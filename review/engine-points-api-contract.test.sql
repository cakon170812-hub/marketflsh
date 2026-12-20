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
DECLARE hand_key bigint; a uuid:='51000000-0000-0000-0000-000000000001'; b uuid:='51000000-0000-0000-0000-000000000002';
BEGIN
 SELECT id INTO STRICT hand_key FROM public.rf_domino_hands WHERE table_id=51 AND status='shuffling';
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=hand_key;
 PERFORM public.rf_domino_finish_shuffle_v012h(hand_key);
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=hand_key;
 PERFORM public.rf_domino_progress_v012h(51);
 UPDATE public.rf_domino_hands SET turn_user_id=a WHERE id=hand_key;
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=a THEN '[[5,6],[1,6]]'::jsonb ELSE '[[3,4],[2,3]]'::jsonb END WHERE hand_id=hand_key;
 PERFORM public.rf_domino_play_internal_v11(hand_key,a,0,'right',false);
 PERFORM public.rf_domino_pass_internal_v11(hand_key,b,false);
 PERFORM public.rf_domino_play_internal_v11(hand_key,a,0,'right',false);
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
