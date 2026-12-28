create table if not exists dfc_private.bot_wallet_ids_r21 (
 currency text primary key check(currency in ('diamonds','points')),
 public_id varchar(6) not null unique check(public_id ~ '^[0-9]{6}$'),
 points_balance bigint not null default 0 check(points_balance>=0)
);
create table if not exists dfc_private.bot_wallet_transfers_r21 (
 request_id uuid primary key, actor_id uuid not null, currency text not null check(currency in ('diamonds','points')),
 direction text not null check(direction in ('in','out')), public_id varchar(6) not null,
 amount numeric(18,3) not null check(amount>0), user_id uuid not null,
 points_delta bigint not null default 0, balance_after numeric(18,3) not null, created_at timestamptz not null default now()
);
create index if not exists bot_wallet_transfers_user_points_r21 on dfc_private.bot_wallet_transfers_r21(user_id) where currency='points';
alter table dfc_private.bot_wallet_ids_r21 enable row level security;
alter table dfc_private.bot_wallet_transfers_r21 enable row level security;
revoke all on dfc_private.bot_wallet_ids_r21,dfc_private.bot_wallet_transfers_r21 from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.rf_make_public_id()
 RETURNS character varying
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE candidate varchar(6); attempts integer:=0;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtext('dfc_public_wallet_id_r21'));
 LOOP
  attempts:=attempts+1;
  IF attempts>5000 THEN RAISE EXCEPTION 'No hay un ID disponible'; END IF;
  candidate:=lpad((floor(random()*900000)+100000)::int::text,6,'0');
  EXIT WHEN NOT EXISTS(SELECT 1 FROM public.rf_profiles p WHERE p.public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM public.rf_admin_wallet aw WHERE aw.wallet_public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM public.rf_roulette_wallet rw WHERE rw.wallet_public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_fund_v17 f WHERE f.wallet_public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM dfc_private.bot_wallet_ids_r21 b WHERE b.public_id=candidate);
 END LOOP;
 RETURN candidate;
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_make_wallet_public_id_v08()
 RETURNS character varying
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE candidate varchar(6); attempts integer:=0;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtext('dfc_public_wallet_id_r21'));
 LOOP
  attempts:=attempts+1;
  IF attempts>5000 THEN RAISE EXCEPTION 'No hay un ID disponible'; END IF;
  candidate:=lpad((floor(random()*900000)+100000)::int::text,6,'0');
  EXIT WHEN NOT EXISTS(SELECT 1 FROM public.rf_profiles p WHERE p.public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM public.rf_admin_wallet aw WHERE aw.wallet_public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM public.rf_roulette_wallet rw WHERE rw.wallet_public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_fund_v17 f WHERE f.wallet_public_id=candidate)
   AND NOT EXISTS(SELECT 1 FROM dfc_private.bot_wallet_ids_r21 b WHERE b.public_id=candidate);
 END LOOP;
 RETURN candidate;
END $function$
;
insert into dfc_private.bot_wallet_ids_r21(currency,public_id) select 'diamonds',public.rf_make_wallet_public_id_v08() where not exists(select 1 from dfc_private.bot_wallet_ids_r21 where currency='diamonds');
insert into dfc_private.bot_wallet_ids_r21(currency,public_id) select 'points',public.rf_make_wallet_public_id_v08() where not exists(select 1 from dfc_private.bot_wallet_ids_r21 where currency='points');
create or replace function dfc_private.cup_spendable_points_bot_wallet_r21(u uuid)
returns bigint language sql stable security definer set search_path='' as $$
 select (dfc_private.cup_effective_points_candidate(u)-coalesce((select sum(points) from dfc_private.cup_exchanges where user_id=u),0)+coalesce((select sum(points_delta) from dfc_private.bot_wallet_transfers_r21 where user_id=u and currency='points'),0))::bigint
