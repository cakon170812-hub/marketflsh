DO $test$
DECLARE u uuid:=gen_random_uuid(); leader_id uuid; cfg jsonb;
BEGIN
 BEGIN
  INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(u,'authenticated','authenticated','cup-permission-test-'||u||'@example.invalid','{}','{}');
  PERFORM set_config('request.jwt.claim.sub',u::text,true);
  BEGIN
    PERFORM public.dfc_cup_admin_config('{"cup_reward":999}'::jsonb);
    RAISE SQLSTATE 'DF996' USING MESSAGE='Non-admin accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
   PERFORM public.dfc_cup_claim_cycle(1);
   RAISE SQLSTATE 'DF996' USING MESSAGE='Dormant cup accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Copa todavía no disponible' THEN RAISE; END IF; END;
  SELECT id INTO STRICT leader_id FROM public.rf_profiles WHERE role='leader' ORDER BY id LIMIT 1;
  PERFORM set_config('request.jwt.claim.sub',leader_id::text,true);
  cfg:=public.dfc_cup_admin_config('{"cup_currency":"fc_chest","cup_reward":12,"vip_currency":"fc","vip_bonus":20,"vip_bonus_enabled":true,"interval_unit":"month","interval_count":2}'::jsonb);
  IF cfg->>'cup_currency'<>'fc_chest' OR (cfg->>'cup_reward')::numeric<>12 OR cfg->>'vip_currency'<>'fc' OR cfg->>'interval_unit'<>'month' OR (cfg->>'interval_count')::int<>2 THEN RAISE EXCEPTION 'Config incorrection'; END IF;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Rollback';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;