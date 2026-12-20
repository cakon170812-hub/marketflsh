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
 mode text NOT NULL DEFAULT 'both' CHECK(mode IN ('both','diamond')),
 stake_diamond numeric(18,3) NOT NULL CHECK(stake_diamond>0 AND stake_diamond<=min_diamond AND stake_diamond<=1000000),
 commission_diamond_pct numeric(6,3) NOT NULL CHECK(commission_diamond_pct BETWEEN 0 AND 50),
 CHECK(revision>0 AND min_diamond>0 AND min_diamond<=1000000 AND pass_dia>0 AND pass_dia<=1000000
 AND ((mode='both' AND pass_fc>0 AND pass_fc<=1000000) OR (mode='diamond' AND pass_fc=0))));
CREATE TABLE dfc_private.fixture_exact_receipt(request uuid PRIMARY KEY,actor uuid NOT NULL,table_id bigint NOT NULL,
 revision bigint NOT NULL,fc numeric(18,3) NOT NULL,dia numeric(18,3) NOT NULL,receipt jsonb NOT NULL);
REVOKE ALL ON dfc_private.fixture_exact_gate,dfc_private.fixture_exact_terms,dfc_private.fixture_exact_receipt FROM PUBLIC;

CREATE TABLE dfc_private.fixture_exit_intents(h bigint NOT NULL,actor uuid NOT NULL,seat uuid NOT NULL, PRIMARY KEY(h,actor));
REVOKE ALL ON dfc_private.fixture_exit_intents FROM PUBLIC;
CREATE TABLE dfc_private.fixture_opted_seat_context(
 tx bigint NOT NULL, table_id bigint NOT NULL, actor uuid NOT NULL, purpose text NOT NULL CHECK(purpose IN('admit','resume')),
 PRIMARY KEY(tx,table_id,actor,purpose)
);
REVOKE ALL ON dfc_private.fixture_opted_seat_context FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_guard_opted_seat() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $guard$
DECLARE v_old bigint; v_purpose text:='admit';
BEGIN
 IF TG_OP='DELETE' OR (TG_OP='UPDATE' AND NEW.state='abandoned' AND OLD.state IS DISTINCT FROM NEW.state) THEN
   IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=OLD.table_id)
   AND EXISTS(SELECT FROM public.rf_domino_hands h JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id
      WHERE h.table_id=OLD.table_id AND h.status IN('shuffling','playing') AND hp.user_id=OLD.user_id)
   THEN RAISE EXCEPTION 'EXACT_DETACH_DURING_HAND_DENIED';END IF;
   IF TG_OP='DELETE' THEN RETURN OLD;END IF;
 END IF;
 IF TG_OP='UPDATE' THEN
   v_old:=OLD.table_id;
   IF (OLD.table_id IS DISTINCT FROM NEW.table_id OR OLD.user_id IS DISTINCT FROM NEW.user_id
       OR OLD.seat_no IS DISTINCT FROM NEW.seat_no) AND EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id IN(OLD.table_id,NEW.table_id))
   THEN RAISE EXCEPTION 'EXACT_SEAT_TRANSFER_DENIED';END IF;
   IF OLD.state='active' OR NEW.state<>'active' THEN RETURN NEW; END IF;
   v_purpose:='resume';
 END IF;
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=NEW.table_id) THEN
   -- Uses the physical table lock already held by authorized admission/resume and by the old exact path.
   PERFORM pg_advisory_xact_lock(1242900000::bigint+NEW.table_id);
   IF NOT EXISTS(SELECT FROM dfc_private.fixture_opted_seat_context WHERE tx=txid_current() AND table_id=NEW.table_id AND actor=NEW.user_id AND purpose=v_purpose)
   THEN RAISE EXCEPTION 'EXACT_SEAT_INGRESS_DENIED'; END IF;
 END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION dfc_private.fixture_guard_opted_seat() FROM PUBLIC;
CREATE TRIGGER fixture_guard_opted_seat BEFORE INSERT OR DELETE OR UPDATE OF table_id,user_id,seat_no,state ON public.rf_domino_seats
FOR EACH ROW EXECUTE FUNCTION dfc_private.fixture_guard_opted_seat();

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
  IF r->>'status'='start_error' AND EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN
    RAISE EXCEPTION 'EXACT_START_FAILED: %', r->>'error';
  END IF;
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
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=s.table_id)
 AND NOT (p_action='deposit' AND EXISTS(SELECT FROM dfc_private.fixture_opted_seat_context
   WHERE tx=txid_current() AND table_id=s.table_id AND actor=v_me AND purpose='admit'))
 THEN RAISE EXCEPTION 'EXACT_UNSUPPORTED_DIAMOND_MOVE';END IF;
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
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms t WHERE t.table_id=p_table_id)
 THEN RAISE EXCEPTION 'EXACT_CURRENCY_JOIN_REQUIRED'; END IF;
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
 IF EXISTS(SELECT FROM public.rf_domino_bot_instances_v18 WHERE user_id=v_uid) THEN RAISE EXCEPTION 'EXACT_BOT_INGRESS_DENIED'; END IF;
 INSERT INTO dfc_private.fixture_opted_seat_context VALUES(txid_current(),p_table_id,v_uid,'admit');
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
 DELETE FROM dfc_private.fixture_opted_seat_context WHERE tx=txid_current() AND table_id=p_table_id AND actor=v_uid AND purpose='admit';
 UPDATE public.rf_domino_seats SET is_ready=true WHERE id=v_seat_id;
 -- No entrometer al nuevo jugador en una mano repartida: entra en la siguiente.
 v_start:=public.rf_domino_maybe_start_hand_v11(p_table_id);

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
INSERT INTO dfc_private.fixture_exact_terms VALUES (7002,1,6.500,0.450,2.500,'both',1,16.650),(7102,1,6.500,0.800,4.250,'both',1,16.650);
CREATE FUNCTION dfc_private.fixture_join_uuid(n integer) RETURNS uuid
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT ('00000000-0300-0000-0000-'||lpad(n::text,12,'0'))::uuid $$;
INSERT INTO auth.users SELECT dfc_private.fixture_join_uuid(n) FROM generate_series(11,18) n;
INSERT INTO public.rf_profiles(id,public_id,balance)
SELECT dfc_private.fixture_join_uuid(n),lpad((9000+n)::text,6,'0'),15 FROM generate_series(11,18) n;
INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water)
SELECT dfc_private.fixture_join_uuid(n),CASE WHEN n in(12,14) THEN 1 ELSE 22 END,
       CASE WHEN n in(12,14) THEN 1 ELSE 22 END FROM generate_series(11,18) n;
SELECT set_config('fixture.synthetic_actor',dfc_private.fixture_join_uuid(11)::text,true);
-- Composition adapter: settlement snapshot 7548ab6b, using admission ledger/seat trigger already installed.
-- Stage D; never run outside the named disposable database and same transaction.
\set ON_ERROR_STOP on
DO $guard$ BEGIN
 IF current_database() <> 'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;
END $guard$;
ALTER TABLE public.dfc_z37_points_matches ADD CONSTRAINT dfc_z37_points_matches_pkey PRIMARY KEY (id);
CREATE TABLE public.dfc_z37_points_participants (
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "seat_number" smallint NOT NULL,
  "team" smallint NOT NULL,
  "points_individual" integer DEFAULT 0 NOT NULL,
  "charged" boolean DEFAULT false NOT NULL,
  "joined_at" timestamp with time zone DEFAULT now() NOT NULL,
  "replay_confirmed_at" timestamp with time zone,
  "absent_at" timestamp with time zone
);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_match_id_seat_number_key" UNIQUE (match_id, seat_number);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_pkey" PRIMARY KEY (match_id, user_id);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_points_individual_check" CHECK (points_individual >= 0);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_seat_number_check" CHECK (seat_number >= 1 AND seat_number <= 4);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_team_check" CHECK (team >= 1 AND team <= 4);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id);
CREATE OR REPLACE FUNCTION dfc_private.settle_pass_wallet(p_user uuid, p_delta numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 insert into dfc_private.flashcoin_pass_debit_context values(txid_current());
 update public.rf_profiles set balance=balance+p_delta,updated_at=now() where id=p_user;
 delete from dfc_private.flashcoin_pass_debit_context where transaction_id=txid_current();
end $function$
;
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
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_return_seat_v11(p_seat_id uuid, p_reason text DEFAULT 'Salida de mesa'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.rf_domino_seats;
begin
  select * into s from public.rf_domino_seats where id=p_seat_id for update;
  if not found then return; end if;
  if exists(select 1 from public.dfc_z37_points_matches where engine_table_id=s.table_id and state='playing') then
    return;
  end if;
  -- Confirmed entrants keep their seats until the tournament engine changes their status.
  if exists (select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments e on e.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=e.id and p.user_id=s.user_id
    where t.engine_table_id=s.table_id and e.state='running' and p.seat_table_id=t.id
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
      and p.status in ('playing','rebuy_window')) then return; end if;
  if s.table_balance<>0 then
    perform dfc_private.settle_pass_wallet(s.user_id,s.table_balance);
    perform public.rf_add_ledger(s.user_id,s.table_balance,case when s.table_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,p_reason,auth.uid());
  end if;
  delete from public.rf_domino_seats where id=s.id;
end $function$
;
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
END $function$
;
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
$function$
;

CREATE TABLE dfc_private.fixture_dual_stakes(
 h bigint not null references public.rf_domino_hands, actor uuid not null, seat uuid not null, amount numeric(18,3) not null check(amount>0), primary key(h,actor),original_fc numeric(18,3) NOT NULL DEFAULT 0 CHECK(original_fc>=0));
CREATE TABLE dfc_private.fixture_dual_pots(
 h bigint primary key references public.rf_domino_hands,
 gross numeric(18,3) not null check(gross>0), fee numeric(18,3) not null check(fee>=0 and fee<=gross),
 paid_winner uuid, paid_partner uuid);
REVOKE ALL ON dfc_private.fixture_dual_stakes,dfc_private.fixture_dual_pots FROM PUBLIC;
CREATE TRIGGER fixture_dual_stakes_frozen BEFORE UPDATE OR DELETE ON dfc_private.fixture_dual_stakes
FOR EACH ROW EXECUTE FUNCTION dfc_private.fixture_dual_terms_frozen();

CREATE FUNCTION dfc_private.fixture_dual_reserve(p_h bigint,p_stake numeric,p_fee numeric,p_fc numeric)
 RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE hd public.rf_domino_hands; x record; cnt integer; saved dfc_private.fixture_dual_pots;
BEGIN
 IF NOT (SELECT enabled FROM dfc_private.fixture_dual_gate) THEN RAISE EXCEPTION 'DUAL_RESERVE_DISABLED'; END IF;
 SELECT * INTO STRICT hd FROM public.rf_domino_hands WHERE id=p_h AND status='shuffling' FOR UPDATE;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_dual_terms WHERE h=p_h AND table_id=hd.table_id) THEN RAISE EXCEPTION 'NOT_DUAL_HAND'; END IF;
 IF p_fc IS NULL OR p_fc<0 OR p_fc<>round(p_fc,3) OR p_stake IS NULL OR p_stake<=0 OR round(p_stake,3)<>p_stake
 OR p_fee IS NULL OR p_fee<0 OR round(p_fee,3)<>p_fee THEN RAISE EXCEPTION 'INVALID_DUAL_RESERVE';END IF;
 SELECT * INTO saved FROM dfc_private.fixture_dual_pots WHERE h=p_h;
 IF FOUND THEN
   IF saved.fee IS DISTINCT FROM p_fee OR EXISTS(SELECT FROM dfc_private.fixture_dual_stakes WHERE h=p_h AND (amount<>p_stake OR original_fc<>p_fc)) THEN
     RAISE EXCEPTION 'DUAL_RESERVE_CONFLICT';
   END IF;
   RETURN;
 END IF;
 SELECT count(*) INTO cnt FROM public.rf_domino_hand_players WHERE hand_id=p_h AND NOT left_table;
 IF cnt NOT BETWEEN 2 AND 4 THEN RAISE EXCEPTION 'SYNTHETIC_ROSTER';END IF;
 INSERT INTO dfc_private.fixture_dual_pots(h,gross,fee) VALUES(p_h,p_stake*cnt,p_fee);
 FOR x IN SELECT hp.user_id,s.id,w.balance
  FROM public.rf_domino_hand_players hp JOIN public.rf_domino_seats s ON s.user_id=hp.user_id AND s.table_id=hd.table_id
  JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id AND w.table_id=s.table_id AND w.user_id=s.user_id
  WHERE hp.hand_id=p_h AND NOT hp.left_table AND s.state='active'
  ORDER BY s.id FOR UPDATE OF s,w
 LOOP
  IF x.balance<p_stake OR NOT public.dfc_z16_table_delta(x.id,-p_stake,'fixture-pot:'||p_h||':reserve:'||x.id,'FIXTURE_POT_RESERVE') THEN
    RAISE EXCEPTION 'DUAL_RESERVE_INSUFFICIENT';
  END IF;
  INSERT INTO dfc_private.fixture_dual_stakes(h,actor,seat,amount,original_fc) VALUES(p_h,x.user_id,x.id,p_stake,p_fc);
 END LOOP;
 IF (SELECT count(*) FROM dfc_private.fixture_dual_stakes WHERE h=p_h)<>cnt THEN RAISE EXCEPTION 'DUAL_RESERVE_CUSTODY_MISSING';END IF;
END
$body$;

CREATE FUNCTION dfc_private.fixture_dual_settle_reserve(p_h bigint,p_winner uuid)
 RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE t dfc_private.fixture_dual_pots; hd public.rf_domino_hands; pay record;
 win_seat smallint; partner uuid; other_share numeric(18,3):=0; net numeric(18,3); v_vault numeric(18,3);
BEGIN
 SELECT * INTO t FROM dfc_private.fixture_dual_pots WHERE h=p_h FOR UPDATE;
 IF NOT FOUND THEN
   IF (SELECT enabled FROM dfc_private.fixture_dual_gate) AND EXISTS(SELECT FROM dfc_private.fixture_dual_terms WHERE h=p_h)
   THEN RAISE EXCEPTION 'DUAL_RESERVE_MISSING'; END IF;
   RETURN;
 END IF;
 IF NOT (SELECT enabled FROM dfc_private.fixture_dual_gate) THEN RAISE EXCEPTION 'DUAL_PENDING_CLOSE_BLOCKED'; END IF;
 IF t.paid_winner IS NOT NULL THEN
   IF t.paid_winner<>p_winner THEN RAISE EXCEPTION 'DUAL_WINNER_CONFLICT';END IF;
   RETURN;
 END IF;
 SELECT * INTO STRICT hd FROM public.rf_domino_hands WHERE id=p_h AND status='playing';
 SELECT hp.seat_no INTO STRICT win_seat FROM public.rf_domino_hand_players hp WHERE hp.hand_id=p_h AND hp.user_id=p_winner;
 IF EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE engine_table_id=hd.table_id AND state='playing') OR
    EXISTS(SELECT FROM public.dfc_z39_tournament_tables WHERE engine_table_id=hd.table_id) THEN
     RAISE EXCEPTION 'OUTSIDE_REGULAR_FIXTURE';
 END IF;
 IF (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=p_h)=4 THEN
   SELECT hp.user_id INTO STRICT partner FROM public.rf_domino_hand_players hp
   WHERE hp.hand_id=p_h AND hp.seat_no=CASE win_seat WHEN 1 THEN 3 WHEN 3 THEN 1 WHEN 2 THEN 4 ELSE 2 END;
 END IF;
 -- Preserve the known regular partner identity; keep per-unit rounding conservative.
 net:=t.gross-t.fee;
 IF partner IS NOT NULL THEN other_share:=trunc(net/2,3); END IF;
 -- No invented main-wallet fallback. If the live seat holder disappeared, fail
 -- closed before settlement; detached-seat reconciliation is not wired here.
 IF (SELECT count(*) FROM public.rf_domino_hand_players hp
  JOIN dfc_private.fixture_dual_stakes ds ON ds.h=p_h AND ds.actor=hp.user_id
  JOIN public.rf_domino_seats s ON s.id=ds.seat AND s.table_id=hd.table_id AND s.user_id=hp.user_id
  JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id AND w.table_id=hd.table_id AND w.user_id=s.user_id
  WHERE hp.hand_id=p_h AND NOT hp.left_table AND s.state IN('active','leave_after_hand'))
  <> (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=p_h)
 THEN RAISE EXCEPTION 'DUAL_FINAL_CUSTODY_NOT_WIRED';END IF;
 FOR pay IN SELECT ds.seat,ds.actor,CASE WHEN ds.actor=p_winner THEN net-other_share ELSE other_share END AS prize
   FROM dfc_private.fixture_dual_stakes ds WHERE ds.h=p_h AND ds.actor IN(p_winner,partner) ORDER BY ds.seat
 LOOP
   IF pay.prize>0 AND NOT public.dfc_z16_table_delta(pay.seat,pay.prize,'fixture-pot:'||p_h||':win:'||pay.actor,'FIXTURE_POT_WIN')
   THEN RAISE EXCEPTION 'DUPLICATE_DUAL_POT_WIN';END IF;
 END LOOP;
 IF t.fee>0 THEN
  UPDATE public.dfc_z15_admin_diamond_vault SET balance=balance+t.fee,updated_at=clock_timestamp()
    WHERE id=1 RETURNING balance INTO STRICT v_vault;
  INSERT INTO public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,actor_id,target_id)
    VALUES('fixture-pot:'||p_h||':house',t.fee,v_vault,'FIXTURE_POT_HOUSE',auth.uid(),p_winner);
 END IF;
 UPDATE dfc_private.fixture_dual_pots SET paid_winner=p_winner,paid_partner=partner WHERE h=p_h;
