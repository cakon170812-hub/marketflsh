-- REVIEW ONLY. Requires terms-consent-refunds.sql and bot identities.
-- No live registration is changed by this file until the whole candidate is applied.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.cancel_human_tournament_signup_candidate(
 p_event uuid,p_user uuid,p_reason text
) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE t public.dfc_z37_tournaments%rowtype;p public.dfc_z37_tournament_players%rowtype;f numeric;d numeric;ref text;
BEGIN
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 SELECT * INTO STRICT p FROM public.dfc_z37_tournament_players WHERE tournament_id=p_event AND user_id=p_user FOR UPDATE;
 IF p.signup_cancelled_at IS NOT NULL THEN RETURN true; END IF;
 IF p.status<>'registered' OR p.entry_confirmed_at IS NOT NULL OR t.state NOT IN ('open','locked') THEN
  RAISE EXCEPTION 'Inscripción no cancelable';
 END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=p_event AND i.user_id=p_user) THEN
  RAISE EXCEPTION 'La devolución de un bot debe regresar a su cartera administrativa';
 END IF;
 IF p_reason NOT IN ('cancelled','expired','tournament_cancelled') OR p_reason IS NULL THEN RAISE EXCEPTION 'Motivo inválido'; END IF;
 f:=CASE WHEN p.signup_currency IN ('fc','both') THEN p.signup_amount ELSE 0 END;
 d:=CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END;
 IF p.signup_currency IS NULL OR p.signup_amount IS NULL THEN RAISE EXCEPTION 'Falta recibo de inscripción'; END IF;
 ref:='DFC:TOURNAMENT:CANCEL:'||p_event||':'||p_user;
 PERFORM dfc_private.issue_tournament_refund_candidate(p_event,p_user,ref||':fc','fc',f,p_reason);
 PERFORM dfc_private.issue_tournament_refund_candidate(p_event,p_user,ref||':diamonds','diamonds',d,p_reason);
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=fc_signup_gross-f,diamond_signup_gross=diamond_signup_gross-d,updated_at=clock_timestamp()
 WHERE tournament_id=p_event AND fc_signup_gross>=f AND diamond_signup_gross>=d;
 IF NOT FOUND THEN RAISE EXCEPTION 'No se pudo conciliar el fondo de inscripción'; END IF;
 UPDATE public.dfc_z37_tournament_players SET signup_cancelled_at=clock_timestamp() WHERE tournament_id=p_event AND user_id=p_user;
 UPDATE dfc_private.tournament_terms_consent_candidate c SET decision=CASE WHEN p_reason='expired' THEN 'expired' ELSE 'cancelled' END,
  decided_at=clock_timestamp()
 WHERE c.tournament_id=p_event AND c.user_id=p_user AND c.decision='pending';
 RETURN true;
END;
$function$;

