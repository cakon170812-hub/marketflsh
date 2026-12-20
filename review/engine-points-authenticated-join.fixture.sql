-- Stage G: role-mediated exact Points ingress. Claims supplied by disposable
-- test driver, not a live Auth server or an Android/iPhone test.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.points_join_funds_context (
  "transaction_id" bigint NOT NULL,
  "user_id" uuid NOT NULL,
  "amount" numeric(18,3) NOT NULL
);
ALTER TABLE dfc_private.points_join_funds_context ADD CONSTRAINT "points_join_funds_context_amount_check" CHECK (amount >= 0::numeric AND amount <= 10000::numeric);
ALTER TABLE dfc_private.points_join_funds_context ADD CONSTRAINT "points_join_funds_context_pkey" PRIMARY KEY (transaction_id, user_id);
CREATE TABLE public.dfc_z37_paid_entry_requests (
  "user_id" uuid NOT NULL,
  "request_id" uuid NOT NULL,
  "match_id" uuid NOT NULL
);
ALTER TABLE public.dfc_z37_paid_entry_requests ADD CONSTRAINT "dfc_z37_paid_entry_requests_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_paid_entry_requests ADD CONSTRAINT "dfc_z37_paid_entry_requests_pkey" PRIMARY KEY (user_id, request_id);
CREATE TABLE dfc_private.fixture_join_context(tx bigint,actor uuid,match_id uuid,ticket uuid,amount numeric(18,3) not null,PRIMARY KEY(tx,actor));
CREATE TABLE dfc_private.fixture_join_receipt(actor uuid,ticket uuid,match_id uuid NOT NULL,fc numeric(18,3) NOT NULL,dia numeric(18,3) NOT NULL,
 quote jsonb NOT NULL,PRIMARY KEY(actor,ticket));
REVOKE ALL ON dfc_private.fixture_join_receipt,dfc_private.fixture_join_context,dfc_private.points_join_funds_context,public.dfc_z37_paid_entry_requests FROM PUBLIC;
-- Preserve exact deployed helpers; replace only out-of-scope production trial config literals.
CREATE OR REPLACE FUNCTION public.dfc_z37_prepare_points_table_internal(p_match uuid)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_match public.dfc_z37_points_matches%rowtype;
 v_name text;
 v_template public.rf_domino_configs%rowtype;
 v_config_id smallint;
 v_table_id bigint;
