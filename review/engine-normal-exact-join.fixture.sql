-- Review fixture ONLY. Load the pinned engine-normal-guard and dual-pass fixtures first,
-- in the same transaction with the outer ROLLBACK retained as the last statement.
\set ON_ERROR_STOP on
DO $guard$ BEGIN
 IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not a disposable engine fixture';END IF;
END $guard$;
CREATE TABLE dfc_private.fixture_exact_gate(enabled boolean NOT NULL);
INSERT INTO dfc_private.fixture_exact_gate VALUES(false);
CREATE TABLE dfc_private.fixture_exact_terms(table_id bigint PRIMARY KEY,revision bigint NOT NULL,
 min_diamond numeric(18,3) NOT NULL,pass_fc numeric(18,3) NOT NULL,pass_dia numeric(18,3) NOT NULL,
 mode text NOT NULL DEFAULT 'both' CHECK(mode IN ('both','diamond')));
CREATE TABLE dfc_private.fixture_exact_receipt(request uuid PRIMARY KEY,actor uuid NOT NULL,table_id bigint NOT NULL,
 revision bigint NOT NULL,fc numeric(18,3) NOT NULL,dia numeric(18,3) NOT NULL,receipt jsonb NOT NULL);
REVOKE ALL ON dfc_private.fixture_exact_gate,dfc_private.fixture_exact_terms,dfc_private.fixture_exact_receipt FROM PUBLIC;
-- Minimal relation adapters used by the catalog-extracted functions below.
CREATE TABLE public.rf_wallet_ledger(user_id uuid,delta numeric,balance_after numeric,movement_type text,reference text,created_by uuid);
CREATE TABLE public.dfc_z16_table_diamond_requests(request_id uuid PRIMARY KEY,user_id uuid,seat_id uuid,action text,amount numeric,result jsonb);
CREATE TABLE IF NOT EXISTS dfc_private.points_final_players(table_id bigint);
CREATE TABLE IF NOT EXISTS dfc_private.z405_archived_domino_configs(config_id smallint);
CREATE TABLE IF NOT EXISTS public.rf_domino_012r_created_tables(table_id bigint,retired_at timestamptz);
CREATE OR REPLACE FUNCTION public.rf_add_ledger(p_user uuid, p_delta numeric, p_type text, p_reference text DEFAULT NULL::text, p_created_by uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
    b numeric(18,3);
begin
    select balance into b from public.rf_profiles where id = p_user;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
    values(p_user,p_delta,b,p_type,p_reference,p_created_by);
end;
$function$;

CREATE OR REPLACE FUNCTION public.rf_domino_maybe_start_hand_v11(p_table_id bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r jsonb;
begin
  r:=public.rf_domino_try_start_v189(p_table_id);
  if coalesce((r->>'started')::boolean,false) then
    return (r->>'hand_id')::bigint;
  end if;
  return null;
end
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z16_table_diamond_close(p_seat_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.dfc_z16_table_diamond_wallet%ROWTYPE;
  v_main numeric(18,3);v_peak numeric(18,3);v_final numeric(18,3);
  v_increase numeric(18,3);v_key text;
BEGIN
 IF p_seat_id IS NULL THEN RETURN;END IF;
 SELECT * INTO w FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id FOR UPDATE;
 IF NOT FOUND THEN RETURN;END IF;
 v_key:='z16:seat-close:'||p_seat_id::text||':'||w.generation::text;
 IF EXISTS(SELECT 1 FROM public.dfc_z16_table_diamond_ledger WHERE event_key=v_key) THEN
   DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id;
   RETURN;
 END IF;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(w.user_id) ON CONFLICT DO NOTHING;
 SELECT balance,high_water INTO v_main,v_peak FROM public.dfc_diamond_wallet_z9
 WHERE user_id=w.user_id FOR UPDATE;
 v_final:=v_main+w.balance;
 UPDATE public.dfc_diamond_wallet_z9
 SET balance=v_final,high_water=greatest(high_water,v_final),updated_at=now()
 WHERE user_id=w.user_id;
 INSERT INTO public.dfc_z16_table_diamond_ledger
   (event_key,seat_id,user_id,table_id,delta,balance_after,category)
 VALUES(v_key,w.seat_id,w.user_id,w.table_id,-w.balance,0,'LIQUIDACION_AL_SALIR');
 -- El nivel VIP progresa solo si al cerrar hay un máximo realmente nuevo.
 v_increase:=greatest(v_final-v_peak,0);
 IF v_increase>0 THEN
  PERFORM public.dfc_z9_level_progress(w.user_id,v_increase);
 END IF;
 DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id;
END $function$;

CREATE OR REPLACE FUNCTION public.dfc_z16_table_diamond_seat_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_generation integer := 0;
begin
  if tg_op = 'INSERT' then
    insert into public.dfc_z16_table_diamond_wallet(seat_id, user_id, table_id)
    values (new.id, new.user_id, new.table_id) on conflict (seat_id) do nothing;
    return new;
  elsif tg_op = 'DELETE' then
    perform public.dfc_z16_table_diamond_close(old.id);
    return old;
  elsif new.table_id is distinct from old.table_id then
    if exists (
      select 1 from public.dfc_z39_tournament_tables a
      join public.dfc_z39_tournament_tables b using (tournament_id)
      where a.engine_table_id = old.table_id and b.engine_table_id = new.table_id
    ) then
      update public.dfc_z16_table_diamond_wallet set table_id = new.table_id, updated_at = now()
       where seat_id = old.id;
      return new;
    end if;
    select generation into v_generation from public.dfc_z16_table_diamond_wallet where seat_id = old.id;
    perform public.dfc_z16_table_diamond_close(old.id);
    insert into public.dfc_z16_table_diamond_wallet(seat_id, user_id, table_id, generation)
    values (new.id, new.user_id, new.table_id, coalesce(v_generation, -1) + 1)
    on conflict (seat_id) do update set user_id = excluded.user_id, table_id = excluded.table_id,
      generation = excluded.generation, balance = 0, updated_at = now();
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z16_table_diamond_move(p_amount numeric, p_request_id uuid, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_me uuid:=auth.uid();s public.rf_domino_seats%ROWTYPE;
 w public.dfc_z16_table_diamond_wallet%ROWTYPE;
 m numeric(18,3);new_main numeric(18,3);new_table numeric(18,3);
 peak numeric(18,3);v_gain numeric(18,3);old_req public.dfc_z16_table_diamond_requests%ROWTYPE;
 v_event text;v_answer jsonb;v_ok boolean;
BEGIN
 IF v_me IS NULL THEN RAISE EXCEPTION 'Inicia sesión';END IF;
 IF p_request_id IS NULL THEN RAISE EXCEPTION 'Falta referencia UUID';END IF;
 IF p_action NOT IN ('deposit','withdraw') THEN RAISE EXCEPTION 'Acción inválida';END IF;
 IF p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR p_amount<>round(p_amount,3)
 THEN RAISE EXCEPTION 'Cantidad no válida de diamantes';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('dfc-z16-request:'||p_request_id::text,0));
 SELECT * INTO old_req FROM public.dfc_z16_table_diamond_requests WHERE request_id=p_request_id;
 IF FOUND THEN
  IF old_req.user_id IS DISTINCT FROM v_me OR old_req.action<>p_action OR old_req.amount<>p_amount
  THEN RAISE EXCEPTION 'Referencia reutilizada con otros datos'; END IF;
  RETURN old_req.result||jsonb_build_object('replayed',true);
 END IF;
 SELECT * INTO s FROM public.rf_domino_seats WHERE user_id=v_me AND state='active' FOR UPDATE;
 IF s.id IS NULL THEN RAISE EXCEPTION 'Debes estar sentado en una mesa activa';END IF;
 IF p_action = 'deposit' AND EXISTS (
   SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id = s.table_id
 ) THEN RAISE EXCEPTION 'El torneo usa sus propios diamantes'; END IF;
 -- Orden de bloqueo: asiento, cartera de mesa, cartera principal.
 INSERT INTO public.dfc_z16_table_diamond_wallet(seat_id,user_id,table_id)
 VALUES(s.id,v_me,s.table_id) ON CONFLICT(seat_id) DO NOTHING;
 SELECT * INTO w FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=s.id FOR UPDATE;
 IF w.user_id<>v_me OR w.table_id<>s.table_id THEN RAISE EXCEPTION 'Asiento cambió; vuelve a consultar';END IF;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(v_me) ON CONFLICT DO NOTHING;
 SELECT balance,high_water INTO m,peak FROM public.dfc_diamond_wallet_z9
 WHERE user_id=v_me FOR UPDATE;
 IF p_action='deposit' THEN
  IF m<p_amount THEN RAISE EXCEPTION 'Diamantes principales insuficientes';END IF;
  new_main:=m-p_amount;new_table:=w.balance+p_amount;
 ELSE
  IF w.balance<p_amount THEN RAISE EXCEPTION 'Diamantes de mesa insuficientes para retirar';END IF;
  new_main:=m+p_amount;new_table:=w.balance-p_amount;
 END IF;
 v_event:='z16:'||p_action||':'||p_request_id::text;
 UPDATE public.dfc_diamond_wallet_z9 SET balance=new_main,
   high_water=greatest(high_water,new_main),updated_at=now() WHERE user_id=v_me;
 UPDATE public.dfc_z16_table_diamond_wallet
 SET balance=new_table,updated_at=now() WHERE seat_id=s.id;
 -- Un nuevo máximo al retirar representa ganancia real recibida en mesa;
 -- devolver un depósito original no puede superar el máximo previo.
 v_gain:=CASE WHEN p_action='withdraw' THEN greatest(new_main-peak,0) ELSE 0 END;
 IF v_gain>0 THEN PERFORM public.dfc_z9_level_progress(v_me,v_gain); END IF;
 INSERT INTO public.dfc_z16_table_diamond_ledger
 (event_key,seat_id,user_id,table_id,delta,balance_after,category)
 VALUES(v_event,s.id,v_me,s.table_id,
   CASE WHEN p_action='deposit' THEN p_amount ELSE -p_amount END,
   new_table,upper(p_action));
 -- Devuelve diamantes sin premiar dos veces puntos VIP por movimientos de cartera.
 -- Solo el nuevo máximo global tras ganancia real podrá solicitar progreso
 -- en la liquidación del asiento, no en traspasos manuales.
 v_answer:=jsonb_build_object('ok',true,'table_id',s.table_id,
   'main_balance',new_main,'table_balance',new_table,'amount',p_amount,
   'action',p_action,'reference',v_event,'replayed',false);
 INSERT INTO public.dfc_z16_table_diamond_requests(request_id,user_id,seat_id,action,amount,result)
 VALUES(p_request_id,v_me,s.id,p_action,p_amount,v_answer);
 RETURN v_answer;
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.z405_regular_config(p_id smallint)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select p_id not in (7,30000) and not exists(
   select 1 from public.rf_domino_tables t where t.config_id=p_id and (
     exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=t.id)
     or exists(select 1 from dfc_private.points_final_players p where p.table_id=t.id)
     or exists(select 1 from public.dfc_z39_tournament_tables x where x.engine_table_id=t.id)
   )
 )
$function$;

CREATE OR REPLACE FUNCTION dfc_private.z407_regular_table(p_table_id bigint)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.id=p_table_id
 AND dfc_private.z405_regular_config(c.id)
 AND NOT EXISTS(SELECT 1 FROM dfc_private.z405_archived_domino_configs a WHERE a.config_id=c.id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012r_created_tables z WHERE z.table_id=t.id AND z.retired_at IS NOT NULL)
 AND (c.mode='paid_pass' OR COALESCE(m.game_mode,'normal')='normal'));
$function$;

CREATE OR REPLACE FUNCTION dfc_private.z4014_public_regular_table(p_table_id bigint)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 WHERE t.id=p_table_id AND c.active AND coalesce(m.is_visible,true)
 AND dfc_private.z407_regular_table(t.id));
