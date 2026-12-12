-- Z40.23: validate the real payout administration RPCs using a rollback-only tournament.
DO $test$
DECLARE leader_id uuid; tid uuid; rule jsonb; current_rule jsonb; caught boolean; n integer;
BEGIN
 SELECT id INTO STRICT leader_id FROM public.rf_profiles WHERE role='leader';
 BEGIN
  PERFORM set_config('request.jwt.claim.sub',leader_id::text,true);
  IF NOT public.dfc_z37_is_admin() THEN RAISE EXCEPTION 'No se pudo comprobar la sesión administrativa temporal'; END IF;
  INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,entry_fc,entry_diamonds,signup_mode,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible)
  VALUES('Prueba rollback Z40.23 reparto','gold_blue',now()+interval '1 day',now()+interval '1 day',10,5,7,'both',100,1,10,10,10,'[25,18,12,10,8,6,5,3,2,1]'::jsonb,'draft',false) RETURNING id INTO tid;
  INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(tid);
  rule:=public.dfc_z40_admin_set_payout_rules(tid,'fc','automatic',
   '[{"threshold":0,"admin_pct":10,"prize_pct":[25,18,12,10,8,6,5,3,2,1]},{"threshold":1000,"admin_pct":20,"prize_pct":[20,15,10,10,8,5,5,3,3,1]}]'::jsonb);
  IF (rule->>'threshold')::numeric<>0 THEN RAISE EXCEPTION 'Escalón inicial incorrecto'; END IF;
  rule:=public.dfc_z40_admin_set_payout_rules(tid,'diamonds','automatic',
   '[{"threshold":0,"admin_pct":10,"prize_pct":[25,18,12,10,8,6,5,3,2,1]},{"threshold":500,"admin_pct":15,"prize_pct":[25,15,12,10,8,5,4,3,2,1]}]'::jsonb);
  UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=tid;
  UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=800,diamond_signup_gross=600 WHERE tournament_id=tid;
  IF (dfc_private.tournament_payout_effective_z40(tid,'fc')->>'threshold')::numeric<>0 OR (dfc_private.tournament_payout_effective_z40(tid,'diamonds')->>'threshold')::numeric<>500 THEN RAISE EXCEPTION 'Los escalones por moneda no son independientes'; END IF;
  IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_payout_history_z40 h WHERE h.tournament_id=tid AND h.currency='diamonds' AND h.source='effective' AND (h.rule->>'threshold')::numeric=500) THEN RAISE EXCEPTION 'No se registró el cambio automático'; END IF;
  UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=1200 WHERE tournament_id=tid;
  IF (dfc_private.tournament_payout_effective_z40(tid,'fc')->>'threshold')::numeric<>1000 THEN RAISE EXCEPTION 'No se aplicó el escalón Flash Coin'; END IF;
  rule:=public.dfc_z40_admin_set_payout_rules(tid,'fc','manual','[{"threshold":0,"admin_pct":10,"prize_pct":[25,18,12,10,8,6,5,3,2,1]}]'::jsonb);
  IF rule->>'mode'<>'manual' OR (rule->>'admin_pct')::numeric<>10 THEN RAISE EXCEPTION 'Edición manual en curso falló'; END IF;
  current_rule:=dfc_private.tournament_prize_snapshot(tid);
  IF (current_rule->>'total_fc')::numeric<>1080 OR (current_rule->>'total_diamonds')::numeric<>510 THEN RAISE EXCEPTION 'El reparto visible no coincide con el bote'; END IF;
  IF (SELECT sum((value->>'amount_fc')::numeric) FROM jsonb_array_elements(current_rule->'positions'))<>1080 OR (SELECT sum((value->>'amount_diamonds')::numeric) FROM jsonb_array_elements(current_rule->'positions'))<>510 THEN RAISE EXCEPTION 'Los diez puestos no cuadran'; END IF;
  caught:=false;
  BEGIN
    PERFORM public.dfc_z40_admin_set_payout_rules(tid,'fc','manual','[{"threshold":0,"admin_pct":20,"prize_pct":[25,18,12,10,8,6,5,3,2,1]}]'::jsonb);
  EXCEPTION WHEN OTHERS THEN caught:=true; END;
  IF NOT caught THEN RAISE EXCEPTION 'Se aceptó un reparto por encima del 100%%'; END IF;
  UPDATE public.dfc_z37_tournaments SET state='settlement_pending' WHERE id=tid;
  caught:=false;
  BEGIN
    PERFORM public.dfc_z40_admin_set_payout_rules(tid,'fc','manual','[{"threshold":0,"admin_pct":10,"prize_pct":[25,18,12,10,8,6,5,3,2,1]}]'::jsonb);
  EXCEPTION WHEN OTHERS THEN caught:=true; END;
  IF NOT caught THEN RAISE EXCEPTION 'Se permitió cambiar la liquidación definitiva'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir torneo ficticio y reglas';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;