begin
 select * into v_match
 from public.dfc_z37_points_matches
 where id=p_match
 for update;
 if not found then
  raise exception 'Partida por puntos no encontrada';
 end if;
 if v_match.engine_table_id is not null then
  return v_match.engine_table_id;
 end if;
 if v_match.state <> 'waiting' then
  raise exception 'Solo se puede preparar una partida en espera';
 end if;

 select name into strict v_name
 from public.dfc_z37_points_configs where id=v_match.config_id;

 select * into v_template
 from public.rf_domino_configs
 where mode='normal'
 order by active desc,id
 limit 1;
 if not found then
  raise exception 'No hay una configuración de Por gane para usar como base';
 end if;

 perform pg_catalog.pg_advisory_xact_lock(1242999999::bigint);
 select candidate.id::smallint into v_config_id
 from pg_catalog.generate_series(8,32767) as candidate(id)
 where not exists (select 1 from public.rf_domino_configs c where c.id=candidate.id)
 order by candidate.id
 limit 1;
 if v_config_id is null then
  raise exception 'Se alcanzó el límite del catálogo de mesas';
 end if;

 -- The points match owns the entry and pot; the board must not collect them.
 insert into public.rf_domino_configs
  (id,name,mode,active,min_entry,hand_stake,commission_pct,pass_fee,min_continue_balance,turn_seconds,shuffle_seconds)
 values
  (v_config_id,pg_catalog.left(v_name,80),'normal',false,v_template.min_entry,0,0,0,0,v_template.turn_seconds,v_template.shuffle_seconds);

 insert into public.rf_domino_tables(config_id,table_no)
 values(v_config_id,1)
 returning id into v_table_id;

 update public.dfc_z37_points_matches
 set engine_table_id=v_table_id
 where id=p_match;

 return v_table_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_board_can_join(p_board dfc_z37_points_matches)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT (SELECT count(*) FROM public.rf_domino_seats s WHERE s.table_id=p_board.engine_table_id)<p_board.players
 OR (p_board.state='waiting' AND EXISTS (
  SELECT 1 FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 b ON b.table_id=s.table_id AND b.user_id=s.user_id
  WHERE s.table_id=p_board.engine_table_id AND s.state='active'
 ));
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_start_time(p_table bigint, p_capacity integer, p_seated integer, p_previous timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select case
  when p_seated>=2 and p_seated<=p_capacity and exists (
    select 1 from public.dfc_z37_points_matches m
    where m.engine_table_id=p_table and m.state='waiting' and m.flexible_capacity is not null
  ) then case
    when p_seated=p_capacity and not exists (
      select 1 from public.rf_domino_seats s
      join public.rf_domino_bot_instances_v18 b on b.table_id=s.table_id and b.user_id=s.user_id
      where s.table_id=p_table and s.state='active'
    ) then clock_timestamp()
    else coalesce(p_previous,clock_timestamp()+interval '10 seconds')
  end
  when p_capacity in (3,4) and p_seated<p_capacity then null
  when p_seated>=p_capacity and exists(
    select 1 from public.rf_domino_seats s
    join public.rf_domino_bot_instances_v18 b on b.table_id=s.table_id and b.user_id=s.user_id
    where s.table_id=p_table and s.state='active'
  ) then coalesce(p_previous,clock_timestamp()+interval '10 seconds')
  when p_seated>=p_capacity then clock_timestamp()
  when p_seated>=2 then coalesce(p_previous,clock_timestamp()+interval '10 seconds')
 end;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_terms(p_players integer, p_target integer, p_fc numeric, p_diamonds bigint, p_admin numeric, p_diamond_admin numeric, p_pass numeric)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('players',p_players,'target_points',p_target,'entry_fc',p_fc,'entry_diamonds',p_diamonds,
   'admin_pct',p_admin,'diamond_admin_pct',p_diamond_admin,'pass_fee_fc',p_pass);
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_terms(p_players integer, p_target integer, p_fc numeric, p_diamonds bigint, p_admin numeric, p_diamond_admin numeric, p_pass numeric, p_scoring_mode text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT dfc_private.points_terms(p_players,p_target,p_fc,p_diamonds,p_admin,p_diamond_admin,p_pass)
 || CASE WHEN p_scoring_mode='individual' THEN jsonb_build_object('scoring_mode','individual') ELSE '{}'::jsonb END
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_waiting_board_eligible(board dfc_z37_points_matches, cfg dfc_z37_points_configs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select board.state='waiting' and board.replay_from is null and board.scoring_mode=cfg.scoring_mode and (
  exists(select 1 from public.dfc_z37_points_participants p where p.match_id=board.id)
  or (board.players=cfg.players and board.target_points=cfg.target_points and board.entry_fc=cfg.entry_fc
      and board.entry_diamonds=cfg.entry_diamonds and board.admin_pct=cfg.admin_pct
      and board.diamond_admin_pct=cfg.diamond_admin_pct)
 );
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.start_waiting_points_match(p_config uuid, p_table bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE game public.dfc_z37_points_matches%rowtype; seated integer; result jsonb;
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended(p_config::text,37)) THEN RETURN false; END IF;
 SELECT m.* INTO game FROM public.dfc_z37_points_matches m
 JOIN public.dfc_z37_points_configs c ON c.id=m.config_id AND c.enabled
 WHERE m.config_id=p_config AND m.state='waiting'
   AND m.starts_at<=clock_timestamp() AND m.engine_table_id=p_table
 ORDER BY m.created_at LIMIT 1 FOR UPDATE OF m;
 IF NOT FOUND THEN RETURN false; END IF;
 IF NOT dfc_private.solo_allowed(p_table) AND NOT EXISTS(select 1 from public.dfc_z37_points_participants p join public.rf_domino_seats s on s.user_id=p.user_id and s.table_id=p_table where p.match_id=game.id and p.charged and s.state='active' and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id)) THEN RETURN false; END IF;
 SELECT count(*) INTO seated FROM public.dfc_z37_points_participants p
 JOIN public.rf_domino_seats s ON s.user_id=p.user_id AND s.table_id=game.engine_table_id AND s.state='active'
 WHERE p.match_id=game.id AND p.charged;
 IF seated<2 OR seated>game.players OR (seated<>game.players AND game.flexible_capacity IS NULL) THEN
  UPDATE public.dfc_z37_points_matches SET starts_at=NULL WHERE id=game.id;
  RETURN false;
 END IF;
 -- Keep the table waiting and eligible for the next server cycle.
 -- The contribution check must use the roster that actually starts.
 game.players:=seated;
 IF NOT dfc_private.points_contributions_ready(game) THEN
  RETURN false;
 END IF;
 -- Keep the confirmed seats if the previous hand is still being shown.
 BEGIN
 UPDATE public.dfc_z37_points_participants p
 SET team=CASE WHEN seated=4 AND game.scoring_mode='unido' THEN 1+mod(p.seat_number+1,2) ELSE ranked.position END
 FROM (
  SELECT user_id,row_number() OVER (ORDER BY seat_number) AS position
  FROM public.dfc_z37_points_participants WHERE match_id=game.id
 ) ranked WHERE p.match_id=game.id AND p.user_id=ranked.user_id;
 UPDATE public.dfc_z37_points_matches SET state='playing',players=seated,starts_at=NULL WHERE id=game.id;
 result:=public.rf_domino_try_start_v189(game.engine_table_id);
 IF result->>'status'='celebration_pending' THEN
  RAISE SQLSTATE 'DF003';
 END IF;
 IF NOT coalesce((result->>'started')::boolean,false) THEN
  RAISE EXCEPTION 'No se pudo iniciar la partida: %',result;
 END IF;
 RETURN true;
 EXCEPTION WHEN SQLSTATE 'DF003' THEN
  RETURN false;
 END;
END;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_contributions_ready(p_game dfc_z37_points_matches)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 WITH confirmed AS (
  SELECT p.user_id
  FROM public.dfc_z37_points_participants p
  JOIN public.rf_domino_seats s
    ON s.table_id=p_game.engine_table_id AND s.user_id=p.user_id AND s.state='active'
  WHERE p.match_id=p_game.id AND p.charged
 )
 SELECT (SELECT count(*) FROM confirmed)=p_game.players
 AND NOT EXISTS (
  SELECT 1 FROM confirmed p
  LEFT JOIN public.dfc_z37_points_fc_reserves f
    ON f.match_id=p_game.id AND f.user_id=p.user_id AND f.status='reserved'
  LEFT JOIN public.dfc_z37_points_diamond_reserves d
    ON d.match_id=p_game.id AND d.user_id=p.user_id AND d.state='reserved'
  WHERE coalesce(f.amount,0) IS DISTINCT FROM p_game.entry_fc
     OR coalesce(d.amount,0) IS DISTINCT FROM p_game.entry_diamonds
 )
 AND (SELECT count(*) FROM public.dfc_z37_points_fc_reserves f
      WHERE f.match_id=p_game.id AND f.status='reserved')
     =CASE WHEN p_game.entry_fc>0 THEN p_game.players ELSE 0 END
 AND (SELECT count(*) FROM public.dfc_z37_points_diamond_reserves d
      WHERE d.match_id=p_game.id AND d.state='reserved')
     =CASE WHEN p_game.entry_diamonds>0 THEN p_game.players ELSE 0 END;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.join_points_at_terms(p_config uuid, p_request uuid, p_terms jsonb, p_table bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 uid uuid:=auth.uid();
 cfg public.dfc_z37_points_configs%rowtype;
 game public.dfc_z37_points_matches%rowtype;
 previous_match uuid;
 table_key bigint;
 seat_number smallint;
 seated integer;
 bot_seat uuid;
 pass_balance numeric;
begin
 if uid is null or p_request is null then raise exception 'Inicia sesión para sentarte'; end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,38));
 perform pg_advisory_xact_lock(hashtextextended(p_config::text,37));
 select match_id into previous_match from public.dfc_z37_paid_entry_requests
 where user_id=uid and request_id=p_request;
 select m.* into game from public.dfc_z37_points_matches m
 join public.dfc_z37_points_participants p on p.match_id=m.id and p.user_id=uid
 join public.rf_domino_seats s on s.table_id=m.engine_table_id and s.user_id=uid and s.state='active'
 where m.config_id=p_config and m.state in ('waiting','playing','settled')
 and (previous_match is null or m.id=previous_match)
 order by m.created_at desc limit 1 for update of m;
 if found then
   insert into public.dfc_z37_paid_entry_requests values(uid,p_request,game.id) on conflict do nothing;
   return jsonb_build_object('state',game.state,'table_id',game.engine_table_id);
 end if;
 if previous_match is not null then
   raise exception using errcode='DF005',message='Esta confirmación ya fue usada. Vuelve a seleccionar la mesa.';
 end if;
 if exists(select 1 from dfc_private.points_spectator_seats where user_id=uid and status='pending') then
   raise exception 'Cancela tu solicitud de asiento antes de entrar a otra mesa.';
 end if;
 if exists(select 1 from public.rf_domino_seats where user_id=uid) then
   raise exception 'Sal de tu mesa actual antes de sentarte';
 end if;
 select * into cfg from public.dfc_z37_points_configs where id=p_config and enabled and players between 2 and 4
 and id<>'00000000-0000-0000-0000-000000000099' for share;
 if not found then raise exception 'Mesa por puntos no disponible'; end if;
 select m.* into game from public.dfc_z37_points_matches m
 where m.config_id=cfg.id and dfc_private.points_waiting_board_eligible(m,cfg)
   and dfc_private.points_board_can_join(m)
   and (p_table is null or m.engine_table_id=p_table)
 order by exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id) desc,
          m.created_at,m.id
 limit 1 for update;
 if not found and p_table is not null then
   raise exception using errcode='DF002',message='Este tablero cambió o ya no admite asientos. Revisa el catálogo.';
 end if;
 if not found then
   insert into public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct)
   values(cfg.id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct)
   returning * into game;
 end if;
 IF (SELECT enabled FROM dfc_private.fixture_points_gate) AND EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=game.id)
 AND NOT EXISTS(SELECT FROM dfc_private.fixture_join_context WHERE tx=txid_current() AND actor=uid AND match_id=game.id AND ticket=p_request)
 THEN RAISE EXCEPTION 'POINTS_CANDIDATE_CONFIRMATION_REQUIRED';END IF;
 if dfc_private.points_terms(coalesce(game.players,cfg.players),
   coalesce(game.target_points,cfg.target_points),coalesce(game.entry_fc,cfg.entry_fc),coalesce(game.entry_diamonds,cfg.entry_diamonds),
   coalesce(game.admin_pct,cfg.admin_pct),coalesce(game.diamond_admin_pct,cfg.diamond_admin_pct),coalesce(game.pass_fee_fc,cfg.pass_fee_fc),game.scoring_mode) is distinct from p_terms then
   raise exception using errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
 end if;
 if game.pass_fee_fc is null then
   update public.dfc_z37_points_matches set pass_fee_fc=cfg.pass_fee_fc where id=game.id;
 end if;
 table_key:=public.dfc_z37_prepare_points_table_internal(game.id);
 select n into seat_number from generate_series(1,game.players) n where not exists(
   select 1 from public.rf_domino_seats where table_id=table_key and seat_no=n
 ) order by n limit 1;
 if seat_number is null then
   select s.id,s.seat_no into bot_seat,seat_number
   from public.rf_domino_seats s
   join public.rf_domino_bot_instances_v18 b on b.table_id=s.table_id and b.user_id=s.user_id
   where s.table_id=table_key and s.state='active'
   order by s.seat_no desc limit 1 for update of s;
   if found then
     perform public.rf_domino_return_seat_v11(bot_seat,'Prioridad de asiento para jugador en Por puntos');
   end if;
 end if;
 if seat_number is null then raise exception 'La mesa está llena'; end if;
 select coalesce((select amount from dfc_private.points_join_funds_context
                  where transaction_id=txid_current() and user_id=uid),0)
 into pass_balance;
 if pass_balance<cfg.min_pass_balance_fc then
   raise exception 'Debes reservar por lo menos % FC para pagar pases',cfg.min_pass_balance_fc;
 end if;
 if pass_balance>0 then
   perform dfc_private.points_require_entry_funds(uid,game.entry_fc+pass_balance,game.entry_diamonds);
 end if;
 insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready)
 values(table_key,uid,seat_number,0,'active',true);
 -- A confirmed user's chosen pass fund is transferred exactly once here,
 -- before the point-match participant/reservation triggers can start play.
 if pass_balance>0 then
   update public.rf_profiles p set balance=p.balance-pass_balance,updated_at=now()
   where p.id=uid and p.balance>=pass_balance;
   if not found then raise exception 'FlashCoin insuficiente para saldo de pases'; end if;
   update public.rf_domino_seats s set table_balance=s.table_balance+pass_balance
   where s.table_id=table_key and s.user_id=uid;
   perform public.rf_add_ledger(uid,-pass_balance,
      'DOMINO_PUNTOS_SALDO_PASES','Mesa por puntos '||table_key,uid);
 end if;
 insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
 values(game.id,uid,seat_number,1,true);
 IF (SELECT enabled FROM dfc_private.fixture_points_gate) AND EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=game.id) THEN
   PERFORM dfc_private.fixture_points_fund_diamonds(game.id,uid,p_request,(SELECT amount FROM dfc_private.fixture_join_context WHERE tx=txid_current() AND actor=uid AND match_id=game.id AND ticket=p_request));
 END IF;
 insert into public.dfc_z37_paid_entry_requests values(uid,p_request,game.id);
 if cfg.bots_allowed then
   perform dfc_private.seat_points_bot(table_key);
 end if;
 select * into strict game from public.dfc_z37_points_matches where id=game.id;
 if game.state='playing' then
   return jsonb_build_object('state',game.state,'table_id',table_key);
 end if;
 select count(*) into seated from public.dfc_z37_points_participants where match_id=game.id;
 if seated>=2 then
   update public.dfc_z37_points_matches
   set starts_at=dfc_private.points_start_time(table_key,game.players,seated,starts_at)
   where id=game.id;
   perform dfc_private.start_waiting_points_match(cfg.id,table_key);
   select * into strict game from public.dfc_z37_points_matches where id=game.id;
 end if;
 return jsonb_build_object('state',game.state,'table_id',table_key);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_z37_points_join_terms(p_config uuid, p_request uuid, p_terms jsonb, p_table bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg public.dfc_z37_points_configs%rowtype; current_terms jsonb; result jsonb;
begin
 if auth.uid() is null then raise exception 'Inicia sesión para sentarte'; end if;
 if p_config='00000000-0000-0000-0000-000000000099' then
   perform pg_advisory_xact_lock(hashtextextended(p_config::text,37));
   select * into cfg from public.dfc_z37_points_configs c where c.id=p_config and c.enabled for share;
   if not found then raise exception 'Mesa de prueba fuera de servicio'; end if;
   if p_table is null then
     select q.terms into current_terms from public.dfc_z37_points_catalog_terms() q where q.id=p_config;
   else
     select dfc_private.points_terms(coalesce(m.players,cfg.players),
   coalesce(m.target_points,cfg.target_points),coalesce(m.entry_fc,cfg.entry_fc),coalesce(m.entry_diamonds,cfg.entry_diamonds),
   coalesce(m.admin_pct,cfg.admin_pct),coalesce(m.diamond_admin_pct,cfg.diamond_admin_pct),coalesce(m.pass_fee_fc,cfg.pass_fee_fc),m.scoring_mode) into current_terms
     from public.dfc_z37_points_matches m where m.config_id=p_config and m.engine_table_id=p_table and m.state='waiting';
   end if;
   if current_terms is null or current_terms is distinct from p_terms then
     raise exception using errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
   end if;
   result:=public.dfc_z37_points_join_engine(p_config,p_request);
 else
   result:=dfc_private.join_points_at_terms(p_config,p_request,p_terms,p_table);
 end if;
 if p_table is not null and (result->>'table_id')::bigint is distinct from p_table then
   raise exception 'Este tablero ya no admite asientos';
 end if;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z37_points_join_with_balance(p_config uuid, p_request uuid, p_terms jsonb, p_table bigint, p_pass_balance numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE result jsonb; uid uuid:=auth.uid();
BEGIN
 IF uid IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'Inicia sesión'; END IF;
 IF p_pass_balance IS NULL OR p_pass_balance<0 OR p_pass_balance>10000
    OR round(p_pass_balance,3)<>p_pass_balance THEN
   RAISE EXCEPTION 'Monto de pases inválido'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(uid::text,38));
 INSERT INTO dfc_private.points_join_funds_context(transaction_id,user_id,amount)
 VALUES(txid_current(),uid,p_pass_balance)
 ON CONFLICT(transaction_id,user_id) DO UPDATE SET amount=excluded.amount;
 result:=public.dfc_z37_points_join_terms(p_config,p_request,p_terms,p_table);
 DELETE FROM dfc_private.points_join_funds_context
 WHERE transaction_id=txid_current() AND user_id=uid;
 RETURN result;
END $function$
;
CREATE FUNCTION public.fixture_points_join_both(p_config uuid,p_ticket uuid,p_table bigint,p_quote jsonb,p_fc_float numeric,p_diamond_float numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $body$
DECLARE v_actor uuid:=auth.uid(); m public.dfc_z37_points_matches; fee dfc_private.fixture_points_fee; result jsonb; legacy_quote jsonb; saved dfc_private.fixture_points_float; receipt dfc_private.fixture_join_receipt;
BEGIN
 IF v_actor IS NULL OR p_ticket IS NULL OR p_table IS NULL THEN RAISE EXCEPTION 'FIXTURE_JOIN_AUTH';END IF;
 IF NOT(SELECT enabled FROM dfc_private.fixture_points_gate) THEN RAISE EXCEPTION 'FIXTURE_JOIN_DISABLED';END IF;
 IF p_diamond_float IS NULL OR p_diamond_float<=0 OR p_diamond_float>10000 OR round(p_diamond_float,3)<>p_diamond_float THEN RAISE EXCEPTION 'FIXTURE_JOIN_INVALID_FLOAT';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_actor::text,38));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_config::text,37));
 SELECT g.* INTO STRICT m FROM public.dfc_z37_points_matches g JOIN dfc_private.fixture_points_fee f ON f.match_id=g.id
 WHERE g.config_id=p_config AND g.engine_table_id=p_table AND g.state IN ('waiting','playing') FOR UPDATE OF g;
 SELECT * INTO STRICT fee FROM dfc_private.fixture_points_fee WHERE match_id=m.id;
 legacy_quote:=dfc_private.points_terms(m.players,m.target_points,m.entry_fc,m.entry_diamonds,m.admin_pct,m.diamond_admin_pct,m.pass_fee_fc,m.scoring_mode);
 IF p_quote IS DISTINCT FROM legacy_quote||pg_catalog.jsonb_build_object('candidate_fc_pass_fee',fee.fc_fee,'diamond_pass_fee',fee.diamond_pass_fee) OR
    p_diamond_float<fee.diamond_pass_fee OR p_fc_float<fee.fc_fee THEN RAISE EXCEPTION 'FIXTURE_JOIN_TERMS_CHANGED';END IF;
 SELECT * INTO saved FROM dfc_private.fixture_points_float WHERE match_id=m.id AND fixture_points_float.actor=v_actor AND ticket=p_ticket;
 IF FOUND AND saved.amount IS DISTINCT FROM p_diamond_float THEN RAISE EXCEPTION 'FIXTURE_JOIN_REFERENCE_CHANGED';END IF;
 SELECT * INTO receipt FROM dfc_private.fixture_join_receipt AS r WHERE r.actor=v_actor AND r.ticket=p_ticket;
 IF FOUND THEN
  IF (receipt.match_id,receipt.fc,receipt.dia,receipt.quote) IS DISTINCT FROM (m.id,p_fc_float,p_diamond_float,p_quote) THEN
   RAISE EXCEPTION 'FIXTURE_JOIN_REFERENCE_CHANGED';
  END IF;
 ELSE
  INSERT INTO dfc_private.fixture_join_receipt VALUES(v_actor,p_ticket,m.id,p_fc_float,p_diamond_float,p_quote);
 END IF;
 INSERT INTO dfc_private.fixture_join_context VALUES(pg_catalog.txid_current(),v_actor,m.id,p_ticket,p_diamond_float);
 result:=public.dfc_z37_points_join_with_balance(p_config,p_ticket,legacy_quote,p_table,p_fc_float);
 DELETE FROM dfc_private.fixture_join_context AS c WHERE c.tx=pg_catalog.txid_current() AND c.actor=v_actor;
 RETURN result;
