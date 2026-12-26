
-- Copas locales persistentes: activación explícita por mesa, sin migración de saldo histórico.
create table dfc_private.local_cup_settings (
 kind text not null check(kind in ('normal','points')), scope_key text not null,
 enabled boolean not null default false, minimum_points bigint not null check(minimum_points>0),
 custom_enabled boolean not null default true, packages bigint[] not null,
 primary key(kind,scope_key)
);
create table dfc_private.local_cup_hands (
 hand_id bigint primary key, kind text not null, scope_key text not null, config_id bigint not null,
 foreign key(kind,scope_key) references dfc_private.local_cup_settings(kind,scope_key)
);
create table dfc_private.local_cup_accounts (
 user_id uuid not null, kind text not null, scope_key text not null, config_id bigint not null,
 net_points bigint not null default 0, withdrawn bigint not null default 0 check(withdrawn>=0),
 high_points bigint not null default 0 check(high_points>=0),
 primary key(user_id,kind,scope_key),
 foreign key(kind,scope_key) references dfc_private.local_cup_settings(kind,scope_key)
);
create table dfc_private.local_cup_withdrawals (
 user_id uuid not null, request_id uuid not null, kind text not null, scope_key text not null,
 points bigint not null check(points>0), custom boolean not null, created_at timestamptz not null default clock_timestamp(),
 primary key(user_id,request_id)
);
create table dfc_private.local_cup_rewards (
 user_id uuid not null, kind text not null, scope_key text not null, level integer not null,
 amount numeric not null check(amount>0), currency text not null check(currency in ('fc','diamonds')),
 sponsor uuid, issued_at timestamptz, chest_id uuid,
 primary key(user_id,kind,scope_key,level)
);
create table dfc_private.local_cup_diamond_chests (
 id uuid primary key, user_id uuid not null, amount numeric not null check(amount>0),
 origin text not null, created_at timestamptz not null default clock_timestamp(), claimed_at timestamptz
);
create index local_cup_diamond_pending on dfc_private.local_cup_diamond_chests(user_id) where claimed_at is null;
alter table dfc_private.local_cup_settings enable row level security;
alter table dfc_private.local_cup_hands enable row level security;
alter table dfc_private.local_cup_accounts enable row level security;
alter table dfc_private.local_cup_withdrawals enable row level security;
alter table dfc_private.local_cup_rewards enable row level security;
alter table dfc_private.local_cup_diamond_chests enable row level security;
revoke all on dfc_private.local_cup_settings,dfc_private.local_cup_hands,dfc_private.local_cup_accounts,dfc_private.local_cup_withdrawals,dfc_private.local_cup_rewards,dfc_private.local_cup_diamond_chests from public,anon,authenticated;

-- La configuración se fija al comenzar una mano y nunca se mezcla con torneos.
create function dfc_private.local_cup_snapshot() returns trigger language plpgsql set search_path='' as $$
begin
 insert into dfc_private.local_cup_hands(hand_id,kind,scope_key,config_id)
 select new.hand_id,s.kind,s.scope_key,new.config_id from dfc_private.copa_vip_config_candidate c
 join dfc_private.local_cup_settings s on (s.kind='normal' and s.scope_key=c.normal_config_id::text or s.kind='points' and s.scope_key=c.points_config_id::text)
 where c.id=new.config_id and c.tournament_id is null and s.enabled on conflict do nothing;
 return new;
end $$;
create trigger dfc_local_cup_snapshot after insert on dfc_private.personal_copa_hand_rule_candidate
 for each row execute function dfc_private.local_cup_snapshot();

create function dfc_private.local_cup_progress(p_config bigint,p_high bigint,p_net bigint) returns jsonb language sql stable set search_path='' as $$
 with lv as(select vip_level,target_points::numeric goal,sum(target_points::numeric) over(order by vip_level) threshold
 from dfc_private.copa_vip_level_candidate where config_id=p_config),
 stats as(select coalesce(max(vip_level),0) levels,coalesce(max(threshold),0) total,
 coalesce((select goal from lv order by vip_level desc limit 1),1) last_goal,
 coalesce(max(vip_level) filter(where threshold<=p_high),0) completed,
 coalesce(max(threshold) filter(where threshold<=p_high),0) completed_threshold from lv),
 cycles as(select *,case when p_high>=total and levels>0 then floor((p_high-total)/last_goal) else 0 end extra from stats),
 x as(select completed+extra as vip,completed_threshold+extra*last_goal as start_at,
 coalesce((select goal from lv where vip_level=completed+1),last_goal) as target from cycles)
 select jsonb_build_object('vip',vip::text,'progress',least(target,greatest(0,p_net-start_at))::text,'target',target::text) from x
