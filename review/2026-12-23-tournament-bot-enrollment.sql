-- REVIEW ONLY. Depends on cupos and tournament-bot-identities candidates.
-- Do not activate until every cancellation path and prize settlement is bot-aware.
-- Bot accounts never pay from a human wallet. All costs are server-derived.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.enroll_tournament_bot_candidate(
 p_tournament uuid,p_bot uuid,p_rebuy_enabled boolean,p_rebuy_limit integer,
 p_currency text,p_expected_fc numeric,p_expected_diamonds numeric,p_request uuid
) RETURNS uuid LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE ev public.dfc_z37_tournaments%rowtype; uid uuid; old record; f numeric; d numeric; wallet_balance numeric; amount numeric;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 IF p_request IS NULL THEN RAISE EXCEPTION 'Solicitud incompleta'; END IF;
 SELECT * INTO STRICT ev FROM public.dfc_z37_tournaments WHERE id=p_tournament FOR UPDATE;
 SELECT r.*,i.bot_profile_id,i.rebuy_enabled,i.rebuy_limit,p.signup_currency INTO old
 FROM dfc_private.tournament_bot_funds_candidate r JOIN dfc_private.tournament_bot_instances_candidate i ON i.tournament_id=r.tournament_id AND i.user_id=r.user_id
 JOIN public.dfc_z37_tournament_players p ON p.tournament_id=r.tournament_id AND p.user_id=r.user_id WHERE r.id=p_request;
 IF FOUND THEN
  IF old.tournament_id<>p_tournament OR old.bot_profile_id<>p_bot OR old.operation<>'signup'
   OR old.fc_amount IS DISTINCT FROM p_expected_fc OR old.diamond_amount IS DISTINCT FROM p_expected_diamonds
   OR old.signup_currency IS DISTINCT FROM p_currency OR old.rebuy_enabled IS DISTINCT FROM p_rebuy_enabled
   OR old.rebuy_limit IS DISTINCT FROM p_rebuy_limit THEN RAISE EXCEPTION 'Referencia de inscripción ya utilizada'; END IF;
  RETURN old.user_id;
 END IF;
 IF ev.state<>'open' OR clock_timestamp()>=least(ev.registration_closes_at,ev.starts_at)
 THEN RAISE EXCEPTION 'Inscripción cerrada'; END IF;
 IF ev.max_players IS NULL THEN RAISE EXCEPTION 'Configura la cantidad máxima de participantes'; END IF;
 IF (SELECT count(*) FROM public.dfc_z37_tournament_players WHERE tournament_id=p_tournament AND signup_cancelled_at IS NULL)>=ev.max_players
 THEN RAISE EXCEPTION 'Torneo lleno'; END IF;
 IF p_currency IS NULL OR NOT (p_currency=ev.signup_mode OR (ev.signup_mode='either' AND p_currency IN ('fc','diamonds'))) OR p_currency='either'
 THEN RAISE EXCEPTION 'Modalidad de inscripción incorrecta'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.dfc_bot_plan WHERE tournament_id=p_tournament AND currency=p_currency)
 THEN RAISE EXCEPTION 'Configura el plan de bots y su moneda'; END IF;
 f:=CASE WHEN p_currency IN ('fc','both') THEN ev.entry_fc ELSE 0 END;
 d:=CASE WHEN p_currency IN ('diamonds','both') THEN ev.entry_diamonds ELSE 0 END;
 amount:=CASE WHEN p_currency='diamonds' THEN d ELSE f END;
 IF f IS DISTINCT FROM p_expected_fc OR d IS DISTINCT FROM p_expected_diamonds THEN RAISE EXCEPTION 'Cambió el importe'; END IF;
 IF p_currency='free' AND (ev.guaranteed_fc<=0 OR ev.funded_fc<ev.guaranteed_fc) THEN RAISE EXCEPTION 'Falta reservar el premio'; END IF;
 uid:=dfc_private.reserve_tournament_bot_identity_candidate(p_tournament,p_bot,p_rebuy_enabled,p_rebuy_limit);
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=p_tournament AND user_id=uid)
 THEN RAISE EXCEPTION 'Este bot ya está inscrito'; END IF;
 -- Lock order: tournament -> identity -> FC bot fund -> diamond bot fund.
 IF f>0 THEN
  UPDATE public.rf_domino_bot_fund_v17 SET balance=balance-f,updated_at=clock_timestamp()
  WHERE id=1 AND balance>=f RETURNING balance INTO wallet_balance;
  IF NOT FOUND THEN RAISE EXCEPTION 'Saldo Flash Coin de bots insuficiente'; END IF;
  INSERT INTO public.rf_domino_bot_fund_moves_v17(delta,balance_after,movement_type,user_id)
  VALUES(-f,wallet_balance,'TORNEO_BOT_INSCRIPCION',uid);
 END IF;
 IF d>0 THEN
  UPDATE public.dfc_bot_diamond_vault_z9 SET balance=balance-d,updated_at=clock_timestamp() WHERE id=1 AND balance>=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diamantes de bots insuficientes'; END IF;
 END IF;
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds)
 VALUES(p_tournament,uid,p_currency,amount,CASE WHEN p_currency='both' THEN d ELSE 0 END);
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=fc_signup_gross+f,diamond_signup_gross=diamond_signup_gross+d,updated_at=clock_timestamp()
 WHERE tournament_id=p_tournament;
 IF NOT FOUND THEN RAISE EXCEPTION 'No existen fondos del torneo'; END IF;
 INSERT INTO dfc_private.tournament_bot_funds_candidate(id,tournament_id,user_id,operation,fc_amount,diamond_amount)
 VALUES(p_request,p_tournament,uid,'signup',f,d);
 RETURN uid;
