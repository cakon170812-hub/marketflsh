-- Z39 review only. Do not deploy until staging validation.
-- Read-only history: never credits balances and never changes gift status.

create schema if not exists dfc_z39_private;
revoke all on schema dfc_z39_private from public, anon;
grant usage on schema dfc_z39_private to authenticated;
create or replace function dfc_z39_private.opened_gifts(p_offset integer, p_limit integer)
returns table(gift_id uuid, amount numeric, created_at timestamptz, expires_at timestamptz, redeemed_at timestamptz, origin_name text, origin_detail text)
language sql stable security definer set search_path = ''
as $$
  select c.id,c.amount,c.created_at,c.expires_at,c.redeemed_at,c.origin_name,c.origin_detail
  from public.dfc_z31_gift_cards c
  where auth.uid() is not null and c.recipient_id = auth.uid() and c.redeemed_at is not null
  order by c.redeemed_at desc,c.id
  limit least(greatest(coalesce(p_limit,50),1),100)
  offset greatest(coalesce(p_offset,0),0);
$$;
revoke all on function dfc_z39_private.opened_gifts(integer,integer) from public, anon;
grant execute on function dfc_z39_private.opened_gifts(integer,integer) to authenticated;
create or replace function public.dfc_z39_opened_gifts(p_offset integer default 0, p_limit integer default 50)
returns table(gift_id uuid, amount numeric, created_at timestamptz, expires_at timestamptz, redeemed_at timestamptz, origin_name text, origin_detail text)
language sql stable security invoker set search_path = ''
as $$
 select * from dfc_z39_private.opened_gifts(p_offset,p_limit);
$$;
revoke all on function public.dfc_z39_opened_gifts(integer,integer) from public, anon;
grant execute on function public.dfc_z39_opened_gifts(integer,integer) to authenticated;

-- Z39 review only: read-only history; apply only after validating production schema.
-- Daily value 10.000 follows 20261118080500_dfc_diamond_flashcards_daily.sql.
-- claim_day is the daily reward date, not the timestamp of collection.

create or replace function public.dfc_z39_opened_diamonds(p_limit integer default 50)
returns table(prize_id uuid,created_on date,amount numeric,origin text,claimed_at timestamptz)
language sql stable security definer set search_path=''
as $$
  select h.prize_id,h.created_on,h.amount,h.origin,h.claimed_at
  from (
    select null::uuid as prize_id,d.claim_day as created_on,10.000::numeric as amount,
           'Recompensa diaria'::text as origin,d.claimed_at as claimed_at
    from public.dfc_diamond_cards_z9 d
    where auth.uid() is not null and d.user_id=auth.uid()
    union all
    select p.id,(p.created_at at time zone 'America/Santo_Domingo')::date,p.amount,p.origin,p.claimed_at
    from public.dfc_z37_points_diamond_cards p
    where auth.uid() is not null and p.user_id=auth.uid() and p.claimed_at is not null
  ) h
  order by h.created_on desc,h.claimed_at desc nulls last,h.prize_id desc nulls last
  limit greatest(1,least(coalesce(p_limit,50),500));
$$;
revoke all on function public.dfc_z39_opened_diamonds(integer) from public,anon,authenticated,service_role;
grant execute on function public.dfc_z39_opened_diamonds(integer) to authenticated;

-- This function must not be used for credits; all credits remain in the existing RPCs.

-- Z39 review: read-only paginated pending transfer notifications.
-- Based on the verified production rf_get_unread_fc_transfers definition.

create or replace function public.rf_z39_unread_fc_transfers(p_after_id bigint default 0)
returns table(notification_id text, receipt_id text, sender_public_id text,
 sender_name text, sender_role text, amount numeric, balance_after numeric, created_at timestamptz)
language sql stable security definer set search_path=''
as $$
 select n.id::text,n.receipt_id::text,
 case when n.sender_kind='admin_wallet' then
   (select aw.wallet_public_id::text from public.rf_admin_wallet aw where aw.id=1)
   else p.public_id::text end,
 case when n.sender_kind='admin_wallet' then 'Cartera Administrativa'
   else coalesce(nullif(trim(p.first_name||' '||p.last_name),''),p.public_id::text) end,
 coalesce(nullif(n.sender_kind,''),case when p.role='leader' then 'leader'::text else 'promoter'::text end),
 n.amount,n.balance_after,n.created_at
 from public.rf_incoming_promoter_notifications n
 left join public.rf_profiles p on p.id=n.promoter_id
 where auth.uid() is not null and n.recipient_id=auth.uid()
 and n.read_at is null and n.id>greatest(0,coalesce(p_after_id,0))
 order by n.id
 limit 100;
