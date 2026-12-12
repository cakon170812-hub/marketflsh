-- Z40.26: reversible fee, pass and negative-limit test.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; evt uuid; tbl uuid; eng bigint; hand bigint; no integer; i integer; bals bigint[]; initial_total bigint; actual bigint;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar con torneos activos'; END IF;
 BEGIN
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid(); u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4026-test-'||uid||'@example.invalid','{}','{}');
  END LOOP;
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_closed_at,max_negative_diamonds,hand_fee_start,hand_fee_cap,hand_fee_step,hand_fee_every)
    VALUES('Prueba rollback Z40.26','gold_blue',now()-interval '10 min',now()-interval '11 min',4,'free',100,3,10,1,0,'[100]','running',false,now()-interval '5 min',5,2,6,2,2) RETURNING id INTO evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(evt);
  SELECT coalesce(max(table_no),0)+1 INTO no FROM public.rf_domino_tables WHERE config_id=30000;
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(30000,no) RETURNING id INTO eng;
  INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id) VALUES(evt,1,eng) RETURNING id INTO tbl;
  FOR i IN 1..4 LOOP
    uid:=u[i];
    INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,seat_table_id,diamonds_remaining,signup_currency,signup_amount,entry_confirmed_at) VALUES(evt,uid,'playing',tbl,case i when 1 then 1 else 100 end,'free',0,now());
    INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(eng,uid,i,0,'active',true,now());
  END LOOP;
  SELECT sum(diamonds_remaining) INTO initial_total FROM public.dfc_z37_tournament_players WHERE tournament_id=evt;
  INSERT INTO public.rf_domino_hands(table_id,status,pot,commission,play_starts_at) VALUES(eng,'shuffling',0,0,now()) RETURNING id INTO hand;
  FOR i IN 1..4 LOOP INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(hand,u[i],i); END LOOP;
  IF dfc_private.tournament_next_hand_fee(eng)<>2 THEN RAISE EXCEPTION 'Cuota inicial incorrecta'; END IF;
  PERFORM dfc_private.charge_tournament_hand_fee(hand,eng);
  PERFORM dfc_private.charge_tournament_hand_fee(hand,eng);
  IF (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1])<>-1 THEN RAISE EXCEPTION 'Cuota inicial duplicada o incorrecta'; END IF;
  UPDATE public.rf_domino_hands SET status='playing',last_play_user_id=u[2],turn_user_id=u[1],turn_deadline=now()+interval '1 minute' WHERE id=hand;
  INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(hand,u[1],'PASS');
  INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(hand,u[1],'AUTO_PASS');
  INSERT INTO public.rf_domino_moves(hand_id,user_id,action) VALUES(hand,u[1],'PASS');
  IF (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1])<>-5 OR (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[2])<>102 THEN RAISE EXCEPTION 'Pases o limite negativo incorrectos'; END IF;
  BEGIN
    UPDATE public.dfc_z37_tournament_players SET diamonds_remaining=-6 WHERE tournament_id=evt AND user_id=u[1];
    RAISE SQLSTATE 'DF996' USING MESSAGE='Permitió superar negativo';
  EXCEPTION WHEN raise_exception THEN NULL;
  END;
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[2],settled_at=now()-interval '20 seconds' WHERE id=hand;
  IF (SELECT diamonds_remaining FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[2])<>110 OR (SELECT sum(diamonds_remaining) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt)<>initial_total THEN RAISE EXCEPTION 'Pago de cuota incorrecto'; END IF;
  UPDATE public.rf_domino_hands SET status='settled' WHERE id=hand;
  IF (SELECT sum(diamonds_remaining) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt)<>initial_total THEN RAISE EXCEPTION 'Pago duplicado'; END IF;
  FOR i IN 2..8 LOOP
   INSERT INTO public.rf_domino_hands(table_id,status,pot,commission,settled_at) VALUES(eng,'settled',0,0,now()-interval '20 seconds');
   actual:=dfc_private.tournament_next_hand_fee(eng);
   IF actual<>least(6,2+(i/2)*2) THEN RAISE EXCEPTION 'Cuota progresiva incorrecta, mano % cuota %',i,actual; END IF;
  END LOOP;
  INSERT INTO public.rf_domino_hands(table_id,status,pot,commission,play_starts_at) VALUES(eng,'shuffling',0,0,now()) RETURNING id INTO hand;
  FOR i IN 1..4 LOOP INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(hand,u[i],i); END LOOP;
  BEGIN
   PERFORM dfc_private.charge_tournament_hand_fee(hand,eng);
   RAISE SQLSTATE 'DF996' USING MESSAGE='Aceptó cuota que excede límite negativo';
  EXCEPTION WHEN raise_exception THEN
   IF SQLERRM <> 'Un jugador no puede cubrir la cuota de la mano' THEN RAISE; END IF;
  END;
  IF EXISTS(SELECT 1 FROM dfc_private.tournament_hand_fees WHERE hand_id=hand) THEN RAISE EXCEPTION 'Dejó cuota incompleta'; END IF;
  UPDATE public.dfc_z37_tournament_players SET diamonds_remaining=diamonds_remaining+20 WHERE tournament_id=evt AND user_id=u[1];
  SELECT array_agg(diamonds_remaining ORDER BY user_id) INTO bals FROM public.dfc_z37_tournament_players WHERE tournament_id=evt;
  PERFORM dfc_private.charge_tournament_hand_fee(hand,eng);
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=null,settled_at=now()-interval '20 seconds' WHERE id=hand;
  IF bals IS DISTINCT FROM (SELECT array_agg(diamonds_remaining ORDER BY user_id) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt) THEN RAISE EXCEPTION 'No devolvió cuotas sin ganador'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;