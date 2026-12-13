-- Rollback-only real score trigger checks, Copa Flash Coin VIP.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; i integer; j integer; engcfg bigint; eng bigint; h bigint; cfg uuid; m uuid; evt uuid; tbl uuid; n bigint; modes text[]:=ARRAY['normal','paid_pass']; md text;
BEGIN
 BEGIN
  UPDATE dfc_private.cup_feature_control SET enabled=true WHERE id=1;
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','cup-trigger-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
  END LOOP;
  FOREACH md IN ARRAY modes LOOP
   SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
   INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee) VALUES(engcfg,'Copa trigger rollback',md,false,0,0);
   INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO eng;
   INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id,turn_deadline) VALUES(eng,'playing','[[6,5],[5,4]]',6,4,u[1],u[1],now()+interval '1 min') RETURNING id INTO h;
   FOR i IN 1..4 LOOP
    INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u[i],i,case i when 1 then '[]'::jsonb when 2 then '[[1,2]]'::jsonb when 3 then '[[0,1]]'::jsonb else '[[0,1]]'::jsonb end);
   END LOOP;
   UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[1],winner_reason='ULTIMA_FICHA',settled_at=now() WHERE id=h;
   UPDATE public.rf_domino_hands SET status='settled' WHERE id=h;
   IF (SELECT count(*) FROM dfc_private.cup_score_events WHERE source_kind='hand' AND source_id=h::text AND points=5 AND game_mode=md AND user_id IN (u[1],u[3]))<>2
   OR EXISTS(SELECT 1 FROM dfc_private.cup_score_events WHERE source_kind='hand' AND source_id=h::text AND user_id IN (u[2],u[4])) THEN RAISE EXCEPTION 'Wrong winning pair %',md; END IF;
  END LOOP;
  INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,enabled) VALUES('Copa trigger rollback',4,200,0,0,0,false) RETURNING id INTO cfg;
  SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
  INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee) VALUES(engcfg,'Copa points trigger rollback','normal',false,0,0);
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO eng;
  INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,state,engine_table_id,pass_fee_fc) VALUES(cfg,4,200,0,0,0,'playing',eng,0) RETURNING id INTO m;
  FOR i IN 1..4 LOOP
   INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged,points_individual) VALUES(m,u[i],i,1+(i-1)%2,true,case when i=1 then 100 when i=3 then 100 else 5 end);
  END LOOP;
  UPDATE public.dfc_z37_points_matches SET team_a_points=200,team_b_points=10 WHERE id=m;
  INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id,turn_deadline) VALUES(eng,'playing','[[6,5],[5,4]]',6,4,u[1],u[1],now()+interval '1 min') RETURNING id INTO h;
  FOR i IN 1..4 LOOP
   INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u[i],i,case i when 2 then '[[5,5]]'::jsonb when 4 then '[[4,6]]'::jsonb else '[]'::jsonb end);
  END LOOP;
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[1],winner_reason='ULTIMA_FICHA',settled_at=now() WHERE id=h;
  IF (SELECT count(*) FROM dfc_private.cup_score_events WHERE source_kind='match' AND source_id=m::text AND points=220 AND user_id IN (u[1],u[3]))<>2
   OR EXISTS(SELECT 1 FROM dfc_private.cup_score_events WHERE source_kind='hand' AND source_id=h::text)
   OR EXISTS(SELECT 1 FROM dfc_private.cup_score_events WHERE source_kind='match' AND source_id=m::text AND user_id IN(u[2],u[4])) THEN RAISE EXCEPTION 'Wrong points match scoring'; END IF;
  -- Tournament: no pairing; single actual winner receives hand total.
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_closed_at)
    VALUES('Copa trigger rollback','gold_blue',now()-interval '10 min',now()-interval '11 min',4,'free',100,1,10,1,0,'[100]','running',false,now()-interval '5 min') RETURNING id INTO evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(evt);
  SELECT coalesce(max(table_no),0)+1 INTO n FROM public.rf_domino_tables WHERE config_id=30000;
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(30000,n) RETURNING id INTO eng;
  INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id) VALUES(evt,1,eng) RETURNING id INTO tbl;
  INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id,turn_deadline) VALUES(eng,'playing','[[6,5],[5,4]]',6,4,u[1],u[1],now()+interval '1 min') RETURNING id INTO h;
  FOR i IN 1..4 LOOP
    INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,seat_table_id,diamonds_remaining,signup_currency,signup_amount,entry_confirmed_at) VALUES(evt,u[i],'playing',tbl,100,'free',0,now());
    INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u[i],i,case i when 1 then '[]'::jsonb else '[[1,2]]'::jsonb end);
  END LOOP;
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[1],winner_reason='ULTIMA_FICHA',settled_at=now() WHERE id=h;
  IF (SELECT count(*) FROM dfc_private.cup_score_events WHERE source_kind='hand' AND source_id=h::text AND game_mode='tournament' AND points=9 AND user_id=u[1])<>1 OR (SELECT count(*) FROM dfc_private.cup_score_events WHERE source_kind='hand' AND source_id=h::text)<>1 THEN RAISE EXCEPTION 'Tournament scoring wrong'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;