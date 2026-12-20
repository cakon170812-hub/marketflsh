begin;
create table dfc_private.infinite_fc_config (
 id int primary key check(id=1), mode text not null default 'paused' check(mode in ('paused','daily','manual')),
 daily_cap numeric(18,3) not null default 0 check(daily_cap>=0),
 manual_remaining numeric(18,3) not null default 0 check(manual_remaining>=0)
);
insert into dfc_private.infinite_fc_config(id) values(1);
create table dfc_private.infinite_fc_ops (
 seq bigint generated always as identity primary key, request_id uuid not null unique, actor uuid not null,
 action text not null check(action in ('configure','grant','send')), destination text,
 amount numeric(18,3), args jsonb not null, result jsonb not null,
 local_day date not null, created_at timestamptz not null default clock_timestamp()
);
create index infinite_fc_ops_day on dfc_private.infinite_fc_ops(local_day) where action='send';
alter table dfc_private.infinite_fc_config enable row level security;
alter table dfc_private.infinite_fc_ops enable row level security;
revoke all on dfc_private.infinite_fc_config,dfc_private.infinite_fc_ops from public, anon, authenticated;

create function public.dfc_infinite_fc_status(p_before bigint default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg dfc_private.infinite_fc_config%rowtype; used numeric; hist jsonb;
begin
 if auth.uid() is null or not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder'; end if;
 select * into strict cfg from dfc_private.infinite_fc_config where id=1;
 select coalesce(sum(amount),0) into used from dfc_private.infinite_fc_ops
  where action='send' and local_day=(clock_timestamp() at time zone 'America/Santo_Domingo')::date;
 select coalesce(jsonb_agg(to_jsonb(h) order by seq desc),'[]'::jsonb) into hist from (
  select seq,action,destination,amount,created_at,request_id,actor,args->>'mode' as mode
  from dfc_private.infinite_fc_ops where p_before is null or seq<p_before order by seq desc limit 30
 ) h;
 return jsonb_build_object('mode',cfg.mode,'daily_cap',cfg.daily_cap,'today_used',used,'manual_remaining',cfg.manual_remaining,
 'available',case cfg.mode when 'daily' then greatest(0,cfg.daily_cap-used) when 'manual' then cfg.manual_remaining else 0 end,'history',hist);
end $$;

create function public.dfc_infinite_fc_action(p_action text,p_request uuid,p_mode text default null,
 p_destination text default null,p_public_id text default null,p_amount numeric default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); cfg dfc_private.infinite_fc_config%rowtype;
 previous dfc_private.infinite_fc_ops%rowtype; d date; used numeric; target_user uuid;
 ref text; bal numeric; receipt bigint; result jsonb; args jsonb;
begin
 if actor is null or not coalesce(public.rf_is_leader(actor),false) then raise exception 'Solo Administrador Líder'; end if;
 if p_request is null or p_action is null or p_action not in ('configure','grant','send') then raise exception 'Solicitud inválida'; end if;
 if p_amount is not null and (p_amount::text in ('NaN','Infinity','-Infinity') or p_amount<=0 or p_amount>999999999999999.999 or p_amount<>round(p_amount,3)) then raise exception 'Importe inválido'; end if;
 args:=jsonb_build_object('action',p_action,'mode',p_mode,'destination',p_destination,'public_id',p_public_id,'amount',p_amount);
 select * into strict cfg from dfc_private.infinite_fc_config where id=1 for update;
 select * into previous from dfc_private.infinite_fc_ops where request_id=p_request;
 if found then
  if previous.actor<>actor or previous.args<>args then raise exception 'Referencia ya usada'; end if;
  return previous.result;
 end if;
 d:=(clock_timestamp() at time zone 'America/Santo_Domingo')::date;
 if p_action='configure' then
  if p_mode is null or p_mode not in ('paused','daily','manual') or ((p_mode='daily')<>(p_amount is not null))
   or p_destination is not null or p_public_id is not null then raise exception 'Configuración inválida'; end if;
  update dfc_private.infinite_fc_config set mode=p_mode,daily_cap=coalesce(p_amount,daily_cap) where id=1;
 elsif p_action='grant' then
  if cfg.mode<>'manual' or p_amount is null or p_mode is not null or p_destination is not null or p_public_id is not null then
   raise exception 'Selecciona el modo de cupo manual y un importe válido'; end if;
  update dfc_private.infinite_fc_config set manual_remaining=manual_remaining+p_amount where id=1;
 else
  if p_amount is null or p_mode is not null or p_destination is null or p_destination not in ('user','admin')
   or (p_destination='admin' and p_public_id is not null) then raise exception 'Envío inválido'; end if;
  if cfg.mode='paused' then raise exception 'El Fondo Infinito está en pausa'; end if;
  if cfg.mode='daily' then
   select coalesce(sum(amount),0) into used from dfc_private.infinite_fc_ops where local_day=d and action='send';
   if used+p_amount>cfg.daily_cap then raise exception 'Tope diario insuficiente'; end if;
  else
   update dfc_private.infinite_fc_config set manual_remaining=manual_remaining-p_amount where id=1 and manual_remaining>=p_amount;
   if not found then raise exception 'Cupo manual insuficiente'; end if;
  end if;
  ref:='Fondo Infinito · '||p_request::text;
  if p_destination='user' then
   select p.id into target_user from public.rf_profiles p where p.public_id=trim(p_public_id)
    and not exists(select 1 from public.rf_domino_bot_claims_v17 b where b.user_id=p.id);
   if not found then raise exception 'Usuario no válido'; end if;
   update public.rf_profiles set balance=balance+p_amount,updated_at=now() where id=target_user returning balance into bal;
   if not found then raise exception 'Usuario no válido'; end if;
   insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
    values(target_user,p_amount,bal,'RECIBIDO_FONDO_INFINITO',ref,actor) returning id into receipt;
   insert into public.rf_incoming_promoter_notifications(recipient_id,promoter_id,receipt_id,amount,balance_after,sender_kind)
    values(target_user,actor,receipt,p_amount,bal,'admin_wallet');
  else
   update public.rf_admin_wallet set balance=balance+p_amount,updated_at=now() where id=1 returning balance into bal;
   if not found then raise exception 'Cartera administrativa no disponible'; end if;
   insert into public.rf_admin_wallet_ledger(delta,balance_after,movement_type,reference,actor_user_id)
    values(p_amount,bal,'RECARGA_FONDO_INFINITO',ref,actor) returning id into receipt;
  end if;
 end if;
 result:=jsonb_build_object('ok',true,'request',p_request,'receipt',receipt);
 insert into dfc_private.infinite_fc_ops(request_id,actor,action,destination,amount,args,result,local_day)
 values(p_request,actor,p_action,case p_destination when 'user' then trim(p_public_id) when 'admin' then 'Cartera administrativa' end,p_amount,args,result,d);
 return result;
end $$;
revoke all on function public.dfc_infinite_fc_status(bigint), public.dfc_infinite_fc_action(text,uuid,text,text,text,numeric) from public, anon, authenticated;
grant execute on function public.dfc_infinite_fc_status(bigint), public.dfc_infinite_fc_action(text,uuid,text,text,text,numeric) to authenticated;
commit;
