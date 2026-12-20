-- Four synthetic human seats, Unidos / diamonds-only; disposable DB.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
BEGIN;
DO $test$
DECLARE cfg uuid:='62000000-0000-0000-0000-000000000010'; g uuid:='62000000-0000-0000-0000-000000000011'; h bigint;
 actor uuid; a uuid; b uuid; c uuid; d uuid; i integer; r jsonb;
 q jsonb:='{"players":4,"target_points":10,"entry_fc":0,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"candidate_fc_pass_fee":0,"diamond_pass_fee":2.5}';
BEGIN
 INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,commission_pct,min_continue_balance) VALUES(62,'Synthetic Unidos diamonds-only','normal',false,0,0,0);
 INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(62,62,1);
 INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,scoring_mode,enabled)
 VALUES(cfg,'Synthetic Unidos dia',4,10,0,5,0,10,0.125,'unido',true);
 INSERT INTO public.dfc_z37_points_matches(id,config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,scoring_mode)
 VALUES(g,cfg,4,10,0,5,0,10,'waiting',62,0.125,'unido');
 INSERT INTO dfc_private.fixture_points_fee VALUES(g,0,2.5);
 FOR i IN 1..4 LOOP
   actor:=('62000000-0000-0000-0000-'||lpad(i::text,12,'0'))::uuid;
   IF i=1 THEN a:=actor; ELSIF i=2 THEN b:=actor; ELSIF i=3 THEN c:=actor; ELSE d:=actor;END IF;
   INSERT INTO auth.users VALUES(actor);
   INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(actor,lpad((620+i)::text,6,'0'),20);
   INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES(actor,20,100);
   PERFORM set_config('fixture.synthetic_actor',actor::text,true);
   r:=public.fixture_points_join_both(cfg,('62000000-0000-0000-0000-'||lpad((20+i)::text,12,'0'))::uuid,62,q,0,4);
   IF r->>'state' IS DISTINCT FROM (CASE WHEN i=4 THEN 'playing' ELSE 'waiting' END) THEN RAISE EXCEPTION 'wrong four-seat readiness: %',r;END IF;
 END LOOP;
 SELECT id INTO STRICT h FROM public.rf_domino_hands WHERE table_id=62 AND status='shuffling';
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=h;
 PERFORM public.rf_domino_finish_shuffle_v012h(h);
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1 second' WHERE id=h;
 PERFORM public.rf_domino_progress_v012h(62);
 UPDATE public.rf_domino_hands SET turn_user_id=a WHERE id=h AND status='playing';
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=a THEN '[[5,6],[1,6]]'::jsonb WHEN user_id=b THEN '[[3,4]]'::jsonb
  WHEN user_id=c THEN '[[2,3]]'::jsonb ELSE '[[1,2]]'::jsonb END WHERE hand_id=h;
 PERFORM set_config('fixture.synthetic_actor',b::text,true);
 r:=public.dfc_z29_request_leave(62);
 IF r->>'status'<>'automatic_until_hand_ends' OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=b)<>11 OR
    EXISTS(SELECT FROM public.dfc_z37_points_fc_reserves WHERE match_id=g) THEN RAISE EXCEPTION 'diamond departure crossed FC or refunded early'; END IF;
 PERFORM public.rf_domino_play_internal_v11(h,a,0,'right',false);
 PERFORM public.rf_domino_tick_v11(62);
 UPDATE public.rf_domino_hands SET auto_pass_started_at=clock_timestamp()-interval '3 seconds' WHERE id=h AND auto_pass_started_at IS NOT NULL;
 PERFORM public.rf_domino_tick_v11(62);
 PERFORM public.rf_domino_pass_internal_v11(h,c,false);
 PERFORM public.rf_domino_pass_internal_v11(h,d,false);
 PERFORM public.rf_domino_play_internal_v11(h,a,0,'right',false);
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id=g AND state='settled' AND team_a_points=10) OR
    (SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=g AND user_id IN(a,c) AND diamond_principal+diamond_profit=9
     AND fc_principal=0 AND fc_profit=0)<>2 OR
    (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=h AND action IN ('PASS','AUTO_PASS') AND amount=0)<>3 OR
    EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=62 AND user_id=b) OR
    EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=62 AND user_id=b) OR
    (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=62 AND state='active' AND table_balance=0)<>3 OR
    (SELECT balance FROM public.rf_profiles WHERE id=b)<>20 OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=b)<>12.5 OR
    EXISTS(SELECT FROM public.dfc_z31_gift_cards WHERE points_match_id=g)
 THEN RAISE EXCEPTION 'Unidos Diamonds-only partial departure leaked FC or changed partner payout';END IF;
END $test$;
ROLLBACK;
