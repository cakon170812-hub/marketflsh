\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE a uuid:='74100000-0000-0000-0000-000000000001';b uuid:='74100000-0000-0000-0000-000000000002';
 c uuid:='74100000-0000-0000-0000-000000000003';d uuid:='74100000-0000-0000-0000-000000000004';
 pc uuid:='74200000-0000-0000-0000-000000000001';m uuid;tb bigint;h bigint;t0 timestamptz;j jsonb;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c),(d);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'741001'),(b,'741002'),(c,'741003'),(d,'741004');
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(174,'Shuffle fixture','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(174,1) RETURNING id INTO tb;
 INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct) VALUES(pc,'Points timing',4,200,0,0,0);
 INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,engine_table_id,state,scoring_mode) VALUES(pc,4,200,0,0,0,tb,'playing','individual') RETURNING id INTO m;
 t0:=clock_timestamp()-interval '9 seconds';
 INSERT INTO public.rf_domino_hands(table_id,status,settled_at,winner_reason) VALUES(tb,'settled',t0,'ULTIMA_FICHA') RETURNING id INTO h;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(h,a,1),(h,b,2),(h,c,3);
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,last_seen_at) VALUES(tb,a,1,clock_timestamp()),(tb,b,2,clock_timestamp()),(tb,c,3,clock_timestamp());
 INSERT INTO public.dfc_z37_points_participants(match_id,user_id) VALUES(m,a),(m,b),(m,c);
 INSERT INTO public.dfc_z37_points_events(match_id,engine_hand_id) VALUES(m,h);
 INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode) VALUES(c,tb,true);
 PERFORM set_config('fixture.uid',a::text,true);
 j:=public.rf_domino_try_start_v189(tb);
 IF j->>'status' IS DISTINCT FROM 'celebration_pending' THEN RAISE EXCEPTION 'Actual points dealer bypassed imports: %',j;END IF;
 IF NOT public.dfc_points_close_panel(m,h,'hand') OR NOT dfc_private.points_result_waiting_candidate(m,h,clock_timestamp()) THEN RAISE EXCEPTION 'First player released other viewer';END IF;
 PERFORM set_config('fixture.uid',d::text,true);
 IF public.dfc_points_close_panel(m,h,'hand') THEN RAISE EXCEPTION 'Spectator acknowledged points hand';END IF;
 RAISE NOTICE 'PASS points dealer blocks before participant acknowledgements';
END $$;
CREATE TABLE public.fixture_points_dispatch(table_id bigint);
CREATE OR REPLACE FUNCTION public.rf_domino_try_start_v189(p_table_id bigint) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN INSERT INTO public.fixture_points_dispatch VALUES(p_table_id);RETURN jsonb_build_object('started',true);END $$;
DO $$
DECLARE a uuid:='74100000-0000-0000-0000-000000000001'; b uuid:='74100000-0000-0000-0000-000000000002';
 m uuid;tb bigint;h bigint;t0 timestamptz;accepted boolean;waiting boolean;
BEGIN
 SELECT id,engine_table_id INTO STRICT m,tb FROM public.dfc_z37_points_matches WHERE scoring_mode='individual';
 SELECT id,settled_at INTO STRICT h,t0 FROM public.rf_domino_hands WHERE table_id=tb;
 PERFORM set_config('fixture.uid',b::text,true);
 accepted:=public.dfc_points_close_panel(m,h,'hand');
 waiting:=dfc_private.points_result_waiting_candidate(m,h,clock_timestamp());
 IF NOT accepted OR waiting THEN RAISE EXCEPTION 'Absent auto player blocked continuity (accepted %, waiting %, closed %)',accepted,waiting,(SELECT closed_by FROM dfc_private.points_panel_closures WHERE match_id=m);END IF;
 IF (SELECT count(*) FROM public.fixture_points_dispatch)<>1 THEN RAISE EXCEPTION 'No immediate dispatch after last actual viewer';END IF;
 PERFORM public.dfc_points_close_panel(m,h,'hand');
 IF (SELECT count(*) FROM public.fixture_points_dispatch)<>1 THEN RAISE EXCEPTION 'Duplicate close dispatched again';END IF;
 IF NOT dfc_private.points_result_waiting_candidate(m,h,t0+interval '7 seconds') THEN RAISE EXCEPTION 'Minimum visual interval bypassed';END IF;
 UPDATE public.dfc_z37_points_matches SET scoring_mode='unido' WHERE id=m;
 IF dfc_private.points_result_waiting_candidate(m,h,clock_timestamp()) THEN RAISE EXCEPTION 'Unido differs from individual';END IF;
 INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode) VALUES(a,tb,true),(b,tb,true);
 IF NOT dfc_private.points_result_waiting_candidate(m,h,t0+interval '17 seconds') OR dfc_private.points_result_waiting_candidate(m,h,t0+interval '18 seconds') THEN RAISE EXCEPTION 'No-viewer fallback failed';END IF;
 DELETE FROM public.dfc_z11_seat_control WHERE user_id=a;
 DELETE FROM dfc_private.points_panel_closures WHERE match_id=m;
 IF NOT dfc_private.points_result_waiting_candidate(m,h,t0+interval '24 seconds') OR dfc_private.points_result_waiting_candidate(m,h,t0+interval '25 seconds') THEN RAISE EXCEPTION 'Legacy timeout failed';END IF;
 UPDATE public.dfc_z37_points_matches SET state='settled',settled_at=clock_timestamp() WHERE id=m;
 INSERT INTO dfc_private.points_final_players(match_id,user_id,auto_mode) VALUES(m,a,false);
 PERFORM set_config('fixture.uid',a::text,true);
 accepted:=public.dfc_points_close_panel(m,0,'victory');
 IF NOT accepted OR NOT EXISTS(SELECT 1 FROM dfc_private.points_final_players WHERE match_id=m AND user_id=a AND continued_at IS NOT NULL) THEN RAISE EXCEPTION 'Final confirmation broken';END IF;
 IF (SELECT count(*) FROM public.fixture_points_dispatch)<>1 THEN RAISE EXCEPTION 'Final confirmation started extra hand';END IF;
 RAISE NOTICE 'PASS points continuity: immediate hand dispatch, auto excluded, individual/unido, idempotency, final confirmation and fallbacks';
END $$;
ROLLBACK;