$$;

create function dfc_private.local_cup_record(p_hand bigint,p_user uuid,p_delta bigint) returns boolean language plpgsql set search_path='' as $$
declare h dfc_private.local_cup_hands%rowtype; a dfc_private.local_cup_accounts%rowtype;
begin
 select * into h from dfc_private.local_cup_hands where hand_id=p_hand;
 if not found then return false; end if;
 insert into dfc_private.local_cup_accounts(user_id,kind,scope_key,config_id,net_points,high_points)
 values(p_user,h.kind,h.scope_key,h.config_id,p_delta,greatest(p_delta,0))
 on conflict(user_id,kind,scope_key) do update set
 net_points=dfc_private.local_cup_accounts.net_points+excluded.net_points,
 high_points=greatest(dfc_private.local_cup_accounts.high_points,dfc_private.local_cup_accounts.net_points+excluded.net_points)
 returning * into a;
 if not dfc_private.copa_is_bot_candidate(p_user) then
 insert into dfc_private.local_cup_rewards(user_id,kind,scope_key,level,amount,currency,sponsor)
 select p_user,h.kind,h.scope_key,l.vip_level,l.reward_amount,l.reward_currency,c.created_by
 from (select *,sum(target_points::numeric) over(order by vip_level) threshold
 from dfc_private.copa_vip_level_candidate where config_id=a.config_id) l
 join dfc_private.copa_vip_config_candidate c on c.id=l.config_id
 where l.threshold<=a.high_points and l.reward_amount>0 and l.reward_currency in ('fc','diamonds') on conflict do nothing;
 end if;
 return true;
end $$;
CREATE OR REPLACE FUNCTION dfc_private.add_personal_copa_delta_candidate(p_hand bigint, p_user uuid, p_kind text, p_source bigint, p_delta bigint)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE cv bigint; before_points bigint; after_points bigint;
BEGIN
 IF p_delta=0 OR p_user IS NULL THEN RETURN;END IF;
 SELECT config_id INTO STRICT cv FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=p_hand;
 PERFORM dfc_private.cup_user_lock_candidate(p_user);
 before_points:=dfc_private.cup_effective_points_candidate(p_user);
 INSERT INTO dfc_private.personal_copa_delta_candidate VALUES(p_hand,p_user,p_kind,p_source,p_delta) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN;END IF;
 IF dfc_private.local_cup_record(p_hand,p_user,p_delta) THEN RETURN; END IF;
 IF dfc_private.copa_is_bot_candidate(p_user) THEN RETURN;END IF;
 after_points:=before_points+p_delta;
 IF NOT dfc_private.refresh_personal_copa_path_candidate(p_user,cv,before_points,after_points) AND p_delta>0 THEN
  PERFORM dfc_private.cup_sync_legacy_cycles_candidate(p_user,after_points);
 END IF;
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.cup_effective_points_candidate(p_user uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT coalesce((SELECT total_points FROM dfc_private.cup_score_totals WHERE user_id=p_user),0)
 +coalesce((SELECT sum(net_points)::bigint FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE user_id=p_user AND applied_at IS NOT NULL),0)
 +coalesce((SELECT sum(delta)::bigint FROM dfc_private.personal_copa_delta_candidate WHERE user_id=p_user),0)
 -coalesce((SELECT sum(net_points)::bigint FROM dfc_private.local_cup_accounts WHERE user_id=p_user),0)
 +coalesce((SELECT sum(withdrawn)::bigint FROM dfc_private.local_cup_accounts WHERE user_id=p_user),0);
$function$
;

create function dfc_private.local_cup_name(k text,s text) returns text language sql stable set search_path='' as $$
 select case when k='normal' then (select name from public.rf_domino_configs where id::text=s)
 when k='points' then (select name from public.dfc_z37_points_configs where id::text=s) end
$$;
create function dfc_private.local_cup_catalog() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); out jsonb;
begin
 if u is null or dfc_private.copa_is_bot_candidate(u) then raise exception 'Sesión no válida' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('kind',a.kind,'key',a.scope_key,'name',coalesce(dfc_private.local_cup_name(a.kind,a.scope_key),'Mesa retirada'),
 'points',a.net_points::text,'available',(a.net_points::numeric-a.withdrawn)::text,'minimum',s.minimum_points::text,'custom',s.custom_enabled,'packages',to_jsonb(s.packages),
 'rewards',coalesce((select jsonb_agg(jsonb_build_object('level',r.level,'amount',r.amount,'currency',r.currency) order by r.level) from dfc_private.local_cup_rewards r where r.user_id=u and r.kind=a.kind and r.scope_key=a.scope_key and r.issued_at is null),'[]'::jsonb))
 ||dfc_private.local_cup_progress(a.config_id,a.high_points,a.net_points) order by a.kind,a.scope_key),'[]'::jsonb) into out
 from dfc_private.local_cup_accounts a join dfc_private.local_cup_settings s using(kind,scope_key) where a.user_id=u;
 return out;
