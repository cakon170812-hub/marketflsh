-- Exact receipt-bound leave reconciliation. Disposable fixture only.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.fixture_points_leave_gate(enabled boolean NOT NULL DEFAULT false);
INSERT INTO dfc_private.fixture_points_leave_gate DEFAULT VALUES;
CREATE TABLE dfc_private.fixture_points_leave_intent(
 actor uuid NOT NULL, request_id uuid NOT NULL, admission_request uuid NOT NULL,
 match_id uuid NOT NULL, config_id uuid NOT NULL, table_id bigint NOT NULL,
 hand_id bigint NOT NULL, seat_id uuid NOT NULL, generation int NOT NULL CHECK(generation>=0),
 state text NOT NULL CHECK(state IN ('automatic_until_hand_ends','cleared_on_return','released_after_settlement','already_closed','stale_seat')),
 PRIMARY KEY(actor,request_id),
 FOREIGN KEY(actor,admission_request) REFERENCES dfc_private.fixture_api_receipt(actor,request));
CREATE UNIQUE INDEX fixture_one_pending_leave_seat ON dfc_private.fixture_points_leave_intent(seat_id,generation) WHERE state='automatic_until_hand_ends';
ALTER TABLE dfc_private.fixture_points_leave_intent ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.fixture_points_leave_gate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.fixture_points_leave_intent,dfc_private.fixture_points_leave_gate FROM PUBLIC;

CREATE FUNCTION public.fixture_points_begin_leave(p_admission uuid,p_request uuid,p_hand bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); rec dfc_private.fixture_api_receipt; q dfc_private.fixture_api_quote; old dfc_private.fixture_points_leave_intent;
 s public.rf_domino_seats; w public.dfc_z16_table_diamond_wallet; r jsonb;
BEGIN
 IF a IS NULL OR p_admission IS NULL OR p_request IS NULL OR p_hand IS NULL OR p_hand<=0 THEN RAISE EXCEPTION 'POINTS_LEAVE_INPUT';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,38));
 SELECT * INTO old FROM dfc_private.fixture_points_leave_intent WHERE actor=a AND request_id=p_request;
 IF FOUND THEN
   IF (old.admission_request,old.hand_id) IS DISTINCT FROM (p_admission,p_hand) THEN RAISE EXCEPTION 'POINTS_LEAVE_RECEIPT_CONFLICT';END IF;
   RETURN pg_catalog.jsonb_build_object('state',old.state,'request',old.request_id,'hand_id',old.hand_id);
 END IF;
 IF NOT(SELECT enabled FROM dfc_private.fixture_points_leave_gate) THEN RAISE EXCEPTION 'POINTS_LEAVE_DISABLED';END IF;
 SELECT * INTO rec FROM dfc_private.fixture_api_receipt WHERE actor=a AND request=p_admission;
 IF NOT FOUND THEN RAISE EXCEPTION 'POINTS_LEAVE_ADMISSION_NOT_OWNED';END IF;
 SELECT * INTO STRICT q FROM dfc_private.fixture_api_quote WHERE token=rec.quote_token AND actor=a;
 -- Never lock a hand/match row after taking a seat: incumbent settlement
 -- already owns hand→match while it may be waiting on the seat.
 PERFORM pg_catalog.pg_advisory_xact_lock(1243000000::bigint+q.table_id);
 SELECT * INTO STRICT s FROM public.rf_domino_seats WHERE user_id=a AND table_id=q.table_id AND state='active' FOR UPDATE;
 SELECT * INTO STRICT w FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=s.id AND user_id=a AND table_id=q.table_id FOR UPDATE;
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_matches m
    JOIN public.dfc_z37_points_participants p ON p.match_id=m.id AND p.user_id=a AND p.charged
    JOIN dfc_private.fixture_points_fee f ON f.match_id=m.id
    WHERE m.id=q.match_id AND m.config_id=q.config_id AND m.engine_table_id=q.table_id AND m.state='playing')
 OR EXISTS(SELECT FROM public.dfc_z39_tournament_tables WHERE engine_table_id=q.table_id)
 OR NOT EXISTS(SELECT FROM public.rf_domino_hands h JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id AND hp.user_id=a AND NOT hp.left_table
 WHERE h.id=p_hand AND h.table_id=q.table_id AND h.status IN('playing','shuffling')) THEN RAISE EXCEPTION 'POINTS_LEAVE_HAND_CHANGED';END IF;
 SELECT * INTO old FROM dfc_private.fixture_points_leave_intent WHERE seat_id=s.id AND generation=w.generation AND state='automatic_until_hand_ends';
 IF FOUND THEN
   IF old.actor<>a OR old.admission_request<>p_admission OR old.match_id<>q.match_id OR old.hand_id<>p_hand THEN RAISE EXCEPTION 'POINTS_LEAVE_PENDING_DIFFERENT';END IF;
   RETURN pg_catalog.jsonb_build_object('state',old.state,'request',old.request_id,'hand_id',old.hand_id);
 END IF;
 r:=public.dfc_z29_request_leave(q.table_id);
 IF r->>'status' IS DISTINCT FROM 'automatic_until_hand_ends' OR (r->>'pending_hand_id')::bigint IS DISTINCT FROM p_hand
 THEN RAISE EXCEPTION 'POINTS_LEAVE_HAND_CHANGED';END IF;
 INSERT INTO dfc_private.fixture_points_leave_intent VALUES(a,p_request,p_admission,q.match_id,q.config_id,q.table_id,p_hand,s.id,w.generation,'automatic_until_hand_ends');
 RETURN pg_catalog.jsonb_build_object('state','automatic_until_hand_ends','request',p_request,'hand_id',p_hand);
