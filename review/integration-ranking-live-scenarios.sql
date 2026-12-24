\set ON_ERROR_STOP on
BEGIN;
-- Only the unrelated prize reader is stubbed; the ranking and ledger are real.
DO $$ BEGIN
 IF to_regprocedure('dfc_private.tournament_prize_snapshot(uuid)') IS NULL THEN
  EXECUTE 'CREATE FUNCTION dfc_private.tournament_prize_snapshot(uuid) RETURNS jsonb LANGUAGE sql STABLE AS ''SELECT ''''{}''''::jsonb''';
 END IF;
END $$;
DO $$
DECLARE ev uuid:='71000000-0000-0000-0000-000000000001'; a uuid:='72000000-0000-0000-0000-000000000001'; b uuid:='72000000-0000-0000-0000-000000000002';
 c uuid:='72000000-0000-0000-0000-000000000003'; d uuid:='72000000-0000-0000-0000-000000000004'; e uuid:='72000000-0000-0000-0000-000000000005'; f uuid:='72000000-0000-0000-0000-000000000006';
 tb bigint; h bigint; j jsonb; rejected boolean:=false;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c),(d),(e),(f);
 INSERT INTO public.rf_profiles(id,public_id,first_name) VALUES(a,'720001','A'),(b,'720002','B'),(c,'720003','C'),(d,'720004','D'),(e,'720005','E'),(f,'720006','F');
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,max_players,visible)
 VALUES(ev,'Ranking fixture','gold_blue',now()+interval '1 day',now(),100,1,10,1,6,true);
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(ev);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(ev);
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) VALUES(ev,5,1,a);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,elimination_order)
 VALUES(ev,a,now(),'playing',20,NULL),(ev,b,now(),'playing',100,NULL),(ev,c,now(),'playing',20,NULL),(ev,d,now(),'eliminated',0,1),(ev,e,now(),'rebuy_window',0,NULL);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=ev;
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(172,'Rank fixture','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(172,1) RETURNING id INTO tb;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(ev,tb,1);
 INSERT INTO public.rf_domino_hands(table_id,status,settled_at) VALUES(tb,'settled',now()-interval '40 seconds') RETURNING id INTO h;
 INSERT INTO dfc_private.tournament_copa_awards_candidate VALUES(ev,h,a,'hand',h,80),(ev,h,b,'hand',h,70),(ev,h,c,'hand',h,80),(ev,h,d,'hand',h,900),(ev,h,e,'hand',h,1000);
 PERFORM set_config('fixture.uid',a::text,true);
 j:=public.dfc_z39_tournament_ranking_panel(ev,true);
 IF j->'ranking'->0->>'position' IS DISTINCT FROM '1' OR j->'ranking'->1->>'position' IS DISTINCT FROM '1'
 OR j->'ranking'->0->>'points' IS DISTINCT FROM '80' OR j->'ranking'->0->>'tie_pending' IS DISTINCT FROM 'true'
 OR j->'ranking'->2->>'player_name' IS DISTINCT FROM 'B' OR j->'ranking'->2->>'position' IS DISTINCT FROM '3'
 OR j->'ranking'->3->>'player_status' IS DISTINCT FROM 'rebuy_window'
 OR j->'history'->0->>'position' IS NOT NULL OR j->'history'->0->>'points' IS DISTINCT FROM '900'
 THEN RAISE EXCEPTION 'Bad provisional ordering: %',j; END IF;
 IF (SELECT count(*) FROM public.dfc_z39_tournament_leaderboard(ev))<>4 THEN RAISE EXCEPTION 'Legacy response shape failed';END IF;
 PERFORM set_config('fixture.uid',f::text,true);
 j:=public.dfc_z39_tournament_ranking_panel(ev,false);
 IF j->'ranking'->0->>'is_me' IS DISTINCT FROM 'false' OR jsonb_array_length(j->'ranking')<>4 THEN RAISE EXCEPTION 'Spectator ranking missing';END IF;
 UPDATE public.dfc_z37_tournaments SET visible=false WHERE id=ev;
 BEGIN PERFORM public.dfc_z39_tournament_ranking_panel(ev,false); EXCEPTION WHEN insufficient_privilege THEN rejected:=true;END;
 IF NOT rejected THEN RAISE EXCEPTION 'Hidden tournament disclosed';END IF;
 PERFORM set_config('fixture.uid',a::text,true);
 PERFORM public.dfc_z39_tournament_ranking_panel(ev,false);
 -- Freeze a genuine final with A as sole active champion, despite D/E higher points.
 UPDATE public.dfc_z37_tournament_players SET status='eliminated',elimination_order=2 WHERE tournament_id=ev AND user_id=b;
 UPDATE public.dfc_z37_tournament_players SET status='eliminated',elimination_order=3 WHERE tournament_id=ev AND user_id=c;
 UPDATE public.dfc_z37_tournament_players SET status='eliminated',elimination_order=4 WHERE tournament_id=ev AND user_id=e;
 UPDATE public.dfc_z39_tournament_tables SET last_balance_hand_id=h WHERE tournament_id=ev;
 IF NOT dfc_private.freeze_tournament_copa_ranking_candidate(ev) THEN RAISE EXCEPTION 'Freeze failed';END IF;
 PERFORM dfc_private.plan_tournament_copa_placements_candidate(ev);
 j:=public.dfc_z39_tournament_ranking_panel(ev,false);
 IF j->'ranking'->0->>'player_name' IS DISTINCT FROM 'A' OR j->'ranking'->0->>'position' IS DISTINCT FROM '1'
 OR j->'ranking'->0->>'position_final' IS DISTINCT FROM 'true' OR j->'ranking'->1->>'player_name' IS DISTINCT FROM 'E'
 THEN RAISE EXCEPTION 'Frozen rank disagrees with final engine: %',j;END IF;
 RAISE NOTICE 'PASS ranking: points first, exact ties, active eligibility, spectators, hidden access, final freeze';
END $$;
ROLLBACK;
