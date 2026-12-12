-- Z40.27: all signup modes and refunds, rolled back.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; evt uuid; item record; i integer; reply jsonb; before_fc numeric; before_d numeric; f numeric; d numeric;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar con torneos activos'; END IF;
 BEGIN
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid(); u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4027-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
   PERFORM public.dfc_z9_diamond_transfer(null,uid,100,'Z4027-TEST:'||uid,'TEST',false,'{}');
  END LOOP;
  FOR item IN SELECT * FROM (VALUES ('fc','fc',10,0),('diamonds','diamonds',0,20),('both','both',10,20),('either','fc',10,0),('either','diamonds',0,20),('free','free',0,0)) v(mode,currency,fc,diamonds)
  LOOP
   BEGIN
    INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,entry_diamonds,guaranteed_fc,funded_fc,prize_sponsor_id,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
    VALUES('Prueba rollback Z40.27','gold_blue',now()+interval '1 hour',now()+interval '50 min',2,item.mode,case when item.mode in ('fc','both','either') then 10 else 0 end,case when item.mode in ('diamonds','both','either') then 20 else 0 end,case when item.mode='free' then 10 else 0 end,case when item.mode='free' then 10 else 0 end,case when item.mode='free' then u[4] else null end,100,1,10,1,0,'[100]','open',true) RETURNING id INTO evt;
    INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(evt);
    IF item.mode='free' THEN UPDATE public.rf_profiles SET balance=90 WHERE id=u[4]; END IF;
    PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
    SELECT balance INTO before_fc FROM public.rf_profiles WHERE id=u[1];
    SELECT balance INTO before_d FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[1];
    reply:=public.dfc_z40_register_tournament_multi(evt,item.currency,item.fc,item.diamonds);
    IF reply->>'status'<>'registered' THEN RAISE EXCEPTION 'Inscripción fallida %',item.mode; END IF;
    reply:=public.dfc_z40_register_tournament_multi(evt,item.currency,item.fc,item.diamonds);
    IF reply->>'status'<>'already_registered' THEN RAISE EXCEPTION 'Reintento no idempotente %',item.mode; END IF;
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>before_fc-item.fc OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[1])<>before_d-item.diamonds THEN RAISE EXCEPTION 'Cargo incorrecto %',item.mode; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt AND fc_signup_gross=item.fc AND diamond_signup_gross=item.diamonds) THEN RAISE EXCEPTION 'Bote incorrecto %',item.mode; END IF;
    UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '1 min',registration_closes_at=now()-interval '2 min' WHERE id=evt;
    IF dfc_private.close_tournament_registration(evt)<>'cancelled' THEN RAISE EXCEPTION 'No canceló por falta de inscritos %',item.mode; END IF;
    PERFORM dfc_private.close_tournament_registration(evt);
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>before_fc OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[1])<>before_d OR (SELECT balance FROM public.rf_profiles WHERE id=u[4])<>100 THEN RAISE EXCEPTION 'Devolución incorrecta %',item.mode; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt AND fc_signup_gross=0 AND diamond_signup_gross=0) THEN RAISE EXCEPTION 'Fondo sin devolver %',item.mode; END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  -- One player declines, one is absent, two confirm. Repeat with minimum 3
  -- so that every remaining receipt is also refunded when attendance is insufficient.
  FOR i IN 2..3 LOOP
   BEGIN
    INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,entry_diamonds,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
    VALUES('Prueba rollback Z40.27','gold_blue',now()+interval '1 hour',now()+interval '50 min',i,'both',10,20,100,1,10,1,0,'[100]','open',true) RETURNING id INTO evt;
    INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(evt);
    PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
    BEGIN
      PERFORM public.dfc_z40_register_tournament_multi(evt,'fc',10,0);
      RAISE SQLSTATE 'DF996' USING MESSAGE='Aceptó moneda no autorizada';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'Elige una modalidad de inscripción autorizada' THEN RAISE; END IF;
    END;
    BEGIN
      PERFORM public.dfc_z40_register_tournament_multi(evt,'both',9,20);
      RAISE SQLSTATE 'DF996' USING MESSAGE='Aceptó precio incorrecto';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'Cambió el importe. Vuelve a abrir Torneos' THEN RAISE; END IF;
    END;
    UPDATE public.dfc_diamond_wallet_z9 SET balance=5 WHERE user_id=u[1];
    BEGIN
      PERFORM public.dfc_z40_register_tournament_multi(evt,'both',10,20);
      RAISE SQLSTATE 'DF996' USING MESSAGE='Aceptó saldo insuficiente';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'Diamantes azules insuficientes' THEN RAISE; END IF;
    END;
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[1])<>100 OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=u[1]) THEN RAISE EXCEPTION 'Cargo parcial sin inscripción'; END IF;
    UPDATE public.dfc_diamond_wallet_z9 SET balance=100 WHERE user_id=u[1];
    FOREACH uid IN ARRAY u LOOP
      PERFORM set_config('request.jwt.claim.sub',uid::text,true);
      PERFORM public.dfc_z40_register_tournament_multi(evt,'both',10,20);
    END LOOP;
    UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '1 min',registration_closes_at=now()-interval '2 min' WHERE id=evt;
    PERFORM set_config('request.jwt.claim.sub',u[1]::text,true);
    IF (public.dfc_z39_confirm_tournament_entry(evt)->>'status')<>'confirmed' THEN RAISE EXCEPTION 'No confirmó entrada'; END IF;
    PERFORM set_config('request.jwt.claim.sub',u[2]::text,true);
    PERFORM public.dfc_z39_confirm_tournament_entry(evt);
    PERFORM set_config('request.jwt.claim.sub',u[3]::text,true);
    PERFORM public.dfc_z40_decline_tournament_entry(evt);
    PERFORM public.dfc_z40_decline_tournament_entry(evt);
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[3])<>100 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[3])<>100 THEN RAISE EXCEPTION 'Devolución por rechazo incorrecta'; END IF;
    UPDATE public.dfc_z37_tournaments SET starts_at=now()-interval '5 min',registration_closes_at=now()-interval '6 min' WHERE id=evt;
    IF dfc_private.close_tournament_entry(evt)<>'closed' THEN RAISE EXCEPTION 'No cerró plazo'; END IF;
    PERFORM dfc_private.close_tournament_entry(evt);
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[4])<>100 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[4])<>100 THEN RAISE EXCEPTION 'Devolución por ausencia incorrecta'; END IF;
    IF i=2 THEN
      IF dfc_private.activate_tournament_engine(evt)<>'running' THEN RAISE EXCEPTION 'No inició con mínimo confirmado'; END IF;
      PERFORM dfc_private.activate_tournament_engine(evt);
      IF (SELECT count(*) FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND status='playing')<>2 OR NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_funds WHERE tournament_id=evt AND fc_signup_gross=20 AND diamond_signup_gross=40 AND diamond_issued_total=200) THEN RAISE EXCEPTION 'Activación incorrecta'; END IF;
    ELSE
      IF dfc_private.activate_tournament_engine(evt)<>'cancelled' THEN RAISE EXCEPTION 'No canceló sin mínimo confirmado'; END IF;
      IF EXISTS(SELECT 1 FROM public.rf_profiles WHERE id=ANY(u) AND balance<>100) OR EXISTS(SELECT 1 FROM public.dfc_diamond_wallet_z9 WHERE user_id=ANY(u) AND balance<>100) THEN RAISE EXCEPTION 'Devolución final incorrecta'; END IF;
    END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;