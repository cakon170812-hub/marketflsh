create table if not exists dfc_private.tournament_notice_reads_r24(
 user_id uuid not null,event_id uuid not null,read_at timestamptz not null default clock_timestamp(),primary key(user_id,event_id)
);
alter table dfc_private.tournament_notice_reads_r24 enable row level security;
revoke all on dfc_private.tournament_notice_reads_r24 from public,anon,authenticated;
create or replace function dfc_private.tournament_notice_stages_r24()
returns table(event_id uuid,tournament_id uuid,tournament_name text,starts_at timestamptz,due_at timestamptz,expires_at timestamptz,minutes integer,state text,registration_closes_at timestamptz)
language sql stable security definer set search_path='' as $$
 with stages as (
 select t.id,t.name,t.starts_at,t.state,t.registration_closes_at,c.schedule_revision,s.m,
 t.starts_at-make_interval(mins=>s.m) as due,
 lead(t.starts_at-make_interval(mins=>s.m)) over(partition by t.id order by s.m desc) as next_due,
 least(coalesce(t.entry_closed_at,'infinity'::timestamptz),t.starts_at+make_interval(mins=>coalesce(t.entry_minutes,3))) as end_at
 from public.dfc_orbita_config c join public.dfc_z37_tournaments t on t.id=c.tournament_id
 cross join lateral (select distinct unnest(array[c.minutes,0]||coalesce(c.reminders,'{}'::integer[])) as m) s
 where c.enabled and t.visible and t.archived_at is null and t.state in ('scheduled','open','locked','running')
 and t.starts_at+make_interval(mins=>coalesce(t.entry_minutes,3))>now()
 and s.m between 0 and 10080
 )
 select md5(id::text||':'||coalesce(schedule_revision::text,'')||':'||extract(epoch from stages.starts_at)::text||':'||m)::uuid,
 id,name,stages.starts_at,due,least(coalesce(next_due,end_at),end_at),m,stages.state,stages.registration_closes_at
 from stages where due<=now() and now()<least(coalesce(next_due,end_at),end_at)
$$;
revoke all on function dfc_private.tournament_notice_stages_r24() from public,anon,authenticated;
create or replace function dfc_private.tournament_notice_eligible_r24(p_user uuid,p_tournament uuid,p_state text,p_close timestamptz,p_minutes integer)
returns boolean language sql stable security definer set search_path='' as $$
 select p_user is not null and not exists(select 1 from public.rf_domino_bot_claims_v17 b where b.user_id=p_user)
 and (exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=p_tournament and p.user_id=p_user and p.status='registered' and p.signup_cancelled_at is null and p.eliminated_at is null and p.entry_confirmed_at is null)
 or (p_minutes>0 and p_state='open' and now()<p_close and not exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=p_tournament and p.user_id=p_user and (p.signup_cancelled_at is null or not p.signup_voluntary_cancelled))))
$$;
revoke all on function dfc_private.tournament_notice_eligible_r24(uuid,uuid,text,timestamptz,integer) from public,anon,authenticated;
create or replace function public.dfc_tournament_countdown_notices_r24()
returns setof jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',s.event_id,'tournament_id',s.tournament_id,'tournament_name',s.tournament_name,'created_at',s.due_at,'starts_at',s.starts_at,'expires_at',s.expires_at,'minutes',s.minutes,'server_now',now())
 from dfc_private.tournament_notice_stages_r24() s
 where auth.uid() is not null and dfc_private.tournament_notice_eligible_r24(auth.uid(),s.tournament_id,s.state,s.registration_closes_at,s.minutes)
 and not exists(select 1 from dfc_private.tournament_notice_reads_r24 r where r.user_id=auth.uid() and r.event_id=s.event_id)
 order by s.due_at desc,s.tournament_id
$$;
revoke all on function public.dfc_tournament_countdown_notices_r24() from public,anon,authenticated;
grant execute on function public.dfc_tournament_countdown_notices_r24() to authenticated;
create or replace function public.dfc_tournament_countdown_read_r24(p_event uuid)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Inicia sesión' using errcode='42501';end if;
 if p_event is null then raise exception 'Aviso inválido';end if;
 if exists(select 1 from dfc_private.tournament_notice_reads_r24 r where r.user_id=auth.uid() and r.event_id=p_event) then return true;end if;
 if not exists(select 1 from dfc_private.tournament_notice_stages_r24() s where s.event_id=p_event and dfc_private.tournament_notice_eligible_r24(auth.uid(),s.tournament_id,s.state,s.registration_closes_at,s.minutes)) then return false;end if;
 insert into dfc_private.tournament_notice_reads_r24(user_id,event_id) values(auth.uid(),p_event) on conflict do nothing;
 return true;
