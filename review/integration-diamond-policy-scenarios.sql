\set ON_ERROR_STOP on
BEGIN;
CREATE TRIGGER dfc012x_vip_after_move AFTER INSERT ON public.rf_domino_moves FOR EACH ROW EXECUTE FUNCTION public.rf_domino_012x_vip_moves();
CREATE TRIGGER dfc_z39_tournament_diamond_pass AFTER INSERT ON public.rf_domino_moves FOR EACH ROW
 WHEN(NEW.action IN('PASS','AUTO_PASS','BOT_PASS')) EXECUTE FUNCTION dfc_private.charge_tournament_diamond_pass();
CREATE TRIGGER dfc_tournament_copa_pass_review AFTER INSERT ON public.rf_domino_moves FOR EACH ROW
 WHEN(NEW.action IN('PASS','AUTO_PASS','BOT_PASS')) EXECUTE FUNCTION dfc_private.record_tournament_copa_pass_review();
DO $$
DECLARE a uuid:='90000000-0000-0000-0000-000000000001';b uuid:='90000000-0000-0000-0000-000000000002';c uuid:='90000000-0000-0000-0000-000000000003';
 t uuid:='91000000-0000-0000-0000-000000000001';pc uuid:='92000000-0000-0000-0000-000000000001';
 tb bigint; pt bigint; tt bigint; h bigint; h2 bigint; h3 bigint; m bigint; payload jsonb; denied boolean:=false;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'900001'),(b,'900002'),(c,'900003');
 INSERT INTO public.dfc_z15_admin_diamond_vault(id,balance) VALUES(1,0);
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(105,'Ordinary','paid_pass'),(106,'Points engine','normal'),(30000,'Tournament engine','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(105,1) RETURNING id INTO tb;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(106,1) RETURNING id INTO pt;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(30000,1) RETURNING id INTO tt;
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no) VALUES(tb,a,1),(tb,b,2);
 INSERT INTO public.dfc_z16_table_diamond_wallet(seat_id,user_id,table_id,balance) SELECT id,user_id,table_id,10 FROM public.rf_domino_seats WHERE table_id=tb;
 PERFORM set_config('fixture.uid',c::text,true);PERFORM set_config('fixture.admin','false',true);
 BEGIN PERFORM public.dfc_web_admin_diamond_pass_set_candidate('normal','105',false); EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Non-admin edited diamond policy';END IF;
 PERFORM set_config('fixture.uid',a::text,true);PERFORM set_config('fixture.admin','true',true);
 PERFORM public.dfc_web_admin_diamond_pass_set_candidate('normal','105',false);
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id) VALUES(tb,'playing',a) RETURNING id INTO h;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,a,1,'[[1,2]]'),(h,b,2,'[[2,3]]');
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h,a,'PLAY'),(h,b,'PASS');
 PERFORM public.dfc_web_admin_diamond_pass_set_candidate('normal','105',true);
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h,b,'AUTO_PASS');
 IF dfc_private.diamond_pass_enabled_for_hand_candidate(h) OR EXISTS(SELECT 1 FROM public.dfc_diamond_moves_z9) THEN RAISE EXCEPTION 'Disabled hand was charged after toggle';END IF;
 UPDATE public.rf_domino_hands SET status='settled',settled_at=now() WHERE id=h;
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id) VALUES(tb,'playing',a) RETURNING id INTO h2;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h2,a,1,'[[1,2]]'),(h2,b,2,'[[2,3]]');
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h2,a,'PLAY'),(h2,b,'BOT_PASS');
 IF (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE user_id=a) IS DISTINCT FROM 10.990
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE user_id=b) IS DISTINCT FROM 9
 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1) IS DISTINCT FROM 0.010
 OR (dfc_private.diamond_hand_imports_candidate(h2)->0->>'debited')::numeric IS DISTINCT FROM 1
 THEN RAISE EXCEPTION 'Enabled table ledger does not reconcile';END IF;
 -- Spectator receives only public transfer details, not tiles or wallet rows.
 PERFORM set_config('fixture.uid',c::text,true);
 payload:=public.dfc_domino_styled_state(tb,true);
 IF payload->'hand'->'my_tiles' IS DISTINCT FROM '[]'::jsonb OR (payload->'diamond_imports'->0->>'points')::numeric IS DISTINCT FROM 0.99
 THEN RAISE EXCEPTION 'Spectator did not see confirmed diamond import or could see hidden tiles';END IF;
 PERFORM set_config('fixture.uid',a::text,true);
 PERFORM public.dfc_web_admin_diamond_pass_set_candidate('engine',tb::text,false);
 UPDATE public.rf_domino_hands SET status='settled',settled_at=now() WHERE id=h2;
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id) VALUES(tb,'playing',a) RETURNING id INTO h3;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h3,a,1,'[]'),(h3,b,2,'[[2,3]]');
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h3,a,'PLAY'),(h3,b,'PASS');
 IF dfc_private.diamond_pass_enabled_for_hand_candidate(h3)
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE user_id=a) IS DISTINCT FROM 11.010
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE user_id=b) IS DISTINCT FROM 9
 THEN RAISE EXCEPTION 'Engine override incorrectly disabled the last-tile award or charged a pass';END IF;
 RAISE NOTICE 'PASS admin-only switch, per-hand snapshot, seat-level diamond conservation, viewer imports and last-tile reward';

 INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct) VALUES(pc,'Points policy',2,200,0,0,0);
 INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,engine_table_id,state)
 VALUES(pc,2,200,0,0,0,pt,'playing');
 PERFORM public.dfc_web_admin_diamond_pass_set_candidate('points',pc::text,false);
 INSERT INTO public.rf_domino_hands(table_id,status) VALUES(pt,'playing') RETURNING id INTO h;
 IF dfc_private.diamond_pass_enabled_for_hand_candidate(h) THEN RAISE EXCEPTION 'Points mode did not inherit own policy';END IF;
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places)
 VALUES(t,'Tournament policy','gold_blue',now()+interval '1 day',now(),100,2,10,1);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining) VALUES(t,a,now(),'playing',100),(t,b,now(),'playing',100);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(t,tt,1);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t);
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) VALUES(t,5,1,a);
 PERFORM public.dfc_web_admin_diamond_pass_set_candidate('tournament',t::text,false);
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id) VALUES(tt,'playing',a) RETURNING id INTO h;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(h,a,1),(h,b,2);
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h,b,'PASS');
 IF (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=t AND user_id=b) IS DISTINCT FROM 100
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=b) IS DISTINCT FROM -5
 THEN RAISE EXCEPTION 'Tournament switch changed Copa points or charged diamonds';END IF;
 UPDATE public.rf_domino_hands SET status='settled',settled_at=now() WHERE id=h;
 PERFORM public.dfc_web_admin_diamond_pass_set_candidate('tournament',t::text,true);
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id) VALUES(tt,'playing',a) RETURNING id INTO h2;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(h2,a,1),(h2,b,2);
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h2,b,'BOT_PASS');
 IF (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=t AND user_id=b) IS DISTINCT FROM 98
 OR (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=t AND user_id=a) IS DISTINCT FROM 102
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=b) IS DISTINCT FROM -10
 OR (dfc_private.diamond_hand_imports_candidate(h2)->0->>'points')::numeric IS DISTINCT FROM 2
 THEN RAISE EXCEPTION 'Tournament enabled charge, score or import wrong';END IF;
 payload:=public.dfc_web_admin_diamond_pass_catalog_candidate();
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(payload) x WHERE x->>'kind'='engine' AND x->>'id'=tb::text AND x->>'enabled'='false')
 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(payload) x WHERE x->>'kind'='points' AND x->>'id'=pc::text AND x->>'enabled'='false')
 THEN RAISE EXCEPTION 'Admin catalog does not include each scope';END IF;
 RAISE NOTICE 'PASS points and tournament policies, signed Copa unaffected, actual tournament diamonds transfer, catalog';
END $$;
ROLLBACK;