end $$;
create function public.dfc_web_local_cup_catalog() returns jsonb language sql security definer set search_path='' as $$ select dfc_private.local_cup_catalog() $$;

create function dfc_private.local_cup_withdraw(p_kind text,p_key text,p_points bigint,p_custom boolean,p_request uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); a dfc_private.local_cup_accounts%rowtype; s dfc_private.local_cup_settings%rowtype; r dfc_private.local_cup_withdrawals%rowtype; prev bigint; after_points bigint;
begin
 if u is null or p_request is null or p_points is null or p_points<=0 or p_custom is null or dfc_private.copa_is_bot_candidate(u) then raise exception 'Solicitud inválida'; end if;
 perform dfc_private.cup_user_lock_candidate(u);
 select * into r from dfc_private.local_cup_withdrawals where user_id=u and request_id=p_request;
 if found then
  if (r.kind,r.scope_key,r.points,r.custom) is distinct from (p_kind,p_key,p_points,p_custom) then raise exception 'La solicitud ya corresponde a otro retiro'; end if;
  return jsonb_build_object('ok',true,'points',r.points::text,'request',r.request_id);
 end if;
 select * into strict a from dfc_private.local_cup_accounts where user_id=u and kind=p_kind and scope_key=p_key for update;
 select * into strict s from dfc_private.local_cup_settings where kind=p_kind and scope_key=p_key;
 if not exists(select 1 from dfc_private.cup_feature_control where id=1 and enabled) then raise exception 'Copa no disponible'; end if;
 if coalesce((dfc_private.local_cup_progress(a.config_id,a.high_points,a.net_points)->>'vip')::numeric,0)<1 then raise exception 'Completa primero VIP 1'; end if;
 if p_points<s.minimum_points or (p_custom and not s.custom_enabled) or (not p_custom and not p_points=any(s.packages)) then raise exception 'Paquete o importe inválido'; end if;
 if a.net_points::numeric-a.withdrawn<p_points then raise exception 'Puntos de mesa insuficientes'; end if;
 prev:=dfc_private.cup_effective_points_candidate(u);
 insert into dfc_private.local_cup_withdrawals values(u,p_request,p_kind,p_key,p_points,p_custom,clock_timestamp());
 update dfc_private.local_cup_accounts set withdrawn=withdrawn+p_points where user_id=u and kind=p_kind and scope_key=p_key;
 after_points:=dfc_private.cup_effective_points_candidate(u);
 if not dfc_private.refresh_personal_copa_path_candidate(u,NULL,prev,after_points) then perform dfc_private.cup_sync_legacy_cycles_candidate(u,after_points); end if;
 return jsonb_build_object('ok',true,'points',p_points::text,'request',p_request);
end $$;
create function public.dfc_web_local_cup_withdraw(p_kind text,p_key text,p_points bigint,p_custom boolean,p_request uuid) returns jsonb language sql security definer set search_path='' as $$ select dfc_private.local_cup_withdraw(p_kind,p_key,p_points,p_custom,p_request) $$;

