\set ON_ERROR_STOP on
BEGIN;
-- Synthetic dealer, tick and payout. No real cards, funds or users are used.
-- The candidate ranking, scoring, final receipt and existing dispatcher are real SQL.
CREATE FUNCTION dfc_private.deal_tournament_tiebreak(ev uuid,ids uuid[]) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE tb bigint; h bigint; ord int; link_id uuid; player_row record;
BEGIN
 SELECT coalesce(max(table_no),0)+1 INTO ord FROM public.rf_domino_tables WHERE config_id=102;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(102,ord) RETURNING id INTO tb;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no)
 SELECT ev,tb,coalesce(max(table_no),0)+1 FROM public.dfc_z39_tournament_tables WHERE tournament_id=ev RETURNING id INTO link_id;
 UPDATE public.dfc_z37_tournament_players SET seat_table_id=link_id WHERE tournament_id=ev AND user_id=ANY(ids);
 INSERT INTO public.rf_domino_hands(table_id,status) VALUES(tb,'playing') RETURNING id INTO h;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) SELECT h,id,k::smallint,'[]' FROM unnest(ids) WITH ORDINALITY x(id,k);
 FOR player_row IN SELECT id,k FROM unnest(ids) WITH ORDINALITY x(id,k) LOOP
  UPDATE public.rf_domino_seats SET table_id=tb,seat_no=player_row.k::smallint,state='active' WHERE user_id=player_row.id;
  IF NOT FOUND THEN INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no) VALUES(tb,player_row.id,player_row.k::smallint); END IF;
 END LOOP;
 RETURN h;