END;
$function$;
CREATE OR REPLACE FUNCTION dfc_private.withdraw_tournament_bot_candidate(p_tournament uuid,p_bot uuid,p_request uuid)
 RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE ev public.dfc_z37_tournaments%rowtype; i dfc_private.tournament_bot_instances_candidate%rowtype; p public.dfc_z37_tournament_players%rowtype;
 old record; f numeric; d numeric; wallet_balance numeric;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 IF p_request IS NULL THEN RAISE EXCEPTION 'Solicitud incompleta'; END IF;
 SELECT * INTO STRICT ev FROM public.dfc_z37_tournaments WHERE id=p_tournament FOR UPDATE;
 SELECT r.*,b.bot_profile_id INTO old FROM dfc_private.tournament_bot_funds_candidate r JOIN dfc_private.tournament_bot_instances_candidate b
 ON b.tournament_id=r.tournament_id AND b.user_id=r.user_id WHERE r.id=p_request;
 IF FOUND THEN
  IF old.tournament_id<>p_tournament OR old.bot_profile_id<>p_bot OR old.operation<>'refund' THEN RAISE EXCEPTION 'Referencia reutilizada'; END IF;
  RETURN true;
 END IF;
 IF ev.state<>'open' OR clock_timestamp()>=least(ev.registration_closes_at,ev.starts_at) THEN RAISE EXCEPTION 'Retiro cerrado'; END IF;
 SELECT * INTO STRICT i FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_tournament AND bot_profile_id=p_bot AND withdrawn_at IS NULL FOR UPDATE;
 SELECT * INTO STRICT p FROM public.dfc_z37_tournament_players WHERE tournament_id=p_tournament AND user_id=i.user_id FOR UPDATE;
 IF p.status<>'registered' OR p.signup_cancelled_at IS NOT NULL OR p.entry_confirmed_at IS NOT NULL THEN RAISE EXCEPTION 'El bot ya no puede retirarse'; END IF;
 f:=CASE WHEN p.signup_currency IN ('fc','both') THEN p.signup_amount ELSE 0 END;
 d:=CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END;
 IF f>0 THEN
  UPDATE public.rf_domino_bot_fund_v17 SET balance=balance+f,updated_at=clock_timestamp() WHERE id=1 RETURNING balance INTO wallet_balance;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta cartera de bots'; END IF;
  INSERT INTO public.rf_domino_bot_fund_moves_v17(delta,balance_after,movement_type,user_id)
  VALUES(f,wallet_balance,'TORNEO_BOT_DEVOLUCION',i.user_id);
 END IF;
 IF d>0 THEN
  UPDATE public.dfc_bot_diamond_vault_z9 SET balance=balance+d,updated_at=clock_timestamp() WHERE id=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta cartera de diamantes de bots'; END IF;
 END IF;
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=fc_signup_gross-f,diamond_signup_gross=diamond_signup_gross-d,updated_at=clock_timestamp()
 WHERE tournament_id=p_tournament AND fc_signup_gross>=f AND diamond_signup_gross>=d;
 IF NOT FOUND THEN RAISE EXCEPTION 'Fondos del torneo no conciliados'; END IF;
 UPDATE public.dfc_z37_tournament_players SET signup_cancelled_at=clock_timestamp() WHERE tournament_id=p_tournament AND user_id=i.user_id;
 UPDATE dfc_private.tournament_bot_instances_candidate SET withdrawn_at=clock_timestamp() WHERE id=i.id;
 INSERT INTO dfc_private.tournament_bot_funds_candidate(id,tournament_id,user_id,operation,fc_amount,diamond_amount)
 VALUES(p_request,p_tournament,i.user_id,'refund',f,d);
 RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.enroll_tournament_bot_candidate(uuid,uuid,boolean,integer,text,numeric,numeric,uuid),
 dfc_private.withdraw_tournament_bot_candidate(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
COMMIT;
