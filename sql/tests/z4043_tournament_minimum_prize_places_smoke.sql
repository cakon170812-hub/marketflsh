-- Z40.43 rollback-only: impossible prize configurations and complete refunds.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; evt uuid; i int; scenario int; leader_id uuid; rejected boolean:=false; reply jsonb;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar con torneos activos'; END IF;
 BEGIN
  SELECT id INTO STRICT leader_id FROM public.rf_profiles WHERE role='leader';
  PERFORM set_config('request.jwt.claim.sub',leader_id::text,true);
  BEGIN
   PERFORM public.dfc_z37_admin_save_tournament(jsonb_build_object(
     'name','Prueba Z40.43','artwork_key','gold_blue','signup_mode','both','entry_fc',10,'entry_diamonds',20,
     'guaranteed_fc',0,'signup_admin_pct',0,'paid_places',3,'prize_pct',jsonb_build_array(50,30,20),
     'starts_at',now()+interval '1 hour','registration_closes_at',now()+interval '50 minutes','min_players',2,
     'rebuy_fc',0,'rebuy_diamonds',0,'visible',false,'diamond_initial',100,'diamond_pass_cost',1,'diamond_minimum',10,'card_expiry_days',30));
  EXCEPTION WHEN OTHERS THEN
   IF SQLERRM NOT LIKE '%mínimo de participantes debe ser igual o mayor%' THEN RAISE; END IF;
   rejected:=true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Aceptó mínimos inferiores a puestos'; END IF;
  FOR i IN 1..3 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4043-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
   PERFORM public.dfc_z9_diamond_transfer(null,uid,100,'Z4043-TEST:'||uid,'TEST',false,'{}');
  END LOOP;
  FOR scenario IN 1..2 LOOP
   BEGIN
    INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,entry_diamonds,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
    VALUES('Prueba legacy Z40.43','gold_blue',now()+interval '1 hour',now()+interval '50 min',2,'both',10,20,100,1,10,3,0,'[50,30,20]','open',true) RETURNING id INTO evt;
    INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(evt);
    -- Scenario one: insufficient registrations; scenario two: enough registrations but insufficient attendance.
    FOR i IN 1..scenario+1 LOOP
     PERFORM set_config('request.jwt.claim.sub',u[i]::text,true);
     reply:=public.dfc_z40_register_tournament_multi(evt,'both',10,20);
     IF reply->>'status'<>'registered' THEN RAISE EXCEPTION 'Inscripción no creada'; END IF;
    END LOOP;
    UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '1 min',registration_closes_at=now()-interval '2 min' WHERE id=evt;
    IF scenario=1 THEN
     IF dfc_private.close_tournament_registration(evt)<>'cancelled' THEN RAISE EXCEPTION 'No canceló el mínimo imposible'; END IF;
    ELSE
     IF dfc_private.close_tournament_registration(evt)<>'locked' THEN RAISE EXCEPTION 'No abrió entrada'; END IF;
     FOR i IN 1..2 LOOP
      PERFORM set_config('request.jwt.claim.sub',u[i]::text,true);
      reply:=public.dfc_z39_confirm_tournament_entry(evt);
      IF reply->>'status'<>'confirmed' THEN RAISE EXCEPTION 'Confirmación incorrecta'; END IF;
     END LOOP;
     UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '5 minutes',registration_closes_at=now()-interval '6 minutes' WHERE id=evt;
     PERFORM dfc_private.close_tournament_entry(evt);
     IF dfc_private.activate_tournament_engine(evt)<>'cancelled' THEN RAISE EXCEPTION 'No canceló por falta de confirmados'; END IF;
    END IF;
    IF EXISTS(SELECT 1 FROM public.rf_profiles WHERE id=ANY(u) AND balance<>100) OR EXISTS(SELECT 1 FROM public.dfc_diamond_wallet_z9 WHERE user_id=ANY(u) AND balance<>100) THEN RAISE EXCEPTION 'Devolución incompleta'; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt AND fc_signup_gross=0 AND diamond_signup_gross=0) THEN RAISE EXCEPTION 'Fondo no conciliado'; END IF;
    IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE tournament_id=evt AND engine_table_id IS NOT NULL) THEN RAISE EXCEPTION 'Creó mesa en torneo inválido'; END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Rollback de escenario';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  -- Positive lifecycle: real registration, confirmed attendance, actual seating, settlement and duplicate prevention.
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,entry_diamonds,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
  VALUES('Prueba integral Z40.43','gold_blue',now()+interval '1 hour',now()+interval '50 min',3,'both',10,20,100,1,10,3,0,'[50,30,20]','open',true) RETURNING id INTO evt;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(evt);
  FOR i IN 1..3 LOOP
   PERFORM set_config('request.jwt.claim.sub',u[i]::text,true);
   reply:=public.dfc_z40_register_tournament_multi(evt,'both',10,20);
   IF reply->>'status'<>'registered' THEN RAISE EXCEPTION 'Inscripción integral fallida'; END IF;
  END LOOP;
  UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '1 min',registration_closes_at=now()-interval '2 min' WHERE id=evt;
  IF dfc_private.close_tournament_registration(evt)<>'locked' THEN RAISE EXCEPTION 'No cerró inscripción integral'; END IF;
  FOR i IN 1..3 LOOP
   PERFORM set_config('request.jwt.claim.sub',u[i]::text,true);
   reply:=public.dfc_z39_confirm_tournament_entry(evt);
   IF reply->>'status'<>'confirmed' THEN RAISE EXCEPTION 'Confirmación integral fallida'; END IF;
  END LOOP;
  UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '5 minutes',registration_closes_at=now()-interval '6 minutes' WHERE id=evt;
  PERFORM dfc_private.close_tournament_entry(evt);
  IF dfc_private.activate_tournament_engine(evt)<>'running' THEN RAISE EXCEPTION 'No activó torneo integral'; END IF;
  IF (SELECT count(*) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND status='playing')<>3 OR (SELECT count(*) FROM public.rf_domino_seats WHERE user_id=ANY(u) AND state='active')<>3 THEN RAISE EXCEPTION 'No sentó a confirmados'; END IF;
  -- Fixture assigns distinct tournament balances only; real SQL resolves standings and both currencies.
  FOR i IN 1..3 LOOP
   UPDATE public.dfc_z37_tournament_players SET diamonds_remaining=100+i WHERE tournament_id=evt AND user_id=u[i];
  END LOOP;
  PERFORM dfc_private.advance_tournament_final(evt);
  PERFORM dfc_private.advance_tournament_final(evt);
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE id=evt AND state='settled') THEN RAISE EXCEPTION 'Torneo integral sin liquidar'; END IF;
  IF (SELECT count(*) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>3 OR (SELECT sum(fc_amount) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>30 OR (SELECT sum(diamond_amount) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>60 THEN RAISE EXCEPTION 'Premios integrales no conciliados'; END IF;
  IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=ANY(u)) THEN RAISE EXCEPTION 'Asientos integrales no liberados'; END IF;
  PERFORM dfc_private.settle_tournament_prizes(evt);
  IF (SELECT count(*) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=evt)<>3 THEN RAISE EXCEPTION 'Duplicación de premios'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback de usuarios temporales';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;