END $$;
CREATE FUNCTION public.rf_domino_tick_v11(bigint) RETURNS jsonb LANGUAGE sql AS $$SELECT '{}'::jsonb$$;
CREATE FUNCTION public.rf_domino_return_seat_v11(s uuid,why text) RETURNS void LANGUAGE sql AS $$DELETE FROM public.rf_domino_seats WHERE id=s$$;
CREATE OR REPLACE FUNCTION dfc_private.settle_tournament_prizes(p_tournament uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM dfc_private.apply_tournament_copa_ranking_review(p_tournament);
 UPDATE public.dfc_z37_tournaments SET state='settled' WHERE id=p_tournament;
END $$;
CREATE TRIGGER aaa_dfc_cup_standard_hand AFTER UPDATE OF status ON public.rf_domino_hands FOR EACH ROW
 WHEN(NEW.status='settled' AND OLD.status IS DISTINCT FROM NEW.status) EXECUTE FUNCTION dfc_private.cup_credit_standard_hand();
CREATE TRIGGER dfc_tournament_copa_pass_review AFTER INSERT ON public.rf_domino_moves FOR EACH ROW
 WHEN(NEW.action IN('PASS','AUTO_PASS','BOT_PASS')) EXECUTE FUNCTION dfc_private.record_tournament_copa_pass_review();
DO $$
DECLARE a uuid:='40000000-0000-0000-0000-000000000001'; b uuid:='40000000-0000-0000-0000-000000000002';
 c uuid:='40000000-0000-0000-0000-000000000003'; d uuid:='40000000-0000-0000-0000-000000000004';
 e uuid:='40000000-0000-0000-0000-000000000005'; f uuid:='40000000-0000-0000-0000-000000000006';
 t1 uuid:='50000000-0000-0000-0000-000000000001';t2 uuid:='50000000-0000-0000-0000-000000000002';
 t3 uuid:='50000000-0000-0000-0000-000000000003'; u uuid; h bigint; tb bigint; i int; payer_row record; hrow record; rejected boolean:=false; payload jsonb; watched_table bigint;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c),(d),(e),(f);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'400001'),(b,'400002'),(c,'400003'),(d,'400004'),(e,'400005'),(f,'400006');
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(102,'Final fixture','normal');
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,max_players)
 SELECT t,'Final fixture','gold_blue',now()+interval '1 day',now(),100,1,10,1,6 FROM unnest(ARRAY[t1,t2,t3]) t;
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id,diamond_elimination_reserve) VALUES(t1,5),(t2,11),(t3,25);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t1),(t2),(t3);
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) SELECT t,5,1,a FROM unnest(ARRAY[t1,t2,t3]) t;
 -- A: highest points but eliminated. B: sole eligible and therefore champion.
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,elimination_order)
 VALUES(t1,a,now(),'eliminated',5,1),(t1,b,now(),'playing',10,NULL),(t1,c,now(),'rebuy_window',0,NULL);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t1;
 IF dfc_private.freeze_tournament_copa_ranking_candidate(t1) THEN RAISE EXCEPTION 'Closed while rebuy pending';END IF;
 UPDATE public.dfc_z37_tournament_players SET status='eliminated',elimination_order=2 WHERE tournament_id=t1 AND user_id=c;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(102,1) RETURNING id INTO tb;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(t1,tb,1);
 INSERT INTO public.rf_domino_hands(table_id,status,settled_at) VALUES(tb,'settled',now()-interval '40 seconds') RETURNING id INTO h;
 INSERT INTO dfc_private.tournament_copa_awards_candidate VALUES(t1,h,a,'hand',h,900),(t1,h,b,'hand',h,400);
 UPDATE public.dfc_z39_tournament_tables SET last_balance_hand_id=h WHERE tournament_id=t1;
 PERFORM dfc_private.advance_tournament_final(t1);
 IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=t1) IS DISTINCT FROM 'settled'
 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=t1 AND user_id=b) IS DISTINCT FROM 1
 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=t1 AND user_id=a) IS DISTINCT FROM 2
 OR (SELECT net_points FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t1 AND user_id=a) IS DISTINCT FROM 900
 THEN RAISE EXCEPTION 'Sole active champion or receipt failed'; END IF;
 PERFORM dfc_private.advance_tournament_final(t1);
 IF (SELECT count(*) FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t1)<>3 THEN RAISE EXCEPTION 'Replayed close duplicated receipts';END IF;
 RAISE NOTICE 'PASS final dispatcher: waits for rebuy, active champion, points order, authoritative receipt';

 -- B: all eliminated in the same hand; equal points and remaining diamonds
 -- between A/B require a free championship hand, C ranks third.
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,elimination_order)
 VALUES(t2,a,now(),'eliminated',5,1),(t2,b,now(),'eliminated',5,2),(t2,c,now(),'eliminated',1,3);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t2;
 INSERT INTO public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,metadata)
 SELECT t2,x,gen_random_uuid(),'diamond_elimination','{"hand_id":999}' FROM unnest(ARRAY[a,b,c]) x;
 PERFORM dfc_private.advance_tournament_final(t2);
 SELECT r.hand_id INTO STRICT h FROM dfc_private.tournament_copa_rank_hand_candidate r JOIN dfc_private.tournament_copa_rank_band_candidate z ON z.id=r.band_id WHERE z.tournament_id=t2;
 UPDATE public.rf_domino_hands SET last_play_user_id=b,turn_user_id=a WHERE id=h;
 INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(h,a,'PASS');
 SELECT table_id INTO STRICT watched_table FROM public.rf_domino_hands WHERE id=h;
 UPDATE public.rf_domino_hands SET board='[{"a":6,"b":5,"secret":"fixture-only"}]' WHERE id=h;
 UPDATE public.rf_domino_hand_players SET tiles='[[6,6]]' WHERE hand_id=h AND user_id=b;
 PERFORM set_config('fixture.uid',a::text,true);
 PERFORM public.rf_domino_resume_v11(watched_table);
 payload:=public.rf_domino_get_state_v160(watched_table);
 IF payload->'tournament'->>'is_tiebreak' IS DISTINCT FROM 'true' OR payload->'hand'->>'me_in_hand' IS DISTINCT FROM 'true'
 OR payload->'hand'->'my_tiles' IS DISTINCT FROM '[]'::jsonb OR payload->'copa_imports'->0->>'points' IS DISTINCT FROM '5'
 THEN RAISE EXCEPTION 'Eliminated free-hand participant could not resume or see own public awards';END IF;
 PERFORM set_config('fixture.uid',c::text,true);
 payload:=public.dfc_tournament_tiebreak_view_review(t2,watched_table);
 IF payload->>'assigned_table' IS NOT NULL OR payload->'board'->0->>'a' IS DISTINCT FROM '6'
 OR (payload->'board'->0) ? 'secret' OR payload ? 'my_tiles' OR payload->'imports'->0->>'points' IS DISTINCT FROM '5'
 THEN RAISE EXCEPTION 'Waiting spectator board privacy or imports failed'; END IF;
 PERFORM set_config('fixture.uid',d::text,true);
 IF public.dfc_tournament_tiebreak_view_review(t2,watched_table) IS NOT NULL THEN RAISE EXCEPTION 'Hidden tournament leaked to outsider'; END IF;
 UPDATE public.dfc_z37_tournaments SET visible=true WHERE id=t2;
 payload:=public.dfc_tournament_tiebreak_view_review(t2,watched_table);
 IF payload->'imports'->0->>'points' IS DISTINCT FROM '5' OR payload->>'assigned_table' IS NOT NULL THEN RAISE EXCEPTION 'Public spectator imports failed';END IF;
 RAISE NOTICE 'PASS free-hand resume, player and spectator point imports, hidden tournament and tile privacy';

 UPDATE public.rf_domino_hand_players SET tiles='[]' WHERE hand_id=h AND user_id=b;
 UPDATE public.rf_domino_hand_players SET tiles='[[1,1]]' WHERE hand_id=h AND user_id=a;
 UPDATE public.rf_domino_hands SET status='settled',winner_user_id=b,winner_reason='ULTIMA_FICHA',settled_at=now()-interval '40 seconds' WHERE id=h;
 FOR i IN 1..12 LOOP PERFORM dfc_private.advance_tournament_final(t2);END LOOP;
 IF (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=t2 AND user_id=b) IS DISTINCT FROM 1
 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=t2 AND user_id=a) IS DISTINCT FROM 2
 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=t2 AND user_id=c) IS DISTINCT FROM 3
 OR (SELECT net_points FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t2 AND user_id=b) IS DISTINCT FROM 7
 OR (SELECT net_points FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t2 AND user_id=a) IS DISTINCT FROM -5
 OR (SELECT diamond_elimination_reserve FROM public.dfc_z37_tournament_funds WHERE tournament_id=t2) IS DISTINCT FROM 6
 THEN RAISE EXCEPTION 'Championship free hand or reserve failed'; END IF;
 RAISE NOTICE 'PASS all eliminated, free champion hand, signed final receipts and reserve preservation';

 -- C: five tied runner-ups split once into stable bands, no one-player table.
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,elimination_order)
 SELECT t3,x,now(),CASE WHEN k=1 THEN 'playing' ELSE 'eliminated' END,CASE WHEN k=1 THEN 10 ELSE 5 END,CASE WHEN k>1 THEN k END
 FROM unnest(ARRAY[a,b,c,d,e,f]) WITH ORDINALITY q(x,k);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t3;
 FOR i IN 1..60 LOOP
  PERFORM dfc_private.advance_tournament_final(t3);
  EXIT WHEN (SELECT state FROM public.dfc_z37_tournaments WHERE id=t3)='settled';
  FOR hrow IN SELECT r.hand_id,r.entrants FROM dfc_private.tournament_copa_rank_hand_candidate r JOIN dfc_private.tournament_copa_rank_band_candidate z ON z.id=r.band_id
    JOIN public.rf_domino_hands h2 ON h2.id=r.hand_id WHERE z.tournament_id=t3 AND h2.status='playing' LOOP
   UPDATE public.rf_domino_hands SET last_play_user_id=hrow.entrants[1],turn_user_id=hrow.entrants[2] WHERE id=hrow.hand_id;
   FOR payer_row IN SELECT id,k FROM unnest(hrow.entrants) WITH ORDINALITY q(id,k) WHERE k>1 LOOP
    INSERT INTO public.rf_domino_moves(hand_id,user_id,action) SELECT hrow.hand_id,payer_row.id,'PASS' FROM generate_series(1,payer_row.k::integer-1);
   END LOOP;
   UPDATE public.rf_domino_hands SET status='settled',winner_user_id=hrow.entrants[1],winner_reason='ULTIMA_FICHA',settled_at=now()-interval '40 seconds' WHERE id=hrow.hand_id;
  END LOOP;
 END LOOP;
 IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=t3) IS DISTINCT FROM 'settled'
 OR (SELECT count(DISTINCT final_position) FROM public.dfc_z37_tournament_players WHERE tournament_id=t3)<>6
 OR (SELECT count(*) FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t3)<>6
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_copa_rank_hand_candidate r JOIN dfc_private.tournament_copa_rank_band_candidate z ON z.id=r.band_id WHERE z.tournament_id=t3 AND cardinality(r.entrants) NOT BETWEEN 2 AND 4)
 THEN RAISE EXCEPTION 'Large tie did not resolve';END IF;
 RAISE NOTICE 'PASS five-player tie, immutable draw, complete placements and receipts';
END $$;
ROLLBACK;