$function$;

CREATE OR REPLACE FUNCTION public.rf_domino_spectator_join_v110(p_table_id bigint, p_buyin numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 v_uid uuid:=auth.uid(); v_cfg_id smallint; v_cfg public.rf_domino_configs;
 v_amount numeric(18,3); v_balance numeric(18,3); v_seat integer;
 v_existing bigint; v_active boolean; v_bot_seat uuid;
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión para sentarte'; END IF;
 IF p_table_id IS NULL OR p_table_id<=0 THEN
  RAISE EXCEPTION 'ID de mesa inválido';
 END IF;
 SELECT t.config_id INTO v_cfg_id FROM public.rf_domino_tables t
 WHERE t.id=p_table_id;
 IF v_cfg_id IS NULL THEN RAISE EXCEPTION 'La mesa ya no existe'; END IF;
 -- Mismo candado de modalidad usado por rf_domino_join_v11.
 PERFORM pg_advisory_xact_lock(1242000000::bigint+v_cfg_id::bigint);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+v_cfg_id::bigint);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=p_table_id FOR UPDATE;
 SELECT * INTO v_cfg FROM public.rf_domino_configs
 WHERE id=v_cfg_id AND active=true;
 IF v_cfg.id IS NULL THEN RAISE EXCEPTION 'Esta modalidad no está disponible'; END IF;
 -- Serializar intentos repetidos del mismo usuario.
 SELECT rp.balance INTO v_balance FROM public.rf_profiles rp
 WHERE rp.id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró tu perfil'; END IF;
 SELECT s.table_id INTO v_existing FROM public.rf_domino_seats s
 WHERE s.user_id=v_uid FOR UPDATE;
 IF FOUND THEN
  IF v_existing=p_table_id THEN
   RETURN jsonb_build_object('ok',true,'status','already_seated',
          'table_id',p_table_id);
  END IF;
  RAISE EXCEPTION 'Ya tienes un asiento en otra mesa';
 END IF;
 IF NOT dfc_private.z4014_public_regular_table(p_table_id) THEN RAISE EXCEPTION 'Esta mesa no está habilitada'; END IF;
 v_amount:=round(coalesce(p_buyin,0),3);
 IF v_amount<v_cfg.min_entry OR v_amount<=0 THEN
  RAISE EXCEPTION 'La entrada mínima para esta mesa es % FC',v_cfg.min_entry;
 END IF;
 IF v_balance<v_amount THEN
  RETURN jsonb_build_object('ok',false,'status','insufficient_balance',
         'message','Saldo Flash Coin insuficiente');
 END IF;
 -- Entre manos, liberar bot sobrante ANTES de ofrecer asiento humano.
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands h
   WHERE h.table_id=p_table_id AND h.status IN ('playing','shuffling')) INTO v_active;
 IF NOT v_active THEN PERFORM public.rf_domino_bot_reconcile_idle_v199(p_table_id); END IF;
 SELECT n INTO v_seat FROM generate_series(1,4) AS n
 WHERE NOT EXISTS (SELECT 1 FROM public.rf_domino_seats s
                   WHERE s.table_id=p_table_id AND s.seat_no=n)
 ORDER BY n LIMIT 1;
 IF v_seat IS NULL AND NOT v_active AND v_cfg.mode IN ('normal','paid_pass') THEN
  SELECT s.id,s.seat_no INTO v_bot_seat,v_seat
  FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 b ON b.table_id=s.table_id AND b.user_id=s.user_id
  WHERE s.table_id=p_table_id
  ORDER BY s.seat_no DESC LIMIT 1 FOR UPDATE OF s;
  IF FOUND THEN
   PERFORM public.rf_domino_return_seat_v11(v_bot_seat,'Prioridad de asiento humano entre manos');
   PERFORM public.rf_domino_bot_sweep_v18();
  END IF;
 END IF;
 IF v_seat IS NULL THEN
  RETURN jsonb_build_object('ok',false,'status','waiting',
     'message','La mesa está llena. Sigue observando y confirma cuando termine la mano; no se descontó saldo.');
 END IF;
 UPDATE public.rf_profiles
 SET balance=balance-v_amount,updated_at=now()
 WHERE id=v_uid AND balance>=v_amount
 RETURNING balance INTO v_balance;
 IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente. Actualiza tu saldo'; END IF;
 PERFORM public.rf_add_ledger(v_uid,-v_amount,'DOMINO_ENTRADA_MESA',
  'Entrada a la mesa de Dominó como espectador',v_uid);
 INSERT INTO public.rf_domino_seats(
  table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at
 ) VALUES(p_table_id,v_uid,v_seat,v_amount,'active',true,clock_timestamp());
 -- No entrometer al nuevo jugador en una mano repartida: entra en la siguiente.
 IF NOT v_active THEN PERFORM public.rf_domino_maybe_start_hand_v11(p_table_id); END IF;
 RETURN jsonb_build_object('ok',true,'status','joined',
  'table_id',p_table_id,'seat_no',v_seat,'balance_remaining',v_balance);
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.fixture_exact_dual_join(p_table_id bigint, p_buyin numeric, p_diamond numeric, p_request uuid,p_revision bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
 v_uid uuid:=auth.uid(); v_cfg_id smallint; v_cfg public.rf_domino_configs;
 v_amount numeric(18,3); v_balance numeric(18,3); v_seat integer;
 v_existing bigint; v_active boolean; v_bot_seat uuid;
 v_terms dfc_private.fixture_exact_terms%ROWTYPE;v_prior dfc_private.fixture_exact_receipt%ROWTYPE;
 v_seat_id uuid;v_deposit jsonb;v_start bigint;v_result jsonb;
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión para sentarte'; END IF;
 IF current_database()<>'engine_guard_fixture' OR NOT (SELECT enabled FROM dfc_private.fixture_exact_gate) THEN
   RAISE EXCEPTION 'EXACT_FIXTURE_DISABLED'; END IF;
 IF p_request IS NULL OR p_revision IS NULL OR p_buyin IS NULL OR p_buyin NOT BETWEEN 0 AND 1000000
   OR p_buyin<>round(p_buyin,3) OR p_diamond IS NULL OR p_diamond NOT BETWEEN 0.001 AND 1000000
   OR p_diamond<>round(p_diamond,3) THEN RAISE EXCEPTION 'EXACT_TERMS_INVALID'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fixture-exact-admission:'||p_request::text,0));
 SELECT * INTO v_prior FROM dfc_private.fixture_exact_receipt WHERE request=p_request;
 IF FOUND THEN
   IF v_prior.actor IS DISTINCT FROM v_uid OR v_prior.table_id IS DISTINCT FROM p_table_id
      OR v_prior.fc<>p_buyin OR v_prior.dia<>p_diamond OR v_prior.revision<>p_revision THEN
      RAISE EXCEPTION 'EXACT_REQUEST_REUSED'; END IF;
   RETURN v_prior.receipt||jsonb_build_object('replayed',true);
 END IF;
 IF p_table_id IS NULL OR p_table_id<=0 THEN
  RAISE EXCEPTION 'ID de mesa inválido';
 END IF;
 SELECT t.config_id INTO v_cfg_id FROM public.rf_domino_tables t
 WHERE t.id=p_table_id;
 IF v_cfg_id IS NULL THEN RAISE EXCEPTION 'La mesa ya no existe'; END IF;
 -- Mismo candado de modalidad usado por rf_domino_join_v11.
 PERFORM pg_advisory_xact_lock(1242000000::bigint+v_cfg_id::bigint);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+v_cfg_id::bigint);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=p_table_id FOR UPDATE;
 SELECT * INTO v_cfg FROM public.rf_domino_configs
 WHERE id=v_cfg_id AND active=true;
 IF v_cfg.id IS NULL OR v_cfg.mode NOT IN ('normal','paid_pass') THEN
  RAISE EXCEPTION 'Esta modalidad no está disponible';END IF;
 SELECT * INTO v_terms FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id FOR UPDATE;
 IF NOT FOUND OR v_terms.revision<>p_revision THEN RAISE EXCEPTION 'EXACT_TERMS_STALE'; END IF;
 IF p_diamond<v_terms.min_diamond THEN RAISE EXCEPTION 'EXACT_AMOUNTS_TOO_LOW'; END IF;
 IF v_terms.mode='diamond' THEN
   -- Explicit fixture-only config: no fake FC and no relaxation of legacy settings.
   IF p_buyin<>0 OR v_cfg.hand_stake<>0 OR v_cfg.min_continue_balance<>0 THEN
     RAISE EXCEPTION 'EXACT_DIAMOND_NO_FC';
   END IF;
 ELSIF p_buyin<greatest(v_cfg.min_entry,v_cfg.hand_stake,v_cfg.min_continue_balance) THEN
   RAISE EXCEPTION 'EXACT_AMOUNTS_TOO_LOW';
 END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.table_id=p_table_id OR b.user_id=v_uid) THEN
  RAISE EXCEPTION 'EXACT_FIXTURE_BOTS_UNSUPPORTED'; END IF;
 -- Serializar intentos repetidos del mismo usuario.
 SELECT rp.balance INTO v_balance FROM public.rf_profiles rp
 WHERE rp.id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró tu perfil'; END IF;
 SELECT s.table_id INTO v_existing FROM public.rf_domino_seats s
 WHERE s.user_id=v_uid FOR UPDATE;
 IF FOUND THEN
  IF v_existing=p_table_id THEN RAISE EXCEPTION 'EXACT_ALREADY_SEATED'; END IF;
  RAISE EXCEPTION 'Ya tienes un asiento en otra mesa';
 END IF;
 IF NOT dfc_private.z4014_public_regular_table(p_table_id) THEN RAISE EXCEPTION 'Esta mesa no está habilitada'; END IF;
 v_amount:=round(coalesce(p_buyin,0),3);
 IF v_terms.mode='both' AND (v_amount<v_cfg.min_entry OR v_amount<=0) THEN
  RAISE EXCEPTION 'La entrada mínima para esta mesa es % FC',v_cfg.min_entry;
 END IF;
 IF v_amount>0 AND v_balance<v_amount THEN
  RETURN jsonb_build_object('ok',false,'status','insufficient_balance',
         'message','Saldo Flash Coin insuficiente');
 END IF;
 -- Entre manos, liberar bot sobrante ANTES de ofrecer asiento humano.
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands h
   WHERE h.table_id=p_table_id AND h.status IN ('playing','shuffling')) INTO v_active;
 IF v_active THEN RAISE EXCEPTION 'EXACT_FIXTURE_LIVE_HAND_UNSUPPORTED'; END IF;
 PERFORM public.rf_domino_bot_reconcile_idle_v199(p_table_id);
 SELECT n INTO v_seat FROM generate_series(1,4) AS n
 WHERE NOT EXISTS (SELECT 1 FROM public.rf_domino_seats s
                   WHERE s.table_id=p_table_id AND s.seat_no=n)
 ORDER BY n LIMIT 1;
 IF v_seat IS NULL AND NOT v_active AND v_cfg.mode IN ('normal','paid_pass') THEN
  SELECT s.id,s.seat_no INTO v_bot_seat,v_seat
  FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 b ON b.table_id=s.table_id AND b.user_id=s.user_id
  WHERE s.table_id=p_table_id
  ORDER BY s.seat_no DESC LIMIT 1 FOR UPDATE OF s;
  IF FOUND THEN
   PERFORM public.rf_domino_return_seat_v11(v_bot_seat,'Prioridad de asiento humano entre manos');
   PERFORM public.rf_domino_bot_sweep_v18();
  END IF;
 END IF;
 IF v_seat IS NULL THEN
  RETURN jsonb_build_object('ok',false,'status','waiting',
     'message','La mesa está llena. Sigue observando y confirma cuando termine la mano; no se descontó saldo.');
 END IF;
 IF v_amount>0 THEN
 UPDATE public.rf_profiles
 SET balance=balance-v_amount,updated_at=now()
 WHERE id=v_uid AND balance>=v_amount
 RETURNING balance INTO v_balance;
 IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente. Actualiza tu saldo'; END IF;
 PERFORM public.rf_add_ledger(v_uid,-v_amount,'DOMINO_ENTRADA_MESA',
  'Entrada a la mesa de Dominó como espectador',v_uid);
 END IF;
 INSERT INTO public.rf_domino_seats(
  table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at
 ) VALUES(p_table_id,v_uid,v_seat,v_amount,'active',false,clock_timestamp())
 RETURNING id INTO v_seat_id;
 -- Atomic: the exact legacy deposit later in this same transaction can reject
 -- the diamonds, rolling back the prior FC debit/ledger and provisional seat.
 v_deposit:=public.dfc_z16_table_diamond_move(p_diamond,gen_random_uuid(),'deposit');
 IF NOT coalesce((v_deposit->>'ok')::boolean,false)
   OR (v_deposit->>'replayed')::boolean IS DISTINCT FROM false
   OR (v_deposit->>'table_id')::bigint IS DISTINCT FROM p_table_id
   OR NOT EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=v_seat_id
       AND user_id=v_uid AND table_id=p_table_id AND balance=p_diamond) THEN
   RAISE EXCEPTION 'EXACT_DIAMOND_POST_FAILED'; END IF;
 UPDATE public.rf_domino_seats SET is_ready=true WHERE id=v_seat_id;
 -- No entrometer al nuevo jugador en una mano repartida: entra en la siguiente.
 v_start:=public.rf_domino_maybe_start_hand_v11(p_table_id);
 IF v_start IS NOT NULL AND v_terms.mode='both' THEN
   -- Immutable metadata consumed by the separately tested pass adapter.
   INSERT INTO dfc_private.fixture_dual_terms(h,table_id,fc,dia)
   VALUES(v_start,p_table_id,v_terms.pass_fc,v_terms.pass_dia);
 END IF;
 v_result:=jsonb_build_object('ok',true,'status','joined','table_id',p_table_id,
   'seat_no',v_seat,'seat_id',v_seat_id,'hand_id',v_start,'replayed',false,
   'balance_remaining',v_balance,'diamond_balance_remaining',(v_deposit->>'main_balance')::numeric);
 INSERT INTO dfc_private.fixture_exact_receipt VALUES(p_request,v_uid,p_table_id,p_revision,p_buyin,p_diamond,v_result);
 RETURN v_result;
