-- Rollback-only smoke test. Every fixture, temporary balance and award is reverted inside a subtransaction.
DO $test$
DECLARE
 u1 uuid; u2 uuid; admin_id uuid; tid uuid; mode_name text; paid text; fc numeric; dia numeric;
 old_fc numeric; old_d numeric; admin_d numeric; receipt jsonb; pool jsonb; f record;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar prueba con torneos activos'; END IF;
 -- Synthetic identities only, rolled back with all fixtures. Real bot wallets are swept automatically
 -- on credits, so they cannot serve as normal-player accounting test fixtures.
 BEGIN
   u1:=gen_random_uuid(); u2:=gen_random_uuid();
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data)
   VALUES(u1,'authenticated','authenticated','z4022-test-'||u1||'@example.invalid','{}'::jsonb,'{}'::jsonb),
         (u2,'authenticated','authenticated','z4022-test-'||u2||'@example.invalid','{}'::jsonb,'{}'::jsonb);
   IF (SELECT count(*) FROM public.rf_profiles WHERE id IN (u1,u2) AND role='user')<>2 THEN RAISE EXCEPTION 'No se crearon perfiles temporales de prueba'; END IF;
   UPDATE public.rf_profiles SET balance=greatest(balance,100) WHERE id IN (u1,u2);
   INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance) VALUES(u1,100),(u2,100) ON CONFLICT(user_id) DO UPDATE SET balance=greatest(public.dfc_diamond_wallet_z9.balance,100);
   SELECT balance INTO old_fc FROM public.rf_profiles WHERE id=u1;
   SELECT balance INTO old_d FROM public.dfc_diamond_wallet_z9 WHERE user_id=u1;
   PERFORM set_config('request.jwt.claim.sub',u1::text,true);
   IF auth.uid() IS DISTINCT FROM u1 THEN RAISE EXCEPTION 'No se pudo preparar identidad temporal'; END IF;
   FOREACH mode_name IN ARRAY ARRAY['free','fc','diamonds','both','either'] LOOP
     INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,entry_fc,entry_diamonds,signup_mode,guaranteed_fc,funded_fc,prize_sponsor_id,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
     VALUES('Prueba rollback Z40.22','gold_blue',now()+interval '1 day',now()+interval '1 day',2,CASE WHEN mode_name IN ('fc','both','either') THEN 5 ELSE 0 END,CASE WHEN mode_name IN ('diamonds','both','either') THEN 7.001 ELSE 0 END,mode_name,CASE WHEN mode_name='free' THEN 5 ELSE 0 END,CASE WHEN mode_name='free' THEN 5 ELSE 0 END,CASE WHEN mode_name='free' THEN u2 END,100,1,10,2,CASE WHEN mode_name='free' THEN 0 ELSE 10 END,CASE WHEN mode_name='free' THEN '[60,40]'::jsonb ELSE '[60,30]'::jsonb END,'open',true) RETURNING id INTO tid;
     INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(tid);
     paid:=CASE WHEN mode_name='either' THEN 'diamonds' ELSE mode_name END;
     fc:=CASE WHEN paid IN ('fc','both') THEN 5 ELSE 0 END;
     dia:=CASE WHEN paid IN ('diamonds','both') THEN 7.001 ELSE 0 END;
     receipt:=public.dfc_z40_register_tournament_multi(tid,paid,fc,dia);
     IF receipt->>'status'<>'registered' THEN RAISE EXCEPTION 'Registro falló en %',mode_name; END IF;
     IF public.dfc_z40_register_tournament_multi(tid,paid,fc,dia)->>'status'<>'already_registered' THEN RAISE EXCEPTION 'Reintento no idempotente'; END IF;
     SELECT * INTO f FROM public.dfc_z37_tournament_funds WHERE tournament_id=tid;
     IF f.fc_signup_gross<>fc OR f.diamond_signup_gross<>dia THEN RAISE EXCEPTION 'Fondos duplicados o incorrectos'; END IF;
     IF dfc_private.close_tournament_registration(tid,true)<>'cancelled' THEN RAISE EXCEPTION 'Cancelación falló'; END IF;
     IF (SELECT balance FROM public.rf_profiles WHERE id=u1)<>old_fc OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u1)<>old_d THEN RAISE EXCEPTION 'Devolución incorrecta en %; diferencia FC %, diamantes %; mismo patrocinador %',mode_name,(select balance from public.rf_profiles where id=u1)-old_fc,(select balance from public.dfc_diamond_wallet_z9 where user_id=u1)-old_d,u1=u2; END IF;
   END LOOP;
   INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,entry_fc,entry_diamonds,signup_mode,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
   VALUES('Prueba liquidación rollback Z40.22','gold_blue',now()+interval '1 day',now()+interval '1 day',2,5,7,'both',100,1,10,2,10,'[60,30]'::jsonb,'open',true) RETURNING id INTO tid;
   INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(tid);
   PERFORM public.dfc_z40_register_tournament_multi(tid,'both',5,7);
   PERFORM set_config('request.jwt.claim.sub',u2::text,true);
   PERFORM public.dfc_z40_register_tournament_multi(tid,'both',5,7);
   INSERT INTO dfc_private.tournament_payout_rules_z40 VALUES(tid,'fc','automatic','[{"threshold":0,"admin_pct":10,"prize_pct":[60,30]},{"threshold":15,"admin_pct":20,"prize_pct":[50,30]}]'::jsonb,now()),
     (tid,'diamonds','automatic','[{"threshold":0,"admin_pct":10,"prize_pct":[60,30]},{"threshold":10,"admin_pct":20,"prize_pct":[50,30]}]'::jsonb,now());
   IF (dfc_private.tournament_payout_effective_z40(tid,'fc')->>'threshold')::numeric<>0 OR (dfc_private.tournament_payout_effective_z40(tid,'diamonds')->>'threshold')::numeric<>10 THEN RAISE EXCEPTION 'Escalón independiente incorrecto'; END IF;
   pool:=dfc_private.tournament_prize_snapshot(tid);
   IF (pool->>'total_fc')::numeric<>9 OR (pool->>'total_diamonds')::numeric<>11.2 THEN RAISE EXCEPTION 'Botes no conciliados'; END IF;
   UPDATE public.dfc_z37_tournament_players SET final_position=CASE WHEN user_id=u1 THEN 1 ELSE 2 END,status=CASE WHEN user_id=u1 THEN 'champion' ELSE 'eliminated' END WHERE tournament_id=tid;
   UPDATE public.dfc_z37_tournaments SET state='settlement_pending' WHERE id=tid;
   SELECT balance INTO admin_d FROM public.dfc_z15_admin_diamond_vault WHERE id=1;
   PERFORM dfc_private.settle_tournament_prizes(tid);
   PERFORM dfc_private.settle_tournament_prizes(tid);
   IF (SELECT sum(fc_amount) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=tid)<>9 OR (SELECT sum(diamond_amount) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=tid)<>11.2 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>admin_d+2.8 THEN RAISE EXCEPTION 'Liquidación o comisión no conciliada'; END IF;
   RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir únicamente los datos temporales de prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;