$$;
revoke all on function public.rf_z39_unread_fc_transfers(bigint) from public,anon,authenticated,service_role;
grant execute on function public.rf_z39_unread_fc_transfers(bigint) to authenticated;

-- Does not alter balances, payment functions, or existing read timestamps.

-- Z39 / Correccion 01: registro Web Push (REVISION; no desplegar sin configurar el emisor).
-- No modifica saldos, mesas, torneos ni funciones de canje.
-- La clave VAPID privada NUNCA se almacena en estas tablas ni en GitHub.
-- El emisor futuro debe comprobar la sesion vigente antes de cada envio,
-- deduplicar eventos por usuario/recompensa y eliminar endpoints 404/410.

create table public.dfc_z39_push_config (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default false,
  public_key text check (public_key is null or public_key ~ '^[A-Za-z0-9_-]{87}$'),
  check (not enabled or public_key is not null)
);
alter table public.dfc_z39_push_config enable row level security;
revoke all on public.dfc_z39_push_config from public, anon, authenticated;
grant select on public.dfc_z39_push_config to authenticated;
grant all on public.dfc_z39_push_config to service_role;
create policy dfc_z39_push_config_read on public.dfc_z39_push_config
  for select to authenticated using ((select auth.uid()) is not null);
insert into public.dfc_z39_push_config(singleton,enabled) values (true,false);

create table public.dfc_z39_web_push_devices (
  endpoint text primary key check (
    length(endpoint) between 25 and 2048
    and endpoint ~ '^https://(fcm[.]googleapis[.]com|updates[.]push[.]services[.]mozilla[.]com|web[.]push[.]apple[.]com|[a-z0-9-]+[.]push[.]apple[.]com)/[^[:space:]#]+$'
  ),
  user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null references auth.sessions(id) on delete cascade,
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth_key text not null check (auth_key ~ '^[A-Za-z0-9_-]{22}$'),
  updated_at timestamptz not null default now()
);
create index dfc_z39_web_push_devices_user_idx on public.dfc_z39_web_push_devices(user_id);
create index dfc_z39_web_push_devices_session_idx on public.dfc_z39_web_push_devices(session_id);
alter table public.dfc_z39_web_push_devices enable row level security;
revoke all on public.dfc_z39_web_push_devices from public, anon, authenticated;
grant select,insert,update,delete on public.dfc_z39_web_push_devices to authenticated;
grant all on public.dfc_z39_web_push_devices to service_role;
create policy dfc_z39_web_push_devices_read on public.dfc_z39_web_push_devices
  for select to authenticated using (user_id=(select auth.uid()));
create policy dfc_z39_web_push_devices_insert on public.dfc_z39_web_push_devices
  for insert to authenticated with check (
    user_id=(select auth.uid())
    and session_id::text=(select auth.jwt()->>'session_id')
    and exists(select 1 from public.dfc_z39_push_config where singleton and enabled)
  );
create policy dfc_z39_web_push_devices_update on public.dfc_z39_web_push_devices
  for update to authenticated using (user_id=(select auth.uid()))
  with check (
    user_id=(select auth.uid())
    and session_id::text=(select auth.jwt()->>'session_id')
    and exists(select 1 from public.dfc_z39_push_config where singleton and enabled)
  );
create policy dfc_z39_web_push_devices_delete on public.dfc_z39_web_push_devices
  for delete to authenticated using (user_id=(select auth.uid()));

-- Restrict internal forensic view, preserve service/admin backend access.
revoke select on public.rf_v061_possible_legacy_duplicates from public, anon, authenticated;
grant select on public.rf_v061_possible_legacy_duplicates to service_role;
alter function public.rf_domino_has_legal_v11(jsonb,integer,integer,boolean) set search_path='pg_catalog';
alter function public.rf_domino_tiles_pips_v11(jsonb) set search_path='pg_catalog';