END $body$;
CREATE OR REPLACE FUNCTION public.rf_domino_heartbeat_v184(p_table_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); present boolean;
begin
 if uid is null then return false; end if;
 update public.rf_domino_seats set last_seen_at=now()
 where table_id=p_table_id and user_id=uid and state='active';
 present:=found;
 if present then
   update public.dfc_z37_points_participants p set absent_at=null
   from public.dfc_z37_points_matches m
   where m.id=p.match_id and m.engine_table_id=p_table_id
     and m.state='playing' and p.user_id=uid and p.absent_at is not null;
 end if;
 return present;
end $function$
;
CREATE ROLE dfc_fixture_points_client NOLOGIN;
REVOKE ALL ON FUNCTION public.rf_domino_heartbeat_v184(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rf_domino_heartbeat_v184(bigint) TO dfc_fixture_points_client;
REVOKE ALL ON FUNCTION public.fixture_points_join_both(uuid,uuid,bigint,jsonb,numeric,numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_points_join_both(uuid,uuid,bigint,jsonb,numeric,numeric),public.dfc_z37_points_join_with_balance(uuid,uuid,jsonb,bigint,numeric) TO dfc_fixture_points_client;
-- Omitted from fixture: hosted token verification, arbitrary actions from a
-- client session, card claim callbacks and automatic/bot/replay side effects.
INSERT INTO auth.users VALUES('50000000-0000-0000-0000-000000000001'),('50000000-0000-0000-0000-000000000002');
INSERT INTO public.rf_profiles(id,public_id,balance) VALUES('50000000-0000-0000-0000-000000000001','000501',20),('50000000-0000-0000-0000-000000000002','000502',20);
INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES('50000000-0000-0000-0000-000000000001',20,100),('50000000-0000-0000-0000-000000000002',6,100);
INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,commission_pct,min_continue_balance) VALUES(41,'Synthetic authenticated Points','normal',false,0,0,0);
INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(41,41,1),(42,41,2);
INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,scoring_mode,enabled)
VALUES('50000000-0000-0000-0000-000000000010','Synthetic authenticated Points',2,10,0.50,5,0,10,0.125,'individual',true);
INSERT INTO public.dfc_z37_points_matches(id,config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,scoring_mode)
VALUES('50000000-0000-0000-0000-000000000011','50000000-0000-0000-0000-000000000010',2,10,0.50,5,0,10,'waiting',41,0.125,'individual'),
('50000000-0000-0000-0000-000000000012','50000000-0000-0000-0000-000000000010',2,10,0.50,5,0,10,'waiting',42,0.125,'individual');
INSERT INTO dfc_private.fixture_points_fee VALUES('50000000-0000-0000-0000-000000000011',0.325,2.500);
CREATE TRIGGER fixture_z16_diamonds_seat_insert AFTER INSERT ON public.rf_domino_seats
FOR EACH ROW EXECUTE FUNCTION public.dfc_z16_table_diamond_seat_trigger();
UPDATE dfc_private.fixture_points_gate SET enabled=true;
SET LOCAL ROLE dfc_fixture_points_client;
SELECT set_config('fixture.synthetic_actor','50000000-0000-0000-0000-000000000001',true);
DO $join$
DECLARE c uuid:='50000000-0000-0000-0000-000000000010'; t uuid:='50000000-0000-0000-0000-000000000021'; q jsonb:='{"players":2,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual","candidate_fc_pass_fee":0.325,"diamond_pass_fee":2.5}'; r jsonb;
BEGIN
 BEGIN
  PERFORM public.dfc_z37_points_join_with_balance(c,t,q-'candidate_fc_pass_fee'-'diamond_pass_fee',41,1);
  RAISE EXCEPTION 'expected old client refusal';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'POINTS_CANDIDATE_CONFIRMATION_REQUIRED' THEN RAISE;END IF;END;
 r:=public.fixture_points_join_both(c,t,41,q,1,4);
 IF (r->>'table_id')::bigint IS DISTINCT FROM 41::bigint OR r->>'state'<>'waiting' THEN RAISE EXCEPTION 'wrong exact selected table: %',r;END IF;
 r:=public.fixture_points_join_both(c,t,41,q,1,4);
 IF (r->>'table_id')::bigint IS DISTINCT FROM 41::bigint THEN RAISE EXCEPTION 'first replay changed target: %',r;END IF;
 BEGIN
  PERFORM public.fixture_points_join_both(c,t,41,q,2,4);RAISE EXCEPTION 'expected changed FC float replay refusal';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'FIXTURE_JOIN_REFERENCE_CHANGED' THEN RAISE;END IF;END;