END
$body$;
REVOKE EXECUTE ON FUNCTION dfc_private.fixture_dual_reserve(bigint,numeric,numeric,numeric),dfc_private.fixture_dual_settle_reserve(bigint,uuid) FROM PUBLIC;
CREATE OR REPLACE FUNCTION public.rf_domino_settle_v11(p_hand_id bigint, p_winner uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hand public.rf_domino_hands;
  v_cfg public.rf_domino_configs;
  v_win_seat integer;
  v_player_count integer;
  v_prize numeric(18,3);
  v_share numeric(18,3);
  v_rec record;
  v_partner_seat integer;
  v_credit numeric(18,3);
  v_balance_after numeric(18,3);
begin
  IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
    JOIN public.rf_domino_012n_matches m ON m.table_id=h.table_id AND m.status='active'
    WHERE h.id=p_hand_id) THEN
    PERFORM public.rf_domino_012n_settle_points(p_hand_id,p_winner,p_reason);
    RETURN;
  END IF;
  select dh.*
  into v_hand
  from public.rf_domino_hands dh
  where dh.id=p_hand_id
    and dh.status<>'settled'
  for update;

  if not found then
    return;
  end if;

  select dc.*
  into v_cfg
  from public.rf_domino_tables dt
  join public.rf_domino_configs dc on dc.id=dt.config_id
  where dt.id=v_hand.table_id;

  select hp.seat_no
  into v_win_seat
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id
    and hp.user_id=p_winner;

  select count(*)
  into v_player_count
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id;

  v_prize:=round(greatest(v_hand.pot-v_hand.commission,0),3);

  if v_player_count=4 and not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=v_hand.table_id and m.state='playing' and m.scoring_mode='individual') then
    v_partner_seat:=case
      v_win_seat
      when 1 then 3
      when 3 then 1
      when 2 then 4
      else 2
    end;
    v_share:=round(v_prize/2,3);

    for v_rec in
      select hp.user_id,hp.seat_no,hp.left_table
      from public.rf_domino_hand_players hp
      where hp.hand_id=v_hand.id
        and hp.seat_no in (v_win_seat,v_partner_seat)
    loop
      if v_rec.left_table or not exists(
        select 1
        from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id
      ) then
        update public.rf_profiles p
        set balance=p.balance+v_share,
            updated_at=now()
        where p.id=v_rec.user_id
        returning p.balance into v_balance_after;

        perform public.rf_add_ledger(
          v_rec.user_id,
          v_share,
          'DOMINO_PREMIO',
          'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
          auth.uid()
        );
      else
        update public.rf_domino_seats ds
        set table_balance=ds.table_balance+v_share
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id;
      end if;
    end loop;

    -- Redondeo de 0.001, si existiera, queda para el ganador principal.
    if v_share*2<v_prize then
      v_credit:=v_prize-v_share*2;
      if exists(
        select 1 from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id and ds.user_id=p_winner
      ) then
        update public.rf_domino_seats
        set table_balance=table_balance+v_credit
        where table_id=v_hand.table_id and user_id=p_winner;
      else
        update public.rf_profiles
        set balance=balance+v_credit,updated_at=now()
        where id=p_winner;
        perform public.rf_add_ledger(
          p_winner,v_credit,'DOMINO_PREMIO',
          'Ajuste de premio Dominó · Mano '||v_hand.id,auth.uid()
        );
      end if;
    end if;
  else
    if exists(
      select 1
      from public.rf_domino_seats ds
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner
    ) then
      update public.rf_domino_seats ds
      set table_balance=ds.table_balance+v_prize
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner;
    else
      update public.rf_profiles p
      set balance=p.balance+v_prize,
          updated_at=now()
      where p.id=p_winner
      returning p.balance into v_balance_after;

      perform public.rf_add_ledger(
        p_winner,
        v_prize,
        'DOMINO_PREMIO',
        'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
        auth.uid()
      );
    end if;
  end if;

  PERFORM dfc_private.fixture_dual_settle_reserve(v_hand.id,p_winner);

  -- Devuelve el saldo de mesa en custodia a todo jugador que salió,
  -- gane o pierda. El premio se maneja arriba por separado.
  for v_rec in
    select hp.user_id,hp.detached_balance
    from public.rf_domino_hand_players hp
    where hp.hand_id=v_hand.id
      and hp.left_table=true
      and hp.detached_balance<>0
  loop
    perform dfc_private.settle_pass_wallet(v_rec.user_id,v_rec.detached_balance);

    perform public.rf_add_ledger(
      v_rec.user_id,
      v_rec.detached_balance,
      case when v_rec.detached_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,
      'Saldo liquidado al finalizar mano · Mano '||v_hand.id,
      auth.uid()
    );

    update public.rf_domino_hand_players hp
    set detached_balance=0
    where hp.hand_id=v_hand.id
      and hp.user_id=v_rec.user_id;
  end loop;

  update public.rf_domino_hands dh
  set status='settled',
      winner_user_id=p_winner,
      winner_reason=p_reason,
      settled_at=now(),
      turn_user_id=null,
      turn_deadline=null
  where dh.id=v_hand.id;

  insert into public.rf_domino_moves(hand_id,user_id,action,amount)
  values(v_hand.id,p_winner,'WIN',v_prize);

  -- Atrás/Dejar la mano conserva su semántica anterior:
  -- sale al lobby y devuelve saldo al finalizar la mano.
  for v_rec in
    select ds.id
    from public.rf_domino_seats ds
    where ds.table_id=v_hand.table_id
      and (ds.state='leave_after_hand' or (
        ds.table_balance<0 and not exists(
          select 1 from public.dfc_z37_points_matches m
          where m.engine_table_id=v_hand.table_id and m.state in ('playing','settled')
            and exists(select 1 from public.dfc_z37_points_participants p
              where p.match_id=m.id and p.user_id=ds.user_id)
        )
      ))
  loop
    perform public.rf_domino_return_seat_v11(
      v_rec.id,
      'Salida después de mano de dominó'
    );
  end loop;
end
$function$
;
REVOKE EXECUTE ON FUNCTION public.rf_domino_settle_v11(bigint,uuid,text), public.rf_domino_return_seat_v11(uuid,text), public.dfc_z16_table_diamond_close(uuid), public.dfc_z16_table_diamond_seat_trigger() FROM PUBLIC;



-- Existing dual-pass fixture and BOTH regressions have already run with the original threshold.
ALTER TABLE dfc_private.fixture_dual_terms DROP CONSTRAINT fixture_dual_terms_fc_check;
ALTER TABLE dfc_private.fixture_dual_terms ADD CHECK (fc>=0);
CREATE OR REPLACE FUNCTION public.rf_domino_pass_internal_v11(p_hand_id bigint, p_user uuid, p_auto boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

DECLARE

  v_hand public.rf_domino_hands;

  v_hp public.rf_domino_hand_players;

  v_cfg public.rf_domino_configs;

  v_seat public.rf_domino_seats;

  v_source_seat public.rf_domino_seats;

  v_fee numeric(18,3) := 0;

  v_paid numeric(18,3) := 0;
  v_dual_dia numeric(18,3);
  v_explicit boolean;
  v_move_id bigint;

  v_source_user uuid;

  v_pass_count integer := 0;

  v_player_count integer := 0;

  v_next_user uuid;

  v_winner uuid;

  v_rec record;

  v_min_pips integer := 999999;

  v_pips integer;

  v_current_seat integer;



BEGIN

  SELECT dh.*

  INTO v_hand

  FROM public.rf_domino_hands dh

  WHERE
    dh.id = p_hand_id
    AND dh.status = 'playing'

  FOR UPDATE;


  IF NOT FOUND
     OR v_hand.turn_user_id <> p_user
  THEN
    RETURN;
  END IF;


  SELECT hp.*

  INTO v_hp

  FROM public.rf_domino_hand_players hp

  WHERE
    hp.hand_id = v_hand.id
    AND hp.user_id = p_user

  FOR UPDATE;


  IF NOT FOUND THEN
    RETURN;
  END IF;


  IF public.rf_domino_has_legal_v11(

    v_hp.tiles,

    v_hand.open_left,

    v_hand.open_right,

    jsonb_array_length(v_hand.board) = 0

  ) THEN

    RETURN;

  END IF;


  SELECT dc.*

  INTO v_cfg

  FROM public.rf_domino_tables dt

  JOIN public.rf_domino_configs dc

    ON dc.id = dt.config_id

  WHERE dt.id = v_hand.table_id;


  SELECT ds.*

  INTO v_seat

  FROM public.rf_domino_seats ds

  WHERE
    ds.table_id = v_hand.table_id
    AND ds.user_id = p_user

  FOR UPDATE;


  -- Penalizacion configurada
  -- para las modalidades aplicables.

  v_fee := GREATEST(
    COALESCE(v_cfg.pass_fee, 0),
    0
  );

  SELECT t.fc,t.dia INTO v_fee,v_dual_dia
    FROM dfc_private.fixture_dual_terms t CROSS JOIN dfc_private.fixture_dual_gate g
    WHERE g.enabled AND t.h=v_hand.id AND t.table_id=v_hand.table_id;
  v_explicit:=FOUND;
  IF NOT v_explicit THEN v_fee:=greatest(coalesce(v_cfg.pass_fee,0),0); END IF;
  v_source_user := v_hand.last_play_user_id;


  IF v_fee > 0
     AND v_source_user IS NOT NULL
     AND v_source_user <> p_user

  THEN


    -- Comprobar destinatario existente.

    IF NOT EXISTS (

      SELECT 1

      FROM public.rf_domino_seats ds

      WHERE
        ds.table_id = v_hand.table_id
        AND ds.user_id = v_source_user

    )

    AND NOT EXISTS (

      SELECT 1

      FROM public.rf_domino_hand_players hp2

      WHERE
        hp2.hand_id = v_hand.id
        AND hp2.user_id = v_source_user

    )

    THEN

      RAISE EXCEPTION
        'Pase sin receptor valido, mano %',
        v_hand.id;

    END IF;


    v_paid := v_fee;


    IF v_paid > 0 THEN


      IF v_seat.id IS NOT NULL THEN

        perform dfc_private.debit_pass_seat(v_seat.id,v_paid);


      ELSE

        UPDATE public.rf_domino_hand_players hp

        SET detached_balance = hp.detached_balance - v_paid

        WHERE
          hp.hand_id = v_hand.id
          AND hp.user_id = p_user;

      END IF;


      SELECT ds.*

      INTO v_source_seat

      FROM public.rf_domino_seats ds

      WHERE
        ds.table_id = v_hand.table_id
        AND ds.user_id = v_source_user

      FOR UPDATE;


      IF v_source_seat.id IS NOT NULL THEN

        UPDATE public.rf_domino_seats ds

        SET table_balance =
          ds.table_balance + v_paid

        WHERE ds.id = v_source_seat.id;


      ELSE

        UPDATE public.rf_domino_hand_players hp

        SET detached_balance =
          hp.detached_balance + v_paid

        WHERE
          hp.hand_id = v_hand.id
          AND hp.user_id = v_source_user;

      END IF;

    END IF;

  END IF;


  -- A diamond-only pass has no FC debit block; lock the actual prior player's seat explicitly.
  IF v_explicit AND v_fee=0 AND v_source_user IS NOT NULL AND v_source_user<>p_user THEN
    SELECT ds.* INTO v_source_seat FROM public.rf_domino_seats ds
    WHERE ds.table_id=v_hand.table_id AND ds.user_id=v_source_user FOR UPDATE;
  END IF;
  IF v_explicit THEN
    INSERT INTO dfc_private.fixture_dual_context VALUES(txid_current(),v_hand.id,p_user);
  END IF;

  INSERT INTO public.rf_domino_moves(

    hand_id,

    user_id,

    action,

    amount

  )

  VALUES (

    v_hand.id,

    p_user,

    CASE
      WHEN p_auto THEN 'AUTO_PASS'
      ELSE 'PASS'
    END,

    v_paid

  ) RETURNING id INTO v_move_id;
  IF v_explicit THEN
    DELETE FROM dfc_private.fixture_dual_context WHERE tx=txid_current() AND h=v_hand.id AND actor=p_user;
    IF v_source_user IS NOT NULL AND v_source_user<>p_user THEN
      PERFORM dfc_private.fixture_dual_post(v_move_id,v_hand.id,v_seat.id,v_source_seat.id,v_dual_dia);
    END IF;
  END IF;


  v_current_seat := v_hp.seat_no;


  UPDATE public.rf_domino_hands dh

  SET consecutive_passes =
    dh.consecutive_passes + 1

  WHERE dh.id = v_hand.id

  RETURNING dh.consecutive_passes
  INTO v_pass_count;


  SELECT COUNT(*)

  INTO v_player_count

  FROM public.rf_domino_hand_players hp

  WHERE hp.hand_id = v_hand.id;


  IF v_pass_count >= v_player_count THEN
    IF EXISTS (
      SELECT 1 FROM public.dfc_z37_points_matches m
      WHERE m.engine_table_id=v_hand.table_id AND m.state='playing'
    ) THEN
      v_winner := public.dfc_z37_points_blocked_winner(v_hand.id);
      PERFORM public.rf_domino_settle_v11(v_hand.id,v_winner,'TRANQUE_MENOS_PUNTOS');
      RETURN;
    END IF;


    FOR v_rec IN

      SELECT
        hp.user_id,
        hp.tiles

      FROM public.rf_domino_hand_players hp

      WHERE hp.hand_id = v_hand.id

    LOOP

      v_pips :=
        public.rf_domino_tiles_pips_v11(
          v_rec.tiles
        );


      IF v_pips < v_min_pips THEN

        v_min_pips := v_pips;

        v_winner := v_rec.user_id;

      END IF;

    END LOOP;


    PERFORM public.rf_domino_settle_v11(

      v_hand.id,

      v_winner,

      'TRANQUE_MENOS_PUNTOS'

    );

    RETURN;

  END IF;


  v_next_user :=
    public.rf_domino_next_user_v11(
      v_hand.id,
      v_current_seat
    );


  UPDATE public.rf_domino_hands dh

  SET
    turn_user_id = v_next_user,

    turn_deadline =
      NOW() +
      MAKE_INTERVAL(
        secs => v_cfg.turn_seconds
      )

  WHERE dh.id = v_hand.id;

END

$function$
;


-- Isolated authorization adapter stands in for production's existing rf_is_leader(auth.uid()).
CREATE FUNCTION public.rf_is_leader(p_uid uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $role$ SELECT p_uid='00000000-0100-0000-0000-000000000001'::uuid $role$;
CREATE FUNCTION public.fixture_admin_regular_diamond_terms(
 p_table bigint,p_revision bigint,p_min numeric,p_pass_fc numeric,p_pass_dia numeric,p_stake numeric,p_pct numeric
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $admin$
DECLARE c smallint; actual_rev bigint; v_next bigint;
BEGIN
 IF current_database()<>'engine_guard_fixture' OR public.rf_is_leader(auth.uid()) IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'EXACT_ADMIN_REQUIRED'; END IF;
 IF p_revision IS NULL OR p_revision<=0 OR p_min IS NULL OR p_pass_fc IS NULL OR p_pass_dia IS NULL OR p_stake IS NULL OR p_pct IS NULL
 OR p_min<>round(p_min,3) OR p_pass_fc<>round(p_pass_fc,3) OR p_pass_dia<>round(p_pass_dia,3) OR p_stake<>round(p_stake,3) OR p_pct<>round(p_pct,3)
 OR p_min NOT BETWEEN 0.001 AND 1000000 OR p_pass_fc NOT BETWEEN 0 AND 1000000 OR p_pass_dia NOT BETWEEN 0.001 AND 1000000
 OR p_stake NOT BETWEEN 0.001 AND p_min OR p_pct NOT BETWEEN 0 AND 50
 THEN RAISE EXCEPTION 'EXACT_ADMIN_INVALID_TERMS'; END IF;
 SELECT config_id INTO c FROM public.rf_domino_tables WHERE id=p_table;
 IF c IS NULL THEN RAISE EXCEPTION 'EXACT_ADMIN_TABLE_MISSING'; END IF;
 PERFORM pg_advisory_xact_lock(1242000000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=p_table AND config_id=c FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'EXACT_ADMIN_TABLE_CHANGED'; END IF;
 SELECT revision INTO actual_rev FROM dfc_private.fixture_exact_terms WHERE table_id=p_table FOR UPDATE;
 IF actual_rev IS NULL THEN RAISE EXCEPTION 'EXACT_ADMIN_NOT_OPTED_IN';END IF;
 IF actual_rev<>p_revision THEN RAISE EXCEPTION 'EXACT_ADMIN_STALE';END IF;
 IF EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table)
 OR EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=p_table AND status IN('shuffling','playing'))
 OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p_table)
 OR EXISTS(SELECT FROM dfc_private.fixture_dual_pots p JOIN public.rf_domino_hands h ON h.id=p.h WHERE h.table_id=p_table AND p.paid_winner IS NULL)
 THEN RAISE EXCEPTION 'EXACT_ADMIN_TABLE_OCCUPIED'; END IF;
 UPDATE dfc_private.fixture_exact_terms SET revision=revision+1,min_diamond=p_min,pass_fc=p_pass_fc,pass_dia=p_pass_dia,
 stake_diamond=p_stake,commission_diamond_pct=p_pct WHERE table_id=p_table RETURNING revision INTO v_next;
 RETURN v_next;
END $admin$;
REVOKE EXECUTE ON FUNCTION public.fixture_admin_regular_diamond_terms(bigint,bigint,numeric,numeric,numeric,numeric,numeric) FROM PUBLIC;
ALTER TABLE dfc_private.fixture_dual_terms ADD COLUMN stake_diamond numeric(18,3), ADD COLUMN commission_diamond_pct numeric(6,3);
CREATE FUNCTION dfc_private.fixture_adopt_exact_hand(p_table bigint,p_h bigint)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $reserve$
DECLARE t dfc_private.fixture_exact_terms; n int; v_fee numeric; v_stake_fc numeric; v_pot_fc numeric;
BEGIN
 SELECT * INTO t FROM dfc_private.fixture_exact_terms WHERE table_id=p_table;
 IF NOT FOUND THEN RETURN; END IF;
 IF t.mode='diamond' AND (t.pass_fc<>0 OR EXISTS(SELECT FROM public.rf_domino_hands WHERE id=p_h AND (pot<>0 OR commission<>0)) OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table AND table_balance<>0)) THEN RAISE EXCEPTION 'DIAMOND_ONLY_FC_INVARIANT'; END IF;
 SELECT count(*) INTO n FROM public.rf_domino_hand_players WHERE hand_id=p_h AND NOT left_table;
 v_fee:=round(t.stake_diamond*n*t.commission_diamond_pct/100,3);
 INSERT INTO dfc_private.fixture_dual_terms(h,table_id,fc,dia,stake_diamond,commission_diamond_pct)
 VALUES(p_h,p_table,t.pass_fc,t.pass_dia,t.stake_diamond,t.commission_diamond_pct);
 SELECT c.hand_stake INTO STRICT v_stake_fc FROM public.rf_domino_tables dt JOIN public.rf_domino_configs c ON c.id=dt.config_id WHERE dt.id=p_table;
 SELECT pot INTO STRICT v_pot_fc FROM public.rf_domino_hands WHERE id=p_h;
 IF v_pot_fc IS DISTINCT FROM v_stake_fc*n THEN RAISE EXCEPTION 'EXACT_FC_RESERVE_NOT_PROVEN'; END IF;
 PERFORM dfc_private.fixture_dual_reserve(p_h,t.stake_diamond,v_fee,v_stake_fc);
