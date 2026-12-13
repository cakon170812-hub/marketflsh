-- Isolated DB only, after cup_shop_staged_disabled.sql. Fixture writes roll back.
DO $test$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); req uuid:=gen_random_uuid(); r jsonb; r2 jsonb; card uuid; before_wallet numeric;
BEGIN
 BEGIN
  INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data)
  VALUES(a,'authenticated','authenticated','cup-shop-'||a||'@example.invalid','{}','{}'),
        (b,'authenticated','authenticated','cup-shop-'||b||'@example.invalid','{}','{}');
  UPDATE dfc_private.cup_feature_control SET enabled=true WHERE id=1;
  UPDATE dfc_private.cup_shop_config SET enabled=true,points_per_diamond=1000,minimum_points=1000 WHERE id=1;
  UPDATE public.dfc_z15_admin_diamond_vault SET balance=100 WHERE id=1;
  PERFORM dfc_private.cup_credit_score(a,'hand','shop-test-1','normal',10000);
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  SELECT coalesce((SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a),0) INTO before_wallet;
  r:=public.dfc_cup_shop_exchange(req,5000,NULL,5);
  r2:=public.dfc_cup_shop_exchange(req,5000,NULL,5);
  card:=(r->>'card_id')::uuid;
  IF card IS NULL OR r2->>'card_id' IS DISTINCT FROM r->>'card_id' OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>95 OR
   dfc_private.cup_shop_available(a)<>5000 OR (SELECT total_points FROM dfc_private.cup_score_totals WHERE user_id=a)<>10000 OR
   coalesce((SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a),0)<>before_wallet THEN RAISE EXCEPTION 'Incorrect reservation, history, or duplicate'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_diamond_prizes_pending() WHERE prize_id=card AND amount=5) THEN RAISE EXCEPTION 'Card not listed'; END IF;
  PERFORM set_config('request.jwt.claim.sub',b::text,true);
  PERFORM public.dfc_z37_diamond_prize_redeem(card);
  IF (SELECT claimed_at FROM public.dfc_z37_points_diamond_cards WHERE id=card) IS NOT NULL THEN RAISE EXCEPTION 'Other account claimed card'; END IF;
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  PERFORM public.dfc_z37_diamond_prize_redeem(card);
  PERFORM public.dfc_z37_diamond_prize_redeem(card);
  IF (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a)<>before_wallet+5 THEN RAISE EXCEPTION 'Card not credited exactly once'; END IF;
  IF (public.dfc_cup_score_status()->>'vip')::integer<>1 THEN RAISE EXCEPTION 'VIP lost by spending'; END IF;
  UPDATE public.dfc_z15_admin_diamond_vault SET balance=0 WHERE id=1;
  BEGIN
   PERFORM public.dfc_cup_shop_exchange(gen_random_uuid(),5000,NULL,5);
   RAISE SQLSTATE 'DF996' USING MESSAGE='Insufficient vault was allowed';
  EXCEPTION WHEN raise_exception THEN
   IF SQLERRM<>'Diamantes administrativos insuficientes; no se descontaron puntos' THEN RAISE; END IF;
  END;
  IF dfc_private.cup_shop_available(a)<>5000 THEN RAISE EXCEPTION 'Lost points on failed exchange'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback all fixture rows';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;