END $join$;
SELECT set_config('fixture.synthetic_actor','50000000-0000-0000-0000-000000000002',true);
DO $join$
DECLARE q jsonb:='{"players":2,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual","candidate_fc_pass_fee":0.325,"diamond_pass_fee":2.5}';
BEGIN
 BEGIN
  PERFORM public.fixture_points_join_both('50000000-0000-0000-0000-000000000010','50000000-0000-0000-0000-000000000022',41,q,1,4);
  RAISE EXCEPTION 'expected principal shortage for float after valid stake';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'Diamantes azules insuficientes' THEN RAISE;END IF;END;
END $join$;
RESET ROLE;
DO $audit$
BEGIN
 IF (SELECT balance FROM public.rf_profiles WHERE public_id='000502')<>20 OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id='50000000-0000-0000-0000-000000000002')<>6 OR
    (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=41)<>1 OR
    EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=42) OR
    (SELECT balance FROM public.rf_profiles WHERE public_id='000501')<>18.5 OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id='50000000-0000-0000-0000-000000000001')<>11
 THEN RAISE EXCEPTION 'principal/seat/retry separation failed';END IF;
END $audit$;
UPDATE public.dfc_diamond_wallet_z9 SET balance=20 WHERE user_id='50000000-0000-0000-0000-000000000002';
SET LOCAL ROLE dfc_fixture_points_client;
DO $join$
DECLARE q jsonb:='{"players":2,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual","candidate_fc_pass_fee":0.325,"diamond_pass_fee":2.5}'; r jsonb;
BEGIN
 r:=public.fixture_points_join_both('50000000-0000-0000-0000-000000000010','50000000-0000-0000-0000-000000000022',41,q,1,4);
 IF r->>'state'<>'playing' OR (r->>'table_id')::bigint<>41 THEN RAISE EXCEPTION 'second join did not really start ordinary Points match: %',r;END IF;