END $reserve$;
REVOKE ALL ON FUNCTION dfc_private.fixture_adopt_exact_hand(bigint,bigint) FROM PUBLIC;
CREATE OR REPLACE FUNCTION public.rf_domino_try_start_v189(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_cfg public.rf_domino_configs;
  v_config_id smallint;
  v_rec record;
  v_count integer:=0;
  v_hand_id bigint;
  v_existing_hand bigint;
  v_deck jsonb;
  v_player_count integer:=0;
  v_offset integer:=0;
  v_j integer;
  v_hand_tiles jsonb;
  v_stake numeric(18,3):=0;
  v_commission numeric(18,3):=0;
  v_start_user uuid;
  v_best_double integer:=-1;
  v_best_sum integer:=-1;
  v_tile jsonb;
  v_a integer;
  v_b integer;
  v_debited integer:=0;
  v_players_dealt integer:=0;
  v_tiles_dealt integer:=0;
  v_unique_tiles integer:=0;
  v_points_mode boolean:=false;
  v_existing_match public.rf_domino_012n_matches%rowtype;
  v_roster jsonb;
  v_match_target integer;
  v_match_capicua integer;
  v_match_round integer;
  v_entry_stake numeric(18,3);
  v_is_visible boolean;
  v_table_commission_pct numeric(7,3);
  v_points_seats_target integer:=4;
  v_new_match_id bigint;
  v_escrow_count integer:=0;
  v_new_roster jsonb:='[]'::jsonb;
  v_new_count integer:=0;
  v_old_count integer:=0;
  v_auto_row record;
  v_z37_match_id uuid;
  v_z37_players integer;
begin
  IF auth.uid() IS NULL AND session_user <> 'postgres' THEN RAISE EXCEPTION 'Debes iniciar sesión'; END IF;
  if p_table_id is null then
    return jsonb_build_object(
      'ok',false,'started',false,'status','invalid_table','error','Mesa inválida'
    );
  end if;

  select dt.config_id
  into v_config_id
  from public.rf_domino_tables dt
  where dt.id=p_table_id;

  if v_config_id is null then
    return jsonb_build_object(
      'ok',false,'started',false,'status','table_not_found','error','La mesa no existe'
    );
  end if;

  IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN
    perform pg_advisory_xact_lock(1242000000::bigint+v_config_id::bigint);
  END IF;
  perform pg_advisory_xact_lock(1242990000::bigint+v_config_id::bigint);
  perform pg_advisory_xact_lock(1242900000::bigint+p_table_id);

  if exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state in ('settled','cancelled')) then
    return jsonb_build_object('ok',true,'started',false,'status','points_target_reached');
  end if;

  select h.id
  into v_existing_hand
  from public.rf_domino_hands h
  where h.table_id=p_table_id
    and h.status in ('shuffling','playing')
  order by h.id desc
  limit 1;

  if v_existing_hand is not null then
    return jsonb_build_object(
      'ok',true,'started',false,'status','already_live','hand_id',v_existing_hand
    );
  end if;

  if not dfc_private.solo_allowed(p_table_id)
  and not exists(select 1 from public.dfc_z37_points_matches where engine_table_id=p_table_id and state='playing')
  and not exists(select 1 from public.rf_domino_012n_matches where table_id=p_table_id and finished_at is null)
  and exists(select 1 from public.rf_domino_seats s join public.rf_domino_bot_instances_v18 b on b.user_id=s.user_id where s.table_id=p_table_id)
  and not exists(select 1 from public.rf_domino_seats s where s.table_id=p_table_id and s.state='active' and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id))
  then return jsonb_build_object('ok',true,'started',false,'status','waiting_for_human'); end if;
  if dfc_private.tournament_merge_pending(p_table_id) then
    return jsonb_build_object('ok',true,'started',false,'status','tournament_reorganizing');
  end if;

  -- 0.12F: dar a todos los teléfonos tiempo de ver la última ficha,
  -- la celebración y la llegada visual de monedas al saldo.
  if exists (
    select 1 from public.rf_domino_hands last_hand
    where last_hand.table_id=p_table_id and last_hand.status='settled'
      and not exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id
        and m.config_id='00000000-0000-0000-0000-000000000099' and m.state='playing' and last_hand.settled_at<m.created_at)
      and (
        (not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state='playing')
         and last_hand.settled_at > clock_timestamp() - (CASE WHEN coalesce(last_hand.winner_reason,'') ILIKE '%TRANQUE%' THEN interval '30 seconds' ELSE interval '25 seconds' END))
        or (last_hand.settled_at > clock_timestamp()-interval '25 seconds' and exists(
          select 1 from public.dfc_z37_points_matches m
          join public.dfc_z37_points_events e on e.match_id=m.id and e.engine_hand_id=last_hand.id
          where m.engine_table_id=p_table_id and m.state='playing' and not exists(
            select 1 from dfc_private.points_panel_closures c where c.match_id=m.id
              and c.hand_id=last_hand.id and c.phase='hand' and c.completed_at is not null)))
      )
  ) then
    return jsonb_build_object('ok',true,'started',false,'status','celebration_pending');
  end if;

  if exists (select 1 from public.dfc_z39_tournament_tables where engine_table_id = p_table_id) then
    return dfc_private.start_tournament_hand(p_table_id);
  end if;

  -- Do not start another normal hand for a player with a confirmed tournament entry.
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table_id AND state='playing')
    AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012n_matches WHERE table_id=p_table_id AND status='active') THEN
    FOR v_rec IN SELECT ds.user_id FROM public.rf_domino_seats ds WHERE ds.table_id=p_table_id AND EXISTS (SELECT 1 FROM public.dfc_z37_tournament_players tp JOIN public.dfc_z37_tournaments te ON te.id=tp.tournament_id WHERE tp.user_id=ds.user_id AND tp.status='registered' AND tp.entry_confirmed_at IS NOT NULL AND tp.signup_cancelled_at IS NULL AND te.state IN ('open','locked','running')) LOOP
      IF NOT dfc_private.release_tournament_previous_seat(v_rec.user_id) THEN
        RETURN jsonb_build_object('ok',true,'started',false,'status','tournament_transfer_pending');
      END IF;
    END LOOP;
  END IF;
  begin
    select dc.*
    into v_cfg
    from public.rf_domino_tables dt
    join public.rf_domino_configs dc on dc.id=dt.config_id
    where dt.id=p_table_id;

    if not found or (not v_cfg.active and not exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state='playing')) then
      return jsonb_build_object(
        'ok',false,'started',false,'status','config_unavailable',
        'error','Configuración de Dominó no disponible'
      );
    end if;

    BEGIN
      PERFORM dfc_private.points_activate_spectator_seats(p_table_id);
    EXCEPTION WHEN SQLSTATE 'DF006' THEN
      RETURN jsonb_build_object('ok',true,'started',false,'status','celebration_pending');
    END;
    SELECT m.id,m.players INTO v_z37_match_id,v_z37_players
    FROM public.dfc_z37_points_matches m
    WHERE m.engine_table_id=p_table_id AND m.state='playing'
    ORDER BY m.created_at DESC LIMIT 1;

    -- 0.12O: la modalidad pertenece al ID físico de mesa, nunca a toda la categoría.
    SELECT (coalesce(m.game_mode,'normal')='points'),
      coalesce(m.points_target,100),coalesce(m.capicua_bonus,30),
      coalesce(m.pass_round_bonus,20)
      INTO v_points_mode,v_match_target,v_match_capicua,v_match_round
    FROM public.rf_domino_tables t
      LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
    WHERE t.id=p_table_id;
    IF v_points_mode THEN
      SELECT coalesce(points_seats_target,4) INTO v_points_seats_target
      FROM public.rf_domino_012o_table_modes WHERE table_id=p_table_id;
      SELECT * INTO v_existing_match FROM public.rf_domino_012n_matches
      WHERE table_id=p_table_id AND status='active' FOR UPDATE;
    END IF;
    -- 0.12P: un aporte fijo POR PARTIDA de puntos, no por mano.
    SELECT coalesce(m.is_visible,true),greatest(v_cfg.min_entry,coalesce(m.entry_stake,v_cfg.hand_stake)),m.commission_pct
      INTO v_is_visible,v_entry_stake,v_table_commission_pct
    FROM public.rf_domino_012o_table_modes m WHERE m.table_id=p_table_id;
    IF coalesce(v_is_visible,true)=false AND (NOT v_points_mode OR v_existing_match.id IS NULL) THEN
      RETURN jsonb_build_object('ok',true,'started',false,'status','table_hidden');
    END IF;
    IF v_points_mode THEN
      v_cfg.hand_stake:=coalesce(v_entry_stake,greatest(v_cfg.min_entry,v_cfg.hand_stake));
      v_cfg.min_continue_balance:=v_cfg.hand_stake;
    END IF;

    IF v_z37_match_id IS NOT NULL THEN
      UPDATE public.rf_domino_seats ds
      SET is_ready=(ds.state='active' AND EXISTS (
        SELECT 1 FROM public.dfc_z37_points_participants p
        WHERE p.match_id=v_z37_match_id AND p.user_id=ds.user_id AND p.charged))
      WHERE ds.table_id=p_table_id;
      SELECT count(*) INTO v_count FROM public.rf_domino_seats ds
      WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready;
      IF v_count<>v_z37_players THEN
        RETURN jsonb_build_object('ok',true,'started',false,'status','waiting_ready','ready_players',v_count);
      END IF;
    ELSE
    -- 1.9.9: antes de cobrar/repartir, conservar un asiento libre para la próxima persona.
    -- Si una mano está en curso el reconciliador NO mueve ningún asiento.
    IF NOT v_points_mode THEN
      perform public.rf_domino_bot_reconcile_idle_v199(p_table_id);
    END IF;

    -- 0.12Z: rearmar el aporte de una NUEVA partida por puntos de modo
    -- ATÓMICO y solo desde saldo ya transferido a la mesa, nunca del principal.
    -- El clic original «Sentarme» consiente esta continuidad; no repetir comisión.
    IF v_points_mode AND v_existing_match.id IS NULL THEN
      FOR v_auto_row IN
       SELECT ds.id AS seat_id,ds.user_id,e.amount
       FROM public.rf_domino_seats ds
       JOIN public.rf_domino_012r_escrow e ON e.table_id=ds.table_id AND e.user_id=ds.user_id
       JOIN public.rf_domino_012z_auto_consent a ON a.table_id=ds.table_id AND a.user_id=ds.user_id
       WHERE ds.table_id=p_table_id AND ds.state='active' AND e.status IN('paid','refunded')
         AND ds.table_balance>=e.amount AND e.amount>0
       ORDER BY ds.seat_no FOR UPDATE OF ds,e
      LOOP
       UPDATE public.rf_domino_seats ds
         SET table_balance=table_balance-v_auto_row.amount,is_ready=true
         WHERE ds.id=v_auto_row.seat_id AND ds.table_balance>=v_auto_row.amount;
       IF NOT FOUND THEN RAISE EXCEPTION 'Reserva automática concurrente: reintentar'; END IF;
       UPDATE public.rf_domino_012r_escrow e SET status='reserved',match_id=NULL,updated_at=now()
        WHERE e.table_id=p_table_id AND e.user_id=v_auto_row.user_id AND e.status IN('paid','refunded');
       IF NOT FOUND THEN RAISE EXCEPTION 'El aporte ya fue reservado en otra operación';END IF;
      END LOOP;
    END IF;
    -- 0.12Z: la segunda confirmación fue eliminada; preparar asientos aptos.
    IF v_points_mode THEN
      UPDATE public.rf_domino_seats ds SET is_ready=true
      WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready=false
       AND EXISTS(SELECT 1 FROM public.rf_domino_012r_escrow e
        WHERE e.table_id=p_table_id AND e.user_id=ds.user_id AND
         ((v_existing_match.id IS NULL AND e.status='reserved') OR
          (v_existing_match.id IS NOT NULL AND
           ((e.status='committed' AND e.match_id=v_existing_match.id) OR e.status='reserved'))));
    ELSE
      UPDATE public.rf_domino_seats ds SET is_ready=true
       WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready=false
        AND ds.table_balance>=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake);
    END IF;

    -- 0.12J: No expulsar al jugador con saldo bajo. Mantener su asiento,
    -- pausar su confirmación y ofrecer la transferencia personal→mesa.
    -- Los jugadores con saldo suficiente sí pueden iniciar la siguiente mano.
    IF NOT v_points_mode THEN
    update public.rf_domino_seats ds set is_ready=false
      where ds.table_id=p_table_id and ds.state='active'
        and ds.table_balance<greatest(v_cfg.min_continue_balance,v_cfg.hand_stake)
        and ds.is_ready is distinct from false;
    END IF;
    -- Los asientos ya abandonados siguen las reglas originales de salida.
    for v_rec in
      select ds.id from public.rf_domino_seats ds
      where ds.table_id=p_table_id and ds.state<>'active' for update
    loop
      perform public.rf_domino_return_seat_v11(v_rec.id,'Salida antes de nueva mano');
    end loop;

    select count(*)
    into v_count
    from public.rf_domino_seats ds
    where ds.table_id=p_table_id
      and ds.state='active'
      and ds.is_ready=true
      and ((v_points_mode AND EXISTS(
          SELECT 1 FROM public.rf_domino_012r_escrow e
          WHERE e.table_id=ds.table_id AND e.user_id=ds.user_id
          AND ((v_existing_match.id IS NULL AND e.status='reserved') OR
               (v_existing_match.id IS NOT NULL AND ((e.status='committed' AND e.match_id=v_existing_match.id) OR e.status='reserved')))
       )) OR
           (NOT v_points_mode AND ds.table_balance>=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake)));

    if v_count<2 then
      return jsonb_build_object(
        'ok',true,'started',false,'status','waiting_ready','ready_players',v_count
      );
    end if;

    if v_count>4 then
      raise exception 'Cantidad inválida de jugadores confirmados: %',v_count;
    end if;

    -- Se permiten 2,3 o 4 jugadores según el cupo máximo de la mesa.
    IF v_points_mode AND v_count>v_points_seats_target THEN
      RAISE EXCEPTION 'Superado cupo de mesa por puntos';END IF;
    IF v_points_mode AND v_existing_match.id IS NOT NULL THEN
      -- Los participantes originales mantienen sus puntos y participaciones;
      -- los nuevos aparecen SOLO desde este siguiente reparto.
      SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',ds.user_id,'seat_no',ds.seat_no)
        ORDER BY ds.seat_no),'[]'::jsonb),count(*)
        INTO v_new_roster,v_new_count
      FROM public.rf_domino_seats ds
      JOIN public.rf_domino_012r_escrow e ON e.table_id=ds.table_id AND e.user_id=ds.user_id
      WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready=true
        AND e.status='reserved';
      v_old_count:=jsonb_array_length(v_existing_match.roster);
      IF v_old_count+v_new_count>v_points_seats_target THEN
        RETURN jsonb_build_object('ok',true,'started',false,'status','points_capacity_reached');END IF;
      -- Deben mantenerse en la mesa 2 participantes aptos como mínimo.
    END IF;
    v_player_count:=v_count;
    v_stake:=CASE WHEN v_points_mode AND v_existing_match.id IS NOT NULL
       THEN coalesce((SELECT sum(e.amount) FROM public.rf_domino_012r_escrow e
           WHERE e.table_id=p_table_id AND e.status='reserved'
             AND EXISTS(SELECT 1 FROM public.rf_domino_seats ds WHERE ds.table_id=e.table_id
               AND ds.user_id=e.user_id AND ds.state='active' AND ds.is_ready=true)),0)
       ELSE round(v_cfg.hand_stake*v_count,3) END;
    IF v_points_mode AND v_existing_match.id IS NULL THEN
      SELECT count(*),coalesce(sum(e.amount),0) INTO v_escrow_count,v_stake
      FROM public.rf_domino_012r_escrow e
      JOIN public.rf_domino_seats ds ON ds.table_id=e.table_id AND ds.user_id=e.user_id
      WHERE e.table_id=p_table_id AND e.status='reserved'
       AND ds.state='active' AND ds.is_ready=true;
      IF v_escrow_count<>v_count THEN RAISE EXCEPTION 'Faltan aportes reservados'; END IF;
    END IF;
    v_commission:=round(v_stake*coalesce(v_table_commission_pct,v_cfg.commission_pct)/100,3);

    IF NOT v_points_mode THEN
    update public.rf_domino_seats ds
    set table_balance=ds.table_balance-v_cfg.hand_stake
    where ds.table_id=p_table_id
      and ds.state='active'
      and ds.is_ready=true
      and ds.table_balance>=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake);

    get diagnostics v_debited = row_count;

    if v_debited<>v_count then
      raise exception 'No se pudo reservar la apuesta de todos los jugadores (%/%).',
        v_debited,v_count;
    end if;

    END IF;

    END IF;

    insert into public.rf_domino_hands(
      table_id,status,pot,commission,play_starts_at
    )
    values(
      p_table_id,'shuffling',v_stake,v_commission,
      now()+interval '14 seconds'
    )
    returning id into v_hand_id;

    -- Stage 1: persist the roster but NOT any actual tile. No user owns a tile during shuffle.
    insert into public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles)
    select v_hand_id,ds.user_id,ds.seat_no,'[]'::jsonb
    from public.rf_domino_seats ds
    where ds.table_id=p_table_id and ds.state='active' and ds.is_ready=true
    order by ds.seat_no;
    PERFORM dfc_private.fixture_adopt_exact_hand(p_table_id,v_hand_id);
    IF v_z37_match_id IS NULL AND v_points_mode AND v_existing_match.id IS NULL THEN
      SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',hp.user_id,'seat_no',hp.seat_no)
        ORDER BY hp.seat_no),'[]'::jsonb) INTO v_roster
      FROM public.rf_domino_hand_players hp WHERE hp.hand_id=v_hand_id;
      INSERT INTO public.rf_domino_012n_matches(table_id,config_id,roster,target,
        capicua_bonus,pass_round_bonus,stake_pot,commission)
      VALUES(p_table_id,v_config_id,v_roster,v_match_target,
        v_match_capicua,v_match_round,v_stake,v_commission) RETURNING id INTO v_new_match_id;
      UPDATE public.rf_domino_012r_escrow e SET status='committed',match_id=v_new_match_id,updated_at=now()
      FROM public.rf_domino_hand_players hp
      WHERE hp.hand_id=v_hand_id AND e.table_id=p_table_id AND e.user_id=hp.user_id AND e.status='reserved';
      GET DIAGNOSTICS v_debited=ROW_COUNT;
      IF v_debited<>v_count THEN RAISE EXCEPTION 'No se confirmó el bote completo'; END IF;
    END IF;
    IF v_points_mode AND v_existing_match.id IS NOT NULL AND v_new_count>0 THEN
       IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_new_roster) j
         WHERE EXISTS(SELECT 1 FROM jsonb_array_elements(v_existing_match.roster) prior
         WHERE (j->>'user_id')=prior->>'user_id' OR (j->>'seat_no')=prior->>'seat_no'))
       THEN RAISE EXCEPTION 'Jugador o asiento duplicado en la partida por puntos';END IF;
       UPDATE public.rf_domino_012n_matches m
        SET roster=m.roster||v_new_roster,stake_pot=m.stake_pot+v_stake,
            commission=m.commission+v_commission
        WHERE m.id=v_existing_match.id AND m.status='active';
       UPDATE public.rf_domino_012r_escrow e SET status='committed',
         match_id=v_existing_match.id,updated_at=now()
       FROM public.rf_domino_hand_players hp WHERE hp.hand_id=v_hand_id
         AND e.table_id=p_table_id AND e.user_id=hp.user_id AND e.status='reserved';
       GET DIAGNOSTICS v_debited=ROW_COUNT;
       IF v_debited<>v_new_count THEN RAISE EXCEPTION 'Aporte nuevo no comprometido';END IF;
    END IF;
    v_players_dealt:=0;v_tiles_dealt:=0;v_unique_tiles:=0;
    -- Stage 2 is triggered by rf_domino_finish_shuffle_v012d, only after 7 real seconds.
    if v_commission>0 then
      perform public.rf_domino_credit_admin_v11(
        v_commission,
        'DOMINO_COMISION',
        'Comisión de mano · Mesa '||p_table_id||' · Mano '||v_hand_id,
        null
      );
    end if;

    return jsonb_build_object(
      'ok',true,
      'started',true,
      'status','started',
      'hand_id',v_hand_id,
      'ready_players',v_count,
      'players_dealt',v_players_dealt,
      'tiles_dealt',v_tiles_dealt,
      'unique_tiles',v_unique_tiles
    );

  exception when others then
    return jsonb_build_object(
      'ok',false,
      'started',false,
      'status','start_error',
      'error',sqlerrm,
      'sqlstate',sqlstate,
      'table_id',p_table_id
    );
  end;
