-- REVIEW ONLY: persistent VIP stages, immutable version per cup, one reward per stage.
-- Only trusted score writers may call advance_copa_vip_path_candidate.
BEGIN;
CREATE FUNCTION dfc_private.advance_copa_vip_path_candidate(p_user uuid,p_tournament uuid,p_config bigint,p_net bigint)
 RETURNS jsonb LANGUAGE plpgsql SET search_path='' AS $$
DECLARE sid bigint; n integer; last_level integer; total numeric; status jsonb;
BEGIN
 IF p_user IS NULL OR p_config IS NULL OR p_net IS NULL THEN RAISE EXCEPTION 'Configuración VIP incompleta';END IF;
 PERFORM dfc_private.cup_user_lock_candidate(p_user);
 SELECT level_count INTO STRICT n FROM dfc_private.copa_vip_config_candidate
 WHERE id=p_config AND (p_tournament IS NULL OR tournament_id=p_tournament);
 IF (SELECT count(*) FROM dfc_private.copa_vip_level_candidate WHERE config_id=p_config)<>n THEN RAISE EXCEPTION 'Configuración VIP sin todos sus niveles';END IF;
 INSERT INTO dfc_private.copa_vip_scope_candidate(user_id,tournament_id) VALUES(p_user,p_tournament) ON CONFLICT DO NOTHING;
 SELECT id INTO STRICT sid FROM dfc_private.copa_vip_scope_candidate WHERE user_id=p_user AND tournament_id IS NOT DISTINCT FROM p_tournament FOR UPDATE;
 SELECT coalesce(max(p.vip_level),0),coalesce(sum(l.target_points),0) INTO last_level,total
 FROM dfc_private.copa_vip_path_candidate p JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level WHERE p.scope_id=sid;
 WHILE last_level<n AND (last_level=0 OR p_net>=total) LOOP
  last_level:=last_level+1;
  INSERT INTO dfc_private.copa_vip_path_candidate(scope_id,vip_level,config_id) VALUES(sid,last_level,p_config);
  SELECT total+target_points INTO STRICT total FROM dfc_private.copa_vip_level_candidate WHERE config_id=p_config AND vip_level=last_level;
 END LOOP;
 WITH stages AS (
  SELECT p.vip_level,l.reward_amount,l.reward_currency,sum(l.target_points) OVER(ORDER BY p.vip_level) threshold
  FROM dfc_private.copa_vip_path_candidate p JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level WHERE p.scope_id=sid
 )
 UPDATE dfc_private.copa_vip_path_candidate p SET reward_earned_at=clock_timestamp(),
 reward_claimed_at=CASE WHEN s.reward_currency='none' OR s.reward_amount=0 THEN clock_timestamp() ELSE NULL END
 FROM stages s WHERE p.scope_id=sid AND p.vip_level=s.vip_level AND p.reward_earned_at IS NULL AND p_net>=s.threshold;
 status:=dfc_private.copa_vip_path_status_candidate(sid,p_net);
 RETURN status||jsonb_build_object('scope_id',sid);
END $$;
CREATE FUNCTION dfc_private.claim_copa_vip_path_reward_candidate(p_scope bigint,p_level integer)
 RETURNS jsonb LANGUAGE plpgsql SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); r record; gift uuid;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501';END IF;
 PERFORM dfc_private.cup_user_lock_candidate(uid);
 SELECT p.reward_earned_at,p.reward_claimed_at,l.reward_amount,l.reward_currency,c.created_by INTO STRICT r
 FROM dfc_private.copa_vip_scope_candidate s JOIN dfc_private.copa_vip_path_candidate p ON p.scope_id=s.id
 JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level
 JOIN dfc_private.copa_vip_config_candidate c ON c.id=p.config_id
 WHERE s.id=p_scope AND s.user_id=uid AND p.vip_level=p_level FOR UPDATE OF p;
 IF r.reward_earned_at IS NULL THEN RAISE EXCEPTION 'Todavía no has completado este nivel';END IF;
 IF r.reward_claimed_at IS NULL THEN
  IF r.reward_amount>0 AND r.reward_currency<>'none' THEN
   gift:=dfc_private.cup_pay_reward(uid,r.reward_amount,r.reward_currency,'DFC-VIP-PATH:'||p_scope||':'||p_level,r.created_by);
  END IF;
  UPDATE dfc_private.copa_vip_path_candidate SET reward_claimed_at=clock_timestamp() WHERE scope_id=p_scope AND vip_level=p_level RETURNING reward_claimed_at INTO r.reward_claimed_at;
 END IF;
 RETURN jsonb_build_object('level',p_level,'amount',r.reward_amount,'currency',r.reward_currency,'claimed_at',r.reward_claimed_at);
END $$;
REVOKE ALL ON FUNCTION dfc_private.advance_copa_vip_path_candidate(uuid,uuid,bigint,bigint),dfc_private.claim_copa_vip_path_reward_candidate(bigint,integer) FROM PUBLIC,anon,authenticated;
COMMIT;
