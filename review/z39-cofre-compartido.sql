-- Z39 review only. Do not deploy until staging validation.
-- Read-only history: never credits balances and never changes gift status.
begin;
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
commit;