end
$function$;
CREATE OR REPLACE FUNCTION public.rf_domino_join_v11(p_config_id smallint, p_buyin numeric)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  cfg public.rf_domino_configs;
  v_existing public.rf_domino_seats;
  v_existing_config smallint;
  v_existing_live boolean:=false;
  t_id bigint;
  v_seat_no integer;
  v_existing_players integer:=0;
  v_auto_ready boolean:=false;
  amt numeric(18,3):=round(coalesce(p_buyin,0),3);
  vbal numeric(18,3);
  next_no integer;
begin
  if uid is null then
    raise exception 'Sesión requerida';
  end if;

  perform pg_advisory_xact_lock(1242000000::bigint+p_config_id::bigint);
  perform pg_advisory_xact_lock(1242990000::bigint+p_config_id::bigint);
  IF EXISTS (SELECT FROM dfc_private.fixture_exact_terms t JOIN public.rf_domino_tables dt ON dt.id=t.table_id WHERE dt.config_id=p_config_id)
  THEN RAISE EXCEPTION 'EXACT_CURRENCY_JOIN_REQUIRED'; END IF;

  select dc.*
  into cfg
  from public.rf_domino_configs dc
  where dc.id=p_config_id
    and dc.active=true and dfc_private.z405_regular_config(dc.id)
    and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=dc.id);

  if not found then
    raise exception 'Mesa no disponible';
  end if;

  select ds.*
  into v_existing
  from public.rf_domino_seats ds
  where ds.user_id=uid
  for update;

  if found then
    select dt.config_id
    into v_existing_config
    from public.rf_domino_tables dt
    where dt.id=v_existing.table_id;

    select exists(
      select 1
      from public.rf_domino_hands dh
      join public.rf_domino_hand_players hp
        on hp.hand_id=dh.id
       and hp.user_id=uid
      where dh.table_id=v_existing.table_id
        and dh.status in ('shuffling','playing')
    )
    into v_existing_live;

    if v_existing_live then
      if v_existing_config<>p_config_id then
        raise exception 'Ya estás participando en una mano de Dominó';
      end if;

      update public.rf_domino_seats
      set state='active',
          is_ready=true,
          last_seen_at=now()
      where id=v_existing.id;

      return v_existing.table_id;
    end if;

    perform public.rf_domino_return_seat_v11(
      v_existing.id,
      'Reentrada limpia a Dominó'
    );
  end if;

  if not exists(select 1 from public.rf_domino_tables t where t.config_id=p_config_id and dfc_private.z4014_public_regular_table(t.id)) then
    raise exception 'No hay mesas habilitadas por administración en esta modalidad';
  end if;

  if amt<cfg.min_entry then
    raise exception 'La entrada mínima es % FC',cfg.min_entry;
  end if;

  perform 1
  from public.rf_profiles rp
  where rp.id=uid
  for update;

  update public.rf_profiles rp
  set balance=rp.balance-amt,
      updated_at=now()
  where rp.id=uid
    and rp.balance>=amt
  returning rp.balance into vbal;

  if vbal is null then
    raise exception 'Saldo Flash Coin insuficiente';
  end if;

  perform public.rf_add_ledger(
    uid,-amt,'DOMINO_ENTRADA_MESA','Entrada a Dominó',uid
  );

  -- Prioriza la mesa del mismo modo con más jugadores y espacio,
  -- incluso si ya existe una mano activa.
  select x.table_id,x.occupied
  into t_id,v_existing_players
  from (
    select
      dt.id as table_id,
      dt.table_no,
      count(ds.id)::integer as occupied,
      count(ds.id) filter(where ds.state='active')::integer as active_count
    from public.rf_domino_tables dt
    left join public.rf_domino_seats ds
      on ds.table_id=dt.id
    where dt.config_id=p_config_id
      and dfc_private.z4014_public_regular_table(dt.id)
    group by dt.id,dt.table_no
  ) x
  where x.occupied<4
  order by x.active_count desc,x.occupied desc,x.table_no asc
  limit 1;

  if t_id is null then
    if exists (select 1 from public.rf_domino_tables dt where dt.config_id=p_config_id)
      and not exists (
       select 1 from public.rf_domino_tables dt
       left join public.rf_domino_012o_table_modes md on md.table_id=dt.id
       where dt.config_id=p_config_id and dfc_private.z4014_public_regular_table(dt.id)
      ) then
       raise exception 'No hay mesas habilitadas por administración en esta modalidad';
    end if;
    select coalesce(max(dt.table_no),0)+1
    into next_no
    from public.rf_domino_tables dt
    where dt.config_id=p_config_id;

    insert into public.rf_domino_tables(config_id,table_no)
    values(p_config_id,next_no)
    returning id into t_id;

    v_existing_players:=0;
  end if;

  select gs.n
  into v_seat_no
  from generate_series(1,4) as gs(n)
  where not exists(
    select 1
    from public.rf_domino_seats ds
    where ds.table_id=t_id
      and ds.seat_no=gs.n
  )
  order by gs.n
  limit 1;

  if v_seat_no is null then
    raise exception 'La mesa está llena';
  end if;

  v_auto_ready:=true;

  insert into public.rf_domino_seats(
    table_id,user_id,seat_no,table_balance,state,joined_at,last_seen_at,is_ready
  )
  values(
    t_id,uid,v_seat_no,amt,'active',now(),now(),v_auto_ready
  );

  -- El primer jugador queda listo y espera. El reparto se inicia únicamente
  -- por rf_domino_try_start_v189 cuando existan al menos 2 confirmados.

  return t_id;
end
$function$
;
UPDATE dfc_private.fixture_dual_gate SET enabled=true;
DO $test_disabled$
BEGIN
 BEGIN
  PERFORM dfc_private.fixture_exact_dual_join(7002,3.2,9.1,dfc_private.fixture_join_uuid(101),1);
  RAISE EXCEPTION 'unguarded adapter';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_FIXTURE_DISABLED' THEN RAISE;END IF; END;
END $test_disabled$;
UPDATE dfc_private.fixture_exact_gate SET enabled=true;