create function dfc_private.local_cup_admin(p_kind text,p_key text,p_enabled boolean,p_min bigint,p_custom boolean,p_packages bigint[]) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg jsonb;
begin
 if auth.uid() is null or not coalesce(public.dfc_z37_is_admin(),false) then raise exception 'Solo Administración' using errcode='42501';end if;
 if p_enabled is null or p_custom is null or p_min is null or p_min<1 or p_min>1000000000000 or p_packages is null or cardinality(p_packages)>30
 or exists(select 1 from unnest(p_packages) p where p is null or p<p_min or p>1000000000000) or (not p_custom and cardinality(p_packages)=0) then raise exception 'Revisa mínimo y paquetes'; end if;
 if p_kind not in ('normal','points') or dfc_private.local_cup_name(p_kind,p_key) is null then raise exception 'Mesa no válida'; end if;
 cfg:=dfc_private.ordinary_seat_cup_config_candidate(p_kind,p_key);
 if p_enabled and not coalesce((cfg->>'ready')::boolean,false) then raise exception 'Guarda primero las metas VIP';end if;
 if p_enabled and exists(select 1 from dfc_private.copa_vip_level_candidate l where l.config_id=(cfg->>'config_id')::bigint and l.reward_currency='diamonds' and (l.reward_amount>1000000 or l.reward_amount<>round(l.reward_amount,3))) then raise exception 'Configura los premios de diamantes hasta 1,000,000 por VIP';end if;
 insert into dfc_private.local_cup_settings values(p_kind,p_key,p_enabled,p_min,p_custom,p_packages)
 on conflict(kind,scope_key) do update set enabled=excluded.enabled,minimum_points=excluded.minimum_points,custom_enabled=excluded.custom_enabled,packages=excluded.packages;
 return jsonb_build_object('ok',true);
end $$;
create function public.dfc_web_admin_local_cup_save(p_kind text,p_key text,p_enabled boolean,p_min bigint,p_custom boolean,p_packages bigint[]) returns jsonb language sql security definer set search_path='' as $$ select dfc_private.local_cup_admin(p_kind,p_key,p_enabled,p_min,p_custom,p_packages) $$;
create function dfc_private.local_cup_admin_read(p_kind text,p_key text) returns jsonb language plpgsql security definer set search_path='' as $$
declare s dfc_private.local_cup_settings%rowtype;
begin
 if auth.uid() is null or not coalesce(public.dfc_z37_is_admin(),false) then raise exception 'Solo Administración' using errcode='42501';end if;
 select * into s from dfc_private.local_cup_settings where kind=p_kind and scope_key=p_key;
 if not found then return jsonb_build_object('enabled',false,'minimum_points',null,'custom_enabled',true,'packages','[]'::jsonb); end if;
 return to_jsonb(s);
end $$;
create function public.dfc_web_admin_local_cup_read(p_kind text,p_key text) returns jsonb language sql security definer set search_path='' as $$ select dfc_private.local_cup_admin_read(p_kind,p_key) $$;

create function dfc_private.local_cup_reward_issue(p_kind text,p_key text,p_level integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r dfc_private.local_cup_rewards%rowtype; card uuid; after_balance numeric; ref text;
begin
 if u is null or dfc_private.copa_is_bot_candidate(u) then raise exception 'Sesión inválida';end if;
 perform dfc_private.cup_user_lock_candidate(u);
 select * into strict r from dfc_private.local_cup_rewards where user_id=u and kind=p_kind and scope_key=p_key and level=p_level for update;
 if r.issued_at is not null then return jsonb_build_object('ok',true,'id',r.chest_id);end if;
 if not exists(select 1 from dfc_private.cup_feature_control where id=1 and enabled) then raise exception 'Copa no disponible';end if;
 if not exists(select 1 from dfc_private.cup_reward_config where id=1 and cup_claims_enabled) then raise exception 'Premios temporalmente pausados';end if;
 ref:='DFC-LOCAL-CUP:'||u||':'||p_kind||':'||p_key||':'||p_level;
 if r.currency='fc' then card:=dfc_private.cup_pay_reward(u,r.amount,'fc_chest',ref,r.sponsor);
 else
  update public.dfc_z15_admin_diamond_vault set balance=balance-r.amount,updated_at=clock_timestamp() where id=1 and balance>=r.amount returning balance into after_balance;
  if not found then raise exception 'Premio pendiente: saldo administrativo insuficiente';end if;
  card:=md5(ref)::uuid;
  insert into dfc_private.local_cup_diamond_chests(id,user_id,amount,origin) values(card,u,r.amount,'Copa de mesa · VIP '||p_level);
  insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id) values(ref,-r.amount,after_balance,'COPA_FLASH_COIN',u);
 end if;
 update dfc_private.local_cup_rewards set issued_at=clock_timestamp(),chest_id=card where user_id=u and kind=p_kind and scope_key=p_key and level=p_level;
 return jsonb_build_object('ok',true,'id',card);
