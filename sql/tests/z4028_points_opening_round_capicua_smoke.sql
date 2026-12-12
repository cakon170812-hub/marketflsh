-- Z40.28: rollback-only opening and round pass checks.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; cfg uuid; m uuid; eng bigint; engcfg bigint; h bigint; n integer; i integer; before_score integer; actual integer;
BEGIN
 BEGIN
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid(); u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4028-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
  END LOOP;
  FOR n IN 2..4 LOOP
   BEGIN
    INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,enabled) VALUES('Prueba rollback Z40.28',n,200,0,0,0,false) RETURNING id INTO cfg;
    SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
    INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee) VALUES(engcfg,'Prueba rollback Z40.28','normal',false,0,0);
    INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO eng;
    INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,state,engine_table_id,pass_fee_fc) VALUES(cfg,n,200,0,0,0,'playing',eng,0) RETURNING id INTO m;
    FOR i IN 1..n LOOP
      INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) VALUES(m,u[i],i,case when n=3 then i else 1+(i-1)%2 end,true);
      INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(eng,u[i],i,0,'active',true,now());
    END LOOP;
    INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id,turn_deadline) VALUES(eng,'playing','[[6,6]]',6,6,u[1],u[2],now()+interval '1 min') RETURNING id INTO h;
    FOR i IN 1..n LOOP INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u[i],i,case when i=1 then '[[6,1],[3,4]]'::jsonb else '[[1,2],[3,4]]'::jsonb end); END LOOP;
    PERFORM public.rf_domino_pass_internal_v11(h,u[2],false);
    IF (SELECT points_individual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1])<>30 OR (SELECT team_a_points FROM public.dfc_z37_points_matches WHERE id=m)<>30 THEN RAISE EXCEPTION 'Primer pase incorrecto en mesa de %',n; END IF;
    PERFORM public.rf_domino_pass_internal_v11(h,u[2],false);
    IF (SELECT points_individual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1])<>30 THEN RAISE EXCEPTION 'Duplicó primer pase %',n; END IF;
    IF n>2 THEN
      FOR i IN 3..n LOOP PERFORM public.rf_domino_pass_internal_v11(h,u[i],true); END LOOP;
      IF (SELECT points_individual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1])<>60 THEN RAISE EXCEPTION 'Pase redondo incorrecto %',n; END IF;
    END IF;
    -- Non-opening play: one pass does not produce the opening award.
    UPDATE public.rf_domino_hands SET board='[[6,6],[6,5]]',open_left=6,open_right=5,consecutive_passes=0,turn_user_id=u[2] WHERE id=h;
    SELECT points_individual INTO before_score FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1];
    PERFORM public.rf_domino_pass_internal_v11(h,u[2],false);
    SELECT points_individual INTO actual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1];
    IF actual<>before_score THEN RAISE EXCEPTION 'Premió un pase no inicial %',n; END IF;
    UPDATE public.rf_domino_hands SET status='settled',settled_at=now() WHERE id=h;
    -- Bonus cannot close match by itself under existing cutoff rule.
    UPDATE public.dfc_z37_points_participants SET points_individual=180 WHERE match_id=m AND user_id=u[1];
    UPDATE public.dfc_z37_points_matches SET team_a_points=180 WHERE id=m;
    INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id,turn_deadline) VALUES(eng,'playing','[[6,6]]',6,6,u[1],u[2],now()+interval '1 min') RETURNING id INTO h;
    FOR i IN 1..n LOOP INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u[i],i,'[[1,2]]'); END LOOP;
    PERFORM public.rf_domino_pass_internal_v11(h,u[2],false);
    IF (SELECT points_individual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1])<>180 THEN RAISE EXCEPTION 'Bonificación superó meta %',n; END IF;
    -- Simulate a legal capicua at settlement: previous ends 6 and 5,
    -- last tile 5-6 played to the right.
    UPDATE public.rf_domino_hands SET status='settled',settled_at=now() WHERE id=h;
    UPDATE public.dfc_z37_points_participants SET points_individual=0 WHERE match_id=m;
    UPDATE public.dfc_z37_points_matches SET team_a_points=0,team_b_points=0 WHERE id=m;
    INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id,turn_deadline) VALUES(eng,'playing','[[6,5],[5,6]]',6,6,u[1],u[1],now()+interval '1 min') RETURNING id INTO h;
    FOR i IN 1..n LOOP INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u[i],i,case when i=1 then '[]'::jsonb else '[[1,2]]'::jsonb end); END LOOP;
    INSERT INTO public.rf_domino_moves(hand_id,user_id,action,tile,side) VALUES(h,u[1],'PLAY','[5,6]','right');
    UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[1],winner_reason='ULTIMA_FICHA',settled_at=now() WHERE id=h;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_events WHERE engine_hand_id=h AND event_type='capicua' AND bonus_points=30 AND points=case when n=2 then 33 else 36 end) THEN RAISE EXCEPTION 'Capicua incorrecta %',n; END IF;
    UPDATE public.rf_domino_hands SET status='settled' WHERE id=h;
    IF (SELECT points_individual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[1])<>(case when n=2 then 33 else 36 end) THEN RAISE EXCEPTION 'Puntos capicua incorrectos %',n; END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;