CREATE FUNCTION dfc_private.fixture_resume_exact_member(p_table bigint,p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $resume$
DECLARE c smallint; v_seat public.rf_domino_seats;
BEGIN
 IF current_database()<>'engine_guard_fixture' OR p_user IS NULL OR p_user IS DISTINCT FROM auth.uid()
 THEN RAISE EXCEPTION 'EXACT_RESUME_NOT_SEATED';END IF;
 SELECT config_id INTO c FROM public.rf_domino_tables WHERE id=p_table;
 PERFORM pg_advisory_xact_lock(1242000000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=p_table AND config_id=c FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'EXACT_RESUME_NOT_SEATED';END IF;
 SELECT * INTO v_seat FROM public.rf_domino_seats WHERE table_id=p_table AND user_id=p_user FOR UPDATE;
 IF v_seat.id IS NULL OR NOT EXISTS(SELECT FROM dfc_private.fixture_exact_receipt
 WHERE actor=p_user AND table_id=p_table AND receipt->>'seat_id'=v_seat.id::text)
 OR NOT EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p_table AND user_id=p_user AND seat_id=v_seat.id)
 THEN RAISE EXCEPTION 'EXACT_RESUME_NOT_SEATED';END IF;
 IF NOT EXISTS(SELECT FROM public.rf_domino_hands h JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id
   JOIN dfc_private.fixture_dual_terms t ON t.h=h.id AND t.table_id=p_table
   WHERE h.table_id=p_table AND h.status IN('shuffling','playing') AND hp.user_id=p_user AND NOT hp.left_table)
 THEN RAISE EXCEPTION 'EXACT_RESUME_NOT_MEMBER';END IF;
 IF v_seat.state NOT IN('active','leave_after_hand') THEN RAISE EXCEPTION 'EXACT_RESUME_NOT_SEATED';END IF;
 INSERT INTO dfc_private.fixture_opted_seat_context VALUES(txid_current(),p_table,p_user,'resume');
 UPDATE public.rf_domino_seats SET state='active',last_seen_at=clock_timestamp() WHERE id=v_seat.id;
 DELETE FROM dfc_private.fixture_exit_intents i USING public.rf_domino_hands h WHERE i.h=h.id AND h.table_id=p_table AND i.actor=p_user AND i.seat=v_seat.id AND h.status IN('shuffling','playing');
 DELETE FROM dfc_private.fixture_opted_seat_context WHERE tx=txid_current() AND table_id=p_table AND actor=p_user AND purpose='resume';
END $resume$;
REVOKE ALL ON FUNCTION dfc_private.fixture_resume_exact_member(bigint,uuid) FROM PUBLIC;
CREATE TABLE IF NOT EXISTS public.rf_domino_012y_departures(match_id bigint,deadline timestamptz);
CREATE OR REPLACE FUNCTION public.rf_domino_resume_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  v_live boolean:=false;
begin
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN PERFORM dfc_private.fixture_resume_exact_member(p_table_id,uid); RETURN; END IF;
  -- Active tournament seats are assigned by the server before a hand starts.
  if uid is not null then
    update public.rf_domino_seats s set last_seen_at=clock_timestamp()
    from public.dfc_z39_tournament_tables t join public.dfc_z37_tournaments ev on ev.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where s.table_id=p_table_id and s.user_id=uid and s.state='active' and t.engine_table_id=s.table_id
      and ev.state='running' and p.user_id=uid and p.status in ('playing','rebuy_window')
      and p.signup_cancelled_at is null;
    if found then return; end if;
  end if;
  select exists(
    select 1
    from public.rf_domino_hands dh
    join public.rf_domino_hand_players hp
      on hp.hand_id=dh.id
     and hp.user_id=uid
    where dh.table_id=p_table_id
      and dh.status in ('shuffling','playing')
  )
  into v_live;

  if not v_live then
    raise exception 'La mano ya terminó y el asiento fue liberado';
  end if;

  update public.rf_domino_seats
  set state='active',
      last_seen_at=now()
  where table_id=p_table_id
    and user_id=uid
    and state='leave_after_hand';

  if not found then
    raise exception 'Ese asiento ya no está disponible';
  end if;
end
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_topup_v012j(p_table_id bigint, p_amount numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid:=auth.uid();
  v_amount numeric(18,3);
  v_personal numeric(18,3);
  v_seat_balance numeric(18,3);
  v_seat_id uuid;
  v_cfg public.rf_domino_configs%rowtype;
BEGIN
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN RAISE EXCEPTION 'EXACT_UNSUPPORTED_FC_TOPUP'; END IF;
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión'; END IF;
  IF p_table_id IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>10000
     OR p_amount<>round(p_amount,3) THEN
    RAISE EXCEPTION 'Monto FC inválido: permite hasta tres decimales';
  END IF;
  v_amount:=round(p_amount,3);
  -- Lock in the same order as the join RPC: profile before seat.
  PERFORM 1 FROM public.rf_profiles p WHERE p.id=v_uid FOR UPDATE;
  UPDATE public.rf_profiles p
  SET balance=p.balance-v_amount,updated_at=now()
  WHERE p.id=v_uid AND p.balance>=v_amount
  RETURNING p.balance INTO v_personal;
  IF NOT FOUND THEN RAISE EXCEPTION 'Saldo personal de Flash Coin insuficiente'; END IF;
  SELECT s.id INTO v_seat_id FROM public.rf_domino_seats s
    WHERE s.table_id=p_table_id AND s.user_id=v_uid AND s.state='active' FOR UPDATE;
  IF v_seat_id IS NULL THEN RAISE EXCEPTION 'Tu asiento ya no está activo. Vuelve a entrar'; END IF;
  SELECT c.* INTO v_cfg FROM public.rf_domino_tables t
     JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=p_table_id;
  IF NOT FOUND OR NOT v_cfg.active THEN RAISE EXCEPTION 'La mesa no está disponible'; END IF;
  UPDATE public.rf_domino_seats s
    SET table_balance=s.table_balance+v_amount,
        is_ready=(s.table_balance+v_amount >= greatest(v_cfg.min_continue_balance,v_cfg.hand_stake))
    WHERE s.id=v_seat_id
  RETURNING s.table_balance INTO v_seat_balance;
  PERFORM public.rf_add_ledger(v_uid,-v_amount,'DOMINO_RECARGA_MESA',
    'Transferencia de saldo personal a mesa '||p_table_id,v_uid);
  RETURN jsonb_build_object('ok',true,'table_balance',v_seat_balance,'personal_balance',v_personal,'amount',v_amount);
END;
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012y_rejoin(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_me uuid:=auth.uid();m public.rf_domino_012n_matches%rowtype;
 d public.rf_domino_012y_departures%rowtype;v_seat integer;v_count integer;v_id uuid;
BEGIN
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN RAISE EXCEPTION 'EXACT_UNSUPPORTED_DETACHED_REJOIN'; END IF;
 IF v_me IS NULL THEN RAISE EXCEPTION 'Inicia sesión';END IF;
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 SELECT * INTO m FROM public.rf_domino_012n_matches
 WHERE table_id=p_table_id AND status='active' ORDER BY id DESC LIMIT 1 FOR UPDATE;
 IF m.id IS NULL THEN RAISE EXCEPTION 'La partida ya terminó';END IF;
 SELECT (j->>'seat_no')::integer INTO v_seat FROM jsonb_array_elements(m.roster) j
 WHERE j->>'user_id'=v_me::text;
 IF v_seat IS NULL THEN RAISE EXCEPTION 'No perteneces a esta partida';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_012r_escrow e
 WHERE e.table_id=p_table_id AND e.user_id=v_me AND e.match_id=m.id AND e.status='committed')
 THEN RAISE EXCEPTION 'Tu aporte no está comprometido en esta partida';END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats s
 WHERE s.user_id=v_me AND s.state IN ('active','leave_after_hand'))
 THEN
  IF EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=v_me
   AND s.table_id=p_table_id AND s.state='active') THEN
   RETURN jsonb_build_object('ok',true,'status','already_seated');
  END IF;
  RAISE EXCEPTION 'Tienes un asiento pendiente o activo: revisa tu mesa';
 END IF;
 SELECT * INTO d FROM public.rf_domino_012y_departures WHERE match_id=m.id FOR UPDATE;
 SELECT count(*) INTO v_count FROM public.rf_domino_seats s WHERE s.table_id=p_table_id AND s.state='active'
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(m.roster) j WHERE j->>'user_id'=s.user_id::text);
 IF v_count=0 THEN RAISE EXCEPTION 'Todos salieron: la partida se está cancelando';END IF;
 IF v_count=1 AND (d.deadline IS NULL OR clock_timestamp()>=d.deadline)
 THEN RAISE EXCEPTION 'Finalizó el plazo de 30 segundos';END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=p_table_id
 AND h.status IN ('playing','shuffling')) THEN RAISE EXCEPTION 'Espera a que termine la mano en curso';END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=p_table_id AND s.seat_no=v_seat)
 THEN RAISE EXCEPTION 'Tu asiento todavía está ocupado';END IF;
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,state,is_ready,table_balance,joined_at,last_seen_at)
 VALUES(p_table_id,v_me,v_seat,'active',true,0,now(),now()) RETURNING id INTO v_id;
 PERFORM public.rf_domino_012y_update_clock(p_table_id);
 RETURN jsonb_build_object('ok',true,'status','rejoined','table_id',p_table_id,'seat_id',v_id,
 'charged_fc',0,'match_id',m.id);
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_manage_v17(p_table_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE enabled_here boolean; live boolean; cfg public.rf_domino_configs;
 desired integer; current_bots integer; humans integer; r record; seat_num integer;
 buyin numeric(18,3); active_bots integer; BEGIN
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN RETURN 0; END IF;
 SELECT (enabled AND active_table_id=p_table_id) INTO enabled_here
 FROM public.rf_domino_bot_fund_v17 WHERE id=1;
 IF NOT coalesce(enabled_here,false) THEN RETURN 0; END IF;
 PERFORM 1 FROM public.rf_domino_bot_fund_v17 WHERE id=1 FOR UPDATE;
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 SELECT dc.* INTO cfg FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs dc ON dc.id=t.config_id WHERE t.id=p_table_id;
 IF cfg.id IS NULL OR NOT cfg.active THEN RETURN 0; END IF;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands WHERE table_id=p_table_id
  AND status IN ('shuffling','playing')) INTO live;
 SELECT count(*) INTO humans FROM public.rf_domino_seats s
 WHERE s.table_id=p_table_id AND NOT EXISTS
  (SELECT 1 FROM public.rf_domino_bot_agents_v17 a WHERE a.user_id=s.user_id);
 desired:=greatest(0,3-humans);
 -- Desactivar sobrantes, SIN interferir en la mano activa.
 FOR r IN SELECT s.id,s.user_id,s.table_balance FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_agents_v17 a ON a.user_id=s.user_id
  WHERE s.table_id=p_table_id AND (a.enabled=false OR
     (SELECT count(*) FROM public.rf_domino_seats ss JOIN public.rf_domino_bot_agents_v17 aa
      ON aa.user_id=ss.user_id WHERE ss.table_id=p_table_id AND ss.state='active')>desired)
  ORDER BY a.slot DESC FOR UPDATE OF s LOOP
  SELECT count(*) INTO active_bots FROM public.rf_domino_seats s
   JOIN public.rf_domino_bot_agents_v17 a ON a.user_id=s.user_id
   WHERE s.table_id=p_table_id AND s.state='active';
  EXIT WHEN active_bots<=desired AND EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 a WHERE a.user_id=r.user_id AND a.enabled);
  IF live THEN
   UPDATE public.rf_domino_seats SET state='leave_after_hand',is_ready=false WHERE id=r.id;
  ELSE
   PERFORM public.rf_domino_return_seat_v11(r.id,'Robot libera asiento entre manos');
  END IF;
 END LOOP;
 IF live THEN RETURN desired; END IF;
 PERFORM public.rf_domino_bot_sweep_v17();
 SELECT count(*) INTO current_bots FROM public.rf_domino_seats s JOIN public.rf_domino_bot_agents_v17 a
 ON a.user_id=s.user_id WHERE s.table_id=p_table_id;
 FOR r IN SELECT a.user_id,a.slot FROM public.rf_domino_bot_agents_v17 a
 WHERE a.enabled AND a.user_id IS NOT NULL AND NOT EXISTS
 (SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=a.user_id)
 ORDER BY a.slot LOOP
  EXIT WHEN current_bots>=desired;
  SELECT n INTO seat_num FROM generate_series(1,4) n
  WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=p_table_id AND s.seat_no=n)
  ORDER BY n LIMIT 1;
  EXIT WHEN seat_num IS NULL;
  buyin:=round(greatest(cfg.min_entry,cfg.min_continue_balance+cfg.hand_stake),3);
  -- El fondo es la única fuente de ingreso para los asientos automáticos.
  IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1)<buyin THEN EXIT; END IF;
  PERFORM public.rf_domino_bot_book_v17(-buyin,'ENTRADA_MESA',r.user_id,p_table_id);
  INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
  VALUES(p_table_id,r.user_id,seat_num,buyin,'active',true,clock_timestamp());
  current_bots:=current_bots+1;
 END LOOP;
 IF current_bots+humans>=2 THEN PERFORM public.rf_domino_maybe_start_hand_v11(p_table_id); END IF;
 RETURN current_bots;
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_manage_v18(p_table_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 v_cfg public.rf_domino_configs%ROWTYPE;
 v_enabled boolean; v_fund_enabled boolean; v_target integer:=0;
 v_humans integer:=0; v_bots integer:=0; v_need numeric(18,3);
 v_last smallint; v_seat integer; r record; v_live boolean;
BEGIN
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN RETURN 0; END IF;
 IF p_table_id IS NULL THEN RETURN 0; END IF;
 IF dfc_private.cleanup_waiting_points_bots(p_table_id) THEN RETURN 0; END IF;
 IF EXISTS (SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table_id AND config_id='b3abde40-ea42-4a52-ab24-0ce93c090200') THEN
  IF EXISTS (SELECT 1 FROM public.dfc_z37_points_matches m JOIN public.dfc_z37_points_configs c ON c.id=m.config_id
    WHERE m.engine_table_id=p_table_id AND c.bots_allowed) THEN
   RETURN public.dfc_z37_seat_trial_bot(p_table_id);
  END IF;
  RETURN 0;
 END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table_id) THEN
  RETURN dfc_private.seat_points_bot(p_table_id);
 END IF;
 PERFORM pg_advisory_xact_lock(1251800000::bigint+p_table_id);
 SELECT enabled INTO v_enabled FROM public.rf_domino_bot_tables_v18 WHERE table_id=p_table_id;
 IF NOT COALESCE(v_enabled,false) THEN RETURN 0; END IF;
 SELECT c.* INTO v_cfg FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=p_table_id;
 IF NOT FOUND OR NOT COALESCE(v_cfg.active,false) THEN RETURN 0; END IF;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=p_table_id
    AND h.status IN ('playing','shuffling')) INTO v_live;
 IF v_live THEN
  RETURN (SELECT count(*)::int FROM public.rf_domino_seats s
   JOIN public.rf_domino_bot_instances_v18 i ON i.table_id=s.table_id AND i.user_id=s.user_id
   WHERE s.table_id=p_table_id);
 END IF;
 SELECT count(*)::int INTO v_humans FROM public.rf_domino_seats s WHERE s.table_id=p_table_id
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 i
                 WHERE i.table_id=s.table_id AND i.user_id=s.user_id);
 SELECT COALESCE(target_count,0) INTO v_target FROM public.rf_domino_bot_targets_v19
 WHERE table_id=p_table_id;
 v_target:=LEAST(GREATEST(COALESCE(v_target,0),0),GREATEST((CASE WHEN v_cfg.mode='paid_pass' OR v_target=4 THEN 4 ELSE 3 END)-v_humans,0));
 IF NOT dfc_private.solo_allowed(p_table_id) AND NOT EXISTS(select 1 from public.rf_domino_012n_matches where table_id=p_table_id and finished_at is null) AND NOT EXISTS(select 1 from public.rf_domino_seats s where s.table_id=p_table_id and s.state='active' and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id)) THEN v_target:=0; END IF;
 v_need:=ROUND(GREATEST(v_cfg.hand_stake,v_cfg.min_continue_balance),3);
 -- Sacar entre manos bots que no pueden continuar, que esperan salir,
 -- se deshabilitaron individualmente, o exceden el cupo.
 FOR r IN SELECT s.id,s.state,s.table_balance,i.slot,COALESCE(a.enabled,false) AS agent_enabled
 FROM public.rf_domino_seats s JOIN public.rf_domino_bot_instances_v18 i
   ON i.user_id=s.user_id AND i.table_id=s.table_id
 LEFT JOIN public.rf_domino_bot_agents_v17 a ON a.slot=i.slot
 WHERE s.table_id=p_table_id ORDER BY i.slot DESC FOR UPDATE OF s LOOP
  SELECT count(*)::int INTO v_bots FROM public.rf_domino_seats s
   JOIN public.rf_domino_bot_instances_v18 i ON i.table_id=s.table_id AND i.user_id=s.user_id
   WHERE s.table_id=p_table_id;
  IF r.state<>'active' OR r.table_balance<v_need OR NOT r.agent_enabled OR v_bots>v_target THEN
   PERFORM public.rf_domino_return_seat_v11(r.id,'Rotación bot Z29 entre manos');
  END IF;
 END LOOP;
 -- Usar funciones contables anteriores para no inventar otro saldo.
 PERFORM public.rf_domino_bot_sweep_v18();
 SELECT count(*)::int INTO v_bots FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 i ON i.table_id=s.table_id AND i.user_id=s.user_id
  WHERE s.table_id=p_table_id;
 SELECT COALESCE(enabled,false) INTO v_fund_enabled FROM public.rf_domino_bot_fund_v17 WHERE id=1;
 IF NOT COALESCE(v_fund_enabled,false) OR v_bots>=v_target THEN RETURN v_bots; END IF;
 INSERT INTO public.dfc_z29_bot_rotation(table_id) VALUES(p_table_id)
 ON CONFLICT(table_id) DO NOTHING;
 SELECT last_slot INTO v_last FROM public.dfc_z29_bot_rotation WHERE table_id=p_table_id FOR UPDATE;
 FOR r IN SELECT i.slot,i.user_id FROM public.rf_domino_bot_instances_v18 i
 JOIN public.rf_domino_bot_agents_v17 a ON a.slot=i.slot AND a.enabled=true
 WHERE i.table_id=p_table_id AND i.user_id IS NOT NULL
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=i.user_id)
 ORDER BY CASE WHEN v_last IS NULL OR i.slot>v_last THEN 0 ELSE 1 END,i.slot LOOP
  EXIT WHEN v_bots>=v_target;
  SELECT x.n INTO v_seat FROM generate_series(1,4) x(n)
    WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s
       WHERE s.table_id=p_table_id AND s.seat_no=x.n)
    ORDER BY x.n LIMIT 1;
  EXIT WHEN v_seat IS NULL;
  -- El fondo nunca puede tener saldo negativo; book realiza el débito atómico.
  IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1) <
     ROUND(GREATEST(v_cfg.min_entry,v_cfg.min_continue_balance+v_cfg.hand_stake),3)
  THEN EXIT; END IF;
  PERFORM public.rf_domino_bot_book_v17(
   -ROUND(GREATEST(v_cfg.min_entry,v_cfg.min_continue_balance+v_cfg.hand_stake),3),
   'ENTRADA_MESA_Z29',r.user_id,p_table_id);
  INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
  VALUES(p_table_id,r.user_id,v_seat,
   ROUND(GREATEST(v_cfg.min_entry,v_cfg.min_continue_balance+v_cfg.hand_stake),3),
   'active',true,clock_timestamp());
  UPDATE public.dfc_z29_bot_rotation SET last_slot=r.slot,updated_at=clock_timestamp()
   WHERE table_id=p_table_id;
  v_last:=r.slot; v_bots:=v_bots+1;
 END LOOP;
 IF v_bots+v_humans>=2 THEN PERFORM public.rf_domino_maybe_start_hand_v11(p_table_id); END IF;
 RETURN v_bots;
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_rebalance_waiting_v189(p_config_id smallint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_target bigint;
  v_source bigint;
  v_source_seat uuid;
  v_free_seat integer;
  v_moved integer:=0;
  v_guard integer:=0;
begin
  IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms e JOIN public.rf_domino_tables t ON t.id=e.table_id WHERE t.config_id=p_config_id) THEN RETURN 0; END IF;
  perform pg_advisory_xact_lock(1242990000::bigint+p_config_id::bigint);

  loop
    v_guard:=v_guard+1;
    exit when v_guard>20;

    -- Destino más lleno con espacio. Puede tener mano activa.
    select x.table_id
    into v_target
    from (
      select
        dt.id as table_id,
        dt.table_no,
        count(ds.id)::integer as occupied,
        count(ds.id) filter(where ds.state='active')::integer as active_count
      from public.rf_domino_tables dt
      left join public.rf_domino_seats ds on ds.table_id=dt.id
      where dt.config_id=p_config_id
      group by dt.id,dt.table_no
    ) x
    where x.occupied between 1 and 3
    order by x.active_count desc,x.occupied desc,x.table_no asc
    limit 1;

    exit when v_target is null;

    -- Origen: otra mesa con un jugador que NO participa en mano viva.
    select dt.id
    into v_source
    from public.rf_domino_tables dt
    where dt.config_id=p_config_id
      and dt.id<>v_target
      and exists(
        select 1
        from public.rf_domino_seats ds
        where ds.table_id=dt.id
          and ds.state='active'
          and not exists(
            select 1
            from public.rf_domino_hands h
            join public.rf_domino_hand_players hp on hp.hand_id=h.id
            where h.status in ('shuffling','playing')
              and hp.user_id=ds.user_id
          )
      )
    order by (
      select count(*)
      from public.rf_domino_seats ds2
      where ds2.table_id=dt.id
        and ds2.state='active'
    ) asc,dt.table_no desc
    limit 1;

    exit when v_source is null;

    select gs.n
    into v_free_seat
    from generate_series(1,4) as gs(n)
    where not exists(
      select 1
      from public.rf_domino_seats ds
      where ds.table_id=v_target
        and ds.seat_no=gs.n
    )
    order by gs.n
    limit 1;

    exit when v_free_seat is null;

    select ds.id
    into v_source_seat
    from public.rf_domino_seats ds
    where ds.table_id=v_source
      and ds.state='active'
      and not exists(
        select 1
        from public.rf_domino_hands h
        join public.rf_domino_hand_players hp on hp.hand_id=h.id
        where h.status in ('shuffling','playing')
          and hp.user_id=ds.user_id
      )
    order by ds.joined_at asc,ds.seat_no asc
    limit 1
    for update;

    exit when v_source_seat is null;

    update public.rf_domino_seats ds
    set table_id=v_target,
        seat_no=v_free_seat,
        joined_at=now(),
        last_seen_at=now(),
        is_ready=false
    where ds.id=v_source_seat;

    v_moved:=v_moved+1;
  end loop;

  -- Si una mesa queda con un único jugador que no participa en una mano viva,
  -- ese jugador vuelve a ser el primero/listo de esa mesa.
  update public.rf_domino_seats ds
  set is_ready=true
  where ds.state='active'
    and not exists(
      select 1
      from public.rf_domino_hands h
      join public.rf_domino_hand_players hp on hp.hand_id=h.id
      where h.status in ('shuffling','playing')
        and hp.user_id=ds.user_id
    )
    and (
      select count(*)
      from public.rf_domino_seats s2
      where s2.table_id=ds.table_id
        and s2.state='active'
    )=1;

  return v_moved;
