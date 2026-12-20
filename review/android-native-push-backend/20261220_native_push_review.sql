-- DFC Native Push review-only. Does not change Web Push or rewards.
begin;

create schema dfc_native_push_private;
revoke all on schema dfc_native_push_private from public, anon, authenticated;
grant usage on schema dfc_native_push_private to service_role;

create table dfc_native_push_private.installation (
  installation_id uuid primary key,
  installation_proof bytea not null,
  binding_id uuid not null,
  generation bigint not null check (generation between 1 and 9007199254740991),
  user_id uuid not null,
  session_id uuid not null,
  registration_token text,
  token_hash bytea unique,
  updated_at timestamptz not null default now(),
  check ((registration_token is null) = (token_hash is null))
);
alter table dfc_native_push_private.installation enable row level security;
revoke all on dfc_native_push_private.installation from public, anon, authenticated, service_role;
create index dfc_native_push_installation_user on dfc_native_push_private.installation
  (user_id, updated_at) where registration_token is not null;

-- Invoker wrapper is service-only; the private definer checks a real, matching,
-- unexpired GoTrue session because auth.sessions isn't exposed to PostgREST.
create function dfc_native_push_private.bind(
  p_user uuid, p_session uuid, p_installation uuid, p_proof text, p_binding uuid,
  p_generation bigint, p_token text, p_revoke boolean
) returns boolean language plpgsql security definer
set search_path = '' as $$
declare v_proof bytea; v_token_hash bytea; v_done integer := 0;
begin
  if p_user is null or p_session is null or p_installation is null or p_binding is null
      or p_proof is null or p_proof !~ '^[A-Za-z0-9_-]{43}$'
      or p_generation is null or p_generation not between 1 and 9007199254740991
      or p_revoke is null then return false; end if;
  if not exists (select 1 from auth.sessions s where s.id=p_session and s.user_id=p_user
                 and (s.not_after is null or s.not_after>pg_catalog.now())) then return false; end if;
  v_proof := pg_catalog.sha256(pg_catalog.convert_to(p_proof, 'UTF8'));
  if p_revoke then
    -- Tombstone wins over a delayed retry, including identical-generation refresh.
    insert into dfc_native_push_private.installation as d
      (installation_id,installation_proof,binding_id,generation,user_id,session_id)
      values (p_installation,v_proof,p_binding,p_generation,p_user,p_session)
    on conflict (installation_id) do update
      set binding_id=p_binding,generation=p_generation,user_id=p_user,session_id=p_session,
        registration_token=null,token_hash=null,updated_at=pg_catalog.now()
      where d.installation_proof=v_proof and
        ((p_generation>d.generation and p_binding<>d.binding_id) or
         (p_generation=d.generation and p_binding=d.binding_id and p_user=d.user_id and p_session=d.session_id));
    get diagnostics v_done = row_count;
    return v_done=1;
  end if;
  if p_token is null or char_length(p_token) not between 24 and 4096 or p_token !~ '^[A-Za-z0-9_:-]+$' then return false; end if;
  v_token_hash := pg_catalog.sha256(pg_catalog.convert_to(p_token, 'UTF8'));

  -- Serialize the per-account active-device quota, not unrelated accounts.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user::text, 6450317));
  if (select count(*) from dfc_native_push_private.installation d
      where d.user_id=p_user and d.installation_id<>p_installation and
        d.registration_token is not null and d.updated_at>pg_catalog.now()-interval '30 days') >= 20
  then return false; end if;

  insert into dfc_native_push_private.installation as d
    (installation_id,installation_proof,binding_id,generation,user_id,session_id,registration_token,token_hash)
    values (p_installation,v_proof,p_binding,p_generation,p_user,p_session,p_token,v_token_hash)
  on conflict (installation_id) do update
    set binding_id=excluded.binding_id,generation=excluded.generation,user_id=excluded.user_id,
      session_id=excluded.session_id,registration_token=excluded.registration_token,
      token_hash=excluded.token_hash,updated_at=pg_catalog.now()
    where d.installation_proof=v_proof and
      ((p_generation>d.generation and p_binding<>d.binding_id) or
       (p_generation=d.generation and p_binding=d.binding_id and p_user=d.user_id
        and p_session=d.session_id and d.registration_token is not null));
  get diagnostics v_done = row_count;
  return v_done=1;
