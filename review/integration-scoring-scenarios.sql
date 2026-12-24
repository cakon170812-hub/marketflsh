\set ON_ERROR_STOP on
BEGIN;
-- Real trigger definitions recreated in the synthetic fixture (not production).
CREATE TRIGGER aaa_dfc_cup_standard_hand AFTER UPDATE OF status ON public.rf_domino_hands FOR EACH ROW
 WHEN(NEW.status='settled' AND OLD.status IS DISTINCT FROM NEW.status) EXECUTE FUNCTION dfc_private.cup_credit_standard_hand();
CREATE TRIGGER dfc_tournament_copa_pass_review AFTER INSERT ON public.rf_domino_moves FOR EACH ROW
 WHEN(NEW.action IN ('PASS','AUTO_PASS','BOT_PASS')) EXECUTE FUNCTION dfc_private.record_tournament_copa_pass_review();
DO $$
DECLARE a uuid:='20000000-0000-0000-0000-000000000001';b uuid:='20000000-0000-0000-0000-000000000002';
 c uuid:='20000000-0000-0000-0000-000000000003';d uuid:='20000000-0000-0000-0000-000000000004';
 t uuid:='30000000-0000-0000-0000-000000000001'; ht bigint; hf bigint; hc bigint; hn bigint; tb bigint; normal_tb bigint;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c),(d);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'200001'),(b,'200002'),(c,'200003'),(d,'200004');
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(101,'Fixture scoring','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(101,1) RETURNING id INTO tb;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(101,2) RETURNING id INTO normal_tb;
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,max_players)
 VALUES(t,'Scores','gold_blue',now()+interval '1 day',now(),100,1,10,1,4);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining)
 SELECT t,x,now(),'playing',100 FROM unnest(ARRAY[a,b,c,d]) x;
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(t,tb,1);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t);
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) VALUES(t,5,1,a);
 INSERT INTO public.rf_domino_hands(table_id,status,board,last_play_user_id,turn_user_id) VALUES(tb,'playing','[{"a":6,"b":6}]',a,b) RETURNING id INTO ht;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(ht,a,1,'[]'),(ht,b,2,'[[1,2]]'),(ht,c,3,'[[2,2]]'),(ht,d,4,'[[1,2]]');
 -- Updating the admin amount does not alter an already-dealt hand.
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) VALUES(t,11,1,a);
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(ht,b,'PASS');
 UPDATE public.rf_domino_hands SET consecutive_passes=1,turn_user_id=c WHERE id=ht;
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(ht,c,'AUTO_PASS');
 UPDATE public.rf_domino_hands SET consecutive_passes=2,turn_user_id=d WHERE id=ht;
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(ht,d,'BOT_PASS');
 UPDATE public.rf_domino_hands SET consecutive_passes=3,turn_user_id=a WHERE id=ht;
 UPDATE public.rf_domino_hands SET status='settled',winner_user_id=a,winner_reason='CAPICUA' WHERE id=ht;
 UPDATE public.rf_domino_hands SET status='settled' WHERE id=ht;
 IF (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=a) IS DISTINCT FROM 115
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=c) IS DISTINCT FROM 35
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=b) IS DISTINCT FROM -5
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=d) IS DISTINCT FROM -5
 THEN RAISE EXCEPTION 'Wrong hand score or partner/bonus'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.cup_score_events WHERE source_id=ht::text) THEN RAISE EXCEPTION 'Duplicate personal credit'; END IF;
 RAISE NOTICE 'PASS live hand triggers, frozen pass cost, signed pass, 30 bonuses, team points';
 UPDATE public.dfc_z37_tournaments SET state='settlement_pending' WHERE id=t;
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id,turn_user_id) VALUES(tb,'playing',b,a) RETURNING id INTO hf;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(hf,a,1,'[[3,4]]'),(hf,b,2,'[]');
 INSERT INTO dfc_private.tournament_free_hand_review(tournament_id,place,hand_id,entrants) VALUES(t,2,hf,ARRAY[a,b]);
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(hf,a,'PASS');
 UPDATE public.rf_domino_hands SET status='settled',winner_user_id=b,winner_reason='ULTIMA_FICHA' WHERE id=hf;
 IF (SELECT net_points FROM dfc_private.tournament_free_hand_signed_candidate(hf) WHERE user_id=a) IS DISTINCT FROM -11
 OR (SELECT net_points FROM dfc_private.tournament_free_hand_signed_candidate(hf) WHERE user_id=b) IS DISTINCT FROM 18
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=a) IS DISTINCT FROM 104
 OR (SELECT net_points FROM dfc_private.tournament_copa_net_candidate(t) WHERE user_id=b) IS DISTINCT FROM 13
 THEN RAISE EXCEPTION 'Wrong free hand score'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.cup_score_events WHERE source_id=hf::text) THEN RAISE EXCEPTION 'Duplicate personal free hand credit'; END IF;
 RAISE NOTICE 'PASS free hand signed score and tournament accumulation';
 -- Champion tie uses the separate finals table; the marker must survive clearing hand_id.
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t;
 INSERT INTO public.rf_domino_hands(table_id,status,last_play_user_id,turn_user_id) VALUES(tb,'playing',a,b) RETURNING id INTO hc;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(hc,a,1,'[]'),(hc,b,2,'[[2,3]]');
 INSERT INTO dfc_private.tournament_finals(tournament_id,hand_id,place_in_play) VALUES(t,hc,1);
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(hc,b,'PASS');
 UPDATE public.rf_domino_hands SET status='settled',winner_user_id=a,winner_reason='ULTIMA_FICHA' WHERE id=hc;
 UPDATE dfc_private.tournament_finals SET hand_id=null WHERE tournament_id=t;
 IF (SELECT net_points FROM dfc_private.tournament_free_hand_signed_candidate(hc) WHERE user_id=a) IS DISTINCT FROM 16
 OR (SELECT net_points FROM dfc_private.tournament_free_hand_signed_candidate(hc) WHERE user_id=b) IS DISTINCT FROM -11
 THEN RAISE EXCEPTION 'Champion free hand classification lost'; END IF;
 RAISE NOTICE 'PASS champion free hand preserves signed history after clearing active hand';

 INSERT INTO public.rf_domino_hands(table_id,status) VALUES(normal_tb,'playing') RETURNING id INTO hn;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(hn,a,1,'[]'),(hn,b,2,'[[3,4]]');
 UPDATE public.rf_domino_hands SET status='settled',winner_user_id=a,winner_reason='ULTIMA_FICHA' WHERE id=hn;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_score_events WHERE source_id=hn::text AND user_id=a AND points=7 AND game_mode='normal') THEN RAISE EXCEPTION 'Legacy standard scoring regression'; END IF;
 RAISE NOTICE 'PASS legacy normal hand still credits personal Copa';
END $$;
ROLLBACK;
