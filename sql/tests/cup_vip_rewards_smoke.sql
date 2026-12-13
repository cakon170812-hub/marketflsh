-- Run after both draft SQL files in an isolated database. All fixture writes roll back.
DO $test$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); req uuid:=gen_random_uuid();
  r jsonb; first_claim jsonb; initial_vault numeric; initial_wallet numeric; fc_before numeric; fc_user_before numeric; card uuid;
BEGIN
 BEGIN
  INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data)
  VALUES(a,'authenticated','authenticated','cup-test-'||a||'@example.invalid','{}','{}'),
        (b,'authenticated','authenticated','cup-test-'||b||'@example.invalid','{}','{}');
  UPDATE dfc_private.cup_feature_control SET enabled=true WHERE id=1;
  UPDATE dfc_private.cup_reward_config SET cup_reward=5,cup_claims_enabled=true,
   vip_bonus_enabled=true,vip_bonus=7,interval_unit='day',interval_count=1 WHERE id=1;
  PERFORM dfc_private.cup_credit_score(a,'hand','test-open','normal',9900);
  PERFORM dfc_private.cup_credit_score(a,'match','test-pair','points',220);
  PERFORM dfc_private.cup_credit_score(b,'match','test-pair','points',220);
  PERFORM dfc_private.cup_credit_score(a,'match','test-pair','points',220);
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  r:=public.dfc_cup_score_status();
  IF (r->>'progress')::bigint<>120 OR (r->>'vip')::int<>1 OR jsonb_array_length(r->'pending_rewards')<>1
  OR (SELECT total_points FROM dfc_private.cup_score_totals WHERE user_id=b)<>220 THEN RAISE EXCEPTION 'Wrong points, pair or rollover'; END IF;
  -- Seed only temporary vault capacity; all changes rolled back.
  UPDATE public.dfc_z15_admin_diamond_vault SET balance=100 WHERE id=1;
  SELECT balance INTO initial_vault FROM public.dfc_z15_admin_diamond_vault WHERE id=1;
  SELECT coalesce((SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a),0) INTO initial_wallet;
  first_claim:=public.dfc_cup_claim_cycle(1);
  r:=public.dfc_cup_claim_cycle(1);
  IF r IS DISTINCT FROM first_claim OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>initial_vault-5 OR
   (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a)<>initial_wallet+5 THEN RAISE EXCEPTION 'Incorrect or duplicated cycle payout'; END IF;
  -- Tournament winner contributes to the same total.
  PERFORM dfc_private.cup_credit_score(a,'hand','test-tournament','tournament',89880);
  r:=public.dfc_cup_score_status();
  IF (r->>'vip')::int<>10 OR NOT (r->>'vip_bonus_claimable')::boolean THEN RAISE EXCEPTION 'VIP10 not unlocked'; END IF;
  first_claim:=public.dfc_cup_claim_vip(req);
  r:=public.dfc_cup_claim_vip(req);
  IF r IS DISTINCT FROM first_claim OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>initial_vault-12 THEN RAISE EXCEPTION 'Duplicate VIP payout'; END IF;
  BEGIN
   PERFORM public.dfc_cup_claim_vip(gen_random_uuid());
   RAISE SQLSTATE 'DF996' USING MESSAGE='Duplicate interval claim permitted';
  EXCEPTION WHEN raise_exception THEN
   IF SQLERRM<>'La bonificación todavía no está disponible' THEN RAISE; END IF;
  END;
  UPDATE public.dfc_z15_admin_diamond_vault SET balance=0 WHERE id=1;
  BEGIN
   PERFORM public.dfc_cup_claim_cycle(2);
   RAISE SQLSTATE 'DF996' USING MESSAGE='Insufficient vault allowed';
  EXCEPTION WHEN raise_exception THEN
   IF SQLERRM<>'Premio pendiente: saldo administrativo insuficiente' THEN RAISE; END IF;
  END;
  IF (SELECT claimed_at FROM dfc_private.cup_cycle_rewards WHERE user_id=a AND cycle_no=2) IS NOT NULL THEN RAISE EXCEPTION 'Lost pending reward'; END IF;
  -- Verify that already-earned diamond rewards are immutable after a currency change.
  UPDATE dfc_private.cup_reward_config SET cup_currency='fc',cup_reward=12,updated_by=b WHERE id=1;
  PERFORM dfc_private.cup_credit_score(a,'hand','test-fc','normal',10000);
  IF (SELECT currency FROM dfc_private.cup_cycle_rewards WHERE user_id=a AND cycle_no=2)<>'diamonds' THEN RAISE EXCEPTION 'Changed previously earned reward'; END IF;
  UPDATE public.rf_admin_wallet SET balance=100 WHERE id=1;
  SELECT balance INTO fc_user_before FROM public.rf_profiles WHERE id=a;
  first_claim:=public.dfc_cup_claim_cycle(11);
  r:=public.dfc_cup_claim_cycle(11);
  IF first_claim IS DISTINCT FROM r OR r->>'currency'<>'fc' OR (SELECT balance FROM public.rf_admin_wallet WHERE id=1)<>88
   OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>fc_user_before+12 THEN RAISE EXCEPTION 'Direct FC wrong or double'; END IF;
  UPDATE dfc_private.cup_reward_config SET cup_currency='fc_chest',cup_reward=8,updated_by=b WHERE id=1;
  PERFORM dfc_private.cup_credit_score(a,'hand','test-chest','paid_pass',10000);
  first_claim:=public.dfc_cup_claim_cycle(12);
  r:=public.dfc_cup_claim_cycle(12);
  card:=(r->>'gift_id')::uuid;
  IF first_claim IS DISTINCT FROM r OR card IS NULL OR (SELECT balance FROM public.rf_admin_wallet WHERE id=1)<>80
   OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>fc_user_before+12 THEN RAISE EXCEPTION 'Chest reservation wrong'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z31_gift_cards g JOIN dfc_private.z40_funded_campaign c ON c.campaign_id=g.campaign_id WHERE g.id=card AND g.amount=8 AND c.funded=8) THEN RAISE EXCEPTION 'Missing funded chest'; END IF;
  r:=public.dfc_lab_gift_redeem_v008(card);
  IF NOT (r->>'ok')::boolean OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>fc_user_before+20 THEN RAISE EXCEPTION 'Chest redemption wrong'; END IF;
  PERFORM public.dfc_lab_gift_redeem_v008(card);
  IF (SELECT balance FROM public.rf_profiles WHERE id=a)<>fc_user_before+20 THEN RAISE EXCEPTION 'Chest duplicated'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback all fixture rows';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;