end
$function$
;

CREATE OR REPLACE FUNCTION public.rf_domino_bot_reconcile_idle_v199(p_table_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_config smallint;
  v_capacity integer;
  v_enabled boolean := false;
  v_target integer := 0;
  v_humans integer := 0;
  v_bots integer := 0;
  v_desired integer := 0;
  v_removed integer := 0;
  r record;
BEGIN
 IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN RETURN 0; END IF;
  IF p_table_id IS NULL THEN RETURN 0; END IF;
  SELECT config_id INTO v_config FROM public.rf_domino_tables WHERE id=p_table_id;
  IF v_config IS NULL THEN RETURN 0; END IF;
  -- Seguir el mismo orden de bloqueos que el motor de reparto.
  PERFORM pg_advisory_xact_lock(1242990000::bigint + v_config::bigint);
  PERFORM pg_advisory_xact_lock(1242900000::bigint + p_table_id);
  IF EXISTS (
     SELECT 1 FROM public.rf_domino_hands
     WHERE table_id=p_table_id AND status IN ('playing','shuffling')
  ) THEN RETURN 0; END IF;

  SELECT COALESCE(bt.enabled,false),
         COALESCE(tg.target_count,CASE WHEN COALESCE(bt.enabled,false) THEN 3 ELSE 0 END)
    INTO v_enabled,v_target
  FROM public.rf_domino_tables t
  LEFT JOIN public.rf_domino_bot_tables_v18 bt ON bt.table_id=t.id
  LEFT JOIN public.rf_domino_bot_targets_v19 tg ON tg.table_id=t.id
  WHERE t.id=p_table_id;

  SELECT count(*)::integer INTO v_humans
  FROM public.rf_domino_seats s
  WHERE s.table_id=p_table_id
    AND NOT EXISTS (
      SELECT 1 FROM public.rf_domino_bot_instances_v18 bi
      WHERE bi.user_id=s.user_id AND bi.table_id=s.table_id
    );
  SELECT CASE WHEN mode='paid_pass' OR v_target=4 THEN 4 ELSE 3 END INTO v_capacity
  FROM public.rf_domino_configs WHERE id=v_config;
  v_desired:=CASE WHEN v_enabled
      THEN LEAST(GREATEST(v_target,0),GREATEST(v_capacity-v_humans,0))
      ELSE 0 END;
  SELECT count(*)::integer INTO v_bots
  FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 bi
    ON bi.user_id=s.user_id AND bi.table_id=s.table_id
  WHERE s.table_id=p_table_id;

  FOR r IN
    SELECT s.id,bi.slot FROM public.rf_domino_seats s
    JOIN public.rf_domino_bot_instances_v18 bi
      ON bi.user_id=s.user_id AND bi.table_id=s.table_id
    WHERE s.table_id=p_table_id
    ORDER BY bi.slot DESC FOR UPDATE OF s
  LOOP
    EXIT WHEN v_bots<=v_desired;
    -- La funcion contable original devuelve el saldo de mesa del bot.
    PERFORM public.rf_domino_return_seat_v11(r.id,
      'Bot libera asiento entre manos para jugador real');
    v_bots:=v_bots-1;
    v_removed:=v_removed+1;
  END LOOP;

  -- Si la salida dejo saldo en cartera dedicada, reintegrarlo al fondo comun.
  -- Esta funcion es idempotente; NO duplica los movimientos ya barridos.
  IF v_removed>0 THEN PERFORM public.rf_domino_bot_sweep_v18(); END IF;

  -- Recuperar solo los asientos restantes que eran bots activos y estaban
  -- erroneamente marcados para salir. Nunca se revive una cuenta humana.
  IF v_enabled THEN
    UPDATE public.rf_domino_seats s
    SET state='active',is_ready=true,last_seen_at=clock_timestamp()
    FROM public.rf_domino_bot_instances_v18 bi
    WHERE bi.user_id=s.user_id AND bi.table_id=p_table_id
      AND s.table_id=p_table_id AND s.state='leave_after_hand';
  END IF;
  RETURN v_removed;
END $function$
;
DO $admin_terms$
DECLARE v integer; actor uuid:=dfc_private.fixture_join_uuid(11);u uuid:='00000000-0100-0000-0000-000000000001';
BEGIN
 PERFORM set_config('fixture.synthetic_actor',actor::text,true);
 BEGIN
  PERFORM public.fixture_admin_regular_diamond_terms(7102,1,6.5,.8,4.25,1.5,12.5);
  RAISE EXCEPTION 'ordinary actor edited terms';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_ADMIN_REQUIRED' THEN RAISE;END IF;END;
 PERFORM set_config('fixture.synthetic_actor',u::text,true);
 BEGIN
  PERFORM public.fixture_admin_regular_diamond_terms(7202,1,6.5,.8,4.25,1.5,12.5);
  RAISE EXCEPTION 'legacy table converted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_ADMIN_NOT_OPTED_IN' THEN RAISE;END IF;END;
 BEGIN
  PERFORM public.fixture_admin_regular_diamond_terms(7102,1,6.5,.8,4.25,1.5,50.001);
  RAISE EXCEPTION 'invalid commission accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_ADMIN_INVALID_TERMS' THEN RAISE;END IF;END;
 v:=public.fixture_admin_regular_diamond_terms(7102,1,6.5,.8,4.25,1.5,12.5);
 IF v<>2 OR NOT EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=7102 AND revision=2 AND stake_diamond=1.5 AND commission_diamond_pct=12.5)
 THEN RAISE EXCEPTION 'valid admin terms lost';END IF;
 BEGIN
  PERFORM public.fixture_admin_regular_diamond_terms(7102,1,6.5,.8,4.25,1.6,12.5);
  RAISE EXCEPTION 'stale admin overwrite accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_ADMIN_STALE' THEN RAISE;END IF;END;
END $admin_terms$;
DO $join_tests$
DECLARE plan record; v_a uuid; v_b uuid; v_r1 uuid; v_r2 uuid; j jsonb; hand_no bigint; before_count bigint; leg_a uuid; leg_b uuid;
BEGIN
 FOR plan IN SELECT * FROM (VALUES
   (7002,7001,11,12,101,102,0.150::numeric,0.450::numeric,2.500::numeric,1,1::numeric),
   (7102,7101,13,14,103,104,0.240::numeric,0.800::numeric,4.250::numeric,2,1.5::numeric)
 ) x(target,sibling,first_user,second_user,first_request,second_request,stake,pass_fc,pass_dia,rev,dia_stake)
 LOOP
   v_a:=dfc_private.fixture_join_uuid(plan.first_user); v_b:=dfc_private.fixture_join_uuid(plan.second_user);
   v_r1:=dfc_private.fixture_join_uuid(plan.first_request); v_r2:=dfc_private.fixture_join_uuid(plan.second_request);
   PERFORM set_config('fixture.synthetic_actor',v_a::text,true);
   BEGIN
     PERFORM dfc_private.fixture_exact_dual_join(plan.target+1,3.200,9.100,v_r1,plan.rev);
     RAISE EXCEPTION 'wrong table allowed';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'La mesa ya no existe' THEN RAISE;END IF; END;
   BEGIN
     PERFORM dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r1,99);
     RAISE EXCEPTION 'wrong terms allowed';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_TERMS_STALE' THEN RAISE;END IF; END;
   j:=dfc_private.fixture_exact_dual_join(plan.target,33.000,9.100,v_r1,plan.rev);
   IF j->>'status'<>'insufficient_balance' OR EXISTS(SELECT FROM public.rf_domino_seats WHERE user_id=v_a)
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=v_a)<>22
   THEN RAISE EXCEPTION 'insufficient FC changed admission or diamonds';END IF;
   j:=dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r1,plan.rev);
   IF (j->>'table_id')::bigint<>plan.target OR j->>'hand_id' IS NOT NULL
      OR NOT EXISTS(SELECT FROM public.rf_domino_seats s JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
        WHERE s.table_id=plan.target AND s.user_id=v_a AND s.is_ready AND s.table_balance=3.200 AND w.balance=9.100)
   THEN RAISE EXCEPTION 'first exact dual player not ready with distinct two balances: %',j;END IF;
   PERFORM set_config('fixture.synthetic_actor','00000000-0100-0000-0000-000000000001',true);
   BEGIN
     PERFORM public.fixture_admin_regular_diamond_terms(plan.target,plan.rev,6.5,plan.pass_fc,plan.pass_dia,2,12.5);
     RAISE EXCEPTION 'occupied admin edit accepted';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_ADMIN_TABLE_OCCUPIED' THEN RAISE;END IF;END;
   PERFORM set_config('fixture.synthetic_actor',v_b::text,true);
   BEGIN
     PERFORM dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,plan.rev);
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
   BEGIN
     UPDATE public.dfc_z16_table_diamond_wallet SET balance=0 WHERE table_id=plan.target AND user_id=v_a;
     BEGIN
       PERFORM dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,plan.rev);
       RAISE EXCEPTION 'reserve unexpectedly succeeded';
     EXCEPTION WHEN raise_exception THEN
       IF SQLERRM<>'EXACT_START_FAILED: DUAL_RESERVE_INSUFFICIENT' THEN RAISE;END IF;
     END;
     IF EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=plan.target)
        OR EXISTS(SELECT FROM public.rf_domino_seats WHERE user_id=v_b)
        OR (SELECT balance FROM public.rf_profiles WHERE id=v_b)<>15
        OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=v_b)<>22
        OR EXISTS(SELECT FROM dfc_private.fixture_exact_receipt WHERE request=v_r2)
     THEN RAISE EXCEPTION 'failed pre-deal reserve leaked funds/seat/hand'; END IF;
     RAISE SQLSTATE 'P4412';
   EXCEPTION WHEN SQLSTATE 'P4412' THEN NULL;END;
   j:=dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,plan.rev);
   hand_no:=(j->>'hand_id')::bigint;
   IF hand_no IS NULL OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=hand_no AND table_id=plan.target AND status='shuffling' AND pot=2*plan.stake)
      OR (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=hand_no AND user_id IN(v_a,v_b))<>2
      OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=plan.sibling)
      OR (SELECT sum(s.table_balance) FROM public.rf_domino_seats s WHERE s.table_id=plan.target)<>2*(3.200-plan.stake)
      OR (SELECT sum(w.balance) FROM public.dfc_z16_table_diamond_wallet w WHERE w.table_id=plan.target)<>18.200-2*plan.dia_stake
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
   j:=dfc_private.fixture_exact_dual_join(plan.target,3.200,9.100,v_r2,plan.rev);
   IF NOT (j->>'replayed')::boolean OR (SELECT count(*) FROM public.rf_wallet_ledger WHERE user_id IN(v_a,v_b))<>before_count
      OR (SELECT count(*) FROM public.dfc_z16_table_diamond_ledger WHERE user_id IN(v_a,v_b))<>4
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
 VALUES (5,'Fixture diamonds only, hidden draft','normal',0.300,0,0,0.275,0,false);
 INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(7301,5,1),(7302,5,2);
 INSERT INTO public.rf_domino_012o_table_modes(table_id,is_visible) VALUES(7301,false),(7302,false);
 INSERT INTO dfc_private.fixture_exact_terms VALUES(7302,1,6.500,0,3.750,'diamond',1,16.650);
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
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_CURRENCY_JOIN_REQUIRED' THEN RAISE;END IF;END;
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
      WHERE s.table_id=7302 AND s.user_id IN(u_a,u_b) AND s.table_balance=0 AND w.balance=8.100)<>2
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
 -- The active hand is exercised below.
 UPDATE dfc_private.fixture_exact_gate SET enabled=false;
END $diamond_only$;
SELECT 'PASS: exact physical table, legacy FC, both atomically, real 2-player normal/Pintintin start plus diamonds-only zero-FC admission' AS result;

