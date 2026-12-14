-- Z40.37 audit cases. All fixtures, wallets and tournament data revert.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; leader_id uuid; evt uuid; entry_evt uuid; old_evt uuid; tbl uuid; eng bigint; no int; i int; req uuid; receipt jsonb; duplicate jsonb; reply jsonb; original_deadline timestamptz; original_wallet numeric;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar prueba con torneos activos'; END IF;
 BEGIN
  SELECT id INTO STRICT leader_id FROM public.rf_profiles WHERE role='leader';
  FOR i IN 1..5 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4037-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
  END LOOP;
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_closed_at,max_negative_diamonds,hand_fee_start,hand_fee_cap,hand_fee_step,hand_fee_every,rebuy_fc,rebuy_diamonds,rebuy_max)
    VALUES('Prueba Z40.37 activa','gold_blue',now()-interval '10 min',now()-interval '11 min',4,'fc',1,100,1,1,1,0,'[100]','running',true,now()-interval '5 min',0,10,10,1,5,1,6,2) RETURNING id INTO evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id,fc_signup_gross) VALUES(evt,4);
  SELECT coalesce(max(table_no),0)+1 INTO no FROM public.rf_domino_tables WHERE config_id=30000;
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(30000,no) RETURNING id INTO eng;
  INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id) VALUES(evt,1,eng) RETURNING id INTO tbl;
  original_deadline:=clock_timestamp()+interval '30 seconds';
  FOR i IN 1..4 LOOP
   INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,seat_table_id,diamonds_remaining,signup_currency,signup_amount,entry_confirmed_at,rebuy_deadline,elimination_order,eliminated_at)
   VALUES(evt,u[i],case i when 1 then 'rebuy_window' when 4 then 'eliminated' else 'playing' end,tbl,case i when 1 then 0 when 4 then 0 else 100 end,'fc',1,now(),case when i=1 then original_deadline end,case when i=4 then 1 end,case when i=4 then now() end);
   IF i<4 THEN INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(eng,u[i],i,0,'active',true,now()); END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub',leader_id::text,true);
  BEGIN
   PERFORM public.dfc_z39_admin_remove_tournament(evt);
   RAISE SQLSTATE 'DF998' USING MESSAGE='Archivó torneo en juego';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN IF SQLERRM NOT LIKE 'El torneo está en curso%' THEN RAISE; END IF;
  END;
  IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE id=evt AND archived_at IS NOT NULL) THEN RAISE EXCEPTION 'Torneo activo archivado'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
  reply:=public.dfc_z39_tournament_ranking_panel(evt,true);
  IF jsonb_array_length(reply->'ranking')<>3 OR jsonb_array_length(reply->'history')<>1 OR (SELECT count(DISTINCT (x->>'position')::int) FROM jsonb_array_elements(reply->'ranking') x)<>3 THEN RAISE EXCEPTION 'Historial o puestos en vivo incorrectos'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[5]::text,true);
  BEGIN
   PERFORM public.dfc_z39_tournament_ranking_panel(evt,true);
   RAISE SQLSTATE 'DF998' USING MESSAGE='Acceso de tercero al historial';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
  req:=gen_random_uuid();
  receipt:=public.dfc_z39_buy_tournament_rebuy(evt,1,req,0,1,6);
  duplicate:=public.dfc_z39_buy_tournament_rebuy(evt,1,req,0,1,6);
  IF receipt IS DISTINCT FROM duplicate OR NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1] AND diamonds_remaining=6 AND rebuys_used=1 AND status='rebuy_window' AND rebuy_deadline=original_deadline) THEN RAISE EXCEPTION 'Recompra insuficiente abrió otra ventana'; END IF;
  IF (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>99 THEN RAISE EXCEPTION 'Cobro duplicado de recompra'; END IF;
  PERFORM public.dfc_z39_buy_tournament_rebuy(evt,1,gen_random_uuid(),1,1,6);
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1] AND diamonds_remaining=12 AND status='playing' AND rebuy_deadline IS NULL) THEN RAISE EXCEPTION 'Saldo suficiente no recuperó juego'; END IF;
  reply:=public.dfc_z40_tournament_invitation_status();
  IF reply->'active'->>'id' IS DISTINCT FROM evt::text OR reply->'active'->'prize_pool' IS NULL THEN RAISE EXCEPTION 'Consulta reducida perdió bote activo'; END IF;
  UPDATE public.dfc_z37_tournament_players SET final_position=array_position(u,user_id) WHERE tournament_id=evt;
  UPDATE public.dfc_z37_tournaments SET state='settled',archived_at=now(),visible=false WHERE id=evt;
  PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
  reply:=public.dfc_z39_tournament_ranking_panel(evt,true);
  IF reply->>'state'<>'settled' OR (reply->>'my_final_position')::int<>4 OR jsonb_array_length(reply->'ranking')<>4 THEN RAISE EXCEPTION 'Resultados históricos no disponibles'; END IF;
  -- Saturate the personal archive, then prove an upcoming tournament is not hidden.
  FOR i IN 1..105 LOOP
   INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,archived_at)
   VALUES('Prueba Z40.37 historial','gold_blue',now()-make_interval(days=>i),now()-make_interval(days=>i,mins=>1),2,'fc',1,100,1,1,1,0,'[100]','settled',false,now()) RETURNING id INTO old_evt;
   INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,signup_currency,signup_amount,entry_confirmed_at,final_position) VALUES(old_evt,u[1],'playing','fc',1,now(),1);
  END LOOP;
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_minutes)
  VALUES('Prueba Z40.37 entrada','gold_blue',now()+interval '1 hour',now()+interval '50 min',2,'fc',1,100,1,1,1,0,'[100]','open',true,3) RETURNING id INTO entry_evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(entry_evt);
  PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z39_public_tournament_signups() WHERE id=entry_evt) THEN RAISE EXCEPTION 'Historial ocultó torneo nuevo'; END IF;
  SELECT balance INTO original_wallet FROM public.rf_profiles WHERE id=u[1];
  PERFORM public.dfc_z40_register_tournament_multi(entry_evt,'fc',1,0);
  PERFORM set_config('request.jwt.claim.sub',u[2]::text,true);
  PERFORM public.dfc_z40_register_tournament_multi(entry_evt,'fc',1,0);
  UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '1 minute',registration_closes_at=now()-interval '2 minutes' WHERE id=entry_evt;
  IF dfc_private.close_tournament_registration(entry_evt)<>'locked' THEN RAISE EXCEPTION 'Entrada no habilitada'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
  SELECT x INTO reply FROM public.dfc_z39_tournament_entry_catalog() x WHERE x->>'id'=entry_evt::text;
  IF reply IS NULL OR (reply->>'entry_other_table')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'No informó asiento ocupado antes del plazo'; END IF;
  reply:=public.dfc_z40_tournament_invitation_status();
  IF reply->'invitation'->>'id' IS DISTINCT FROM entry_evt::text THEN RAISE EXCEPTION 'Invitación individual incorrecta'; END IF;
  PERFORM public.dfc_z39_confirm_tournament_entry(entry_evt);
  SELECT x INTO reply FROM public.dfc_z39_tournament_entry_catalog() x WHERE x->>'id'=entry_evt::text;
  IF reply->>'entry_confirmed_at' IS NULL OR (reply->>'entry_other_table')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Entrada pendiente de asiento no se mostró'; END IF;
  -- An occupied seat is never silently charged twice or destroyed.
  UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '5 minutes',registration_closes_at=now()-interval '6 minutes' WHERE id=entry_evt;
  PERFORM dfc_private.close_tournament_entry(entry_evt);
  IF (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>original_wallet-1 OR NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=u[1] AND table_id=eng) OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=entry_evt AND user_id=u[1] AND signup_cancelled_at IS NOT NULL) THEN RAISE EXCEPTION 'No conservó asiento e inscripción confirmada'; END IF;
  IF has_function_privilege('anon','public.dfc_z40_tournament_invitation_status()','execute') THEN RAISE EXCEPTION 'Invitación accesible a anónimo'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir todos los casos';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;
