-- Z40.42: final panel stays attached to the paid points table until human choice.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; cfg uuid; m uuid; eng bigint; engcfg smallint; h bigint; i int; seatid uuid; reply jsonb; terms jsonb; old_fc numeric;
BEGIN
 BEGIN
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4042-test-'||uid||'@example.invalid','{}','{}');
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
  UPDATE public.rf_domino_hands SET board='[[6,5]]',open_left=6,open_right=5,status='playing' WHERE id=h;
  UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=u[4] THEN '[]'::jsonb ELSE '[[0,0]]'::jsonb END WHERE hand_id=h;
  PERFORM public.rf_domino_settle_v11(h,u[4],'ULTIMA_FICHA');
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_events WHERE match_id=m AND engine_hand_id=h AND points=0) THEN RAISE EXCEPTION 'No registró cierre de cero puntos'; END IF;
  IF EXISTS(SELECT 1 FROM public.dfc_z37_points_participants WHERE match_id=m AND points_individual<>0) THEN RAISE EXCEPTION 'Alteró puntos'; END IF;
  reply:=public.rf_domino_try_start_v189(eng);
  IF reply->>'status'<>'celebration_pending' THEN RAISE EXCEPTION 'No respetó el panel: %',reply; END IF;
  IF (public.dfc_points_scoreboard_victory(eng)#>>'{last_hand,id}')::bigint IS DISTINCT FROM h THEN RAISE EXCEPTION 'No publicó la mano cero'; END IF;
  IF public.dfc_domino_closed_hand_scene(eng,h)#>>'{my_diamond_activity,entries}' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'No informó actividad propia'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback de todos los datos de prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;