$$;
revoke all on function dfc_private.cup_spendable_points_bot_wallet_r21(uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.dfc_cup_score_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); v_points bigint; cfg dfc_private.cup_reward_config%rowtype; due timestamptz; rewards jsonb; sid bigint; path_status jsonb; tournament_rewards jsonb;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 v_points:=dfc_private.cup_effective_points_candidate(uid);
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 SELECT id INTO sid FROM dfc_private.copa_vip_scope_candidate WHERE user_id=uid AND tournament_id IS NULL;
 SELECT coalesce(jsonb_agg(jsonb_build_object('scope_id',s.id,'level',p.vip_level,'name',t.name,'amount',l.reward_amount,'currency',l.reward_currency) ORDER BY p.reward_earned_at,s.id,p.vip_level),'[]'::jsonb) INTO tournament_rewards
 FROM dfc_private.copa_vip_scope_candidate s JOIN public.dfc_z37_tournaments t ON t.id=s.tournament_id JOIN dfc_private.copa_vip_path_candidate p ON p.scope_id=s.id JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level
 WHERE s.user_id=uid AND t.state='settled' AND p.reward_earned_at IS NOT NULL AND p.reward_claimed_at IS NULL;
 IF sid IS NOT NULL THEN
  path_status:=dfc_private.copa_vip_path_status_candidate(sid,v_points);
  SELECT coalesce(jsonb_agg(jsonb_build_object('cycle_no',p.vip_level,'amount',l.reward_amount,'currency',l.reward_currency,'earned_at',p.reward_earned_at) ORDER BY p.vip_level),'[]'::jsonb) INTO rewards
  FROM dfc_private.copa_vip_path_candidate p JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level WHERE p.scope_id=sid AND p.reward_earned_at IS NOT NULL AND p.reward_claimed_at IS NULL;
  RETURN jsonb_build_object('enabled',(SELECT enabled FROM dfc_private.cup_feature_control WHERE id=1),'total_points',v_points,'available_points',dfc_private.cup_spendable_points_bot_wallet_r21(uid),'completed_cups',path_status->'vip','cup_claims_enabled',cfg.cup_claims_enabled,'pending_rewards',rewards,'versioned_vip',true,'vip_bonus_enabled',false,'vip_bonus_claimable',false,'tournament_rewards',tournament_rewards)||path_status;
 END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.cycle_no),'[]'::jsonb) INTO rewards FROM
 (SELECT cycle_no,amount,currency,earned_at FROM dfc_private.cup_cycle_rewards WHERE user_id=uid AND claimed_at IS NULL ORDER BY cycle_no LIMIT 100) r;
 due:=dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count);
 RETURN jsonb_build_object('enabled',(SELECT enabled FROM dfc_private.cup_feature_control WHERE id=1),'total_points',v_points,'available_points',dfc_private.cup_spendable_points_bot_wallet_r21(uid),'progress',CASE WHEN v_points<0 THEN v_points ELSE v_points%10000 END,'completed_cups',greatest(v_points,0)/10000,
 'vip',least(10,greatest(v_points,0)/10000),'target',10000,'cup_reward',cfg.cup_reward,'cup_currency',cfg.cup_currency,'cup_claims_enabled',cfg.cup_claims_enabled,
 'pending_rewards',rewards,'tournament_rewards',tournament_rewards,'vip_bonus_enabled',cfg.vip_bonus_enabled,'vip_bonus',cfg.vip_bonus,'vip_currency',cfg.vip_currency,
 'vip_bonus_due',CASE WHEN isfinite(due) THEN due END,
 'vip_bonus_claimable',v_points>=100000 AND cfg.vip_bonus_enabled AND due<=statement_timestamp());
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_shop_status()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
select to_jsonb(c)||jsonb_build_object('available_points',dfc_private.cup_spendable_points_bot_wallet_r21(auth.uid())) from dfc_private.cup_shop_config c where id=1 and auth.uid() is not null $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_shop_exchange(p_request uuid, p_points bigint, p_package_id uuid, p_expected_diamonds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid();c dfc_private.cup_shop_config%rowtype;r dfc_private.cup_exchanges%rowtype;d int;bal numeric;total bigint;
begin
 if u is null or p_request is null or p_points is null or p_expected_diamonds is null then raise exception 'Solicitud incompleta';end if;
 perform dfc_private.cup_user_lock_candidate(u);
 total:=dfc_private.cup_effective_points_candidate(u);
 select * into r from dfc_private.cup_exchanges where user_id=u and request_id=p_request;
 if found then
 if r.points<>p_points or r.package_id is distinct from p_package_id or r.diamonds<>p_expected_diamonds then raise exception 'Solicitud reutilizada';end if;
 else
 select * into strict c from dfc_private.cup_shop_config where id=1 for share;
 if not c.enabled then raise exception 'Tienda desactivada';end if;
 if p_points<c.minimum_points or p_points>dfc_private.cup_spendable_points_bot_wallet_r21(u) then raise exception 'Revisa mínimo y saldo de puntos';end if;
 if p_package_id is null then
 if p_points%c.points_per_diamond<>0 then raise exception 'Importe inválido';end if;
 d:=p_points/c.points_per_diamond;
 else
 select (value->>'diamonds')::int into d from jsonb_array_elements(c.packages) where (value->>'id')::uuid=p_package_id and (value->>'points')::bigint=p_points;
 end if;
 if d is distinct from p_expected_diamonds or d not between 1 and 1000000 then raise exception 'Precio cambiado. Actualiza la tienda';end if;
 insert into dfc_private.cup_exchanges(user_id,request_id,package_id,points,diamonds) values(u,p_request,p_package_id,p_points,d) returning * into r;
 update public.dfc_z15_admin_diamond_vault set balance=balance-d,updated_at=clock_timestamp() where id=1 and balance>=d returning balance into bal;
 if not found then raise exception 'Reserva administrativa insuficiente';end if;
 insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id) values('shop:'||r.id,-d,bal,'CANJE_COPA',u);
 end if;
 return to_jsonb(r)||jsonb_build_object('available_points',dfc_private.cup_spendable_points_bot_wallet_r21(u));
