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
GRANT EXECUTE ON FUNCTION public.dfc_z29_request_leave(bigint) TO dfc_fixture_points_client;
DO $seed$
DECLARE a uuid:='61000000-0000-0000-0000-000000000001'; b uuid:='61000000-0000-0000-0000-000000000002';
 cfg uuid:='61000000-0000-0000-0000-000000000010'; h bigint;
 q jsonb:='{"players":2,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual","candidate_fc_pass_fee":0.325,"diamond_pass_fee":2.5}';
BEGIN
 PERFORM set_config('fixture.synthetic_actor',a::text,true);
 PERFORM public.fixture_points_join_both(cfg,'61000000-0000-0000-0000-000000000021',61,q,1,4);
 PERFORM set_config('fixture.synthetic_actor',b::text,true);
 PERFORM public.fixture_points_join_both(cfg,'61000000-0000-0000-0000-000000000022',61,q,1,4);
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