exception when unique_violation then
  -- Do not expose token contents or which installation already has this token.
  return false;
end $$;
revoke all on function dfc_native_push_private.bind(uuid,uuid,uuid,text,uuid,bigint,text,boolean)
  from public, anon, authenticated;
grant execute on function dfc_native_push_private.bind(uuid,uuid,uuid,text,uuid,bigint,text,boolean)
  to service_role;

create function public.dfc_native_push_bind(
  p_user uuid, p_session uuid, p_installation uuid, p_proof text, p_binding uuid,
  p_generation bigint, p_token text, p_revoke boolean
) returns boolean language sql security invoker set search_path = ''
as $$select dfc_native_push_private.bind(p_user,p_session,p_installation,p_proof,p_binding,p_generation,p_token,p_revoke)$$;
revoke all on function public.dfc_native_push_bind(uuid,uuid,uuid,text,uuid,bigint,text,boolean)
  from public, anon, authenticated;
grant execute on function public.dfc_native_push_bind(uuid,uuid,uuid,text,uuid,bigint,text,boolean)
  to service_role;

-- Private FCM sender only. A nonexistent, wrong-owner, expired, or settled key
-- yields zero devices and never calls the claim functions.
create function dfc_native_push_private.targets(p_user uuid, p_key text)
returns table (installation_id uuid, binding_id uuid, generation bigint, registration_token text)
language plpgsql stable security definer set search_path = '' as $$
declare v_id text; v_kind text; v_pending boolean := false;
begin
  if p_user is null or p_key is null or char_length(p_key)>48 then return; end if;
  v_kind := split_part(p_key, ':', 1); v_id := substr(p_key, char_length(v_kind)+2);
  if v_kind in ('flash','prize') and v_id ~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then
    if v_kind='flash' then
      select exists(select 1 from public.dfc_z31_gift_cards g
        where g.id=v_id::uuid and g.recipient_id=p_user and g.redeemed_at is null
          and g.refund_at is null and g.expired_acknowledged_at is null
          and (g.expires_at is null or g.expires_at>pg_catalog.now())) into v_pending;
    else
      select (exists(select 1 from public.dfc_z37_points_diamond_cards d
        where d.id=v_id::uuid and d.user_id=p_user and d.claimed_at is null) or
        exists(select 1 from dfc_private.cup_exchanges d
        where d.id=v_id::uuid and d.user_id=p_user and d.claimed_at is null)) into v_pending;
    end if;
  elsif v_kind='daily' and v_id ~ '^\d{4}-\d{2}-\d{2}$' then
    select exists(select 1 from public.dfc_z9_card_window(p_user) w
      where w.last_day>=w.first_day and w.last_day::text=v_id
        and dfc_private.z40_diamond_eligible(p_user,w.last_day)
        and not exists(select 1 from public.dfc_diamond_cards_z9 c
          where c.user_id=p_user and c.claim_day=w.last_day)) into v_pending;
  elsif v_kind='transfer' and v_id ~ '^[1-9][0-9]{0,18}$' then
    if v_id::numeric <= 9223372036854775807 then
      select exists(select 1 from public.rf_incoming_promoter_notifications n
        where n.id=v_id::bigint and n.recipient_id=p_user and n.read_at is null) into v_pending;
    end if;
  end if;
  if not v_pending then return; end if;
  return query select d.installation_id,d.binding_id,d.generation,d.registration_token
    from dfc_native_push_private.installation d join auth.sessions s on s.id=d.session_id and s.user_id=d.user_id
    where d.user_id=p_user and d.registration_token is not null
      and d.updated_at>pg_catalog.now()-interval '30 days'
      and (s.not_after is null or s.not_after>pg_catalog.now());
end $$;
revoke all on function dfc_native_push_private.targets(uuid,text) from public, anon, authenticated;
grant execute on function dfc_native_push_private.targets(uuid,text) to service_role;

create function public.dfc_native_push_targets(p_user uuid, p_key text)
returns table (installation_id uuid, binding_id uuid, generation bigint, registration_token text)
language sql stable security invoker set search_path = ''
as $$select * from dfc_native_push_private.targets(p_user,p_key)$$;
revoke all on function public.dfc_native_push_targets(uuid,text) from public, anon, authenticated;
grant execute on function public.dfc_native_push_targets(uuid,text) to service_role;
commit;