END $function$;

CREATE TRIGGER fixture_exact_diamond_wallet_open
AFTER INSERT OR UPDATE OF table_id OR DELETE ON public.rf_domino_seats
FOR EACH ROW EXECUTE FUNCTION public.dfc_z16_table_diamond_seat_trigger();
REVOKE EXECUTE ON FUNCTION dfc_private.fixture_exact_dual_join(bigint,numeric,numeric,uuid,bigint) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.rf_domino_spectator_join_v110(bigint,numeric) FROM PUBLIC;

INSERT INTO public.rf_domino_configs(id,name,mode,min_entry,min_continue_balance,hand_stake,pass_fee,commission_pct,active) VALUES
 (2,'Fixture normal exact','normal',0.300,0.100,0.150,0.450,0,true),
 (3,'Fixture Pintintin exact','paid_pass',0.400,0.120,0.240,0.800,0,true),
 (4,'Fixture legacy FC exact','normal',0.300,0.100,0.150,0.450,0,true);
INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES
 (7001,2,1),(7002,2,2),(7101,3,1),(7102,3,2),(7201,4,1),(7202,4,2);
INSERT INTO dfc_private.fixture_exact_terms VALUES (7002,1,6.500,0.450,2.500,'both'),(7102,1,6.500,0.800,4.250,'both');
CREATE FUNCTION dfc_private.fixture_join_uuid(n integer) RETURNS uuid
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT ('00000000-0300-0000-0000-'||lpad(n::text,12,'0'))::uuid $$;
INSERT INTO auth.users SELECT dfc_private.fixture_join_uuid(n) FROM generate_series(11,18) n;
INSERT INTO public.rf_profiles(id,public_id,balance)
SELECT dfc_private.fixture_join_uuid(n),lpad((9000+n)::text,6,'0'),15 FROM generate_series(11,18) n;
INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water)
SELECT dfc_private.fixture_join_uuid(n),CASE WHEN n in(12,14) THEN 1 ELSE 22 END,
       CASE WHEN n in(12,14) THEN 1 ELSE 22 END FROM generate_series(11,18) n;
