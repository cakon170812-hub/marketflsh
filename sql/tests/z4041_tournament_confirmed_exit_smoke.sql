-- Z40.41: rollback-only tournament elimination, rebuy and final positions.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; evt uuid; tbl uuid; eng bigint; first_eng bigint; hand bigint; no integer; j integer; i integer; idx integer; req uuid:=gen_random_uuid(); receipt jsonb; duplicate jsonb; positions integer[]; rankdata jsonb; tie_hand bigint; tie_engine bigint; seat_state jsonb; lobby_state jsonb; end_state jsonb;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar con torneos activos'; END IF;
 BEGIN
  FOR i IN 1..12 LOOP
   uid:=gen_random_uuid(); u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4041-test-'||uid||'@example.invalid','{}','{}');
  END LOOP;
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,entry_diamonds,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_closed_at,rebuy_fc,rebuy_diamonds,rebuy_max)
    VALUES('Prueba rollback Z40.25','gold_blue',now()-interval '10 min',now()-interval '11 min',12,'both',10,20,100,1,10,10,10,'[9,9,9,9,9,9,9,9,9,9]','running',false,now()-interval '5 min',5,100,2) RETURNING id INTO evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id,fc_signup_gross,diamond_signup_gross) VALUES(evt,120,240);
  SELECT coalesce(max(table_no),0) INTO no FROM public.rf_domino_tables WHERE config_id=30000;
  FOR j IN 1..3 LOOP
   INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(30000,no+j) RETURNING id INTO eng;
   INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id) VALUES(evt,j,eng) RETURNING id INTO tbl;
   IF j=1 THEN
     first_eng:=eng;
     INSERT INTO public.rf_domino_hands(table_id,status,pot,commission,settled_at) VALUES(eng,'settled',0,0,now()-interval '35 seconds') RETURNING id INTO hand;
   END IF;
   FOR i IN 1..4 LOOP
    idx:=(j-1)*4+i; uid:=u[idx];
    INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,seat_table_id,diamonds_remaining,signup_currency,signup_amount,signup_both_diamonds,entry_confirmed_at,rebuys_used) VALUES(evt,uid,'playing',tbl,case idx when 1 then 0 when 2 then 1 when 3 then 2 else 200-idx end,'both',10,20,now(),case idx when 1 then 2 else 0 end);
    INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(eng,uid,i,0,'active',true,now());
    IF j=1 THEN INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no) VALUES(hand,uid,i); END IF;
   END LOOP;
  END LOOP;
  UPDATE public.rf_profiles SET balance=20 WHERE id=u[3];
  PERFORM dfc_private.finish_tournament_table_round(first_eng);
  IF (SELECT status FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1])<>'eliminated' OR (SELECT count(*) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND status='rebuy_window')<>2 THEN RAISE EXCEPTION 'Falla en eliminación o ventana'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
  seat_state:=public.rf_domino_012r_my_seat();
  IF seat_state->>'state'<>'free' OR seat_state->>'table_id' IS NOT NULL THEN RAISE EXCEPTION 'Eliminado conserva asiento %',seat_state; END IF;
  lobby_state:=public.rf_domino_get_lobby_v11();
  IF lobby_state->>'my_table' IS NOT NULL THEN RAISE EXCEPTION 'Eliminado conserva Volver a mesa'; END IF;
  end_state:=public.rf_domino_get_state_v160(first_eng);
  IF end_state->>'tournament_eliminated'<>'true' THEN RAISE EXCEPTION 'Eliminado sin panel final'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[3]::text,true);
  receipt:=public.dfc_z39_buy_tournament_rebuy(evt,2,req,0,5,100);
  duplicate:=public.dfc_z39_buy_tournament_rebuy(evt,2,req,0,5,100);
  IF receipt IS DISTINCT FROM duplicate OR (receipt->>'diamonds')::int<>202 OR (receipt->>'left')::int<>0 OR (SELECT balance FROM public.rf_profiles WHERE id=u[3])<>10 OR (SELECT fc_rebuy_gross FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt)<>10 THEN RAISE EXCEPTION 'Falla de recompra o doble cobra: %',receipt; END IF;
  BEGIN
   PERFORM public.dfc_z39_buy_tournament_rebuy(evt,1,gen_random_uuid(),2,5,100);
   RAISE SQLSTATE 'DF996' USING MESSAGE='Aceptó tercer paquete';
  EXCEPTION WHEN SQLSTATE 'DF011' THEN NULL; END;
  UPDATE public.dfc_z37_tournament_players SET rebuy_deadline=now()-interval '1 second' WHERE tournament_id=evt AND user_id=u[2];
  PERFORM dfc_private.finish_tournament_table_round(first_eng);
  IF (SELECT count(*) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND status='eliminated')<>2 THEN RAISE EXCEPTION 'No eliminó al vencer plazo'; END IF;
  rankdata:=public.dfc_z39_tournament_ranking_panel(evt,true);
  IF (rankdata->>'eliminated')::int<>2 OR jsonb_array_length(rankdata->'history')<>2 OR jsonb_array_length(rankdata->'ranking')<>10 THEN RAISE EXCEPTION 'Panel de clasificación incorrecto'; END IF;
  UPDATE public.dfc_z37_tournament_players SET diamonds_remaining=202 WHERE tournament_id=evt AND user_id=u[4];
  PERFORM dfc_private.advance_tournament_final(evt);
  SELECT hand_id INTO tie_hand FROM dfc_private.tournament_finals WHERE tournament_id=evt;
  IF tie_hand IS NULL OR (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=tie_hand)<>2 THEN RAISE EXCEPTION 'No creó mano de desempate'; END IF;
  UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[3],settled_at=now()-interval '35 seconds' WHERE id=tie_hand;
  PERFORM dfc_private.advance_tournament_final(evt);
  SELECT array_agg(final_position ORDER BY final_position) INTO positions FROM public.dfc_z37_tournament_players WHERE tournament_id=evt;
  IF positions IS DISTINCT FROM ARRAY[1,2,3,4,5,6,7,8,9,10,11,12] OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1])<>12 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[2])<>11 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[3])<>1 THEN RAISE EXCEPTION 'Clasificación incorrecta: %',positions; END IF;
  IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=evt)<>'settlement_pending' THEN RAISE EXCEPTION 'No pasó a liquidación'; END IF;
  SELECT table_id INTO tie_engine FROM public.rf_domino_hands WHERE id=tie_hand;
  PERFORM set_config('request.jwt.claim.sub',u[3]::text,true);
  end_state:=public.rf_domino_get_state_v160(tie_engine);
  seat_state:=public.rf_domino_012r_my_seat();
  IF end_state#>>'{tournament_result,state}' IS DISTINCT FROM 'settlement_pending' OR seat_state->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'No preservó asiento durante liquidación'; END IF;
  PERFORM dfc_private.advance_tournament_final(evt);
  IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=evt)<>'settled' THEN RAISE EXCEPTION 'Liquidación fallida'; END IF;
  IF (SELECT count(*) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>10 OR (SELECT sum(fc_amount) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>113 OR (SELECT sum(diamond_amount) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>216 THEN RAISE EXCEPTION 'Premios no conservan fondos'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt AND fc_admin_share=17 AND diamond_admin_share=24) THEN RAISE EXCEPTION 'Comisión incorrecta'; END IF;
  FOR i IN 1..12 LOOP
    PERFORM set_config('request.jwt.claim.sub',u[i]::text,true);
    seat_state:=public.rf_domino_012r_my_seat();
    IF seat_state->>'state' IS DISTINCT FROM 'free' OR seat_state->>'table_id' IS NOT NULL OR seat_state->>'waiting_table_id' IS NOT NULL THEN RAISE EXCEPTION 'Asiento no liberado jugador %',i; END IF;
    lobby_state:=public.rf_domino_get_lobby_v11();
    IF lobby_state->>'my_table' IS NOT NULL THEN RAISE EXCEPTION 'Volver a mesa residual jugador %',i; END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub',u[3]::text,true);
  end_state:=public.rf_domino_get_state_v160(tie_engine);
  IF end_state#>>'{tournament_result,state}' IS DISTINCT FROM 'settled' OR (end_state#>>'{tournament_result,place}')::int<>1 OR (end_state#>>'{tournament_result,amount_fc}')::numeric<=0 THEN RAISE EXCEPTION 'Resultado final no disponible después de liberar'; END IF;
  PERFORM dfc_private.settle_tournament_prizes(evt);
  IF (SELECT count(*) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>10 THEN RAISE EXCEPTION 'Duplicó premios'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;