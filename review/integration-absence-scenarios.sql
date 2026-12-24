\set ON_ERROR_STOP on
BEGIN;
-- Account movement is represented by one isolated release row; no real balance is used.
CREATE TEMP TABLE release_log(seat_id uuid PRIMARY KEY);
CREATE FUNCTION public.rf_domino_return_seat_v11(s uuid,why text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN INSERT INTO release_log VALUES(s);DELETE FROM public.rf_domino_seats WHERE id=s;END $$;
CREATE TRIGGER presence_test AFTER UPDATE OF status ON public.rf_domino_hands FOR EACH ROW EXECUTE FUNCTION public.dfc_z29_mark_exit_after_hand();
CREATE TRIGGER points_presence_test AFTER UPDATE OF state ON public.dfc_z37_points_matches FOR EACH ROW WHEN(OLD.state='playing' AND NEW.state='settled') EXECUTE FUNCTION dfc_private.points_mark_auto_departures();
DO $$
DECLARE a uuid:='73100000-0000-0000-0000-000000000001'; b uuid:='73100000-0000-0000-0000-000000000002'; c uuid:='73100000-0000-0000-0000-000000000003'; d uuid:='73100000-0000-0000-0000-000000000004';
 ev uuid:='73200000-0000-0000-0000-000000000001'; pc uuid:='73200000-0000-0000-0000-000000000002'; m uuid;
 normal bigint; tm bigint; pt bigint; hn bigint; ht bigint; hp bigint; sa uuid; rejected boolean:=false;j jsonb;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c),(d);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'731001'),(b,'731002'),(c,'731003'),(d,'731004');
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(173,'Presence fixture','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(173,1) RETURNING id INTO normal;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(173,2) RETURNING id INTO tm;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(173,3) RETURNING id INTO pt;
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,max_players)
 VALUES(ev,'Tournament fixture','gold_blue',now()+interval '1 day',now(),100,1,10,1,6);
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(ev,tm,1);
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,last_seen_at) VALUES(normal,a,1,now()-interval '2 minutes') RETURNING id INTO sa;
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,last_seen_at) VALUES(normal,b,2,now()),(tm,c,1,now()-interval '2 minutes'),(pt,d,1,now()-interval '2 minutes');
 INSERT INTO public.rf_domino_hands(table_id,status) VALUES(normal,'playing') RETURNING id INTO hn;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(hn,a,1,'[]'),(hn,b,2,'[]');
 UPDATE public.rf_domino_hands SET status='settled',settled_at=now() WHERE id=hn;
 IF (SELECT state FROM public.rf_domino_seats WHERE id=sa)<>'leave_after_hand' THEN RAISE EXCEPTION 'Absent player not marked';END IF;
 IF (SELECT state FROM public.rf_domino_seats WHERE user_id=b)<>'active' THEN RAISE EXCEPTION 'Present player marked';END IF;
 PERFORM public.dfc_z29_finish_departures();
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE id=sa) THEN RAISE EXCEPTION 'Released during results';END IF;
 UPDATE public.rf_domino_hands SET settled_at=now()-interval '40 seconds' WHERE id=hn;
 PERFORM public.dfc_z29_finish_departures();
 PERFORM public.dfc_z29_finish_departures();
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE id=sa) OR (SELECT count(*) FROM release_log WHERE seat_id=sa)<>1 THEN RAISE EXCEPTION 'Release failed or duplicated';END IF;
 PERFORM set_config('fixture.uid',a::text,true);
 IF public.rf_domino_012r_my_seat()->>'state'<>'free' THEN RAISE EXCEPTION 'Seat API did not confirm free';END IF;
 BEGIN PERFORM public.rf_domino_resume_v11(normal); EXCEPTION WHEN others THEN rejected:=true;END;
 IF NOT rejected THEN RAISE EXCEPTION 'Closed seat resurrected';END IF;
 PERFORM set_config('fixture.uid',b::text,true);
 PERFORM public.rf_domino_resume_v11(normal);
 UPDATE public.rf_domino_seats SET state='abandoned' WHERE user_id=b;
 IF public.rf_domino_012r_my_seat()->>'state'<>'abandoned' THEN RAISE EXCEPTION 'Unsettled abandoned seat reported free';END IF;

 INSERT INTO public.rf_domino_hands(table_id,status,settled_at) VALUES(tm,'settled',now()-interval '40 seconds') RETURNING id INTO ht;
 INSERT INTO public.dfc_z29_table_presence VALUES(c,tm,false,ht,now(),now());
 PERFORM public.dfc_z29_finish_departures();
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=c AND table_id=tm) THEN RAISE EXCEPTION 'Tournament auto seat removed';END IF;

 INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct) VALUES(pc,'Points fixture',2,200,0,0,0);
 INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,engine_table_id,state,scoring_mode) VALUES(pc,2,200,0,0,0,pt,'playing','individual') RETURNING id INTO m;
 INSERT INTO public.rf_domino_hands(table_id,status,settled_at) VALUES(pt,'settled',now()-interval '45 seconds') RETURNING id INTO hp;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(hp,d,1,'[]');
 INSERT INTO public.dfc_z29_table_presence VALUES(d,pt,false,hp,now(),now());
 PERFORM public.dfc_z29_finish_departures();
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=d AND table_id=pt) THEN RAISE EXCEPTION 'Points seat removed before match goal';END IF;
 PERFORM set_config('fixture.uid',d::text,true);
 PERFORM public.rf_domino_resume_v11(pt);
 IF NOT (SELECT inside_table FROM public.dfc_z29_table_presence WHERE user_id=d) THEN RAISE EXCEPTION 'Points return between hands denied';END IF;
 INSERT INTO dfc_private.points_final_players VALUES(m,d,true);
 UPDATE public.dfc_z37_points_matches SET state='settled',settled_at=now() WHERE id=m;
 PERFORM public.dfc_z29_finish_departures();
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=d AND table_id=pt) THEN RAISE EXCEPTION 'Points final did not release absent user';END IF;
 RAISE NOTICE 'PASS absence reconciliation: stale close, result barrier, idempotent release, resume, tournament protection, points final';
END $$;
ROLLBACK;
