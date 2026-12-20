-- Fresh synthetic Points board for the two-connection departure race.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
INSERT INTO auth.users VALUES('61000000-0000-0000-0000-000000000001'),('61000000-0000-0000-0000-000000000002');
INSERT INTO public.rf_profiles(id,public_id,balance) VALUES('61000000-0000-0000-0000-000000000001','000611',20),('61000000-0000-0000-0000-000000000002','000612',20);
INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES('61000000-0000-0000-0000-000000000001',20,100),('61000000-0000-0000-0000-000000000002',20,100);
INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,commission_pct,min_continue_balance)
VALUES(61,'Synthetic Points concurrent presence','normal',false,0,0,0);
INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(61,61,1);
INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,scoring_mode,enabled)
VALUES('61000000-0000-0000-0000-000000000010','Synthetic Points concurrent presence',2,10,0.50,5,0,10,0.125,'individual',true);
INSERT INTO public.dfc_z37_points_matches(id,config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,scoring_mode)
VALUES('61000000-0000-0000-0000-000000000011','61000000-0000-0000-0000-000000000010',2,10,0.50,5,0,10,'waiting',61,0.125,'individual');
INSERT INTO dfc_private.fixture_points_fee VALUES('61000000-0000-0000-0000-000000000011',0.325,2.5);
UPDATE dfc_private.fixture_points_gate SET enabled=true;
UPDATE dfc_private.fixture_points_leave_gate SET enabled=true;
UPDATE dfc_private.fixture_api_gate SET enabled=true;
INSERT INTO dfc_private.fixture_api_policy VALUES('61000000-0000-0000-0000-000000000010',61,'61000000-0000-0000-0000-000000000011',1);
GRANT EXECUTE ON FUNCTION public.dfc_z29_request_leave(bigint) TO dfc_fixture_points_client;
DO $seed$
DECLARE a uuid:='61000000-0000-0000-0000-000000000001'; b uuid:='61000000-0000-0000-0000-000000000002';
 cfg uuid:='61000000-0000-0000-0000-000000000010'; h bigint;
 q jsonb:='{"players":2,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual","candidate_fc_pass_fee":0.325,"diamond_pass_fee":2.5}';
BEGIN
 PERFORM set_config('fixture.synthetic_actor',a::text,true);
 q:=public.fixture_api_points_quote(cfg,61);
 PERFORM public.fixture_api_points_join((q->>'quote_token')::uuid,'61000000-0000-0000-0000-000000000021',1,4);
 PERFORM set_config('fixture.synthetic_actor',b::text,true);
 q:=public.fixture_api_points_quote(cfg,61);
 PERFORM public.fixture_api_points_join((q->>'quote_token')::uuid,'61000000-0000-0000-0000-000000000022',1,4);
 SELECT id INTO STRICT h FROM public.rf_domino_hands WHERE table_id=61 AND status='shuffling';
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=h;
 PERFORM public.rf_domino_finish_shuffle_v012h(h);
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=h;
 PERFORM public.rf_domino_progress_v012h(61);
 UPDATE public.rf_domino_hands SET turn_user_id=a WHERE id=h AND status='playing';
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=a THEN '[[5,6],[1,6]]'::jsonb ELSE '[[3,4],[2,3]]'::jsonb END WHERE hand_id=h;
 PERFORM public.rf_domino_play_internal_v11(h,a,0,'right',false);
 PERFORM public.rf_domino_pass_internal_v11(h,b,true);
 IF NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=h AND status='playing' AND turn_user_id=a) THEN
   RAISE EXCEPTION 'not ready for race terminal move';
 END IF;
END $seed$;

UPDATE dfc_private.fixture_api_gate SET enabled=false;
DO $resume$
DECLARE h bigint; b uuid:='61000000-0000-0000-0000-000000000002'; r uuid:='61000000-0000-0000-0000-000000000031';
BEGIN
 SELECT id INTO STRICT h FROM public.rf_domino_hands WHERE table_id=61 AND status='playing';
 PERFORM set_config('fixture.synthetic_actor',b::text,true);
 BEGIN
   IF public.fixture_points_begin_leave('61000000-0000-0000-0000-000000000022',r,h)->>'state'<>'automatic_until_hand_ends' THEN RAISE EXCEPTION 'begin leave';END IF;
   IF public.fixture_points_restore_presence(r)->>'state'<>'cleared_on_return' OR public.fixture_points_reconcile_leave(r)->>'state'<>'cleared_on_return' THEN
      RAISE EXCEPTION 'same-seat resume failed';END IF;
   IF NOT EXISTS(SELECT FROM public.dfc_z29_table_presence WHERE user_id=b AND table_id=61 AND inside_table AND pending_hand_id IS NULL)
      OR EXISTS(SELECT FROM public.dfc_z11_seat_control WHERE user_id=b AND table_id=61 AND auto_mode)
      OR (SELECT table_balance FROM public.rf_domino_seats WHERE user_id=b AND table_id=61)<>0.675
      OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE user_id=b AND table_id=61)<>1.5
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=b)<>11
   THEN RAISE EXCEPTION 'same-seat reopen moved funds or changed controls';END IF;
   RAISE SQLSTATE 'P6191';
 EXCEPTION WHEN SQLSTATE 'P6191' THEN NULL; END;
END $resume$;
