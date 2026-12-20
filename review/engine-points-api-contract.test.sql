-- Exact backend tests, role-restricted fake subjects. Called in rollback-only scope.
SET LOCAL ROLE dfc_fixture_points_client;
SELECT set_config('fixture.synthetic_actor','51000000-0000-0000-0000-000000000001',true);
DO $test$
BEGIN
 IF public.fixture_api_points_quote('51000000-0000-0000-0000-000000000010',51)->>'state'<>'not_available' THEN RAISE EXCEPTION 'fixture gate default not off';END IF;
END $test$;
RESET ROLE;
UPDATE dfc_private.fixture_api_gate SET enabled=true;
SET LOCAL ROLE dfc_fixture_points_client;
DO $test$
DECLARE c uuid:='51000000-0000-0000-0000-000000000010'; q jsonb;
BEGIN
 IF public.fixture_api_points_quote(c,52)->>'state'<>'not_available' THEN RAISE EXCEPTION 'decoy quote unexpectedly available';END IF;
 q:=public.fixture_api_points_quote(c,51);
 IF (q->>'revision')::int<>1 OR q#>>'{quote,mode}'<>'both' OR
    (q#>>'{quote,diamond_pass_fee}')::numeric<>2.5 OR (q#>>'{confirmed_pots,diamonds}')::numeric<>0 THEN RAISE EXCEPTION 'authoritative snapshot wrong: %',q;END IF;
 PERFORM set_config('fixture.q_token',q->>'quote_token',true);
END $test$;
SELECT set_config('fixture.synthetic_actor','51000000-0000-0000-0000-000000000002',true);
DO $test$
BEGIN
 BEGIN
  PERFORM public.fixture_api_points_join(current_setting('fixture.q_token')::uuid,'51000000-0000-0000-0000-000000000022',1,4);
  RAISE EXCEPTION 'foreign token worked';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_QUOTE_NOT_OWNED' THEN RAISE;END IF;END;
END $test$;
RESET ROLE;
UPDATE dfc_private.fixture_api_policy SET revision=2 WHERE table_id=51;
SET LOCAL ROLE dfc_fixture_points_client;
SELECT set_config('fixture.synthetic_actor','51000000-0000-0000-0000-000000000001',true);
DO $test$
DECLARE c uuid:='51000000-0000-0000-0000-000000000010'; q jsonb; r jsonb;
BEGIN
 BEGIN
  PERFORM public.fixture_api_points_join(current_setting('fixture.q_token')::uuid,'51000000-0000-0000-0000-000000000021',1,4);
  RAISE EXCEPTION 'stale quote worked';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_QUOTE_REVISION_CHANGED' THEN RAISE;END IF;END;
 q:=public.fixture_api_points_quote(c,51);
 PERFORM set_config('fixture.q_token',q->>'quote_token',true);
 r:=public.fixture_api_points_join((q->>'quote_token')::uuid,'51000000-0000-0000-0000-000000000021',1,4);
 IF r->>'state'<>'waiting' OR (r->>'revision')::int<>2 THEN RAISE EXCEPTION 'real candidate admission not recorded: %',r;END IF;
 PERFORM set_config('fixture.q_receipt',r::text,true);
END $test$;
SELECT set_config('fixture.synthetic_actor','51000000-0000-0000-0000-000000000002',true);
DO $test$
DECLARE c uuid:='51000000-0000-0000-0000-000000000010'; q jsonb; r jsonb;
BEGIN
 q:=public.fixture_api_points_quote(c,51);
 IF (q#>>'{confirmed_pots,fc}')::numeric<>0.5 OR (q#>>'{confirmed_pots,diamonds}')::numeric<>5 THEN
  RAISE EXCEPTION 'app pots must reflect actual MATCH reservations and not pass float: %',q;END IF;
 r:=public.fixture_api_points_join((q->>'quote_token')::uuid,'51000000-0000-0000-0000-000000000022',1,4);
 IF r->>'state'<>'playing' THEN RAISE EXCEPTION 'candidate second real admission did not start match: %',r;END IF;
END $test$;
RESET ROLE;
DO $test$
DECLARE hand_key bigint; boundary bigint; reply jsonb; pass_reply jsonb; a uuid:='51000000-0000-0000-0000-000000000001'; b uuid:='51000000-0000-0000-0000-000000000002';
BEGIN
 SELECT id INTO STRICT hand_key FROM public.rf_domino_hands WHERE table_id=51 AND status='shuffling';
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=hand_key;
 PERFORM public.rf_domino_finish_shuffle_v012h(hand_key);
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=hand_key;
 PERFORM public.rf_domino_progress_v012h(51);
 UPDATE public.rf_domino_hands SET turn_user_id=a WHERE id=hand_key;
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=a THEN '[[5,6],[1,6]]'::jsonb ELSE '[[3,4],[2,3]]'::jsonb END WHERE hand_id=hand_key;
 IF current_setting('fixture.verify_points_presence',true)='on' THEN
   PERFORM dfc_private.fixture_assert_points_presence(51,hand_key,a,b);
 END IF;
 IF current_setting('fixture.verify_api_actions',true)='on' THEN
   -- Running case must not authorize manual refunds or unsafe match cancellation.
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
   reply:=public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','cancel','51000000-0000-0000-0000-000000000041',NULL,NULL);
   IF reply->>'reason'<>'cancel_not_implemented' THEN RAISE EXCEPTION 'unsafe cancellation entered engine';END IF;
   reply:=public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','exit','51000000-0000-0000-0000-000000000042',NULL,NULL);
   IF reply->>'reason'<>'wait_until_match_settles' THEN RAISE EXCEPTION 'running match exited early';END IF;
   PERFORM set_config('fixture.synthetic_actor',a::text,true);
   reply:=public.fixture_api_points_action('51000000-0000-0000-0000-000000000021','pass','51000000-0000-0000-0000-000000000043',hand_key,0);
   IF reply->>'reason'<>'legal_tile_available' THEN RAISE EXCEPTION 'empty board pass was charged';END IF;
 END IF;
 PERFORM public.rf_domino_play_internal_v11(hand_key,a,0,'right',false);
 IF current_setting('fixture.verify_api_actions',true)='on' THEN
   SELECT max(id) INTO STRICT boundary FROM public.rf_domino_moves WHERE hand_id=hand_key;
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
   BEGIN
     PERFORM public.fixture_api_points_action('51000000-0000-0000-0000-000000000021','pass','51000000-0000-0000-0000-000000000044',hand_key,boundary);
     RAISE EXCEPTION 'foreign admission used';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_ACTION_ADMISSION_NOT_OWNED' THEN RAISE;END IF;END;
   BEGIN
     PERFORM public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','pass','51000000-0000-0000-0000-000000000045',hand_key,0);
     RAISE EXCEPTION 'stale boundary used';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_ACTION_TURN_STALE' THEN RAISE;END IF;END;
   BEGIN
     UPDATE public.dfc_z16_table_diamond_wallet SET balance=1 WHERE table_id=51 AND user_id=b;
     reply:=public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','pass','51000000-0000-0000-0000-000000000046',hand_key,boundary);
     IF reply->>'reason'<>'pass_funds_or_custody_unavailable' OR
        (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=51 AND user_id=b)<>1 OR
        (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=51 AND user_id=b)<>1 OR
        (SELECT turn_user_id FROM public.rf_domino_hands WHERE id=hand_key) IS DISTINCT FROM b OR
        EXISTS(SELECT FROM public.rf_domino_moves WHERE hand_id=hand_key AND action='PASS')
     THEN RAISE EXCEPTION 'failed pass changed first currency, move, or turn';END IF;
     RAISE SQLSTATE 'P3170';
   EXCEPTION WHEN SQLSTATE 'P3170' THEN NULL; END;
   UPDATE dfc_private.fixture_points_gate SET enabled=false;
   BEGIN
     PERFORM public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','pass','51000000-0000-0000-0000-000000000049',hand_key,boundary);
     RAISE EXCEPTION 'disabled candidate fell through to legacy';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_ACTION_GATE_DISABLED' THEN RAISE;END IF;END;
   UPDATE dfc_private.fixture_points_gate SET enabled=true;
   pass_reply:=public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','pass','51000000-0000-0000-0000-000000000047',hand_key,boundary);
   IF pass_reply->>'state'<>'passed' OR 
      public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','pass','51000000-0000-0000-0000-000000000047',hand_key,boundary) IS DISTINCT FROM pass_reply OR
      (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=hand_key AND action='PASS' AND amount=0.325)<>1 OR
      (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=51 AND user_id=b)<>1.5 OR
      (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=51 AND user_id=a)<>6.5
   THEN RAISE EXCEPTION 'legal dual pass or immutable action receipt wrong';END IF;
   BEGIN
    PERFORM public.fixture_api_points_action('51000000-0000-0000-0000-000000000022','pass','51000000-0000-0000-0000-000000000047',hand_key,0);
    RAISE EXCEPTION 'changed action replay allowed';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_ACTION_REPLAY_CONFLICT' THEN RAISE;END IF;END;
 ELSE
   PERFORM public.rf_domino_pass_internal_v11(hand_key,b,false);
 END IF;
 PERFORM public.rf_domino_play_internal_v11(hand_key,a,0,'right',false);
 IF current_setting('fixture.verify_api_actions',true)='on' THEN
   PERFORM set_config('fixture.synthetic_actor',a::text,true);
   reply:=public.fixture_api_points_action('51000000-0000-0000-0000-000000000021','exit','51000000-0000-0000-0000-000000000048',NULL,NULL);
   IF reply->>'state'<>'left' OR public.fixture_api_points_action('51000000-0000-0000-0000-000000000021','exit','51000000-0000-0000-0000-000000000048',NULL,NULL) IS DISTINCT FROM reply
   OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=51 AND user_id=a)
   OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>19.825 OR
      (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a)<>22.520
   THEN RAISE EXCEPTION 'settled awarded exit failed or refunded twice';END IF;
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
 END IF;
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id='51000000-0000-0000-0000-000000000011' AND state='settled') THEN RAISE EXCEPTION 'real match did not close';END IF;
END $test$;
UPDATE dfc_private.fixture_api_gate SET enabled=false;
UPDATE dfc_private.fixture_api_quote SET expires_at=clock_timestamp()-interval '1 second';
SET LOCAL ROLE dfc_fixture_points_client;
DO $test$
BEGIN
 IF public.fixture_api_points_receipt('51000000-0000-0000-0000-000000000021')->>'state'<>'not_found' THEN RAISE EXCEPTION 'foreign archived receipt disclosed';END IF;
END $test$;
SELECT set_config('fixture.synthetic_actor','51000000-0000-0000-0000-000000000001',true);
DO $test$
DECLARE request_key uuid:='51000000-0000-0000-0000-000000000021'; r jsonb;
BEGIN
 r:=public.fixture_api_points_receipt(request_key);
 IF r IS DISTINCT FROM current_setting('fixture.q_receipt')::jsonb OR
    public.fixture_api_points_join(current_setting('fixture.q_token')::uuid,request_key,1,4) IS DISTINCT FROM r
 THEN RAISE EXCEPTION 'receipt changed after actual closure and quote expiry';END IF;
 BEGIN
  PERFORM public.fixture_api_points_join(current_setting('fixture.q_token')::uuid,request_key,2,4);RAISE EXCEPTION 'archive changed request accepted';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'API_REQUEST_CONFLICT' THEN RAISE;END IF;END;
END $test$;
RESET ROLE;
DO $test$
BEGIN
 IF (SELECT count(*) FROM dfc_private.fixture_api_receipt)<>2 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=52) THEN
  RAISE EXCEPTION 'receipt replay changed occupancy or made duplicate';END IF;
END $test$;
