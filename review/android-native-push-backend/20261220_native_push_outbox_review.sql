-- Review-only native outbox. Requires the companion registration migration.
-- No trigger, cron, network call, real sender, public client policy or reward write.
begin;
create table dfc_native_push_private.outbox (
  id bigint generated always as identity primary key,
  owner uuid not null,
  reward_key text not null check (char_length(reward_key)<=48),
  installation_id uuid not null,
  binding_id uuid not null,
  generation bigint not null,
  state text not null default 'queued' check (state in ('queued','accepted','skipped','unregistered','failed','expired')),
  attempt_count integer not null default 0 check (attempt_count between 0 and 6),
  run_after timestamptz not null default now(),
  expires_at timestamptz not null,
  lease_id uuid,
  lease_until timestamptz,
  finished_at timestamptz,
  unique (owner,reward_key,installation_id,binding_id,generation),
  check ((lease_id is null)=(lease_until is null))
);
alter table dfc_native_push_private.outbox enable row level security;
revoke all on dfc_native_push_private.outbox from public, anon, authenticated, service_role;
-- Keep exact token invalidation separate from explicit sign-out tombstones.
-- A legitimate later token refresh on the same binding still works.
create table dfc_native_push_private.fcm_unregistered (
  token_hash bytea primary key,
  invalidated_at timestamptz not null default now()
);
alter table dfc_native_push_private.fcm_unregistered enable row level security;
revoke all on dfc_native_push_private.fcm_unregistered from public,anon,authenticated,service_role;

create index dfc_native_push_outbox_pending on dfc_native_push_private.outbox(run_after,id) where state='queued';

create function dfc_native_push_private.enqueue(p_owner uuid,p_reward_key text)
returns integer language sql security definer set search_path='' as $$
  with inserted as (
    insert into dfc_native_push_private.outbox(owner,reward_key,installation_id,binding_id,generation,expires_at)
      select p_owner,p_reward_key,d.installation_id,d.binding_id,d.generation,now()+interval '12 hours'
      from dfc_native_push_private.targets(p_owner,p_reward_key) d
      where not exists (select 1 from dfc_native_push_private.fcm_unregistered x where
        x.token_hash=pg_catalog.sha256(pg_catalog.convert_to(d.registration_token,'UTF8')))
      on conflict (owner,reward_key,installation_id,binding_id,generation) do nothing
      returning 1
  ) select count(*)::integer from inserted
$$;

create function dfc_native_push_private.lease(p_limit integer)
returns table (outbox_id bigint, ticket uuid, attempt integer)
language sql security definer set search_path='' as $$
  with expired as (
    select q.id from dfc_native_push_private.outbox q
    where q.state='queued' and (q.expires_at<=now() or q.attempt_count>=6)
      and (q.lease_until is null or q.lease_until<=now())
    order by q.expires_at,q.id for update skip locked limit 160
  ), sweep as (
    update dfc_native_push_private.outbox q set
      state=case when q.expires_at<=now() then 'expired' else 'failed' end,
      lease_id=null,lease_until=null,finished_at=now()
    from expired e where q.id=e.id
  ), ready as (
    select q.id from dfc_native_push_private.outbox q
    where q.state='queued' and q.run_after<=now() and q.expires_at>now()
      and q.attempt_count<6 and (q.lease_until is null or q.lease_until<=now())
    order by q.run_after,q.id for update skip locked limit greatest(0,least(12,coalesce(p_limit,4)))
  )
  update dfc_native_push_private.outbox q set lease_id=pg_catalog.gen_random_uuid(),
    lease_until=least(q.expires_at,now()+interval '2 minutes'),attempt_count=q.attempt_count+1
  from ready r where q.id=r.id returning q.id,q.lease_id,q.attempt_count
$$;

create function dfc_native_push_private.preflight(p_id bigint,p_ticket uuid)
returns table (owner uuid,reward_key text,registration_token text,fingerprint text,ttl_seconds integer)
language sql stable security definer set search_path='' as $$
  select q.owner,q.reward_key,d.registration_token,
    pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(d.registration_token,'UTF8')),'hex'),
    least(300,floor(extract(epoch from least(q.expires_at,q.lease_until)-now()))::integer)
  from dfc_native_push_private.outbox q
  cross join lateral dfc_native_push_private.targets(q.owner,q.reward_key) d
  where q.id=p_id and q.lease_id=p_ticket and q.state='queued'
    and q.lease_until>now()+interval '5 seconds' and q.expires_at>now()+interval '5 seconds'
    and d.installation_id=q.installation_id and d.binding_id=q.binding_id and d.generation=q.generation
    and not exists (select 1 from dfc_native_push_private.fcm_unregistered x where
      x.token_hash=pg_catalog.sha256(pg_catalog.convert_to(d.registration_token,'UTF8')))
$$;