SELECT set_config('fixture.synthetic_actor',dfc_private.fixture_join_uuid(11)::text,true);
DO $test_disabled$
BEGIN
 BEGIN
  PERFORM dfc_private.fixture_exact_dual_join(7002,3.2,9.1,dfc_private.fixture_join_uuid(101),1);
  RAISE EXCEPTION 'unguarded adapter';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_FIXTURE_DISABLED' THEN RAISE;END IF; END;
END $test_disabled$;
UPDATE dfc_private.fixture_exact_gate SET enabled=true;
DO $join_tests$
DECLARE plan record; v_a uuid; v_b uuid; v_r1 uuid; v_r2 uuid; j jsonb; hand_no bigint; before_count bigint; leg_a uuid; leg_b uuid;
BEGIN
 FOR plan IN SELECT * FROM (VALUES
   (7002,7001,11,12,101,102,0.150::numeric,0.450::numeric,2.500::numeric),
   (7102,7101,13,14,103,104,0.240::numeric,0.800::numeric,4.250::numeric)
 ) x(target,sibling,first_user,second_user,first_request,second_request,stake,pass_fc,pass_dia)
 LOOP
   v_a:=dfc_private.fixture_join_uuid(plan.first_user); v_b:=dfc_private.fixture_join_uuid(plan.second_user);
   v_r1:=dfc_private.fixture_join_uuid(plan.first_request); v_r2:=dfc_private.fixture_join_uuid(plan.second_request);
   PERFORM set_config('fixture.synthetic_actor',v_a::text,true);
   BEGIN
     PERFORM dfc_private.fixture_exact_dual_join(plan.target+1,3.200,9.100,v_r1,1);
     RAISE EXCEPTION 'wrong table allowed';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'La mesa ya no existe' THEN RAISE;END IF; END;
   BEGIN
     PERFORM dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r1,2);
     RAISE EXCEPTION 'wrong terms allowed';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_TERMS_STALE' THEN RAISE;END IF; END;
   j:=dfc_private.fixture_exact_dual_join(plan.target,33.000,9.100,v_r1,1);
   IF j->>'status'<>'insufficient_balance' OR EXISTS(SELECT FROM public.rf_domino_seats WHERE user_id=v_a)
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=v_a)<>22
   THEN RAISE EXCEPTION 'insufficient FC changed admission or diamonds';END IF;
   j:=dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r1,1);
   IF (j->>'table_id')::bigint<>plan.target OR j->>'hand_id' IS NOT NULL
      OR NOT EXISTS(SELECT FROM public.rf_domino_seats s JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
        WHERE s.table_id=plan.target AND s.user_id=v_a AND s.is_ready AND s.table_balance=3.200 AND w.balance=9.100)
   THEN RAISE EXCEPTION 'first exact dual player not ready with distinct two balances: %',j;END IF;
   PERFORM set_config('fixture.synthetic_actor',v_b::text,true);
   BEGIN
     PERFORM dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,1);
     RAISE EXCEPTION 'expected diamond rejection after FC debit';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Diamantes principales insuficientes' THEN RAISE;END IF;END;
   IF (SELECT balance FROM public.rf_profiles WHERE id=v_b)<>15
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=v_b)<>1
      OR EXISTS(SELECT FROM public.rf_wallet_ledger WHERE user_id=v_b)
      OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_ledger WHERE user_id=v_b)
      OR EXISTS(SELECT FROM public.rf_domino_seats WHERE user_id=v_b)
      OR EXISTS(SELECT FROM dfc_private.fixture_exact_receipt WHERE request=v_r2)
      OR EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=plan.target)
   THEN RAISE EXCEPTION 'second failure did not roll back both monies, seat and hand';END IF;
   UPDATE public.dfc_diamond_wallet_z9 SET balance=22,high_water=22 WHERE user_id=v_b;
   j:=dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,1);
   hand_no:=(j->>'hand_id')::bigint;
   IF hand_no IS NULL OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=hand_no AND table_id=plan.target AND status='shuffling' AND pot=2*plan.stake)
      OR (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=hand_no AND user_id IN(v_a,v_b))<>2
      OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=plan.sibling)
      OR (SELECT sum(s.table_balance) FROM public.rf_domino_seats s WHERE s.table_id=plan.target)<>2*(3.200-plan.stake)
      OR (SELECT sum(w.balance) FROM public.dfc_z16_table_diamond_wallet w WHERE w.table_id=plan.target)<>18.200
      OR (SELECT sum(balance) FROM public.rf_profiles WHERE id IN(v_a,v_b))<>23.600
      OR (SELECT sum(balance) FROM public.dfc_diamond_wallet_z9 WHERE user_id IN(v_a,v_b))<>25.800
      OR NOT EXISTS(SELECT FROM dfc_private.fixture_dual_terms WHERE fixture_dual_terms.h=hand_no AND table_id=plan.target AND fc=plan.pass_fc AND dia=plan.pass_dia)
   THEN RAISE EXCEPTION 'wrong table, hand, custody, or first pot: %',j;END IF;
   UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=hand_no;
   j:=public.rf_domino_finish_shuffle_v012h(hand_no);
   IF j->>'status'<>'assigned' THEN RAISE EXCEPTION 'foundations did not deal: %',j;END IF;
   UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=hand_no;
   j:=public.rf_domino_progress_v012h(plan.target);
   IF j->>'status'<>'playing' OR (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=hand_no AND jsonb_array_length(tiles)=7)<>2
   THEN RAISE EXCEPTION 'hand not playable after exact join: %',j;END IF;
   SELECT count(*) INTO before_count FROM public.rf_wallet_ledger WHERE user_id IN(v_a,v_b);
   j:=dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,1);
   IF NOT (j->>'replayed')::boolean OR (SELECT count(*) FROM public.rf_wallet_ledger WHERE user_id IN(v_a,v_b))<>before_count
      OR (SELECT count(*) FROM public.dfc_z16_table_diamond_ledger WHERE user_id IN(v_a,v_b))<>2
   THEN RAISE EXCEPTION 'retry did not preserve wallet invariants';END IF;
 END LOOP;
 leg_a:=dfc_private.fixture_join_uuid(15);leg_b:=dfc_private.fixture_join_uuid(16);
 PERFORM set_config('fixture.synthetic_actor',leg_a::text,true);
 j:=public.rf_domino_spectator_join_v110(7202,3.200);
 IF j->>'status'<>'joined' OR (j->>'table_id')::bigint<>7202 THEN RAISE EXCEPTION 'old exact-join route changed'; END IF;
 PERFORM set_config('fixture.synthetic_actor',leg_b::text,true);
 j:=public.rf_domino_spectator_join_v110(7202,3.200);
 IF j->>'status'<>'joined' OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=7202 AND status='shuffling' AND pot=0.300)
  OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=7201)
  OR (SELECT sum(balance) FROM public.dfc_diamond_wallet_z9 WHERE user_id IN(leg_a,leg_b))<>44
  OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_ledger WHERE user_id IN(leg_a,leg_b))
 THEN RAISE EXCEPTION 'legacy FC comparison broke or touched diamonds: %',j;END IF;