END $f$;

CREATE FUNCTION public.fixture_points_restore_presence(p_request uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); i dfc_private.fixture_points_leave_intent; r jsonb;
BEGIN
 IF a IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'POINTS_LEAVE_INPUT';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,38));
 SELECT * INTO STRICT i FROM dfc_private.fixture_points_leave_intent WHERE actor=a AND request_id=p_request FOR UPDATE;
 IF i.state<>'automatic_until_hand_ends' THEN RETURN pg_catalog.jsonb_build_object('state',i.state);END IF;
 IF NOT(SELECT enabled FROM dfc_private.fixture_points_leave_gate) THEN RAISE EXCEPTION 'POINTS_LEAVE_DISABLED';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(1243000000::bigint+i.table_id);
 PERFORM 1 FROM public.rf_domino_seats s JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id AND w.user_id=s.user_id AND w.table_id=s.table_id
 WHERE s.id=i.seat_id AND s.user_id=a AND s.table_id=i.table_id AND s.state='active' AND w.generation=i.generation FOR UPDATE OF s,w;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id=i.match_id AND config_id=i.config_id AND engine_table_id=i.table_id AND state='playing') OR
 NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=i.hand_id AND table_id=i.table_id AND status IN('playing','shuffling')) THEN
  RETURN pg_catalog.jsonb_build_object('state','restore_not_same_live_hand');
 END IF;
 r:=public.dfc_z29_table_screen(i.table_id,true);
 IF (r->>'ok')::boolean IS DISTINCT FROM true OR (r->>'inside_table')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'POINTS_RESTORE_NOT_CONFIRMED';END IF;
 UPDATE dfc_private.fixture_points_leave_intent SET state='cleared_on_return' WHERE actor=a AND request_id=p_request;
 RETURN pg_catalog.jsonb_build_object('state','cleared_on_return');
END $f$;

