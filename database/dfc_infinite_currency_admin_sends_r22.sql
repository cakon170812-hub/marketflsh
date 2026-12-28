alter table dfc_private.infinite_fc_config drop constraint infinite_fc_config_mode_check;
alter table dfc_private.infinite_fc_config add constraint infinite_fc_config_mode_check check(mode in ('paused','daily','manual','unlimited'));
create table if not exists dfc_private.infinite_diamond_send_r22 (
 request_id uuid primary key, actor uuid not null, public_id varchar(6) not null, destination text not null,
 amount numeric(18,3) not null check(amount>0), target_id uuid, result jsonb not null, created_at timestamptz not null default clock_timestamp()
);
alter table dfc_private.infinite_diamond_send_r22 enable row level security;
revoke all on dfc_private.infinite_diamond_send_r22 from public,anon,authenticated;
create or replace function dfc_private.infinite_target_r22(currency text, public_id text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare dest text:=trim(public_id); p public.rf_profiles%rowtype;
begin
 if currency is null or currency not in ('fc','diamonds') or dest is null or dest !~ '^[0-9]{6}$' then raise exception 'ID o moneda inválidos';end if;
 if exists(select 1 from dfc_private.bot_wallet_ids_r21 b where b.public_id=dest) then
   if currency='diamonds' and exists(select 1 from dfc_private.bot_wallet_ids_r21 b where b.public_id=dest and b.currency='diamonds') then
    return jsonb_build_object('kind','bots','name','Diamantes BOTS','id',dest);
   end if;
   raise exception 'El ID corresponde a otra moneda';
 end if;
 if exists(select 1 from public.rf_domino_bot_fund_v17 where wallet_public_id=dest) then
  if currency<>'fc' then raise exception 'El ID corresponde a Flash Coin';end if;
  return jsonb_build_object('kind','bots','name','Flash Coin BOTS','id',dest);
 end if;
 if exists(select 1 from public.rf_admin_wallet where wallet_public_id=dest) then
  if currency<>'fc' then raise exception 'El ID corresponde a Flash Coin';end if;
  return jsonb_build_object('kind','admin','name','Cartera administrativa Flash Coin','id',dest);
 end if;
 if exists(select 1 from public.rf_roulette_wallet where wallet_public_id=dest) then
  if currency<>'fc' then raise exception 'El ID corresponde a Flash Coin';end if;
  return jsonb_build_object('kind','roulette','name','Cartera de ruleta Flash Coin','id',dest);
 end if;
 select * into p from public.rf_profiles r where r.public_id=dest;
 if not found or exists(select 1 from public.rf_domino_bot_claims_v17 where user_id=p.id) or exists(select 1 from public.rf_domino_bot_fund_v17 where receiver_user_id=p.id) then raise exception 'ID de usuario no válido';end if;
 return jsonb_build_object('kind','user','name',coalesce(nullif(trim(concat_ws(' ',p.first_name,p.last_name)),''),'Usuario'),'id',dest,'user_id',p.id);
end $$;
revoke all on function dfc_private.infinite_target_r22(text,text) from public,anon,authenticated;
create or replace function public.dfc_infinite_fund_target_r22(p_currency text,p_public_id text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.rf_is_leader(auth.uid()) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 return dfc_private.infinite_target_r22(p_currency,p_public_id)-'user_id';
end $$;
revoke all on function public.dfc_infinite_fund_target_r22(text,text) from public,anon,authenticated;
grant execute on function public.dfc_infinite_fund_target_r22(text,text) to authenticated;
CREATE OR REPLACE FUNCTION public.dfc_infinite_fc_action(p_action text, p_request uuid, p_mode text DEFAULT NULL::text, p_destination text DEFAULT NULL::text, p_public_id text DEFAULT NULL::text, p_amount numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 actor uuid:=auth.uid(); cfg dfc_private.infinite_fc_config%rowtype;
 previous dfc_private.infinite_fc_ops%rowtype; d date; used numeric; target_user uuid;
 ref text; bal numeric; receipt bigint; result jsonb; args jsonb; target jsonb; kind text;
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
  if p_mode is null or p_mode not in ('paused','daily','manual','unlimited') or ((p_mode='daily')<>(p_amount is not null))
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
  elsif cfg.mode='manual' then
   update dfc_private.infinite_fc_config set manual_remaining=manual_remaining-p_amount where id=1 and manual_remaining>=p_amount;
   if not found then raise exception 'Cupo manual insuficiente'; end if;
  end if;
  ref:='Fondo Infinito · '||p_request::text;
  if p_destination='user' then
   target:=dfc_private.infinite_target_r22('fc',p_public_id);kind:=target->>'kind';
  else kind:='admin';end if;
  if kind='bots' then
   perform public.rf_domino_bot_book_v17(p_amount,'RECARGA_FONDO_INFINITO',actor,null);
   select balance into bal from public.rf_domino_bot_fund_v17 where id=1;
  elsif kind='roulette' then
   update public.rf_roulette_wallet set balance=balance+p_amount,updated_at=now() where id=1 returning balance into strict bal;
   insert into public.rf_roulette_wallet_ledger(delta,balance_after,movement_type,reference,actor_user_id) values(p_amount,bal,'RECARGA_FONDO_INFINITO',ref,actor) returning id into receipt;
  elsif kind='user' then
   target_user:=(target->>'user_id')::uuid;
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
 result:=jsonb_build_object('ok',true,'request',p_request,'receipt',receipt,'destination_name',target->>'name','balance',bal);
 insert into dfc_private.infinite_fc_ops(request_id,actor,action,destination,amount,args,result,local_day)
 values(p_request,actor,p_action,case p_destination when 'user' then trim(p_public_id) when 'admin' then 'Cartera administrativa' end,p_amount,args,result,d);
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_infinite_fc_status(p_before bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 'available',case cfg.mode when 'daily' then greatest(0,cfg.daily_cap-used) when 'manual' then cfg.manual_remaining when 'unlimited' then null else 0 end,'unlimited',cfg.mode='unlimited','history',hist);
end $function$
;
create or replace function public.dfc_infinite_diamond_send_r22(p_public_id text,p_amount numeric,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); target jsonb; u uuid; b numeric; ev text; prior dfc_private.infinite_diamond_send_r22%rowtype; result jsonb; dest text:=trim(p_public_id);
begin
 if a is null or not public.rf_is_leader(a) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 if p_request is null or dest is null or dest !~ '^[0-9]{6}$' or p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity') or p_amount<0.001 or p_amount>1000000 or round(p_amount,3)<>p_amount then raise exception 'ID o cantidad inválidos (máximo 1,000,000 por operación)' using errcode='22023';end if;
 ev:='infinite-diamond-r22:'||p_request;
 perform pg_advisory_xact_lock(hashtextextended(ev,0));
 select * into prior from dfc_private.infinite_diamond_send_r22 where request_id=p_request;
 if found then
  if (prior.actor,prior.public_id,prior.amount) is distinct from (a,dest,p_amount) then raise exception 'Referencia ya usada' using errcode='22023';end if;
  return prior.result||jsonb_build_object('replayed',true);
 end if;
 target:=dfc_private.infinite_target_r22('diamonds',dest);
 if target->>'kind'='bots' then
  update public.dfc_bot_diamond_vault_z9 set balance=balance+p_amount,updated_at=clock_timestamp() where id=1 returning balance into strict b;
  insert into dfc_private.bot_diamond_ledger_r19(event_key,delta,balance_after,movement_type,actor_id) values(ev,p_amount,b,'RECARGA_FONDO_INFINITO',a);
 else
  u:=(target->>'user_id')::uuid;
  if u is null then raise exception 'Destino inválido';end if;
  if not public.dfc_z9_diamond_transfer(null,u,p_amount,ev,'RECIBIDO_FONDO_INFINITO',false,jsonb_build_object('administrator',a,'request_id',p_request)) then raise exception 'Crédito no confirmado';end if;
  select balance into strict b from public.dfc_diamond_wallet_z9 where user_id=u;
 end if;
 result:=jsonb_build_object('ok',true,'request',p_request,'amount',p_amount,'destination_name',target->>'name','public_id',dest,'balance',b,'replayed',false);
 insert into dfc_private.infinite_diamond_send_r22(request_id,actor,public_id,destination,amount,target_id,result) values(p_request,a,dest,target->>'kind',p_amount,u,result);
 return result;
end $$;
revoke all on function public.dfc_infinite_diamond_send_r22(text,numeric,uuid) from public,anon,authenticated;
grant execute on function public.dfc_infinite_diamond_send_r22(text,numeric,uuid) to authenticated;
create or replace function public.dfc_infinite_diamond_history_r22()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.rf_is_leader(auth.uid()) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) from (select public_id,amount,created_at,request_id,result->>'destination_name' as destination_name from dfc_private.infinite_diamond_send_r22 order by created_at desc limit 30) r);
end $$;
revoke all on function public.dfc_infinite_diamond_history_r22() from public,anon,authenticated;
grant execute on function public.dfc_infinite_diamond_history_r22() to authenticated;
revoke all on function public.dfc_infinite_fc_action(text,uuid,text,text,text,numeric), public.dfc_infinite_fc_status(bigint) from public,anon,authenticated;
grant execute on function public.dfc_infinite_fc_action(text,uuid,text,text,text,numeric), public.dfc_infinite_fc_status(bigint) to authenticated;
