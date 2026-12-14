-- Rollback-only deferred-entry regression: no real users, balances or tournaments changed.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; evt uuid; cfg uuid; matchid uuid; pointshand bigint; engcfg smallint; j int; normal_id bigint; points_id bigint; handid bigint; no int; i int; reply jsonb; dest bigint;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar prueba con torneos activos'; END IF;
 BEGIN
  FOR i IN 1..8 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4038-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
   PERFORM public.dfc_z9_diamond_transfer(NULL,uid,100,'Z4038-TEST:'||uid,'TEST',false,'{}');
  END LOOP;
  PERFORM pg_advisory_xact_lock(1242990003::bigint);
  SELECT coalesce(max(table_no),0)+1 INTO no FROM public.rf_domino_tables WHERE config_id=3;
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(3,no) RETURNING id INTO normal_id;
  SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
  INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee) VALUES(engcfg,'Prueba Z40.38','normal',false,0,0);
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO points_id;
  INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(normal_id,u[1],1,0,'active',true,now());
  INSERT INTO public.rf_domino_hands(table_id,status) VALUES(normal_id,'shuffling') RETURNING id INTO handid;
  INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,enabled,bots_allowed,allow_short_start,scoring_mode)
   VALUES('Prueba Z40.38 200 puntos',4,200,1,10,0,0,true,false,true,'individual') RETURNING id INTO cfg;
  INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,starts_at)
   VALUES(cfg,4,200,1,10,0,0,'waiting',points_id,0,now()-interval '1 second') RETURNING id INTO matchid;
  FOR j IN 1..4 LOOP
   uid:=CASE WHEN j=4 THEN u[2] ELSE u[j+5] END;
   INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(points_id,uid,j,0,'active',true,now());
   INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) VALUES(matchid,uid,j,1,true);
  END LOOP;
  IF NOT dfc_private.start_waiting_points_match(cfg,points_id) THEN RAISE EXCEPTION 'No comenzó Por puntos'; END IF;
  SELECT id INTO STRICT pointshand FROM public.rf_domino_hands WHERE table_id=points_id AND status IN ('shuffling','playing');
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_minutes)
   VALUES('Prueba Z40.38 diferida','gold_blue',now()-interval '5 minutes',now()-interval '6 minutes',2,'fc',1,100,1,1,1,0,'[100]','locked',true,3) RETURNING id INTO evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id,fc_signup_gross) VALUES(evt,5);
  FOR i IN 1..5 LOOP
    INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,signup_currency,signup_amount,entry_confirmed_at)
     VALUES(evt,u[i],'registered','fc',1,case when i<5 then now()-interval '4 minutes' end);
  END LOOP;
  IF dfc_private.close_tournament_entry(evt)<>'closed' THEN RAISE EXCEPTION 'No cerró la entrada'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[5] AND signup_cancelled_at IS NOT NULL) OR (SELECT fc_signup_gross FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt)<>4 THEN RAISE EXCEPTION 'Ausente no devuelto'; END IF;
  IF dfc_private.activate_tournament_engine(evt)<>'running' THEN RAISE EXCEPTION 'No inició con las entradas confirmadas'; END IF;
  IF (SELECT count(*) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND status='playing')<>2 THEN RAISE EXCEPTION 'No separó confirmados ocupados de libres'; END IF;
  IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id IN(u[1],u[2]) AND (signup_cancelled_at IS NOT NULL OR status<>'registered' OR seat_table_id IS NULL)) THEN RAISE EXCEPTION 'No reservó plazas'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=u[1] AND table_id=normal_id) OR NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=u[2] AND table_id=points_id) THEN RAISE EXCEPTION 'Salida prematura'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[2]::text,true);
  reply:=public.dfc_z40_tournament_invitation_status();
  IF reply->'pending'->>'id' IS DISTINCT FROM evt::text OR reply->>'invitation' IS NOT NULL THEN RAISE EXCEPTION 'Invitación confirmada no persistió'; END IF;
  PERFORM dfc_private.advance_tournament_final(evt);
  IF EXISTS(SELECT 1 FROM dfc_private.tournament_finals WHERE tournament_id=evt) THEN RAISE EXCEPTION 'Final antes de admitir confirmados'; END IF;
  -- Simulate the normal hand being over, with no recent celebration.
  DELETE FROM public.rf_domino_hands WHERE id=handid;
  IF dfc_private.admit_waiting_tournament_players(evt)<>1 THEN RAISE EXCEPTION 'No admitió al jugador al terminar la mano'; END IF;
  SELECT tt.engine_table_id INTO dest FROM public.dfc_z37_tournament_players p JOIN public.dfc_z39_tournament_tables tt ON tt.id=p.seat_table_id WHERE p.tournament_id=evt AND p.user_id=u[1];
  IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=u[1] AND table_id=dest) THEN RAISE EXCEPTION 'No trasladó el asiento'; END IF;
  IF (SELECT diamond_issued_total FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt)<>300 OR dfc_private.admit_waiting_tournament_players(evt)<>0 THEN RAISE EXCEPTION 'Emisión duplicada o salida de puntos prematura'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
  reply:=public.dfc_z40_tournament_invitation_status();
  IF (reply->'active'->>'entry_engine_table_id')::bigint IS DISTINCT FROM dest THEN RAISE EXCEPTION 'No informa nuevo asiento'; END IF;
  -- The still-playing 200-point match must remain untouched between hands.
  IF dfc_private.release_tournament_previous_seat(u[2]) THEN RAISE EXCEPTION 'Abandonó los 200 puntos antes de la meta'; END IF;
  UPDATE public.rf_domino_hands SET board='[[6,5]]',open_left=6,open_right=5,status='playing' WHERE id=pointshand;
  UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=u[2] THEN '[]'::jsonb ELSE '[[1,2]]'::jsonb END WHERE hand_id=pointshand;
  UPDATE public.dfc_z37_points_participants SET points_individual=CASE WHEN user_id=u[2] THEN 195 ELSE 0 END WHERE match_id=matchid;
  UPDATE public.dfc_z37_points_matches SET team_a_points=0,team_b_points=195 WHERE id=matchid;
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[2],winner_reason='ULTIMA_FICHA',settled_at=now()-interval '30 seconds' WHERE id=pointshand;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE id=matchid AND state='settled' AND winner_team=4) THEN RAISE EXCEPTION 'No completó meta'; END IF;
  IF dfc_private.admit_waiting_tournament_players(evt)<>1 THEN RAISE EXCEPTION 'No trasladó jugador de puntos tras meta'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_payouts WHERE match_id=matchid AND user_id=u[2] AND paid_at IS NOT NULL AND fc_principal+fc_profit=4 AND diamond_principal+diamond_profit=40) THEN RAISE EXCEPTION 'No conservó premio de puntos'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z31_gift_cards WHERE points_match_id=matchid AND recipient_id=u[2] AND amount=4) THEN RAISE EXCEPTION 'No creó cofre de premio'; END IF;
  IF (SELECT diamond_issued_total FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt)<>400 OR dfc_private.admit_waiting_tournament_players(evt)<>0 THEN RAISE EXCEPTION 'Emisión final incorrecta'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir todos los casos';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;