-- REVIEW ONLY: existing personal Copa UI endpoints use the versioned path when present.
BEGIN;
CREATE OR REPLACE FUNCTION public.dfc_cup_score_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); v_points bigint; cfg dfc_private.cup_reward_config%rowtype; due timestamptz; rewards jsonb; sid bigint; path_status jsonb; tournament_rewards jsonb;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 v_points:=dfc_private.cup_effective_points_candidate(uid);
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 SELECT id INTO sid FROM dfc_private.copa_vip_scope_candidate WHERE user_id=uid AND tournament_id IS NULL;
 SELECT coalesce(jsonb_agg(jsonb_build_object('scope_id',s.id,'level',p.vip_level,'name',t.name,'amount',l.reward_amount,'currency',l.reward_currency) ORDER BY p.reward_earned_at,s.id,p.vip_level),'[]'::jsonb) INTO tournament_rewards
 FROM dfc_private.copa_vip_scope_candidate s JOIN public.dfc_z37_tournaments t ON t.id=s.tournament_id JOIN dfc_private.copa_vip_path_candidate p ON p.scope_id=s.id JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level
 WHERE s.user_id=uid AND p.reward_earned_at IS NOT NULL AND p.reward_claimed_at IS NULL;
 IF sid IS NOT NULL THEN
  path_status:=dfc_private.copa_vip_path_status_candidate(sid,v_points);
  SELECT coalesce(jsonb_agg(jsonb_build_object('cycle_no',p.vip_level,'amount',l.reward_amount,'currency',l.reward_currency,'earned_at',p.reward_earned_at) ORDER BY p.vip_level),'[]'::jsonb) INTO rewards
  FROM dfc_private.copa_vip_path_candidate p JOIN dfc_private.copa_vip_level_candidate l ON l.config_id=p.config_id AND l.vip_level=p.vip_level WHERE p.scope_id=sid AND p.reward_earned_at IS NOT NULL AND p.reward_claimed_at IS NULL;
  RETURN jsonb_build_object('enabled',(SELECT enabled FROM dfc_private.cup_feature_control WHERE id=1),'total_points',v_points,'available_points',v_points-coalesce((SELECT sum(points) FROM dfc_private.cup_exchanges WHERE user_id=uid),0),'completed_cups',path_status->'vip','cup_claims_enabled',cfg.cup_claims_enabled,'pending_rewards',rewards,'versioned_vip',true,'vip_bonus_enabled',false,'vip_bonus_claimable',false,'tournament_rewards',tournament_rewards)||path_status;
 END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.cycle_no),'[]'::jsonb) INTO rewards FROM
 (SELECT cycle_no,amount,currency,earned_at FROM dfc_private.cup_cycle_rewards WHERE user_id=uid AND claimed_at IS NULL ORDER BY cycle_no LIMIT 100) r;
 due:=dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count);
 RETURN jsonb_build_object('enabled',(SELECT enabled FROM dfc_private.cup_feature_control WHERE id=1),'total_points',v_points,'available_points',v_points-coalesce((select sum(points) from dfc_private.cup_exchanges where user_id=uid),0),'progress',CASE WHEN v_points<0 THEN v_points ELSE v_points%10000 END,'completed_cups',greatest(v_points,0)/10000,
 'vip',least(10,greatest(v_points,0)/10000),'target',10000,'cup_reward',cfg.cup_reward,'cup_currency',cfg.cup_currency,'cup_claims_enabled',cfg.cup_claims_enabled,
 'pending_rewards',rewards,'tournament_rewards',tournament_rewards,'vip_bonus_enabled',cfg.vip_bonus_enabled,'vip_bonus',cfg.vip_bonus,'vip_currency',cfg.vip_currency,
 'vip_bonus_due',CASE WHEN isfinite(due) THEN due END,
 'vip_bonus_claimable',v_points>=100000 AND cfg.vip_bonus_enabled AND due<=statement_timestamp());
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_claim_cycle(p_cycle bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_reward_config%rowtype; r dfc_private.cup_cycle_rewards%rowtype; card uuid; sid bigint;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RAISE EXCEPTION 'Copa todavía no disponible'; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(uid);
 SELECT id INTO sid FROM dfc_private.copa_vip_scope_candidate WHERE user_id=uid AND tournament_id IS NULL;
 IF sid IS NOT NULL THEN
  IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_reward_config WHERE id=1 AND cup_claims_enabled) THEN RAISE EXCEPTION 'Reclamos temporalmente desactivados';END IF;
  RETURN dfc_private.claim_copa_vip_path_reward_candidate(sid,p_cycle::integer)||jsonb_build_object('ok',true,'cycle',p_cycle);
 END IF;
 SELECT * INTO STRICT r FROM dfc_private.cup_cycle_rewards WHERE user_id=uid AND cycle_no=p_cycle FOR UPDATE;
 IF r.claimed_at IS NULL THEN
   SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1 FOR SHARE;
   IF NOT cfg.cup_claims_enabled THEN RAISE EXCEPTION 'Reclamos temporalmente desactivados'; END IF;
   card:=dfc_private.cup_pay_reward(uid,r.amount,r.currency,'DFC-CUP:'||uid||':'||p_cycle,coalesce(r.sponsor_id,cfg.updated_by));
   UPDATE dfc_private.cup_cycle_rewards SET claimed_at=clock_timestamp(),gift_id=card WHERE user_id=uid AND cycle_no=p_cycle RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'cycle',r.cycle_no,'amount',r.amount,'currency',r.currency,'gift_id',r.gift_id,'claimed_at',r.claimed_at);
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_claim_vip(p_request uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_reward_config%rowtype; v_points bigint; r dfc_private.cup_vip_bonus_claims%rowtype; card uuid;
BEGIN
 IF uid IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'Solicitud inválida'; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RAISE EXCEPTION 'Copa todavía no disponible'; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(uid);
 v_points:=dfc_private.cup_effective_points_candidate(uid);
 SELECT * INTO r FROM dfc_private.cup_vip_bonus_claims WHERE user_id=uid AND request_id=p_request;
 IF NOT FOUND THEN
   IF EXISTS(SELECT 1 FROM dfc_private.copa_vip_scope_candidate WHERE user_id=uid AND tournament_id IS NULL) THEN RAISE EXCEPTION 'Utiliza los premios de nivel de tu Copa VIP';END IF;
   IF v_points<100000 THEN RAISE EXCEPTION 'Debes alcanzar VIP 10'; END IF;
   SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1 FOR SHARE;
   IF NOT cfg.vip_bonus_enabled OR dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count)>clock_timestamp() THEN RAISE EXCEPTION 'La bonificación todavía no está disponible'; END IF;
   card:=dfc_private.cup_pay_reward(uid,cfg.vip_bonus,cfg.vip_currency,'DFC-CUP-VIP:'||uid||':'||p_request,cfg.updated_by);
   INSERT INTO dfc_private.cup_vip_bonus_claims(user_id,request_id,amount,currency,gift_id) VALUES(uid,p_request,cfg.vip_bonus,cfg.vip_currency,card) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'amount',r.amount,'currency',r.currency,'gift_id',r.gift_id,'claimed_at',r.claimed_at);
END $function$
;
CREATE FUNCTION public.dfc_web_copa_tournament_vip_claim_candidate(p_scope bigint,p_level integer) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM dfc_private.copa_vip_scope_candidate WHERE id=p_scope AND user_id=auth.uid() AND tournament_id IS NOT NULL) THEN RAISE EXCEPTION 'Premio no disponible' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) OR NOT EXISTS(SELECT 1 FROM dfc_private.cup_reward_config WHERE id=1 AND cup_claims_enabled) THEN RAISE EXCEPTION 'Reclamos temporalmente desactivados';END IF;
 RETURN dfc_private.claim_copa_vip_path_reward_candidate(p_scope,p_level);
END $$;
REVOKE ALL ON FUNCTION public.dfc_web_copa_tournament_vip_claim_candidate(bigint,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_copa_tournament_vip_claim_candidate(bigint,integer) TO authenticated;
COMMIT;