CREATE FUNCTION public.fixture_points_reconcile_leave(p_request uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); i dfc_private.fixture_points_leave_intent; phase text; s public.rf_domino_seats; v_gen int; result text;
BEGIN
 IF a IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'POINTS_LEAVE_INPUT';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,38));
 SELECT * INTO STRICT i FROM dfc_private.fixture_points_leave_intent WHERE actor=a AND request_id=p_request FOR UPDATE;
 IF i.state<>'automatic_until_hand_ends' THEN RETURN pg_catalog.jsonb_build_object('state',i.state);END IF;
 IF NOT(SELECT enabled FROM dfc_private.fixture_points_leave_gate) THEN RAISE EXCEPTION 'POINTS_LEAVE_DISABLED';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i.config_id::text,37));
 PERFORM pg_catalog.pg_advisory_xact_lock(1242900000::bigint+i.table_id);
 PERFORM pg_catalog.pg_advisory_xact_lock(1243000000::bigint+i.table_id);
 SELECT state INTO phase FROM public.dfc_z37_points_matches WHERE id=i.match_id AND config_id=i.config_id AND engine_table_id=i.table_id;
 IF phase='playing' THEN RETURN pg_catalog.jsonb_build_object('state','automatic_until_hand_ends'); END IF;
 SELECT * INTO s FROM public.rf_domino_seats WHERE user_id=a FOR UPDATE;
 IF FOUND AND (s.id,s.table_id) IS DISTINCT FROM (i.seat_id,i.table_id) THEN
   result:='stale_seat';
 ELSIF s.id IS NULL AND EXISTS(SELECT FROM public.dfc_z16_table_diamond_ledger l
    WHERE l.event_key='z16:seat-close:'||i.seat_id||':'||i.generation
      AND l.seat_id=i.seat_id AND l.table_id=i.table_id AND l.user_id=a AND l.category='LIQUIDACION_AL_SALIR') THEN
   result:='already_closed';
 ELSIF s.id IS NULL THEN
   RETURN pg_catalog.jsonb_build_object('state','custody_unconfirmed');
 ELSIF phase IS DISTINCT FROM 'settled' OR NOT EXISTS(SELECT FROM public.rf_domino_hands
        WHERE id=i.hand_id AND table_id=i.table_id AND status='settled') OR EXISTS(
        SELECT FROM public.dfc_z37_points_matches m WHERE m.engine_table_id=i.table_id AND m.id<>i.match_id AND m.state IN('waiting','playing')) THEN
   result:='stale_seat';
 ELSE
   SELECT generation INTO v_gen FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=i.seat_id AND table_id=i.table_id AND user_id=a FOR UPDATE;
   IF v_gen IS DISTINCT FROM i.generation THEN
     result:='stale_seat';
   ELSIF EXISTS(SELECT FROM public.dfc_z29_table_presence p WHERE p.user_id=a AND p.table_id=i.table_id AND p.inside_table) THEN
     result:='cleared_on_return';
   ELSIF NOT EXISTS(SELECT FROM public.dfc_z29_table_presence p WHERE p.user_id=a AND p.table_id=i.table_id AND NOT p.inside_table AND p.pending_hand_id=i.hand_id) THEN
     RETURN pg_catalog.jsonb_build_object('state','custody_unconfirmed');
   ELSE
     PERFORM public.rf_domino_return_seat_v11(i.seat_id,'fixture exact settled leave '||i.request_id::text);
     IF EXISTS(SELECT FROM public.rf_domino_seats WHERE id=i.seat_id) OR NOT EXISTS(
       SELECT FROM public.dfc_z16_table_diamond_ledger l WHERE l.event_key='z16:seat-close:'||i.seat_id||':'||i.generation
          AND l.seat_id=i.seat_id AND l.user_id=a AND l.table_id=i.table_id) THEN RAISE EXCEPTION 'POINTS_LEAVE_RELEASE_NOT_CONFIRMED';END IF;
     DELETE FROM public.dfc_z29_table_presence WHERE user_id=a AND table_id=i.table_id AND pending_hand_id=i.hand_id AND NOT inside_table;
     DELETE FROM public.dfc_z11_seat_control WHERE user_id=a AND table_id=i.table_id;
     result:='released_after_settlement';
   END IF;
 END IF;
 UPDATE dfc_private.fixture_points_leave_intent SET state=result WHERE actor=a AND request_id=p_request;
 RETURN pg_catalog.jsonb_build_object('state',result);
END $f$;
REVOKE ALL ON FUNCTION public.fixture_points_begin_leave(uuid,uuid,bigint),public.fixture_points_restore_presence(uuid),public.fixture_points_reconcile_leave(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_points_begin_leave(uuid,uuid,bigint),public.fixture_points_restore_presence(uuid),public.fixture_points_reconcile_leave(uuid) TO dfc_fixture_points_client;
