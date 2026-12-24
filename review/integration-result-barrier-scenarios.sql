\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE a uuid:='80000000-0000-0000-0000-000000000001';b uuid:='80000000-0000-0000-0000-000000000002';c uuid:='80000000-0000-0000-0000-000000000003';tb bigint; h bigint; t0 timestamptz; result jsonb;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'800001'),(b,'800002'),(c,'800003');
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(104,'Result timing fixture','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(104,1) RETURNING id INTO tb;
 t0:=clock_timestamp()-interval '9 seconds';
 INSERT INTO public.rf_domino_hands(table_id,status,settled_at,winner_reason) VALUES(tb,'settled',t0,'ULTIMA_FICHA') RETURNING id INTO h;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(h,a,1),(h,b,2);
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,last_seen_at) VALUES(tb,a,1,clock_timestamp()),(tb,b,2,clock_timestamp());
 PERFORM set_config('fixture.uid',a::text,true);
 result:=public.rf_domino_try_start_v189(tb);
 IF result->>'status' IS DISTINCT FROM 'celebration_pending' THEN RAISE EXCEPTION 'Actual dealer bypassed result barrier: %',result;END IF;
 IF NOT dfc_private.domino_result_waiting_candidate(h,t0+interval '7 seconds') OR NOT dfc_private.domino_result_waiting_candidate(h,t0+interval '24 seconds') OR dfc_private.domino_result_waiting_candidate(h,t0+interval '25 seconds') THEN RAISE EXCEPTION 'Legacy fallback window wrong';END IF;
 PERFORM set_config('fixture.uid',c::text,true);
 IF public.dfc_acknowledge_domino_result(tb,h) THEN RAISE EXCEPTION 'Spectator acknowledged a hand';END IF;
 PERFORM set_config('fixture.uid',a::text,true);
 IF NOT public.dfc_acknowledge_domino_result(tb,h) OR NOT dfc_private.domino_result_waiting_candidate(h,clock_timestamp()) THEN RAISE EXCEPTION 'Single player must not release other player';END IF;
 RAISE NOTICE 'PASS actual dealer blocks premature shuffle; spectator cannot acknowledge; legacy fallback preserved';
END $$;
-- Spy only at the dealer boundary: proves last valid acknowledgement dispatches immediately.
CREATE TABLE public.fixture_dealer_dispatch(table_id bigint);
CREATE OR REPLACE FUNCTION public.rf_domino_try_start_v189(p_table_id bigint) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN INSERT INTO public.fixture_dealer_dispatch VALUES(p_table_id);RETURN jsonb_build_object('started',true);END $$;
DO $$
DECLARE a uuid:='80000000-0000-0000-0000-000000000001';b uuid:='80000000-0000-0000-0000-000000000002';tb bigint;h bigint;n bigint;t0 timestamptz; accepted boolean; pending boolean; dispatched int; t uuid:='81000000-0000-0000-0000-000000000001';
BEGIN
 SELECT table_id INTO STRICT tb FROM public.rf_domino_seats WHERE user_id=a;
 SELECT id,settled_at INTO STRICT h,t0 FROM public.rf_domino_hands WHERE table_id=tb;
 PERFORM set_config('fixture.uid',b::text,true);
 accepted:=public.dfc_acknowledge_domino_result(tb,h);
 pending:=dfc_private.domino_result_waiting_candidate(h,clock_timestamp());
 SELECT count(*) INTO dispatched FROM public.fixture_dealer_dispatch;
 IF NOT accepted OR pending OR dispatched<>1 THEN RAISE EXCEPTION 'Final verified acknowledgement did not dispatch (accepted %, pending %, dispatched %)',accepted,pending,dispatched;END IF;
 INSERT INTO public.rf_domino_hands(table_id,status) VALUES(tb,'shuffling') RETURNING id INTO n;
 IF public.dfc_acknowledge_domino_result(tb,h) THEN RAISE EXCEPTION 'Stale acknowledgement accepted';END IF;
 UPDATE public.rf_domino_hands SET status='settled',settled_at=clock_timestamp(),winner_reason='TRANQUE_MENOS_PUNTOS' WHERE id=n;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(n,a,1),(n,b,2);
 IF public.dfc_acknowledge_domino_result(tb,n) THEN RAISE EXCEPTION 'Premature acknowledgement accepted';END IF;
 INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode) VALUES(a,tb,true),(b,tb,true);
 SELECT settled_at INTO t0 FROM public.rf_domino_hands WHERE id=n;
 IF NOT dfc_private.domino_result_waiting_candidate(n,t0+interval '17 seconds') OR dfc_private.domino_result_waiting_candidate(n,t0+interval '18 seconds') THEN RAISE EXCEPTION 'Auto-only table stalled or skipped presentation';END IF;
 -- Tournament old clients retain 30 seconds; the real acknowledgement barrier can finish earlier.
 DELETE FROM public.dfc_z11_seat_control WHERE table_id=tb;
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places)
 VALUES(t,'Timing tournament','gold_blue',now()+interval '1 day',now(),100,1,10,1);
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id) VALUES(t,1,tb);
 IF NOT dfc_private.domino_result_waiting_candidate(n,t0+interval '29 seconds') OR dfc_private.domino_result_waiting_candidate(n,t0+interval '30 seconds') THEN RAISE EXCEPTION 'Tournament fallback wrong';END IF;
 RAISE NOTICE 'PASS immediate last-ack dispatch; old hand and early-ack rejection; automated seats and tournament fallback';
END $$;
ROLLBACK;
