-- Z39 / Correccion 01: registro Web Push (REVISION; no desplegar sin configurar el emisor).
-- No modifica saldos, mesas, torneos ni funciones de canje.
-- La clave VAPID privada NUNCA se almacena en estas tablas ni en GitHub.
-- El emisor futuro debe comprobar la sesion vigente antes de cada envio,
-- deduplicar eventos por usuario/recompensa y eliminar endpoints 404/410.
begin;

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
commit;