END $join$;
RESET ROLE;
UPDATE public.dfc_z37_points_participants SET absent_at=now()-interval '1 minute'
 WHERE match_id='50000000-0000-0000-0000-000000000011' AND user_id='50000000-0000-0000-0000-000000000001';
UPDATE public.rf_domino_seats SET last_seen_at=now()-interval '1 minute'
 WHERE table_id=41 AND user_id='50000000-0000-0000-0000-000000000001';
SET LOCAL ROLE dfc_fixture_points_client;
-- Same authenticated actor regains an active seat without a new reservation.
-- This proves re-entry idempotence, not WebSocket/network reconnection.
SELECT set_config('fixture.synthetic_actor','50000000-0000-0000-0000-000000000001',true);
DO $reentry$
DECLARE q jsonb:='{"players":2,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual","candidate_fc_pass_fee":0.325,"diamond_pass_fee":2.5}'; r jsonb;
BEGIN
 IF NOT public.rf_domino_heartbeat_v184(41) OR public.rf_domino_heartbeat_v184(42) THEN RAISE EXCEPTION 'heartbeat not scoped to exact held seat';END IF;
 r:=public.fixture_points_join_both('50000000-0000-0000-0000-000000000010','50000000-0000-0000-0000-000000000021',41,q,1,4);
 IF r->>'state'<>'playing' OR (r->>'table_id')::bigint<>41 THEN RAISE EXCEPTION 'existing seat re-entry lost: %',r;END IF;
