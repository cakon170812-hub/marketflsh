begin;

alter table dfc_private.domino_voice_notes
  drop constraint domino_voice_notes_audio_check,
  add constraint domino_voice_notes_audio_check
    check (octet_length(audio) between 1 and 16777216);

do $migration$
declare
  source text;
begin
  source := pg_get_functiondef('public.dfc_domino_send_voice(bigint,uuid,text,text)'::regprocedure);
  if source !~ 'length\(p_audio\) NOT BETWEEN 1 AND (699052|6990508)\s'
     or source !~ 'octet_length\(clip\) NOT BETWEEN 1 AND (524288|5242880)\s' then
    raise exception 'No se reconocieron los límites de voz del servidor';
  end if;
  -- 16 MiB binary, rounded up to the next base64 block.
  source := regexp_replace(source, 'length\(p_audio\) NOT BETWEEN 1 AND [0-9]+',
    'length(p_audio) NOT BETWEEN 1 AND 22369624');
  source := regexp_replace(source, 'octet_length\(clip\) NOT BETWEEN 1 AND [0-9]+',
    'octet_length(clip) NOT BETWEEN 1 AND 16777216');
  execute source;

  source := pg_get_functiondef('public.dfc_domino_read_voice(bigint,uuid)'::regprocedure);
  if position('interval ''10 minutes''' in source)=0 then
    raise exception 'No se reconoció la vigencia de la lectura de voz';
  end if;
  execute replace(source,'interval ''10 minutes''','interval ''48 hours''');
end;
$migration$;

create or replace function public.dfc_domino_voice_history(p_table_id bigint)
returns table(id uuid, sender_name text, created_at timestamptz, mine boolean)
language sql stable security definer set search_path = ''
as $function$
  select recent.id,recent.sender_name,recent.created_at,recent.mine
  from (
    select n.id,
      coalesce(nullif(trim(concat_ws(' ',p.first_name,p.last_name)),''),'Jugador') as sender_name,
      n.created_at,n.sender_id=auth.uid() as mine
    from dfc_private.domino_voice_notes n
    join public.rf_profiles p on p.id=n.sender_id
    where n.table_id=p_table_id and n.created_at>statement_timestamp()-interval '48 hours'
      and exists (
        select 1 from public.rf_domino_seats s
        where s.table_id=n.table_id and s.user_id=auth.uid() and s.state='active'
          and s.joined_at<=n.created_at
      )
      and not exists (
        select 1 from public.dfc_mod_blocked_users_v002 b
        where b.blocker_id=auth.uid() and b.blocked_id=n.sender_id
      )
    order by n.created_at desc,n.id desc limit 48
  ) recent
  order by recent.created_at,recent.id
$function$;

create or replace function public.dfc_domino_list_voice(p_table_id bigint)
returns table(id uuid, sender_name text, created_at timestamptz)
language sql stable security invoker set search_path = ''
as $function$
  select h.id,h.sender_name,h.created_at
  from public.dfc_domino_voice_history(p_table_id) h where not h.mine
  order by h.created_at,h.id
$function$;

revoke all on function public.dfc_domino_voice_history(bigint) from public,anon,authenticated;
grant execute on function public.dfc_domino_voice_history(bigint) to authenticated;

do $retention$
declare
  voice_job bigint;
begin
  select jobid into strict voice_job from cron.job where jobname='dfc-expire-domino-voice';
  perform cron.alter_job(voice_job,command=>
    'delete from dfc_private.domino_voice_notes where created_at <= now() - interval ''7 days''',
    active=>true);
end;
$retention$;

commit;