END $join_tests$;
-- Separate create-new fixture: inactive config and explicitly hidden exact table.
-- This only inserts terms and draft metadata, never funds any profile.
CREATE FUNCTION dfc_private.fixture_new_hidden_diamond_config()
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog' AS $draft$
BEGIN
 IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not a disposable engine fixture';END IF;
 INSERT INTO public.rf_domino_configs(id,name,mode,min_entry,min_continue_balance,hand_stake,pass_fee,commission_pct,active)
 VALUES (5,'Fixture diamonds only, hidden draft','normal',0.300,0,0,0,0,false);
 INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(7301,5,1),(7302,5,2);
 INSERT INTO public.rf_domino_012o_table_modes(table_id,is_visible) VALUES(7301,false),(7302,false);
 INSERT INTO dfc_private.fixture_exact_terms VALUES(7302,1,6.500,0,3.750,'diamond');
 RETURN 7302;
END $draft$;
REVOKE EXECUTE ON FUNCTION dfc_private.fixture_new_hidden_diamond_config() FROM PUBLIC;

DO $diamond_only$
DECLARE u_a uuid:=dfc_private.fixture_join_uuid(17);u_b uuid:=dfc_private.fixture_join_uuid(18);
        r_a uuid:=dfc_private.fixture_join_uuid(107);r_b uuid:=dfc_private.fixture_join_uuid(108);
        reply jsonb;hand_id_new bigint;wallet_before numeric;diamond_before numeric;ledger_before bigint;
