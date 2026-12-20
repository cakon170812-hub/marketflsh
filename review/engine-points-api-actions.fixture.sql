-- Isolated Points app actions only; no live Supabase grants or user data.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.fixture_api_action_gate(enabled boolean NOT NULL DEFAULT false);
INSERT INTO dfc_private.fixture_api_action_gate DEFAULT VALUES;
CREATE TABLE dfc_private.fixture_api_action_receipt(
 actor uuid NOT NULL, action_request uuid NOT NULL, admission_request uuid NOT NULL,
 action text NOT NULL CHECK(action IN ('pass','exit','cancel')),
 expected_hand_id bigint, expected_after_move_id bigint,
 match_id uuid NOT NULL, table_id bigint NOT NULL,result jsonb NOT NULL,
 PRIMARY KEY(actor,action_request),
 FOREIGN KEY(actor,admission_request) REFERENCES dfc_private.fixture_api_receipt(actor,request));
REVOKE ALL ON dfc_private.fixture_api_action_gate,dfc_private.fixture_api_action_receipt FROM PUBLIC;
ALTER TABLE dfc_private.fixture_api_action_gate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.fixture_api_action_receipt ENABLE ROW LEVEL SECURITY;

CREATE FUNCTION public.fixture_api_points_action(p_request uuid,p_action text,p_action_request uuid,p_hand bigint,p_after bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $action$
DECLARE a uuid:=auth.uid(); admission dfc_private.fixture_api_receipt; q dfc_private.fixture_api_quote;
 old_action dfc_private.fixture_api_action_receipt; g public.dfc_z37_points_matches; h public.rf_domino_hands;
 tiles jsonb; last_move bigint; r jsonb; return_state jsonb; move_key bigint;
BEGIN
 IF a IS NULL OR p_request IS NULL OR p_action_request IS NULL OR p_action IS NULL
    OR p_action NOT IN ('pass','exit','cancel') THEN RAISE EXCEPTION 'API_ACTION_INPUT'; END IF;
 IF (p_action='pass' AND (p_hand IS NULL OR p_hand<=0 OR p_after IS NULL OR p_after<0)) OR
    (p_action<>'pass' AND (p_hand IS NOT NULL OR p_after IS NOT NULL)) THEN RAISE EXCEPTION 'API_ACTION_INPUT';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,38));
 SELECT * INTO old_action FROM dfc_private.fixture_api_action_receipt WHERE actor=a AND action_request=p_action_request;
 IF FOUND THEN
   IF (old_action.admission_request,old_action.action,old_action.expected_hand_id,old_action.expected_after_move_id)
      IS DISTINCT FROM (p_request,p_action,p_hand,p_after) THEN RAISE EXCEPTION 'API_ACTION_REPLAY_CONFLICT';END IF;
   RETURN old_action.result;
 END IF;
 SELECT * INTO admission FROM dfc_private.fixture_api_receipt WHERE actor=a AND request=p_request;
 IF NOT FOUND THEN RAISE EXCEPTION 'API_ACTION_ADMISSION_NOT_OWNED';END IF;
 SELECT * INTO STRICT q FROM dfc_private.fixture_api_quote WHERE token=admission.quote_token AND actor=a;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_api_action_gate WHERE enabled) THEN RAISE EXCEPTION 'API_ACTION_GATE_DISABLED';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(q.config_id::text,37));
 PERFORM pg_catalog.pg_advisory_xact_lock(1242900000::bigint+q.table_id);
 SELECT * INTO g FROM public.dfc_z37_points_matches
 WHERE id=q.match_id AND config_id=q.config_id AND engine_table_id=q.table_id FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM public.dfc_z37_points_participants
      WHERE match_id=q.match_id AND user_id=a AND charged)
 OR NOT EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=q.match_id)
 OR EXISTS(SELECT FROM public.dfc_z39_tournament_tables WHERE engine_table_id=q.table_id)
 THEN RAISE EXCEPTION 'API_ACTION_EXACT_BOARD_CHANGED';END IF;

 IF p_action='cancel' THEN
   -- Never invoke cancellation or refund-match fanout from this fixture route.
   r:=pg_catalog.jsonb_build_object('state','blocked','reason','cancel_not_implemented');
 ELSIF p_action='exit' THEN
   IF g.state<>'settled' THEN
     r:=pg_catalog.jsonb_build_object('state','blocked','reason','wait_until_match_settles');
   ELSIF NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=q.table_id AND user_id=a) THEN
     r:=pg_catalog.jsonb_build_object('state','left');
   ELSE
     PERFORM dfc_private.fixture_replay_abort_on_exit(g.id,a);
     return_state:=public.dfc_points_replay_choice_with_balance(g.id,'exit','{}',0);
     IF return_state->>'state'='left' AND NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=q.table_id AND user_id=a) THEN
       r:=pg_catalog.jsonb_build_object('state','left');
     ELSE
       r:=pg_catalog.jsonb_build_object('state','blocked','reason','exit_custody_not_released');
     END IF;
   END IF;
 ELSE
   IF NOT (SELECT enabled FROM dfc_private.fixture_points_gate) THEN RAISE EXCEPTION 'API_ACTION_GATE_DISABLED';END IF;
   IF g.state<>'playing' OR NOT EXISTS(SELECT FROM public.rf_domino_seats
           WHERE table_id=q.table_id AND user_id=a AND state='active') THEN RAISE EXCEPTION 'API_ACTION_NOT_SEATED_PLAYING';END IF;
   SELECT * INTO h FROM public.rf_domino_hands WHERE id=p_hand AND table_id=q.table_id AND status='playing' FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'API_ACTION_TURN_STALE';END IF;
   SELECT coalesce(max(id),0) INTO last_move FROM public.rf_domino_moves WHERE hand_id=h.id;
   IF last_move<>p_after OR h.turn_user_id IS DISTINCT FROM a OR h.turn_deadline IS NULL OR h.turn_deadline<=pg_catalog.clock_timestamp() THEN
     RAISE EXCEPTION 'API_ACTION_TURN_STALE';
   END IF;
   SELECT hp.tiles INTO tiles FROM public.rf_domino_hand_players hp WHERE hp.hand_id=h.id AND hp.user_id=a AND NOT hp.left_table;
   IF NOT FOUND THEN RAISE EXCEPTION 'API_ACTION_NOT_SEATED_PLAYING';END IF;
   IF public.rf_domino_has_legal_v11(tiles,h.open_left,h.open_right,pg_catalog.jsonb_array_length(h.board)=0) THEN
     r:=pg_catalog.jsonb_build_object('state','blocked','reason','legal_tile_available');
   ELSE
     BEGIN
       -- This is the exact tested candidate call; never send an amount or recipient.
       PERFORM public.rf_domino_pass_internal_v11(h.id,a,false);
       SELECT max(id) INTO move_key FROM public.rf_domino_moves
       WHERE hand_id=h.id AND id>last_move AND user_id=a AND action='PASS';
       IF move_key IS NULL THEN RAISE EXCEPTION 'API_ACTION_NO_MATCHING_MOVE';END IF;
       r:=pg_catalog.jsonb_build_object('state','passed','move_id',move_key);
     EXCEPTION WHEN raise_exception THEN
       IF sqlerrm NOT IN ('DUAL_DIAMONDS_UNAVAILABLE','DUAL_NO_CUSTODY_OR_FC') THEN RAISE;END IF;
       -- The subtransaction rolls back any first-leg, trigger, move or turn effects.
       r:=pg_catalog.jsonb_build_object('state','blocked','reason','pass_funds_or_custody_unavailable');
     END;
   END IF;
 END IF;
 r:=r||pg_catalog.jsonb_build_object('exact_table_id',q.table_id,'match_id',q.match_id,'hand_id',p_hand,
    'action',p_action,'action_request',p_action_request);
 INSERT INTO dfc_private.fixture_api_action_receipt VALUES(a,p_action_request,p_request,p_action,p_hand,p_after,q.match_id,q.table_id,r);
 RETURN r;
END $action$;
REVOKE ALL ON FUNCTION public.fixture_api_points_action(uuid,text,uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_api_points_action(uuid,text,uuid,bigint,bigint) TO dfc_fixture_points_client;