-- Exact-mode replacement for old exit-now: preserve both currencies until canonical settlement.
CREATE FUNCTION dfc_private.fixture_exact_exit(p_table bigint,p_uid uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $exit$
DECLARE c smallint; hand_id_ bigint; seat_id_ uuid;
BEGIN
 IF current_database()<>'engine_guard_fixture' OR p_uid IS NULL OR p_uid IS DISTINCT FROM auth.uid()
 THEN RAISE EXCEPTION 'Sesión requerida'; END IF;
 SELECT config_id INTO c FROM public.rf_domino_tables WHERE id=p_table;
 IF c IS NULL THEN RETURN jsonb_build_object('status','not_seated'); END IF;
 PERFORM pg_advisory_xact_lock(1242000000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=p_table AND config_id=c FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('status','not_seated'); END IF;
 SELECT h.id INTO hand_id_ FROM public.rf_domino_hands h JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id
 WHERE h.table_id=p_table AND h.status IN('shuffling','playing') AND hp.user_id=p_uid
 ORDER BY h.id DESC LIMIT 1 FOR UPDATE OF h;
 SELECT s.id INTO seat_id_ FROM public.rf_domino_seats s WHERE s.table_id=p_table AND s.user_id=p_uid FOR UPDATE;
 IF seat_id_ IS NULL THEN RETURN jsonb_build_object('status','not_seated'); END IF;
 IF hand_id_ IS NOT NULL THEN
   INSERT INTO dfc_private.fixture_exit_intents(h,actor,seat) VALUES(hand_id_,p_uid,seat_id_) ON CONFLICT DO NOTHING;
   UPDATE public.rf_domino_seats SET state='leave_after_hand',is_ready=false,last_seen_at=clock_timestamp() WHERE id=seat_id_;
   RETURN jsonb_build_object('status','exit_deferred','hand_id',hand_id_);
 END IF;
 PERFORM public.rf_domino_return_seat_v11(seat_id_,'Salida de mesa de moneda configurada');
 RETURN jsonb_build_object('status','returned');
END $exit$;
REVOKE ALL ON FUNCTION dfc_private.fixture_exact_exit(bigint,uuid) FROM PUBLIC;


CREATE TYPE dfc_private.fixture_cancel_reason AS ENUM ('all_explicitly_left');
CREATE TABLE dfc_private.fixture_terminal_cancel(
 h bigint PRIMARY KEY REFERENCES public.rf_domino_hands,reason dfc_private.fixture_cancel_reason NOT NULL,
 n integer NOT NULL CHECK(n BETWEEN 2 AND 4), refunded_fc numeric(18,3) NOT NULL,refunded_dia numeric(18,3) NOT NULL
);
REVOKE ALL ON dfc_private.fixture_terminal_cancel FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_cancel_exact(
 p_h bigint,p_reason dfc_private.fixture_cancel_reason
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $cancel$
DECLARE t bigint;c smallint;hd public.rf_domino_hands;pot dfc_private.fixture_dual_pots;
 done dfc_private.fixture_terminal_cancel; x record;n int;seen int:=0;gross_fc numeric;gross_dia numeric;
BEGIN
 IF current_database()<>'engine_guard_fixture' OR p_reason IS DISTINCT FROM 'all_explicitly_left'::dfc_private.fixture_cancel_reason
 THEN RAISE EXCEPTION 'EXACT_CANCEL_NOT_SUPPORTED'; END IF;
 SELECT h.table_id,dt.config_id INTO t,c FROM public.rf_domino_hands h JOIN public.rf_domino_tables dt ON dt.id=h.table_id
 WHERE h.id=p_h AND EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=h.table_id);
 IF t IS NULL THEN RAISE EXCEPTION 'EXACT_CANCEL_NOT_SUPPORTED'; END IF;
 PERFORM pg_advisory_xact_lock(1242000000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+t);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=t AND config_id=c FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'EXACT_CANCEL_NOT_SUPPORTED'; END IF;
 SELECT * INTO STRICT hd FROM public.rf_domino_hands WHERE id=p_h AND table_id=t FOR UPDATE;
 SELECT * INTO done FROM dfc_private.fixture_terminal_cancel WHERE h=p_h;
 IF FOUND THEN
  IF hd.status<>'settled' OR hd.winner_user_id IS NOT NULL OR hd.winner_reason<>'ALL_EXPLICITLY_LEFT' THEN
    RAISE EXCEPTION 'EXACT_CANCEL_RECEIPT_MISMATCH';
  END IF;
  RETURN jsonb_build_object('status','cancelled','replayed',true,'fc',done.refunded_fc,'diamonds',done.refunded_dia);
 END IF;
 IF hd.status NOT IN('shuffling','playing') OR hd.winner_user_id IS NOT NULL THEN RAISE EXCEPTION 'EXACT_CANCEL_NOT_LIVE';END IF;
 IF hd.commission<>0 THEN RAISE EXCEPTION 'EXACT_CANCEL_FC_COMMISSION_REQUIRES_REVERSAL';END IF;
 SELECT * INTO STRICT pot FROM dfc_private.fixture_dual_pots WHERE h=p_h FOR UPDATE;
 IF pot.paid_winner IS NOT NULL OR EXISTS(SELECT FROM public.rf_domino_moves WHERE hand_id=p_h AND action='WIN') THEN
   RAISE EXCEPTION 'EXACT_CANCEL_ALREADY_PAID';
 END IF;
 SELECT count(*) INTO n FROM public.rf_domino_hand_players WHERE hand_id=p_h;
 SELECT coalesce(sum(original_fc),0),coalesce(sum(amount),0) INTO gross_fc,gross_dia FROM dfc_private.fixture_dual_stakes WHERE h=p_h;
 IF n NOT BETWEEN 2 AND 4 OR (SELECT count(*) FROM dfc_private.fixture_dual_stakes WHERE h=p_h)<>n
 OR gross_fc IS DISTINCT FROM hd.pot OR gross_dia IS DISTINCT FROM pot.gross
 THEN RAISE EXCEPTION 'EXACT_CANCEL_RESERVE_MISMATCH'; END IF;
 FOR x IN
   SELECT st.* FROM public.rf_domino_hand_players hp
   JOIN dfc_private.fixture_dual_stakes st ON st.h=hp.hand_id AND st.actor=hp.user_id
   JOIN public.rf_domino_seats s ON s.id=st.seat AND s.table_id=t AND s.user_id=st.actor
   JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=st.seat AND w.table_id=t AND w.user_id=st.actor
   JOIN dfc_private.fixture_exit_intents i ON i.h=st.h AND i.actor=st.actor AND i.seat=st.seat
   WHERE hp.hand_id=p_h AND NOT hp.left_table AND hp.detached_balance=0 AND s.state='leave_after_hand'
   ORDER BY st.seat FOR UPDATE OF s,w
 LOOP
   seen:=seen+1;
 END LOOP;
 IF seen<>n THEN RAISE EXCEPTION 'EXACT_CANCEL_NOT_ALL_EXPLICITLY_LEFT'; END IF;
 FOR x IN SELECT * FROM dfc_private.fixture_dual_stakes WHERE h=p_h ORDER BY seat LOOP
   IF x.original_fc<>0 THEN UPDATE public.rf_domino_seats SET table_balance=table_balance+x.original_fc WHERE id=x.seat;END IF;
   IF NOT public.dfc_z16_table_delta(x.seat,x.amount,'fixture-cancel:'||p_h||':'||x.seat,'FIXTURE_POT_REFUND')
   THEN RAISE EXCEPTION 'EXACT_CANCEL_DUPLICATE_REFUND_EVENT'; END IF;
 END LOOP;
 INSERT INTO dfc_private.fixture_terminal_cancel VALUES(p_h,p_reason,n,gross_fc,gross_dia);
 UPDATE public.rf_domino_hands SET status='settled',winner_reason='ALL_EXPLICITLY_LEFT',
 settled_at=clock_timestamp(),turn_user_id=NULL,turn_deadline=NULL WHERE id=p_h;
 FOR x IN SELECT seat FROM dfc_private.fixture_dual_stakes WHERE h=p_h ORDER BY seat LOOP
   PERFORM public.rf_domino_return_seat_v11(x.seat,'Salida tras cancelación sin ganador');
   IF EXISTS(SELECT FROM public.rf_domino_seats WHERE id=x.seat)
      OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=x.seat)
   THEN RAISE EXCEPTION 'EXACT_CANCEL_RETURN_INCOMPLETE';END IF;
 END LOOP;
 RETURN jsonb_build_object('status','cancelled','replayed',false,'fc',gross_fc,'diamonds',gross_dia);
END $cancel$;
REVOKE ALL ON FUNCTION dfc_private.fixture_cancel_exact(bigint,dfc_private.fixture_cancel_reason) FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_exact_terminal_barrier() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $terminal$
BEGIN
 IF NEW.status='settled' AND OLD.status IN ('shuffling','playing') AND
    EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=OLD.table_id) AND
    NOT EXISTS(SELECT FROM dfc_private.fixture_dual_pots WHERE h=OLD.id AND paid_winner IS NOT NULL
      AND paid_winner IS NOT DISTINCT FROM NEW.winner_user_id)
    AND NOT (NEW.winner_user_id IS NULL AND NEW.winner_reason='ALL_EXPLICITLY_LEFT' AND
      EXISTS(SELECT FROM dfc_private.fixture_terminal_cancel WHERE h=OLD.id))
 THEN RAISE EXCEPTION 'EXACT_CANONICAL_TERMINAL_REQUIRED'; END IF;
 RETURN NEW;
END $terminal$;
REVOKE ALL ON FUNCTION dfc_private.fixture_exact_terminal_barrier() FROM PUBLIC;
CREATE TRIGGER fixture_exact_terminal_barrier BEFORE UPDATE OF status ON public.rf_domino_hands
FOR EACH ROW EXECUTE FUNCTION dfc_private.fixture_exact_terminal_barrier();
CREATE OR REPLACE FUNCTION public.rf_domino_exit_now_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  s public.rf_domino_seats;
  h_id bigint;
begin
  IF EXISTS(SELECT FROM dfc_private.fixture_exact_terms WHERE table_id=p_table_id) THEN
    PERFORM dfc_private.fixture_exact_exit(p_table_id,uid); RETURN;
  END IF;
  if uid is not null and exists(select 1 from public.dfc_z39_tournament_tables m join public.dfc_z37_tournaments e on e.id=m.tournament_id where m.engine_table_id=p_table_id and e.state='running') then
    perform public.dfc_z29_table_screen(p_table_id,false);
    return;
  end if;
  if uid is null then
    raise exception 'Sesión requerida';
  end if;

  perform pg_advisory_xact_lock(1243000000::bigint+p_table_id);

  select ds.*
  into s
  from public.rf_domino_seats ds
  where ds.table_id=p_table_id
    and ds.user_id=uid
  for update;

  if not found then
    return;
  end if;

  update public.dfc_z37_points_participants p
  set absent_at=coalesce(p.absent_at,clock_timestamp())
  from public.dfc_z37_points_matches m
  where m.id=p.match_id and m.engine_table_id=p_table_id and m.state='playing' and p.user_id=uid;
  if found then return; end if;

  select dh.id
  into h_id
  from public.rf_domino_hands dh
  where dh.table_id=p_table_id
    and dh.status in ('shuffling','playing')
    and exists(
      select 1
      from public.rf_domino_hand_players hp
      where hp.hand_id=dh.id
        and hp.user_id=uid
    )
  order by dh.id desc
  limit 1;

  if h_id is null then
    perform public.rf_domino_return_seat_v11(
      s.id,
      'Salida inmediata de mesa'
    );
    return;
  end if;

  update public.rf_domino_hand_players hp
  set left_table=true,
      exit_forfeit_prize=false,
      detached_balance=round(coalesce(hp.detached_balance,0)+s.table_balance,3)
  where hp.hand_id=h_id
    and hp.user_id=uid;

  -- El asiento queda disponible inmediatamente para otro usuario.
  delete from public.rf_domino_seats
  where id=s.id;
end
$function$
;
DO $exact_flow$
DECLARE v_h bigint; w uuid; l uuid;
BEGIN
 SELECT id,turn_user_id INTO STRICT v_h,w FROM public.rf_domino_hands WHERE table_id=7002 AND status='playing';
 SELECT user_id INTO STRICT l FROM public.rf_domino_hand_players WHERE hand_id=v_h AND user_id<>w;
 -- Same established high water as settlement fixture; new level progression is outside this custody scenario.
 UPDATE public.dfc_diamond_wallet_z9 SET high_water=100 WHERE user_id IN(w,l);
 UPDATE dfc_private.fixture_dual_gate SET enabled=true;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_dual_pots WHERE h=v_h AND gross=2 AND fee=0.333) THEN RAISE EXCEPTION 'no reserve at real start'; END IF;
 -- Fix legal hands for a deterministic real opening, forced pass and game-ending play.
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=w THEN '[[6,6],[5,6]]'::jsonb
 ELSE '[[1,2],[2,3]]'::jsonb END WHERE hand_id=v_h;
 PERFORM public.rf_domino_play_internal_v11(v_h,w,0,'right',false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,l,false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,l,false);
 IF (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='PASS' AND amount=0.450)<>1
 OR (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=7002 AND user_id=l)<>2.600
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=7002 AND user_id=l)<>5.600
 THEN RAISE EXCEPTION 'exact admitted pass failed'; END IF;
 UPDATE public.rf_domino_seats SET state='leave_after_hand' WHERE table_id=7002;
 PERFORM public.rf_domino_play_internal_v11(v_h,w,0,'right',false);
 PERFORM public.rf_domino_settle_v11(v_h,w,'FIXTURE_REPLAY');
 IF NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=v_h AND status='settled' AND winner_user_id=w)
 OR (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='WIN')<>1
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id IN(7001,7002))
 OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id IN(7001,7002))
 OR (SELECT balance FROM public.rf_profiles WHERE id=w)<>15.600
 OR (SELECT balance FROM public.rf_profiles WHERE id=l)<>14.400
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w)<>25.187
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l)<>18.500
 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>0.333
 THEN RAISE EXCEPTION 'exact admitted settlement/return mismatch: FC %, %; diamonds %, %',
 (SELECT balance FROM public.rf_profiles WHERE id=w),(SELECT balance FROM public.rf_profiles WHERE id=l),
 (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w),(SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l); END IF;
 UPDATE dfc_private.fixture_dual_gate SET enabled=false;
END $exact_flow$;

DO $pintintin_flow$
DECLARE v_h bigint; w uuid; l uuid;
BEGIN
 SELECT id,turn_user_id INTO STRICT v_h,w FROM public.rf_domino_hands WHERE table_id=7102 AND status='playing';
 SELECT user_id INTO STRICT l FROM public.rf_domino_hand_players WHERE hand_id=v_h AND user_id<>w;
 -- Same established high water as settlement fixture; new level progression is outside this custody scenario.
 UPDATE public.dfc_diamond_wallet_z9 SET high_water=100 WHERE user_id IN(w,l);
 UPDATE dfc_private.fixture_dual_gate SET enabled=true;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_dual_pots WHERE h=v_h AND gross=3 AND fee=0.375) THEN RAISE EXCEPTION 'no reserve at real start'; END IF;
 -- Fix legal hands for a deterministic real opening, forced pass and game-ending play.
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=w THEN '[[6,6],[5,6]]'::jsonb
 ELSE '[[1,2],[2,3]]'::jsonb END WHERE hand_id=v_h;
 PERFORM public.rf_domino_play_internal_v11(v_h,w,0,'right',false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,l,false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,l,false);
 IF (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='PASS' AND amount=0.800)<>1
 OR (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=7102 AND user_id=l)<>2.160
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=7102 AND user_id=l)<>3.350
 THEN RAISE EXCEPTION 'exact admitted pass failed'; END IF;

 BEGIN
  DELETE FROM public.rf_domino_seats WHERE table_id=7102 AND user_id=l;
  RAISE EXCEPTION 'legacy detached live seat';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_DETACH_DURING_HAND_DENIED' THEN RAISE;END IF;END;
 BEGIN
  UPDATE public.rf_profiles SET balance=balance+99 WHERE id=l;
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=l WHERE id=v_h;
  RAISE EXCEPTION 'direct terminal route skipped canonical payout';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_CANONICAL_TERMINAL_REQUIRED' THEN RAISE;END IF;END;
 PERFORM set_config('fixture.synthetic_actor',l::text,true);
 PERFORM public.rf_domino_exit_now_v11(7102);
 PERFORM public.rf_domino_exit_now_v11(7102);
 PERFORM set_config('fixture.synthetic_actor',w::text,true);
 PERFORM public.rf_domino_exit_now_v11(7102);
 IF (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=7102 AND state='leave_after_hand')<>2
 OR EXISTS(SELECT FROM public.rf_domino_hand_players WHERE hand_id=v_h AND (left_table OR detached_balance<>0))
 OR (SELECT balance FROM public.rf_profiles WHERE id=l)<>11.800
 THEN RAISE EXCEPTION 'retained seat or pre-terminal custody changed'; END IF;
 PERFORM public.rf_domino_play_internal_v11(v_h,w,0,'right',false);
 PERFORM public.rf_domino_settle_v11(v_h,w,'FIXTURE_REPLAY');
 IF NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=v_h AND status='settled' AND winner_user_id=w)
 OR (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='WIN')<>1
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id IN(7101,7102))
 OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id IN(7101,7102))
 OR (SELECT balance FROM public.rf_profiles WHERE id=w)<>16.040
 OR (SELECT balance FROM public.rf_profiles WHERE id=l)<>13.960
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w)<>27.395
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l)<>16.250
 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>0.708
 THEN RAISE EXCEPTION 'exact admitted settlement/return mismatch: FC %, %; diamonds %, %',
 (SELECT balance FROM public.rf_profiles WHERE id=w),(SELECT balance FROM public.rf_profiles WHERE id=l),
 (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w),(SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l); END IF;
 UPDATE dfc_private.fixture_dual_gate SET enabled=false;
END $pintintin_flow$;

DO $legacy_guard$
DECLARE u uuid:=dfc_private.fixture_join_uuid(20); joined bigint;
BEGIN
 INSERT INTO auth.users VALUES(u);
 INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(u,'009020',15);
 PERFORM set_config('fixture.synthetic_actor',u::text,true);
 BEGIN
   PERFORM public.rf_domino_join_v11(2::smallint,3.2);
   RAISE EXCEPTION 'legacy config path seated on opt-in config';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_CURRENCY_JOIN_REQUIRED' THEN RAISE; END IF; END;
 BEGIN
   PERFORM public.rf_domino_spectator_join_v110(7002,3.2);
   RAISE EXCEPTION 'legacy exact path seated on open opt-in table';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_CURRENCY_JOIN_REQUIRED' THEN RAISE; END IF; END;
 IF EXISTS(SELECT FROM public.rf_domino_seats WHERE user_id=u)
 OR EXISTS(SELECT FROM public.rf_wallet_ledger WHERE user_id=u)
 OR (SELECT balance FROM public.rf_profiles WHERE id=u)<>15
 THEN RAISE EXCEPTION 'legacy guarded call left money/membership';END IF;
 joined:=public.rf_domino_join_v11(4::smallint,3.2);
 IF joined NOT IN(7201,7202) OR (SELECT balance FROM public.rf_profiles WHERE id=u)<>11.8
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE user_id=u)<>0
 THEN RAISE EXCEPTION 'ordinary config legacy FC regression';END IF;
 PERFORM public.rf_domino_topup_v012j(joined,1);
 IF (SELECT balance FROM public.rf_profiles WHERE id=u)<>10.8
 OR (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=joined AND user_id=u)<>4.2
 THEN RAISE EXCEPTION 'legacy FC top-up regression';END IF;