END $reentry$;
RESET ROLE;
DO $game$
DECLARE v_h bigint; opener uuid:='50000000-0000-0000-0000-000000000001'; opponent uuid:='50000000-0000-0000-0000-000000000002'; match_key uuid:='50000000-0000-0000-0000-000000000011'; row_ record; rematch_result jsonb;
BEGIN
 SELECT id INTO STRICT v_h FROM public.rf_domino_hands WHERE table_id=41 AND status='shuffling';
 IF (SELECT count(*) FROM dfc_private.fixture_points_float WHERE match_id=match_key)<>2 OR
    (SELECT balance FROM public.rf_profiles WHERE public_id='000501')<>18.5 OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id='50000000-0000-0000-0000-000000000001')<>11 OR
    EXISTS(SELECT FROM public.dfc_z37_points_participants WHERE match_id=match_key AND user_id=opener AND absent_at IS NOT NULL) OR
    NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=41 AND user_id=opener AND last_seen_at>now()-interval '10 seconds') OR
    (SELECT count(*) FROM public.dfc_z37_points_participants WHERE match_id=match_key AND ((seat_number=1 AND team=1) OR (seat_number=2 AND team=2)))<>2
 OR (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=41 AND table_balance=1 AND is_ready=true)<>2
 OR (SELECT count(*) FROM public.dfc_z16_table_diamond_wallet WHERE table_id=41 AND balance=4)<>2
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=42) THEN RAISE EXCEPTION 'wrong exact ready or joined wallet';END IF;
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=v_h;
 PERFORM public.rf_domino_finish_shuffle_v012h(v_h);
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=v_h;
 PERFORM public.rf_domino_progress_v012h(41);
 IF (SELECT status FROM public.rf_domino_hands WHERE id=v_h)<>'playing' THEN RAISE EXCEPTION 'join-start-tick did not open playable turn';END IF;
 -- Deterministic legal terminal sequence after verified real shuffle/start.
 UPDATE public.rf_domino_hands SET turn_user_id=opener WHERE id=v_h;
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=opener THEN '[[5,6],[1,6]]'::jsonb ELSE '[[3,4],[2,3]]'::jsonb END WHERE hand_id=v_h;
 PERFORM public.rf_domino_play_internal_v11(v_h,opener,0,'right',false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,opponent,false);
 PERFORM public.rf_domino_play_internal_v11(v_h,opener,0,'right',false);
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=match_key AND user_id=opener AND fc_principal+fc_profit=1
  AND diamond_principal+diamond_profit=9 AND paid_at IS NULL) THEN RAISE EXCEPTION 'no authoritative Points payout plan';END IF;
 IF current_setting('fixture.keep_replay_for_concurrency',true)='on' THEN
   RETURN; -- second disposable runner continues with two PostgreSQL sessions
 END IF;
 IF current_setting('fixture.verify_rematch_guard',true)='on' THEN
   PERFORM set_config('fixture.synthetic_actor',opener::text,true);
   rematch_result:=public.dfc_points_replay_choice_with_balance(match_key,'check','{}',0);
   IF rematch_result->>'state'<>'replay_currency_validation_required' THEN RAISE EXCEPTION 'candidate replay quoted legacy terms: %',rematch_result;END IF;
   BEGIN
     PERFORM public.dfc_points_replay_choice_terms(match_key,'confirm','{}');RAISE EXCEPTION 'expected public confirmation block';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'POINTS_CANDIDATE_REPLAY_NOT_VALIDATED' THEN RAISE;END IF;END;
   BEGIN
     PERFORM dfc_private.confirm_points_replay_at_terms(match_key,'{}');RAISE EXCEPTION 'expected internal confirmation block';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'POINTS_CANDIDATE_REPLAY_NOT_VALIDATED' THEN RAISE;END IF;END;
   IF (SELECT dfc_private.points_replay_can_rotate(m) FROM public.dfc_z37_points_matches m WHERE id=match_key) THEN
     RAISE EXCEPTION 'background rotation can bypass candidate guard';
   END IF;
   PERFORM dfc_private.rotate_paid_points(41);
   IF EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE replay_from=match_key) OR
      (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=41)<>2 OR
      EXISTS(SELECT FROM public.dfc_z37_points_participants WHERE match_id=match_key AND replay_confirmed_at IS NOT NULL) THEN
     RAISE EXCEPTION 'candidate rematch changed original custody or match';
   END IF;
 END IF;
 IF current_setting('fixture.verify_rematch_carry',true)='on' THEN
   PERFORM dfc_private.fixture_assert_replay_carry(match_key,opener,opponent);
 END IF;
 IF current_setting('fixture.verify_rematch_confirm',true)='on' THEN
   PERFORM dfc_private.fixture_assert_replay_offer(match_key,opener,opponent);
 END IF;
 FOR row_ IN SELECT id,user_id FROM public.rf_domino_seats WHERE table_id=41 ORDER BY id LOOP
   IF current_setting('fixture.verify_rematch_guard',true)='on' THEN
     PERFORM set_config('fixture.synthetic_actor',row_.user_id::text,true);
     rematch_result:=public.dfc_points_replay_choice_with_balance(match_key,'exit','{}',0);
     IF rematch_result->>'state'<>'left' THEN RAISE EXCEPTION 'guard blocked rightful exit: %',rematch_result;END IF;
   ELSE
     PERFORM public.rf_domino_return_seat_v11(row_.id,'fixture seat float return');
   END IF;
   PERFORM public.rf_domino_return_seat_v11(row_.id,'fixture seat float replay');
 END LOOP;
 IF (SELECT balance FROM public.rf_profiles WHERE public_id='000501')<>19.825 OR
    (SELECT balance FROM public.rf_profiles WHERE public_id='000502')<>19.175 OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=opener)<>17.520+(CASE WHEN current_setting('fixture.verify_awards',true)='on' THEN 5 ELSE 0 END) OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=opponent)<>12.500 OR
    EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=41)
 THEN RAISE EXCEPTION 'actual joined bankroll not returned';END IF;
 UPDATE dfc_private.fixture_points_gate SET enabled=false;
END $game$;
