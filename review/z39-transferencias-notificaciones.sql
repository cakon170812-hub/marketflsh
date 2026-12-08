-- Z39 review: read-only paginated pending transfer notifications.
-- Based on the verified production rf_get_unread_fc_transfers definition.
begin;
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
 join public.rf_profiles p on p.id=n.promoter_id
 where auth.uid() is not null and n.recipient_id=auth.uid()
 and n.read_at is null and n.id>greatest(0,coalesce(p_after_id,0))
 order by n.id
 limit 100;
$$;
revoke all on function public.rf_z39_unread_fc_transfers(bigint) from public,anon,authenticated,service_role;
grant execute on function public.rf_z39_unread_fc_transfers(bigint) to authenticated;
commit;
-- Does not alter balances, payment functions, or existing read timestamps.