END $legacy_guard$;


DO $alternate_ingress$
DECLARE u uuid; other uuid:=dfc_private.fixture_join_uuid(19); sid uuid; n0 bigint; n1 bigint; f numeric; d numeric;
BEGIN
 SELECT user_id,id INTO STRICT u,sid FROM public.rf_domino_seats WHERE table_id=7302 AND seat_no=1;
 SELECT count(*) INTO n0 FROM public.rf_wallet_ledger;
 SELECT count(*) INTO n1 FROM public.dfc_z16_table_diamond_ledger;
 SELECT balance INTO f FROM public.rf_profiles WHERE id=u;
 SELECT balance INTO d FROM public.dfc_diamond_wallet_z9 WHERE user_id=u;
 PERFORM set_config('fixture.synthetic_actor',other::text,true);
 BEGIN
  PERFORM public.rf_domino_resume_v11(7302);
  RAISE EXCEPTION 'outsider resumed';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_RESUME_NOT_SEATED' THEN RAISE; END IF; END;
 BEGIN
  INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready)
  VALUES(7302,other,3,0,'active',true);
  RAISE EXCEPTION 'alternate insertion escaped invariant';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_SEAT_INGRESS_DENIED' THEN RAISE; END IF; END;
 PERFORM set_config('fixture.synthetic_actor',u::text,true);
 BEGIN
   UPDATE public.rf_domino_seats SET state='leave_after_hand' WHERE id=sid;
   UPDATE public.rf_domino_hand_players hp SET left_table=true FROM public.rf_domino_hands h
   WHERE h.id=hp.hand_id AND h.table_id=7302 AND h.status='playing' AND hp.user_id=u;
   BEGIN
    PERFORM public.rf_domino_resume_v11(7302);
    RAISE EXCEPTION 'detached roster member resumed';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_RESUME_NOT_MEMBER' THEN RAISE; END IF; END;
   RAISE SQLSTATE 'P4412';
 EXCEPTION WHEN SQLSTATE 'P4412' THEN NULL; END;
 BEGIN
  PERFORM public.rf_domino_012y_rejoin(7302);
  RAISE EXCEPTION 'old detached rejoin ran';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_UNSUPPORTED_DETACHED_REJOIN' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.rf_domino_topup_v012j(7302,2);
  RAISE EXCEPTION 'old FC topup ran';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_UNSUPPORTED_FC_TOPUP' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.dfc_z16_table_diamond_move(1,dfc_private.fixture_join_uuid(199),'withdraw');
  RAISE EXCEPTION 'old diamond withdraw ran';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_UNSUPPORTED_DIAMOND_MOVE' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.dfc_z16_table_diamond_move(1,dfc_private.fixture_join_uuid(199),'deposit');
  RAISE EXCEPTION 'old diamond deposit ran';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_UNSUPPORTED_DIAMOND_MOVE' THEN RAISE; END IF; END;
 BEGIN
  UPDATE public.rf_domino_seats SET table_id=7301 WHERE id=sid;
  RAISE EXCEPTION 'old routing moved the seat';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_SEAT_TRANSFER_DENIED' THEN RAISE; END IF; END;
 IF public.rf_domino_rebalance_waiting_v189(5::smallint)<>0 OR public.rf_domino_bot_manage_v17(7302)<>0
 OR public.rf_domino_bot_manage_v18(7302)<>0 OR public.rf_domino_bot_reconcile_idle_v199(7302)<>0
 THEN RAISE EXCEPTION 'old reconciler acted on an opted-in table';END IF;
 UPDATE public.rf_domino_seats SET state='leave_after_hand' WHERE id=sid;
 BEGIN
  UPDATE public.rf_domino_seats SET state='active' WHERE id=sid;
  RAISE EXCEPTION 'unsupported regular seat reactivation';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_SEAT_INGRESS_DENIED' THEN RAISE; END IF; END;
 PERFORM public.rf_domino_resume_v11(7302);
 PERFORM public.rf_domino_resume_v11(7302);
 IF NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE id=sid AND user_id=u AND table_id=7302 AND state='active')
 OR (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=7302)<>2
 OR (SELECT balance FROM public.rf_profiles WHERE id=u)<>f
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u)<>d
 OR (SELECT count(*) FROM public.rf_wallet_ledger)<>n0
 OR (SELECT count(*) FROM public.dfc_z16_table_diamond_ledger)<>n1
 OR EXISTS(SELECT FROM dfc_private.fixture_opted_seat_context)
 THEN RAISE EXCEPTION 'manual resume changed seat origin, custody or ledger';END IF;
END $alternate_ingress$;
DO $diamond_complete$
DECLARE h1 bigint; w uuid;l uuid; old_house numeric; old_vip_pass bigint; before_fc bigint;
BEGIN
 SELECT id,turn_user_id INTO STRICT h1,w FROM public.rf_domino_hands WHERE table_id=7302 AND status='playing';
 SELECT user_id INTO STRICT l FROM public.rf_domino_hand_players WHERE hand_id=h1 AND user_id<>w;
 SELECT balance INTO old_house FROM public.dfc_z15_admin_diamond_vault WHERE id=1;
 SELECT count(*) INTO old_vip_pass FROM public.dfc_z15_admin_diamond_ledger WHERE movement_type='COMISION_PASE';
 SELECT count(*) INTO before_fc FROM public.rf_wallet_ledger;
 UPDATE public.dfc_diamond_wallet_z9 SET high_water=100 WHERE user_id IN(w,l);
 UPDATE dfc_private.fixture_dual_gate SET enabled=true;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_dual_pots WHERE h=h1 AND gross=2 AND fee=0.333) OR
 NOT EXISTS(SELECT FROM dfc_private.fixture_dual_terms WHERE h=h1 AND fc=0 AND dia=3.750)
 THEN RAISE EXCEPTION 'diamond-only terms/reserve not present at start'; END IF;
 BEGIN
  UPDATE dfc_private.fixture_dual_terms SET fc=1 WHERE h=h1;
  RAISE EXCEPTION 'immutable diamond terms mutated';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'DUAL_TERMS_FROZEN' THEN RAISE;END IF;END;
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=w THEN '[[6,6],[5,6]]'::jsonb ELSE '[[1,2],[2,3]]'::jsonb END WHERE hand_id=h1;
 PERFORM public.rf_domino_play_internal_v11(h1,w,0,'right',false);
 BEGIN
  UPDATE public.dfc_z16_table_diamond_wallet SET balance=1 WHERE table_id=7302 AND user_id=l;
  BEGIN
   PERFORM public.rf_domino_pass_internal_v11(h1,l,false);
   RAISE EXCEPTION 'insufficient positive diamond pass succeeded';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'DUAL_DIAMONDS_UNAVAILABLE' THEN RAISE;END IF;END;
  IF EXISTS(SELECT FROM public.rf_domino_moves WHERE hand_id=h1 AND action='PASS')
    OR (SELECT turn_user_id FROM public.rf_domino_hands WHERE id=h1) IS DISTINCT FROM l
  THEN RAISE EXCEPTION 'insufficient diamond pass changed move or turn';END IF;
  RAISE SQLSTATE 'P4412';
 EXCEPTION WHEN SQLSTATE 'P4412' THEN NULL;END;
 PERFORM public.rf_domino_pass_internal_v11(h1,l,false);
 PERFORM public.rf_domino_pass_internal_v11(h1,l,false);
 IF (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=h1 AND action='PASS' AND amount=0)<>1
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=7302 AND user_id=l)<>4.350
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=7302 AND user_id=w)<>11.850
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=7302 AND table_balance<>0)
 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>old_house
 OR (SELECT count(*) FROM public.dfc_z15_admin_diamond_ledger WHERE movement_type='COMISION_PASE')<>old_vip_pass
 THEN RAISE EXCEPTION 'diamond-only pass affected FC/legacy VIP or wrong balances'; END IF;
 UPDATE public.rf_domino_seats SET state='leave_after_hand' WHERE table_id=7302;
 PERFORM public.rf_domino_play_internal_v11(h1,w,0,'right',false);
 PERFORM public.rf_domino_settle_v11(h1,w,'FIXTURE_REPLAY');
 IF NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=h1 AND status='settled' AND winner_user_id=w AND pot=0)
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id IN(7301,7302))
 OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id IN(7301,7302))
 OR (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=h1 AND action='WIN')<>1
 OR (SELECT count(*) FROM public.rf_wallet_ledger)<>before_fc
 OR (SELECT count(*) FROM public.rf_profiles WHERE id IN(w,l) AND balance=0)<>2
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w)<>26.437
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l)<>17.250
 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>old_house+0.333
 THEN RAISE EXCEPTION 'diamond-only settle/exit or zero FC failed: %, %', (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w),(SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l);END IF;
 UPDATE dfc_private.fixture_dual_gate SET enabled=false;
END $diamond_complete$;

DO $cancel_exact$
DECLARE p record; u uuid;v uuid; r1 uuid;r2 uuid; v_hand bigint; s uuid; z jsonb; old_house numeric; movements bigint; opener uuid; passer uuid; expected_state text;
BEGIN
 SELECT balance INTO old_house FROM public.dfc_z15_admin_diamond_vault WHERE id=1;
 FOR p IN SELECT * FROM (VALUES (6,7402,22,23,'both',.137::numeric,3.2::numeric), (8,7502,24,25,'diamond',0::numeric,0::numeric))
  f(cfg,t,a,b,kind,stake,entry_fc)
 LOOP
   u:=dfc_private.fixture_join_uuid(p.a);v:=dfc_private.fixture_join_uuid(p.b);
   r1:=dfc_private.fixture_join_uuid(p.a+1000);r2:=dfc_private.fixture_join_uuid(p.b+1000);
   INSERT INTO auth.users VALUES(u),(v);
   INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(u,lpad((9900+p.a)::text,6,'0'),CASE WHEN p.entry_fc=0 THEN 0 ELSE 15 END),
         (v,lpad((9900+p.b)::text,6,'0'),CASE WHEN p.entry_fc=0 THEN 0 ELSE 15 END);
   INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES(u,22,100),(v,22,100);
   INSERT INTO public.rf_domino_configs(id,name,mode,min_entry,min_continue_balance,hand_stake,pass_fee,commission_pct,active)
   VALUES(p.cfg,'Synthetic cancellation','normal',0.300,0,p.stake,0.275,0,true);
   INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(p.t,p.cfg,1);
   INSERT INTO public.rf_domino_012o_table_modes(table_id,is_visible) VALUES(p.t,true);
   INSERT INTO dfc_private.fixture_exact_terms VALUES(p.t,1,6.500,CASE WHEN p.kind='both' THEN .45 ELSE 0 END,3.750,p.kind,1.123,12.500);
   UPDATE dfc_private.fixture_exact_gate SET enabled=true;
   UPDATE dfc_private.fixture_dual_gate SET enabled=true;
   PERFORM set_config('fixture.synthetic_actor',u::text,true);
   PERFORM dfc_private.fixture_exact_dual_join(p.t,p.entry_fc,9.1,r1,1);
   PERFORM set_config('fixture.synthetic_actor',v::text,true);
   z:=dfc_private.fixture_exact_dual_join(p.t,p.entry_fc,9.1,r2,1);
   v_hand:=(z->>'hand_id')::bigint;
   IF v_hand IS NULL OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=v_hand AND status='shuffling')
    OR (SELECT count(*) FROM dfc_private.fixture_dual_stakes WHERE fixture_dual_stakes.h=(z->>'hand_id')::bigint AND original_fc=p.stake AND amount=1.123)<>2
   THEN RAISE EXCEPTION 'canonical actual starts failed to persist both exact reserves: %',z; END IF;

   expected_state:='shuffling';
   IF p.kind='both' THEN
     UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=v_hand;
     PERFORM public.rf_domino_finish_shuffle_v012h(v_hand);
     UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=v_hand;
     PERFORM public.rf_domino_progress_v012h(p.t);
     SELECT turn_user_id INTO STRICT opener FROM public.rf_domino_hands WHERE id=v_hand AND status='playing';
     SELECT user_id INTO STRICT passer FROM public.rf_domino_hand_players WHERE hand_id=v_hand AND user_id<>opener;
     UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=opener THEN '[[6,6],[5,6]]'::jsonb ELSE '[[1,2],[2,3]]'::jsonb END WHERE hand_id=v_hand;
     PERFORM public.rf_domino_play_internal_v11(v_hand,opener,0,'right',false);
     PERFORM public.rf_domino_pass_internal_v11(v_hand,passer,false);
     expected_state:='playing';
   END IF;
   PERFORM public.rf_domino_exit_now_v11(p.t);
   BEGIN
     PERFORM dfc_private.fixture_cancel_exact(v_hand,'all_explicitly_left');
     RAISE EXCEPTION 'cancelled while one retained member remains';
   EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_CANCEL_NOT_ALL_EXPLICITLY_LEFT' THEN RAISE;END IF;END;
   -- A resumed member revokes the existing exit intent, no refund yet.
   PERFORM public.rf_domino_resume_v11(p.t);
   IF EXISTS(SELECT FROM dfc_private.fixture_exit_intents i WHERE i.h=v_hand AND actor=v) THEN RAISE EXCEPTION 'resume did not revoke cancellation consent'; END IF;
   PERFORM public.rf_domino_exit_now_v11(p.t);
   PERFORM set_config('fixture.synthetic_actor',u::text,true);
   PERFORM public.rf_domino_exit_now_v11(p.t);
   SELECT id INTO s FROM public.rf_domino_seats WHERE table_id=p.t AND user_id=u;
   BEGIN
     -- Fault injection: the second posting must roll back even if an earlier seat got a refund.
     SELECT seat INTO s FROM dfc_private.fixture_dual_stakes st WHERE st.h=v_hand ORDER BY seat DESC LIMIT 1;
     IF NOT public.dfc_z16_table_delta(s,1.123,'fixture-cancel:'||v_hand||':'||s,'FIXTURE_POT_REFUND') THEN RAISE EXCEPTION 'fault injection failed';END IF;
     BEGIN
       PERFORM dfc_private.fixture_cancel_exact(v_hand,'all_explicitly_left');
       RAISE EXCEPTION 'duplicate movement accepted';
     EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXACT_CANCEL_DUPLICATE_REFUND_EVENT' THEN RAISE;END IF;END;
     IF (SELECT count(*) FROM public.dfc_z16_table_diamond_ledger WHERE table_id=p.t AND category='FIXTURE_POT_REFUND')<>1
       OR EXISTS(SELECT FROM dfc_private.fixture_terminal_cancel tc WHERE tc.h=v_hand)
       OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=v_hand AND status=expected_state)
     THEN RAISE EXCEPTION 'refund failure leaked a credit or terminal state'; END IF;
     RAISE SQLSTATE 'P4412';
   EXCEPTION WHEN SQLSTATE 'P4412' THEN NULL; END;
   z:=dfc_private.fixture_cancel_exact(v_hand,'all_explicitly_left');
   IF z->>'status'<>'cancelled' OR (z->>'replayed')::boolean THEN RAISE EXCEPTION 'cancel receipt wrong: %',z;END IF;
   SELECT count(*) INTO movements FROM public.dfc_z16_table_diamond_ledger WHERE table_id=p.t;
   z:=dfc_private.fixture_cancel_exact(v_hand,'all_explicitly_left');
   IF NOT (z->>'replayed')::boolean
    OR (SELECT count(*) FROM public.dfc_z16_table_diamond_ledger WHERE table_id=p.t)<>movements
    OR (SELECT count(*) FROM public.dfc_z16_table_diamond_ledger WHERE table_id=p.t AND category='FIXTURE_POT_REFUND' AND delta=1.123)<>2
    OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p.t)
    OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p.t)
    OR EXISTS(SELECT FROM public.rf_domino_moves WHERE hand_id=v_hand AND action='WIN')
    OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=v_hand AND status='settled' AND winner_user_id IS NULL AND winner_reason='ALL_EXPLICITLY_LEFT')
    OR (SELECT sum(balance) FROM public.dfc_diamond_wallet_z9 WHERE user_id IN(u,v))<>44
    OR (SELECT sum(balance) FROM public.rf_profiles WHERE id IN(u,v))<>(CASE WHEN p.entry_fc=0 THEN 0 ELSE 30 END)

    OR (p.kind='both' AND ((SELECT balance FROM public.rf_profiles WHERE id=opener)<>15.45
      OR (SELECT balance FROM public.rf_profiles WHERE id=passer)<>14.55
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=opener)<>25.75
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=passer)<>18.25))
    OR (p.entry_fc=0 AND EXISTS(SELECT FROM public.rf_wallet_ledger WHERE user_id IN(u,v)))
    OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>old_house
   THEN RAISE EXCEPTION 'cancel state, per-currency refund, fee or replay wrong: %',z; END IF;
 END LOOP;
END $cancel_exact$;