BEGIN
 SELECT sum(balance) INTO wallet_before FROM public.rf_profiles;
 SELECT sum(balance) INTO diamond_before FROM public.dfc_diamond_wallet_z9;
 SELECT count(*) INTO ledger_before FROM public.rf_wallet_ledger;
 IF dfc_private.fixture_new_hidden_diamond_config()<>7302
  OR dfc_private.z4014_public_regular_table(7302) OR dfc_private.z4014_public_regular_table(7301)
  OR (SELECT sum(balance) FROM public.rf_profiles)<>wallet_before
  OR (SELECT sum(balance) FROM public.dfc_diamond_wallet_z9)<>diamond_before
  OR (SELECT count(*) FROM public.rf_wallet_ledger)<>ledger_before
 THEN RAISE EXCEPTION 'fresh hidden draft leaked visibility or wallet effects'; END IF;
 PERFORM set_config('fixture.synthetic_actor',u_a::text,true);
 BEGIN
   PERFORM dfc_private.fixture_exact_dual_join(7302,0,9.1,r_a,1);
   RAISE EXCEPTION 'inactive draft seated dual user';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Esta modalidad no está disponible' THEN RAISE;END IF;END;
 -- Enabling the configuration alone does not open an exact hidden physical table.
 UPDATE public.rf_domino_configs SET active=true WHERE id=5;
 BEGIN
   PERFORM public.rf_domino_spectator_join_v110(7302,1.200);
   RAISE EXCEPTION 'hidden draft seated through old exact route';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Esta mesa no está habilitada' THEN RAISE;END IF;END;
 BEGIN
   PERFORM dfc_private.fixture_exact_dual_join(7302,0,9.1,r_a,1);
   RAISE EXCEPTION 'hidden draft seated through new route';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Esta mesa no está habilitada' THEN RAISE;END IF;END;
 IF EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id IN(7301,7302))
  OR EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id IN(7301,7302))
  OR (SELECT sum(balance) FROM public.rf_profiles)<>wallet_before
  OR (SELECT sum(balance) FROM public.dfc_diamond_wallet_z9)<>diamond_before
  OR (SELECT count(*) FROM public.rf_wallet_ledger)<>ledger_before
 THEN RAISE EXCEPTION 'hidden guard made a money/seat/hand change'; END IF;
 -- Deliberate open of only the selected test fixture; sibling stays hidden.
 UPDATE public.rf_domino_012o_table_modes SET is_visible=true WHERE table_id=7302;
 IF NOT dfc_private.z4014_public_regular_table(7302) OR dfc_private.z4014_public_regular_table(7301) THEN
   RAISE EXCEPTION 'deliberate exact fixture publication changed sibling'; END IF;
 -- A positive FC minimum remains in the isolated config (required by legacy DDL);
 -- no positive FC balance, amount, ledger or pot may be needed by the new path.
 UPDATE public.rf_profiles SET balance=0 WHERE id IN(u_a,u_b);
 PERFORM set_config('fixture.synthetic_actor',u_a::text,true);
 BEGIN
   PERFORM dfc_private.fixture_exact_dual_join(7302,1.2,9.1,r_a,1);
   RAISE EXCEPTION 'wrong FC amount accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_DIAMOND_NO_FC' THEN RAISE;END IF;END;
 reply:=dfc_private.fixture_exact_dual_join(7302,0,9.1,r_a,1);
 IF reply->>'status'<>'joined' OR reply->>'hand_id' IS NOT NULL THEN RAISE EXCEPTION 'first diamonds-only seat: %',reply; END IF;
 PERFORM set_config('fixture.synthetic_actor',u_b::text,true);
 reply:=dfc_private.fixture_exact_dual_join(7302,0,9.1,r_b,1);
 hand_id_new:=(reply->>'hand_id')::bigint;
 IF hand_id_new IS NULL OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=hand_id_new AND table_id=7302 AND status='shuffling' AND pot=0)
   OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=7301)
   OR EXISTS(SELECT FROM public.rf_wallet_ledger WHERE user_id IN(u_a,u_b))
   OR NOT EXISTS(SELECT FROM public.rf_profiles WHERE id=u_a AND balance=0)
   OR NOT EXISTS(SELECT FROM public.rf_profiles WHERE id=u_b AND balance=0)
   OR (SELECT count(*) FROM public.rf_domino_seats s JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
      WHERE s.table_id=7302 AND s.user_id IN(u_a,u_b) AND s.table_balance=0 AND w.balance=9.100)<>2
   OR (SELECT count(*) FROM public.dfc_diamond_wallet_z9 WHERE user_id IN(u_a,u_b) AND balance=12.900)<>2
 THEN RAISE EXCEPTION 'diamonds-only failed or unexpectedly touched FC'; END IF;
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=hand_id_new;
 reply:=public.rf_domino_finish_shuffle_v012h(hand_id_new);
 IF reply->>'status'<>'assigned' THEN RAISE EXCEPTION 'diamond-only tiles not dealt %',reply; END IF;
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=hand_id_new;
 reply:=public.rf_domino_progress_v012h(7302);
 IF reply->>'status'<>'playing'
   OR (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=hand_id_new AND user_id IN(u_a,u_b) AND jsonb_array_length(tiles)=7)<>2
 THEN RAISE EXCEPTION 'diamond-only hand not active: %',reply; END IF;
 -- This fixture does not call a diamond-only pass or issue a prize.
 UPDATE dfc_private.fixture_exact_gate SET enabled=false;
END $diamond_only$;
SELECT 'PASS: exact physical table, legacy FC, both atomically, real 2-player normal/Pintintin start plus diamonds-only zero-FC admission' AS result;
