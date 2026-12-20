-- Stage I: prove actual card ownership/redemption and request replay safety.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
DO $cards$
DECLARE match_key uuid:='50000000-0000-0000-0000-000000000011'; w uuid:='50000000-0000-0000-0000-000000000001'; card_fc uuid; card_dia uuid;
BEGIN
 SELECT id INTO STRICT card_fc FROM public.dfc_z31_gift_cards WHERE points_match_id=match_key AND recipient_id=w AND amount=1 AND points_full_prize AND redeemed_at IS NULL;
 SELECT id INTO STRICT card_dia FROM public.dfc_z37_points_diamond_cards WHERE match_id=match_key AND user_id=w AND amount=4 AND claimed_at IS NULL;
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=match_key AND user_id=w AND fc_card_issued AND paid_at IS NOT NULL)
 THEN RAISE EXCEPTION 'exact award/exit lifecycle did not finish';END IF;
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id=match_key AND replay_v2 AND state='settled') THEN
  RAISE EXCEPTION 'legacy replay flag not enabled on settlement';
 END IF;
 PERFORM set_config('fixture.fc_card',card_fc::text,true);
 PERFORM set_config('fixture.dia_card',card_dia::text,true);
END $cards$;
SET LOCAL ROLE dfc_fixture_points_client;
SELECT set_config('fixture.synthetic_actor','50000000-0000-0000-0000-000000000002',true);
DO $forbidden$
BEGIN
 BEGIN
  PERFORM public.dfc_lab_gift_redeem_v008(current_setting('fixture.fc_card')::uuid);
  RAISE EXCEPTION 'expected foreign owner rejection';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'Tarjeta no encontrada' THEN RAISE;END IF;END;
 IF (public.dfc_z37_diamond_prize_redeem(current_setting('fixture.dia_card')::uuid)->>'redeemed')::boolean IS DISTINCT FROM false
 THEN RAISE EXCEPTION 'foreign diamonds accepted';END IF;
END $forbidden$;
SELECT set_config('fixture.synthetic_actor','50000000-0000-0000-0000-000000000001',true);
DO $claim$
DECLARE out jsonb;
BEGIN
 out:=public.dfc_lab_gift_redeem_v008(current_setting('fixture.fc_card')::uuid);
 IF (out->>'ok')::boolean IS DISTINCT FROM true OR (out->>'amount')::numeric IS DISTINCT FROM 1::numeric THEN RAISE EXCEPTION 'exact FC claim failed: %',out;END IF;
 out:=public.dfc_lab_gift_redeem_v008(current_setting('fixture.fc_card')::uuid);
 IF (out->>'already_redeemed')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'exact FC repeat was not rejected: %',out;END IF;
 out:=public.dfc_z37_diamond_prize_redeem(current_setting('fixture.dia_card')::uuid);
 IF (out->>'redeemed')::boolean IS DISTINCT FROM true OR (out->>'amount')::numeric IS DISTINCT FROM 4::numeric THEN RAISE EXCEPTION 'exact diamond claim failed: %',out;END IF;
 out:=public.dfc_z37_diamond_prize_redeem(current_setting('fixture.dia_card')::uuid);
 IF (out->>'redeemed')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'exact diamond repeat was not rejected: %',out;END IF;
END $claim$;
RESET ROLE;
DO $balances$
DECLARE w uuid:='50000000-0000-0000-0000-000000000001';
BEGIN
 IF (SELECT balance FROM public.rf_profiles WHERE id=w)<>20.825 OR
    (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w)<>26.520 OR
    (SELECT count(*) FROM public.rf_wallet_ledger WHERE user_id=w AND reference='DFC-Z31-CARD:'||current_setting('fixture.fc_card'))<>1 OR
    (SELECT count(*) FROM public.dfc_diamond_moves_z9 WHERE recipient=w AND event_key='points-card:'||current_setting('fixture.dia_card'))<>1 OR
    (SELECT count(*) FROM public.dfc_diamond_moves_z9 WHERE recipient=w AND event_key='points-diamond-principal:50000000-0000-0000-0000-000000000011:'||w)<>1
 THEN RAISE EXCEPTION 'wallet/ledger duplicate or missing actual award';END IF;
END $balances$;

-- Legacy settled match created earlier remains eligible for the same quote.
UPDATE public.dfc_z37_points_configs SET enabled=true WHERE name='Synthetic individual';
SELECT set_config('fixture.legacy_replay_match',(SELECT m.id::text FROM public.dfc_z37_points_matches m JOIN public.dfc_z37_points_configs c ON m.config_id=c.id WHERE c.name='Synthetic individual'),true);
SET LOCAL ROLE dfc_fixture_points_client;
SELECT set_config('fixture.synthetic_actor','00000000-0000-0000-0000-000000000111',true);
DO $legacy$
DECLARE q jsonb:='{"players":4,"target_points":10,"entry_fc":0.5,"entry_diamonds":5,"admin_pct":0,"diamond_admin_pct":10,"pass_fee_fc":0.125,"scoring_mode":"individual"}'; r jsonb;
BEGIN
 r:=public.dfc_points_replay_choice_terms(current_setting('fixture.legacy_replay_match')::uuid,'check',q);
 IF r->>'state'<>'pending' OR (r->>'minimum_fc')::numeric IS DISTINCT FROM 0::numeric OR
 (r->>'wallet_fc')::numeric IS DISTINCT FROM 19.500::numeric THEN RAISE EXCEPTION 'legacy current replay quote was changed: %',r;END IF;
END $legacy$;
RESET ROLE;