end $function$
;
create or replace function public.dfc_web_admin_bot_wallet_status_r21()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.rf_is_leader(auth.uid()) then raise exception 'Solo Administrador Líder' using errcode='42501'; end if;
 return jsonb_build_object(
 'fc',(select jsonb_build_object('id',wallet_public_id,'balance',balance) from public.rf_domino_bot_fund_v17 where id=1),
 'diamonds',(select jsonb_build_object('id',i.public_id,'balance',v.balance) from dfc_private.bot_wallet_ids_r21 i cross join public.dfc_bot_diamond_vault_z9 v where i.currency='diamonds' and v.id=1),
 'points',(select jsonb_build_object('id',public_id,'balance',points_balance) from dfc_private.bot_wallet_ids_r21 where currency='points'));
end $$;
revoke all on function public.dfc_web_admin_bot_wallet_status_r21() from public,anon,authenticated;
grant execute on function public.dfc_web_admin_bot_wallet_status_r21() to authenticated;
create or replace function public.dfc_web_admin_bot_wallet_transfer_r21(p_currency text,p_direction text,p_public_id text,p_amount numeric,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); u uuid; b numeric; pd bigint:=0; w dfc_private.bot_wallet_ids_r21%rowtype; prev dfc_private.bot_wallet_transfers_r21%rowtype; ev text; dest text:=trim(p_public_id);
begin
 if a is null or not public.rf_is_leader(a) then raise exception 'Solo Administrador Líder' using errcode='42501'; end if;
 if p_currency is null or p_currency not in ('diamonds','points') or p_direction is null or p_direction not in ('in','out') or dest is null or dest !~ '^[0-9]{6}$' or p_request is null or p_amount is null or p_amount not between 0.001 and 1000000 or round(p_amount,3)<>p_amount or (p_currency='points' and trunc(p_amount)<>p_amount) or (p_currency='diamonds' and p_direction='out' and p_amount>2500) then raise exception 'Solicitud inválida'; end if;
 ev:='bot-wallet-r21:'||p_request;
 perform pg_advisory_xact_lock(hashtextextended(ev,0));
 select * into prev from dfc_private.bot_wallet_transfers_r21 where request_id=p_request;
 if found then
  if (prev.actor_id,prev.currency,prev.direction,prev.public_id,prev.amount) is distinct from (a,p_currency,p_direction,dest,p_amount) then raise exception 'Referencia reutilizada';end if;
  return jsonb_build_object('ok',true,'replayed',true,'balance',prev.balance_after,'amount',prev.amount,'reference',p_request);
 end if;
 select * into strict w from dfc_private.bot_wallet_ids_r21 where currency=p_currency;
 if p_direction='in' then
  if dest<>w.public_id then raise exception 'El ID no corresponde a esta cartera';end if;
  u:=a;
 else
  select id into u from public.rf_profiles where public_id=dest;
  if u is null or exists(select 1 from public.rf_domino_bot_claims_v17 where user_id=u) or exists(select 1 from public.rf_domino_bot_fund_v17 where receiver_user_id=u) then raise exception 'ID destinatario no permitido';end if;
 end if;
 if p_currency='diamonds' then
  -- El orden es primero cartera personal y después fondo, igual que la recarga existente.
  if p_direction='in' then
   if not public.dfc_z9_diamond_transfer(u,null,p_amount,ev,'RECARGA_FONDO_BOTS',true,jsonb_build_object('request_id',p_request)) then raise exception 'Débito no confirmado';end if;
   update public.dfc_bot_diamond_vault_z9 set balance=balance+p_amount,updated_at=clock_timestamp() where id=1 returning balance into strict b;
  else
   if not public.dfc_z9_diamond_transfer(null,u,p_amount,ev,'ENVIO_FONDO_BOTS',false,jsonb_build_object('request_id',p_request)) then raise exception 'Crédito no confirmado';end if;
   update public.dfc_bot_diamond_vault_z9 set balance=balance-p_amount,updated_at=clock_timestamp() where id=1 and balance>=p_amount returning balance into b;
   if not found then raise exception 'Saldo de diamantes BOTS insuficiente';end if;
  end if;
  insert into dfc_private.bot_diamond_ledger_r19(event_key,delta,balance_after,movement_type,actor_id,target_id) values(ev,case when p_direction='in' then p_amount else -p_amount end,b,case when p_direction='in' then 'RECARGA_FONDO_BOTS' else 'ENVIO_FONDO_BOTS' end,a,case when p_direction='out' then u end);
 else
  perform dfc_private.cup_user_lock_candidate(u);
  if p_direction='in' then
   if dfc_private.cup_spendable_points_bot_wallet_r21(u)<p_amount then raise exception 'Saldo principal de puntos insuficiente';end if;
   pd:=-p_amount::bigint;
   update dfc_private.bot_wallet_ids_r21 set points_balance=points_balance+p_amount::bigint where currency='points' returning points_balance into strict b;
  else
   pd:=p_amount::bigint;
   update dfc_private.bot_wallet_ids_r21 set points_balance=points_balance-p_amount::bigint where currency='points' and points_balance>=p_amount returning points_balance into b;
   if not found then raise exception 'Saldo de puntos BOTS insuficiente';end if;
  end if;
 end if;
 insert into dfc_private.bot_wallet_transfers_r21(request_id,actor_id,currency,direction,public_id,amount,user_id,points_delta,balance_after) values(p_request,a,p_currency,p_direction,dest,p_amount,u,pd,b);
 return jsonb_build_object('ok',true,'replayed',false,'balance',b,'amount',p_amount,'reference',p_request);
end $$;
revoke all on function public.dfc_web_admin_bot_wallet_transfer_r21(text,text,text,numeric,uuid) from public,anon,authenticated;
grant execute on function public.dfc_web_admin_bot_wallet_transfer_r21(text,text,text,numeric,uuid) to authenticated;