-- The new version must already have been fully validated against the same
-- server rules as the draft admin editor. This function records consent
-- and charges only the differences in the chosen new currency/currencies.
CREATE OR REPLACE FUNCTION public.dfc_web_confirm_tournament_terms_candidate(
 p_revision uuid,p_currency text,p_expected_fc numeric,p_expected_diamonds numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid();ev uuid;t public.dfc_z37_tournaments%rowtype;r dfc_private.tournament_terms_revision_candidate%rowtype;
 c dfc_private.tournament_terms_consent_candidate%rowtype;p public.dfc_z37_tournament_players%rowtype;
 m text;f numeric;d numeric;delta_f numeric;delta_d numeric;balance_after numeric;ref text;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT tournament_id INTO STRICT ev FROM dfc_private.tournament_terms_revision_candidate WHERE id=p_revision;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 SELECT * INTO STRICT r FROM dfc_private.tournament_terms_revision_candidate WHERE id=p_revision FOR UPDATE;
 SELECT * INTO STRICT c FROM dfc_private.tournament_terms_consent_candidate WHERE revision_id=p_revision AND user_id=uid FOR UPDATE;
 SELECT * INTO STRICT p FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND user_id=uid FOR UPDATE;
 IF c.decision='accepted' THEN
  IF c.new_fc IS DISTINCT FROM p_expected_fc OR c.new_diamonds IS DISTINCT FROM p_expected_diamonds THEN RAISE EXCEPTION 'La confirmación ya fue registrada con otros importes'; END IF;
  RETURN jsonb_build_object('status','accepted','version',r.version);
 END IF;
 IF c.decision<>'pending' OR r.state<>'pending' OR t.state<>'open' OR clock_timestamp()>=r.confirm_until
  OR p.signup_cancelled_at IS NOT NULL OR p.entry_confirmed_at IS NOT NULL OR p.status<>'registered' THEN RAISE EXCEPTION 'La confirmación ya no está disponible'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=ev AND i.user_id=uid)
 THEN RAISE EXCEPTION 'El bot requiere confirmación administrativa'; END IF;
 m:=r.proposed_terms->>'signup_mode';
 IF p_currency IS NULL OR m IS NULL OR p_currency NOT IN ('free','fc','diamonds','both')
  OR NOT (p_currency=m OR (m='either' AND p_currency IN ('fc','diamonds'))) THEN RAISE EXCEPTION 'Moneda inválida'; END IF;
 f:=CASE WHEN p_currency IN ('fc','both') THEN (r.proposed_terms->>'entry_fc')::numeric ELSE 0 END;
 d:=CASE WHEN p_currency IN ('diamonds','both') THEN (r.proposed_terms->>'entry_diamonds')::numeric ELSE 0 END;
 IF f IS NULL OR d IS NULL OR f<0 OR d<0 OR f>1000000 OR d>1000000 OR trunc(f,2)<>f OR trunc(d,3)<>d
 OR f IS DISTINCT FROM p_expected_fc OR d IS DISTINCT FROM p_expected_diamonds THEN RAISE EXCEPTION 'Cambió el importe'; END IF;
 IF (CASE WHEN p.signup_currency IN ('fc','both') THEN p.signup_amount ELSE 0 END) IS DISTINCT FROM c.old_fc
 OR (CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END) IS DISTINCT FROM c.old_diamonds
 THEN RAISE EXCEPTION 'El recibo anterior no coincide'; END IF;
 delta_f:=f-c.old_fc;delta_d:=d-c.old_diamonds;ref:='DFC:TOURNAMENT:TERMS:'||p_revision||':'||uid;
 IF delta_f>0 THEN
  UPDATE public.rf_profiles SET balance=balance-delta_f,updated_at=clock_timestamp() WHERE id=uid AND balance>=delta_f RETURNING balance INTO balance_after;
  IF NOT FOUND THEN RAISE EXCEPTION 'Flash Coin insuficiente'; END IF;
  INSERT INTO public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference) VALUES(uid,-delta_f,balance_after,'TORNEO_CAMBIO_INSCRIPCION',ref||':fc');
 ELSIF delta_f<0 THEN
  PERFORM dfc_private.issue_tournament_refund_candidate(ev,uid,ref||':fc','fc',-delta_f,'terms_difference');
 END IF;
 IF delta_d>0 THEN
  IF NOT public.dfc_z9_diamond_transfer(uid,NULL,delta_d,ref||':diamonds','TORNEO_CAMBIO_INSCRIPCION',true,jsonb_build_object('tournament_id',ev))
  THEN RAISE EXCEPTION 'Cargo de diamantes no confirmado'; END IF;
 ELSIF delta_d<0 THEN
  PERFORM dfc_private.issue_tournament_refund_candidate(ev,uid,ref||':diamonds','diamonds',-delta_d,'terms_difference');
 END IF;
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=fc_signup_gross+delta_f,diamond_signup_gross=diamond_signup_gross+delta_d,updated_at=clock_timestamp()
 WHERE tournament_id=ev AND fc_signup_gross+delta_f>=0 AND diamond_signup_gross+delta_d>=0;
 IF NOT FOUND THEN RAISE EXCEPTION 'Fondos del torneo no conciliados'; END IF;
 UPDATE public.dfc_z37_tournament_players SET signup_currency=p_currency,
  signup_amount=CASE WHEN p_currency='diamonds' THEN d ELSE f END,signup_both_diamonds=CASE WHEN p_currency='both' THEN d ELSE 0 END
 WHERE tournament_id=ev AND user_id=uid;
 UPDATE dfc_private.tournament_terms_consent_candidate SET decision='accepted',new_fc=f,new_diamonds=d,decided_at=clock_timestamp()
 WHERE revision_id=p_revision AND user_id=uid;
 RETURN jsonb_build_object('status','accepted','version',r.version,'delta_fc',delta_f,'delta_diamonds',delta_d);
END;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_decline_tournament_terms_candidate(p_revision uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid();ev uuid;r dfc_private.tournament_terms_revision_candidate%rowtype;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT tournament_id INTO STRICT ev FROM dfc_private.tournament_terms_revision_candidate WHERE id=p_revision;
 PERFORM 1 FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 SELECT * INTO STRICT r FROM dfc_private.tournament_terms_revision_candidate WHERE id=p_revision FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_terms_consent_candidate WHERE revision_id=p_revision AND user_id=uid) THEN RAISE EXCEPTION 'No estás inscrito'; END IF;
 IF r.state<>'pending' OR clock_timestamp()>=r.confirm_until THEN RAISE EXCEPTION 'La confirmación ya no está disponible'; END IF;
 RETURN dfc_private.cancel_human_tournament_signup_candidate(ev,uid,'cancelled');
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.cancel_human_tournament_signup_candidate(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_web_confirm_tournament_terms_candidate(uuid,text,numeric,numeric),public.dfc_web_decline_tournament_terms_candidate(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_confirm_tournament_terms_candidate(uuid,text,numeric,numeric),public.dfc_web_decline_tournament_terms_candidate(uuid) TO authenticated;
COMMIT;
