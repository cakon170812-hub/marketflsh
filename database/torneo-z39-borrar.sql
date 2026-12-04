begin;

alter table public.dfc_z37_tournaments
  add column archived_at timestamptz;

do $migration$
declare
  source text;
  patch record;
begin
  -- Reuse the existing refund and prize-release path for an explicit cancellation.
  source := pg_get_functiondef('dfc_private.close_tournament_registration(uuid)'::regprocedure);
  for patch in select * from (values
    ($$close_tournament_registration(p_tournament uuid)$$,
     $$close_tournament_registration(p_tournament uuid, p_cancel boolean)$$),
    ($$  if not found or (v_t.state <> 'open' and (v_t.state <> 'locked' or v_t.entry_closed_at is null)) then return 'unchanged'; end if;$$,
     $$  if not found then return 'unchanged'; end if;
  if p_cancel then
    if v_t.state not in ('draft','open','locked') then return 'unchanged'; end if;
  elsif v_t.state <> 'open' and (v_t.state <> 'locked' or v_t.entry_closed_at is null) then
    return 'unchanged';
  end if;$$),
    ($$  if clock_timestamp() < least(v_t.registration_closes_at, v_t.starts_at) then$$,
     $$  if not p_cancel and clock_timestamp() < least(v_t.registration_closes_at, v_t.starts_at) then$$),
    ($$  if v_count >= v_t.min_players and v_t.state = 'locked' then return 'locked'; end if;
  if v_count >= v_t.min_players then$$,
     $$  if not p_cancel and v_count >= v_t.min_players and v_t.state = 'locked' then return 'locked'; end if;
  if not p_cancel and v_count >= v_t.min_players then$$)
  ) as changes(anchor,replacement) loop
    if (length(source)-length(replace(source,patch.anchor,'')))<>length(patch.anchor) then
      raise exception 'Cambió la lógica de cierre de inscripciones';
    end if;
    source:=replace(source,patch.anchor,patch.replacement);
  end loop;
  execute source;
end;
$migration$;

create or replace function dfc_private.close_tournament_registration(p_tournament uuid)
returns text
language plpgsql set search_path = ''
as $function$
begin
  return dfc_private.close_tournament_registration(p_tournament,false);
end;
$function$;

revoke all on function dfc_private.close_tournament_registration(uuid,boolean) from public,anon,authenticated;

create function public.dfc_z39_admin_remove_tournament(p_tournament uuid)
returns text
language plpgsql security definer set search_path = ''
as $function$
declare
  tournament public.dfc_z37_tournaments%rowtype;
  removal text := 'archived';
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode='42501';
  end if;

  select * into tournament from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then return 'archived'; end if;
  if tournament.archived_at is not null then return 'archived'; end if;

  if tournament.state='draft' and tournament.funded_fc=0
    and not exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_tournament)
    and not exists(select 1 from public.dfc_z37_tournament_funds where tournament_id=p_tournament
      and (fc_signup_gross<>0 or diamond_signup_gross<>0 or fc_rebuy_gross<>0 or diamond_issued_total<>0
        or fc_prize_share<>0 or fc_admin_share<>0)) then
    update public.dfc_z37_tournaments set state='cancelled',frozen_at=now() where id=p_tournament;
  elsif tournament.state in ('draft','open','locked') then
    if dfc_private.close_tournament_registration(p_tournament,true) is distinct from 'cancelled' then
      raise exception 'No se pudo cancelar el torneo ni confirmar las devoluciones';
    end if;
    removal:='cancelled';
  end if;

  update public.dfc_z37_tournaments
    set archived_at=now(),visible=false,updated_at=now()
    where id=p_tournament;
  return removal;
end;
$function$;

revoke all on function public.dfc_z39_admin_remove_tournament(uuid) from public,anon,authenticated;
grant execute on function public.dfc_z39_admin_remove_tournament(uuid) to authenticated;

do $migration$
declare
  source text;
  patch record;
begin
  for patch in select * from (values
    ('public.dfc_z37_admin_tournaments()',
     $$from public.dfc_z37_tournaments order by created_at$$,
     $$from public.dfc_z37_tournaments where archived_at is null order by created_at$$),
    ('public.dfc_z39_public_tournament_signups()',
     $$  where (t.state='draft' and t.visible)
     or t.state in ('open','locked','running','settlement_pending','settled')
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     ))$$,
     $$  where (t.archived_at is null or exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.user_id=auth.uid()
    )) and ((t.state='draft' and t.visible)
     or t.state in ('open','locked','running','settlement_pending','settled')
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     )))$$),
    ('public.dfc_z39_tournament_entry_catalog()',
     $$    'entry_minutes', t.entry_minutes,$$,
     $$    'entry_minutes', t.entry_minutes,
    'archived_at', t.archived_at,$$)
  ) as changes(signature,anchor,replacement) loop
    source:=pg_get_functiondef(to_regprocedure(patch.signature));
    if source is null or (length(source)-length(replace(source,patch.anchor,'')))<>length(patch.anchor) then
      raise exception 'Cambió el listado de torneos: %',patch.signature;
    end if;
    execute replace(source,patch.anchor,patch.replacement);
  end loop;
end;
$migration$;

commit;