end $$;
revoke all on function public.dfc_tournament_countdown_read_r24(uuid) from public,anon,authenticated;
grant execute on function public.dfc_tournament_countdown_read_r24(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.dfc_push_batch42(candidate jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare priv text; pub text; batch jsonb;
begin
 perform pg_advisory_xact_lock(72424551);
 select decrypted_secret into priv from vault.decrypted_secrets where name='dfc42_vapid';
 if priv is null then
  perform vault.create_secret(candidate->>'privateKey','dfc42_vapid');
  priv:=candidate->>'privateKey';
  update public.dfc_z39_push_config set enabled=true,public_key=candidate->>'publicKey' where singleton;
 end if;
 select public_key into pub from public.dfc_z39_push_config where singleton;
 with devices as materialized (
 select d.*,encode(sha256(convert_to(d.endpoint,'UTF8')),'hex') device
 from public.dfc_z39_web_push_devices d join auth.sessions s on s.id=d.session_id and s.user_id=d.user_id
 where (s.not_after is null or s.not_after>now()) and exists(select 1 from public.dfc_z39_push_config where enabled)),
 recipients as (select distinct user_id from devices),
 stages as materialized (select * from dfc_private.tournament_notice_stages_r24()),
 eligible as (
 select u.user_id, x.reward from recipients u cross join lateral (
 select 'flash:'||g.id reward from public.dfc_z31_gift_cards g where g.recipient_id=u.user_id and g.redeemed_at is null and g.refund_at is null and g.expired_acknowledged_at is null and (g.expires_at is null or g.expires_at>now())
 union all select 'prize:'||id from public.dfc_z37_points_diamond_cards where user_id=u.user_id and claimed_at is null
 union all select 'prize:'||id from dfc_private.cup_exchanges where user_id=u.user_id and claimed_at is null
 union all select 'transfer:'||id from public.rf_incoming_promoter_notifications where recipient_id=u.user_id and read_at is null
 union all select 'daily:'||w.last_day::text from public.dfc_z9_card_window(u.user_id) w where w.last_day>=w.first_day and dfc_private.z40_diamond_eligible(u.user_id,w.last_day) and not exists(select 1 from public.dfc_diamond_cards_z9 c where c.user_id=u.user_id and c.claim_day=w.last_day)
 union all select 'countdown:'||s.event_id from stages s where dfc_private.tournament_notice_eligible_r24(u.user_id,s.tournament_id,s.state,s.registration_closes_at,s.minutes) and not exists(select 1 from dfc_private.tournament_notice_reads_r24 r where r.user_id=u.user_id and r.event_id=s.event_id)
 ) x),
 ready as (select d.user_id,d.device,e.reward from eligible e join devices d using(user_id)
 left join dfc_private.push42_log l on l.owner=d.user_id and l.device=d.device and l.reward=e.reward
 where l.ticket is null or (l.attempt<4 and coalesce(l.code,0) not between 200 and 299 and l.ts<now()-interval '3 minutes')
 order by l.ts nulls first limit 24),
 claimed as (insert into dfc_private.push42_log as l(owner,device,reward) select * from ready
 on conflict(owner,device,reward) do update set ts=now(),attempt=l.attempt+1,code=null,ticket=gen_random_uuid()
 returning ticket,owner,device,reward)
 select jsonb_agg(jsonb_build_object('ticket',c.ticket,'owner',c.owner,'reward',c.reward,'endpoint',d.endpoint,'p256dh',d.p256dh,'auth_key',d.auth_key,'countdown',case when s.event_id is not null then jsonb_build_object('tournament_id',s.tournament_id,'name',s.tournament_name,'starts_at',s.starts_at,'expires_at',s.expires_at,'minutes',s.minutes) end)) into batch from claimed c join devices d on d.device=c.device and d.user_id=c.owner left join stages s on c.reward='countdown:'||s.event_id;
 return jsonb_build_object('publicKey',pub,'privateKey',priv,'jobs',coalesce(batch,'[]'::jsonb));
end $function$
;
revoke all on function public.dfc_push_batch42(jsonb) from public,anon,authenticated;
grant execute on function public.dfc_push_batch42(jsonb) to service_role;