end $$;
create function public.dfc_web_local_cup_reward(p_kind text,p_key text,p_level integer) returns jsonb language sql security definer set search_path='' as $$ select dfc_private.local_cup_reward_issue(p_kind,p_key,p_level) $$;
CREATE OR REPLACE FUNCTION public.dfc_z37_diamond_prizes_pending()
 RETURNS TABLE(prize_id uuid, created_on date, amount numeric, origin text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select id,(created_at at time zone 'America/Santo_Domingo')::date,amount,origin
 from public.dfc_z37_points_diamond_cards where user_id=auth.uid() and claimed_at is null union all select id,(created_at at time zone 'America/Santo_Domingo')::date,diamonds::numeric,'Tienda de la copa'::text from dfc_private.cup_exchanges where user_id=auth.uid() and claimed_at is null
 union all
 select id,(created_at at time zone 'America/Santo_Domingo')::date,amount,origin
 from dfc_private.tournament_diamond_chests_review where user_id=auth.uid() and claimed_at is null
 union all select id,(created_at at time zone 'America/Santo_Domingo')::date,amount,origin from dfc_private.local_cup_diamond_chests where user_id=auth.uid() and claimed_at is null order by 2,1;
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_z37_diamond_prize_redeem(p_prize_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare x dfc_private.cup_exchanges%rowtype;card public.dfc_z37_points_diamond_cards%rowtype;
 tour_card dfc_private.tournament_diamond_chests_review%rowtype; remaining numeric; part numeric; chunk integer:=0;
 local_card dfc_private.local_cup_diamond_chests%rowtype;
begin
 update dfc_private.local_cup_diamond_chests set claimed_at=clock_timestamp() where id=p_prize_id and user_id=auth.uid() and claimed_at is null returning * into local_card;
 if found then
  remaining:=local_card.amount;
  while remaining>0 loop
   chunk:=chunk+1;part:=least(1000000,remaining);
   if not public.dfc_z9_diamond_transfer(null,local_card.user_id,part,'local-cup-card:'||local_card.id||':'||chunk,'COPA_FLASH_COIN',false,jsonb_build_object('source','local_cup')) then raise exception 'No se pudo acreditar el cofre';end if;
   remaining:=remaining-part;
  end loop;
  return jsonb_build_object('redeemed',true,'amount',local_card.amount);
 end if;
 update dfc_private.tournament_diamond_chests_review set claimed_at=clock_timestamp()
 where id=p_prize_id and user_id=auth.uid() and claimed_at is null returning * into tour_card;
 if found then
  remaining:=tour_card.amount;
  while remaining>0 loop
   chunk:=chunk+1;part:=least(1000000,remaining);
   if not public.dfc_z9_diamond_transfer(null,tour_card.user_id,part,'tournament-card:'||tour_card.id||':'||chunk,
    'TORNEO_PREMIO_DIAMANTES_COFRE',false,jsonb_build_object('tournament_id',tour_card.tournament_id,'source',tour_card.source,'position',tour_card.position))
   then raise exception 'No se pudo acreditar el premio de torneo'; end if;
   remaining:=remaining-part;
  end loop;
  return jsonb_build_object('redeemed',true,'amount',tour_card.amount);
 end if;
 update dfc_private.cup_exchanges set claimed_at=now() where id=p_prize_id and user_id=auth.uid() and claimed_at is null returning * into x;
 if found then
 if not public.dfc_z9_diamond_transfer(null,x.user_id,x.diamonds,'cup-shop:'||x.id,'CANJE_COPA',false,jsonb_build_object('exchange_id',x.id)) then raise exception 'Canje ya acreditado';end if;
 return jsonb_build_object('redeemed',true,'amount',x.diamonds);
 end if;
 update public.dfc_z37_points_diamond_cards set claimed_at=now()
 where id=p_prize_id and user_id=auth.uid() and claimed_at is null returning * into card;
 if not found then return jsonb_build_object('redeemed',false); end if;
 if not public.dfc_z9_diamond_transfer(null,card.user_id,card.amount,'points-card:'||card.id,'DOMINO_PUNTOS_TARJETA',false,jsonb_build_object('match_id',card.match_id)) then
  raise exception 'Ya se acreditó este premio';
 end if;
 return jsonb_build_object('redeemed',true,'amount',card.amount);
end $function$
;

create function dfc_private.local_cup_seats(p_table bigint,p_state jsonb) returns jsonb language plpgsql stable set search_path='' as $$
declare h dfc_private.local_cup_hands%rowtype; v_hand bigint; rows jsonb; cfg jsonb;
begin
 v_hand:=coalesce((p_state#>>'{hand,id}')::bigint,(p_state#>>'{last_result,id}')::bigint);
 select * into h from dfc_private.local_cup_hands where hand_id=v_hand;
 if not found then
  -- No cambiar las reglas de una mano en curso. Cuando aún no hay mano, mostrar el saldo guardado de la mesa.
  if (p_state#>>'{hand,id}') is not null then return null; end if;
  select 'points',m.config_id::text into h.kind,h.scope_key from public.dfc_z37_points_matches m where m.engine_table_id=p_table;
  if not found then
   select 'normal',t.config_id::text into h.kind,h.scope_key from public.rf_domino_tables t where t.id=p_table;
  end if;
  if h.scope_key is null or not exists(select 1 from dfc_private.local_cup_settings s where s.kind=h.kind and s.scope_key=h.scope_key and s.enabled) then return null; end if;
  cfg:=dfc_private.ordinary_seat_cup_config_candidate(h.kind,h.scope_key);
  if not coalesce((cfg->>'ready')::boolean,false) then return null; end if;
  h.config_id:=(cfg->>'config_id')::bigint;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('user_id',s.user_id,'points',coalesce(a.net_points,0)::text,'available',(coalesce(a.net_points,0)::numeric-coalesce(a.withdrawn,0))::text)
 ||dfc_private.local_cup_progress(coalesce(a.config_id,h.config_id),coalesce(a.high_points,0),coalesce(a.net_points,0)) order by s.seat_no),'[]'::jsonb) into rows
 from public.rf_domino_seats s left join dfc_private.local_cup_accounts a on a.user_id=s.user_id and a.kind=h.kind and a.scope_key=h.scope_key
 where s.table_id=p_table and s.state in('active','leave_after_hand')
 and exists(select 1 from jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v where v->>'user_id'=s.user_id::text);
 return rows;
end $$;
CREATE OR REPLACE FUNCTION dfc_private.ordinary_seat_cups_candidate(p_table bigint, p_state jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
 SET plan_cache_mode TO 'force_custom_plan'
AS $function$
DECLARE cfg jsonb; cv bigint; nk text; ck text; mid uuid; current_h bigint; first_join timestamptz; v_rows jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled)
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=p_table)
 THEN RETURN '[]'::jsonb; END IF;
 v_rows:=dfc_private.local_cup_seats(p_table,p_state); IF v_rows IS NOT NULL THEN RETURN v_rows; END IF;
 SELECT id,config_id::text INTO mid,ck FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table;
 IF mid IS NOT NULL THEN nk:='points';
 ELSE
  SELECT config_id::text INTO ck FROM public.rf_domino_tables WHERE id=p_table;
  nk:='normal';
 END IF;
 IF ck IS NULL THEN RETURN '[]'::jsonb; END IF;
 cfg:=dfc_private.ordinary_seat_cup_config_candidate(nk,ck);
 IF NOT coalesce((cfg->>'enabled')::boolean,false) OR NOT coalesce((cfg->>'ready')::boolean,false)
 THEN RETURN '[]'::jsonb; END IF;
 cv:=(cfg->>'config_id')::bigint;
 current_h:=(p_state#>>'{hand,id}')::bigint;
 IF current_h IS NOT NULL THEN
  -- Never show a fabricated cup for an in-progress hand which did not enable points.
  SELECT config_id INTO cv FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=current_h;
  IF cv IS NULL THEN RETURN '[]'::jsonb; END IF;
 ELSIF mid IS NOT NULL THEN
  -- A points match retains its server-snapshotted configuration.
  cv:=coalesce((SELECT config_id FROM dfc_private.personal_copa_match_rule_candidate WHERE match_id=mid),cv);
 END IF;
 SELECT min(s.joined_at) INTO first_join FROM public.rf_domino_seats s
 WHERE s.table_id=p_table AND s.state IN ('active','leave_after_hand')
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v WHERE v->>'user_id'=s.user_id::text);
 IF first_join IS NULL THEN RETURN '[]'::jsonb; END IF;
 -- Bound one hand scan to the earliest visible seating; indexed probes avoid scanning all historical players/deltas.
 WITH active_seats AS MATERIALIZED (
  SELECT s.id,s.user_id,s.seat_no,s.joined_at FROM public.rf_domino_seats s
  WHERE s.table_id=p_table AND s.state IN ('active','leave_after_hand')
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v WHERE v->>'user_id'=s.user_id::text)
 ), recent_hands AS MATERIALIZED (
  SELECT h.id,h.created_at FROM public.rf_domino_hands h
  WHERE h.table_id=p_table AND h.created_at>=first_join
 ), eligible_hands AS MATERIALIZED (
  SELECT s.id seat_id,s.user_id,h.id hand_id FROM active_seats s
  JOIN recent_hands h ON h.created_at>=s.joined_at
  JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id AND hp.user_id=s.user_id
  JOIN dfc_private.personal_copa_hand_rule_candidate r ON r.hand_id=h.id
 ), totals AS (
  SELECT e.seat_id,min(e.hand_id) first_hand,coalesce(sum(d.delta),0) points
  FROM eligible_hands e
  LEFT JOIN dfc_private.personal_copa_delta_candidate d ON d.hand_id=e.hand_id AND d.user_id=e.user_id AND d.kind IN ('pass','hand','capicua','opening_pass','round_pass')
  GROUP BY e.seat_id
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',s.user_id,'points',coalesce(net.points,0)::text,'target',target.target_points::text) ORDER BY s.seat_no),'[]'::jsonb)
 INTO v_rows FROM active_seats s
 LEFT JOIN totals net ON net.seat_id=s.id
 LEFT JOIN dfc_private.personal_copa_hand_rule_candidate first_rule ON first_rule.hand_id=net.first_hand
 JOIN dfc_private.copa_vip_level_candidate target ON target.config_id=coalesce(first_rule.config_id,cv) AND target.vip_level=1;
 RETURN v_rows;
END $function$
;

-- Funciones privilegiadas encapsuladas en esquema privado, con validación explícita de identidad.
revoke all on function dfc_private.local_cup_snapshot(),dfc_private.local_cup_record(bigint,uuid,bigint),dfc_private.local_cup_progress(bigint,bigint,bigint),dfc_private.local_cup_name(text,text),dfc_private.local_cup_seats(bigint,jsonb) from public,anon,authenticated;
revoke all on function dfc_private.local_cup_catalog(),dfc_private.local_cup_withdraw(text,text,bigint,boolean,uuid),dfc_private.local_cup_admin(text,text,boolean,bigint,boolean,bigint[]),dfc_private.local_cup_admin_read(text,text),dfc_private.local_cup_reward_issue(text,text,integer) from public,anon,authenticated;
revoke all on function public.dfc_web_local_cup_catalog(),public.dfc_web_local_cup_withdraw(text,text,bigint,boolean,uuid),public.dfc_web_admin_local_cup_save(text,text,boolean,bigint,boolean,bigint[]),public.dfc_web_admin_local_cup_read(text,text),public.dfc_web_local_cup_reward(text,text,integer) from public,anon,authenticated;
grant execute on function public.dfc_web_local_cup_catalog(),public.dfc_web_local_cup_withdraw(text,text,bigint,boolean,uuid),public.dfc_web_admin_local_cup_save(text,text,boolean,bigint,boolean,bigint[]),public.dfc_web_admin_local_cup_read(text,text),public.dfc_web_local_cup_reward(text,text,integer) to authenticated;