create function dfc_native_push_private.finish(
  p_id bigint,p_ticket uuid,p_result text,p_retry_seconds integer,p_fingerprint text
) returns boolean language plpgsql security definer set search_path='' as $$
declare row_q dfc_native_push_private.outbox%rowtype;
  next_state text;
  next_try timestamptz := now()+pg_catalog.make_interval(secs=>greatest(10,least(1800,coalesce(p_retry_seconds,10))));
  affected integer;
begin
  if p_result is null or p_result not in ('accepted','skipped','unregistered','failed','retry') then return false; end if;
  select * into row_q from dfc_native_push_private.outbox q
    where q.id=p_id and q.lease_id=p_ticket and q.lease_until>now() and q.state='queued' for update;
  if not found then return false; end if;
  if p_result='unregistered' then
    if p_fingerprint is null or p_fingerprint !~ '^[0-9a-f]{64}$' then return false; end if;
    -- Lock only the exact snapshot. If it was already rotated, never blacklist
    -- the replacement. If it rotates afterwards, the new fingerprint is valid.
    perform 1 from dfc_native_push_private.installation d
    where d.installation_id=row_q.installation_id and d.binding_id=row_q.binding_id
      and d.generation=row_q.generation and d.user_id=row_q.owner
      and d.token_hash=pg_catalog.decode(p_fingerprint,'hex') for update;
    if found then
      insert into dfc_native_push_private.fcm_unregistered(token_hash)
        values (pg_catalog.decode(p_fingerprint,'hex')) on conflict do nothing;
      affected:=1;
    else affected:=0; end if;
    if affected=0 then
      -- Rotation or account switch after preflight: never disable the new binding/token.
      if exists(select 1 from dfc_native_push_private.targets(row_q.owner,row_q.reward_key) t
        where t.installation_id=row_q.installation_id and t.binding_id=row_q.binding_id and t.generation=row_q.generation)
      then p_result:='retry'; else p_result:='skipped'; end if;
    end if;
  end if;
  next_state:= case
    when p_result<>'retry' then p_result
    when next_try>=row_q.expires_at then 'expired'
    when row_q.attempt_count>=6 then 'failed'
    else 'queued' end;
  update dfc_native_push_private.outbox q set state=next_state,
    run_after=case when next_state='queued' then next_try else q.run_after end,
    finished_at=case when next_state='queued' then null else now() end,
    lease_id=null,lease_until=null
  where q.id=row_q.id;
  return true;
end $$;

revoke all on function dfc_native_push_private.enqueue(uuid,text) from public,anon,authenticated;
grant execute on function dfc_native_push_private.enqueue(uuid,text) to service_role;
create function public.dfc_native_push_outbox_enqueue(p_owner uuid,p_reward_key text)
returns integer language sql security invoker set search_path=''
as $$select dfc_native_push_private.enqueue(p_owner,p_reward_key)$$;
revoke all on function public.dfc_native_push_outbox_enqueue(uuid,text) from public,anon,authenticated;
grant execute on function public.dfc_native_push_outbox_enqueue(uuid,text) to service_role;

revoke all on function dfc_native_push_private.lease(integer) from public,anon,authenticated;
grant execute on function dfc_native_push_private.lease(integer) to service_role;
create function public.dfc_native_push_outbox_lease(p_limit integer)
returns table (outbox_id bigint, ticket uuid, attempt integer) language sql security invoker set search_path=''
as $$select * from dfc_native_push_private.lease(p_limit)$$;
revoke all on function public.dfc_native_push_outbox_lease(integer) from public,anon,authenticated;
grant execute on function public.dfc_native_push_outbox_lease(integer) to service_role;

revoke all on function dfc_native_push_private.preflight(bigint,uuid) from public,anon,authenticated;
grant execute on function dfc_native_push_private.preflight(bigint,uuid) to service_role;
create function public.dfc_native_push_outbox_preflight(p_id bigint,p_ticket uuid)
returns table (owner uuid,reward_key text,registration_token text,fingerprint text,ttl_seconds integer) language sql security invoker set search_path=''
as $$select * from dfc_native_push_private.preflight(p_id,p_ticket)$$;
revoke all on function public.dfc_native_push_outbox_preflight(bigint,uuid) from public,anon,authenticated;
grant execute on function public.dfc_native_push_outbox_preflight(bigint,uuid) to service_role;

revoke all on function dfc_native_push_private.finish(bigint,uuid,text,integer,text) from public,anon,authenticated;
grant execute on function dfc_native_push_private.finish(bigint,uuid,text,integer,text) to service_role;
create function public.dfc_native_push_outbox_finish(p_id bigint,p_ticket uuid,p_result text,p_retry_seconds integer,p_fingerprint text)
returns boolean language sql security invoker set search_path=''
as $$select dfc_native_push_private.finish(p_id,p_ticket,p_result,p_retry_seconds,p_fingerprint)$$;
revoke all on function public.dfc_native_push_outbox_finish(bigint,uuid,text,integer,text) from public,anon,authenticated;
grant execute on function public.dfc_native_push_outbox_finish(bigint,uuid,text,integer,text) to service_role;
commit;
