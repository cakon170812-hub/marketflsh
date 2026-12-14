-- Z40.39: final panel stays attached to the paid points table until human choice.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; cfg uuid; m uuid; eng bigint; engcfg smallint; h bigint; i int; seatid uuid; reply jsonb; terms jsonb; old_fc numeric;
BEGIN
 BEGIN
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4039-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
   PERFORM public.dfc_z9_diamond_transfer(NULL,uid,100,'Z4039-TEST:'||uid,'TEST',false,'{}');
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
  INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,enabled,bots_allowed,allow_short_start,scoring_mode,min_pass_balance_fc)
   VALUES('Prueba Z40.39',4,200,1,10,0,0,true,false,true,'individual',0) RETURNING id INTO cfg;
  SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
  INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee) VALUES(engcfg,'Prueba Z40.39','normal',false,0,0);
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO eng;
  INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,starts_at)
   VALUES(cfg,4,200,1,10,0,0,'waiting',eng,0,now()-interval '1 second') RETURNING id INTO m;
  FOR i IN 1..4 LOOP
   INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(eng,u[i],i,0,'active',true,now());
   INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) VALUES(m,u[i],i,1,true);
  END LOOP;
  IF NOT dfc_private.start_waiting_points_match(cfg,eng) THEN RAISE EXCEPTION 'No comenzó prueba'; END IF;
  SELECT id INTO STRICT h FROM public.rf_domino_hands WHERE table_id=eng AND status IN ('shuffling','playing');
  SELECT id INTO STRICT seatid FROM public.rf_domino_seats WHERE table_id=eng AND user_id=u[1];
  PERFORM dfc_private.debit_pass_seat(seatid,0.02);
  SELECT balance INTO old_fc FROM public.rf_profiles WHERE id=u[1];
  UPDATE public.rf_domino_hands SET board='[[6,5]]',open_left=6,open_right=5,status='playing' WHERE id=h;
  UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=u[4] THEN '[]'::jsonb ELSE '[[1,2]]'::jsonb END WHERE hand_id=h;
  UPDATE public.dfc_z37_points_participants SET points_individual=CASE WHEN user_id=u[4] THEN 195 ELSE 0 END WHERE match_id=m;
  UPDATE public.dfc_z37_points_matches SET team_a_points=0,team_b_points=195 WHERE id=m;
  PERFORM public.rf_domino_settle_v11(h,u[4],'ULTIMA_FICHA');
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE id=m AND state='settled' AND winner_team=4) THEN RAISE EXCEPTION 'No terminó la meta'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE id=seatid AND table_balance=-0.02 AND state='active') OR (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>old_fc THEN RAISE EXCEPTION 'Expulsó o liquidó al jugador negativo al ganar'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z31_gift_cards WHERE points_match_id=m AND recipient_id=u[4] AND amount=4) THEN RAISE EXCEPTION 'Premio faltante'; END IF;
  UPDATE dfc_private.points_final_players SET continued_at=now()-interval '1 minute' WHERE match_id=m;
  SELECT dfc_private.points_replay_terms(g,c) INTO terms FROM public.dfc_z37_points_matches g JOIN public.dfc_z37_points_configs c ON c.id=g.config_id WHERE g.id=m;
  PERFORM set_config('request.jwt.claim.sub',u[2]::text,true);
  reply:=public.dfc_points_replay_choice_with_balance(m,'timeout',terms,0);
  IF reply->>'state'<>'pending' OR NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE table_id=eng AND user_id=u[2]) THEN RAISE EXCEPTION 'Tiempo agotado expulsó saldo positivo'; END IF;
  IF (SELECT dfc_private.points_replay_can_rotate(g) FROM public.dfc_z37_points_matches g WHERE id=m) THEN RAISE EXCEPTION 'Rotación sin decisión humana'; END IF;
  PERFORM dfc_private.rotate_paid_points(eng);
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE id=m AND engine_table_id=eng) THEN RAISE EXCEPTION 'Resultado desapareció'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
  reply:=public.dfc_points_replay_choice_with_balance(m,'exit',terms,0);
  IF reply->>'state'<>'left' OR EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=u[1]) OR (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>old_fc-0.02 THEN RAISE EXCEPTION 'Abandonar no liquidó/liberó una vez'; END IF;
  PERFORM public.dfc_points_replay_choice_with_balance(m,'exit',terms,0);
  IF (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>old_fc-0.02 THEN RAISE EXCEPTION 'Abandono duplicó deuda'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
  reply:=public.dfc_points_replay_choice_with_balance(m,'confirm',terms,0);
  IF reply->>'state'<>'confirmed' OR NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[4] AND replay_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'Confirmación después de 10 segundos falló'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback de todos los datos de prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;