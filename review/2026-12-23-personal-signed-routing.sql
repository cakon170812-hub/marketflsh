-- REVIEW ONLY: the existing personal Copa endpoints must all use the same signed balance.
-- Preserve the legacy fixed-cycle schedule until the versioned personal VIP path is cut over.
BEGIN;
CREATE FUNCTION dfc_private.cup_user_lock_candidate(p_user uuid) RETURNS void
LANGUAGE sql VOLATILE SET search_path='' AS $$
 SELECT pg_advisory_xact_lock(hashtextextended('dfc-personal-copa:'||p_user::text,0));
$$;
CREATE FUNCTION dfc_private.cup_sync_legacy_cycles_candidate(p_user uuid,p_total bigint) RETURNS void
LANGUAGE plpgsql SET search_path='' AS $$
DECLARE highest bigint; cfg dfc_private.cup_reward_config%rowtype;
BEGIN
 SELECT coalesce(max(cycle_no),0) INTO highest FROM dfc_private.cup_cycle_rewards WHERE user_id=p_user;
 IF greatest(p_total,0)/10000<=highest THEN RETURN;END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 INSERT INTO dfc_private.cup_cycle_rewards(user_id,cycle_no,amount,currency,sponsor_id)
 SELECT p_user,c,cfg.cup_reward,cfg.cup_currency,cfg.updated_by FROM generate_series(highest+1,greatest(p_total,0)/10000) c
 ON CONFLICT DO NOTHING;
END $$;
CREATE OR REPLACE FUNCTION dfc_private.cup_snapshot_cycles() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM dfc_private.cup_sync_legacy_cycles_candidate(NEW.user_id,
 NEW.total_points+coalesce((SELECT sum(net_points)::bigint FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE user_id=NEW.user_id AND applied_at IS NOT NULL),0));
 RETURN NEW;
END $$;
CREATE FUNCTION dfc_private.cup_snapshot_receipt_cycles_candidate() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF NEW.net_points>0 AND NEW.applied_at IS NOT NULL AND (TG_OP='INSERT' OR OLD.applied_at IS NULL) THEN
  PERFORM dfc_private.cup_sync_legacy_cycles_candidate(NEW.user_id,dfc_private.cup_effective_points_candidate(NEW.user_id));
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER dfc_cup_receipt_cycles_candidate AFTER INSERT OR UPDATE OF applied_at ON dfc_private.tournament_copa_personal_receipt_candidate
FOR EACH ROW EXECUTE FUNCTION dfc_private.cup_snapshot_receipt_cycles_candidate();
REVOKE ALL ON FUNCTION dfc_private.cup_user_lock_candidate(uuid),dfc_private.cup_sync_legacy_cycles_candidate(uuid,bigint),dfc_private.cup_snapshot_receipt_cycles_candidate() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.cup_credit_score(p_user uuid, p_kind text, p_source text, p_mode text, p_points integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 IF p_points IS NULL OR p_points<=0 OR p_user IS NULL
   OR EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p_user)
 THEN RETURN; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(p_user);
 INSERT INTO dfc_private.cup_score_events(user_id,source_kind,source_id,game_mode,points)
 VALUES(p_user,p_kind,p_source,p_mode,p_points) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN; END IF;
 INSERT INTO dfc_private.cup_score_totals(user_id,total_points) VALUES(p_user,p_points)
 ON CONFLICT(user_id) DO UPDATE SET total_points=dfc_private.cup_score_totals.total_points+EXCLUDED.total_points,
 updated_at=clock_timestamp();
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_score_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); v_points bigint; cfg dfc_private.cup_reward_config%rowtype; due timestamptz; rewards jsonb;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 v_points:=dfc_private.cup_effective_points_candidate(uid);
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.cycle_no),'[]'::jsonb) INTO rewards FROM
 (SELECT cycle_no,amount,currency,earned_at FROM dfc_private.cup_cycle_rewards WHERE user_id=uid AND claimed_at IS NULL ORDER BY cycle_no LIMIT 100) r;
 due:=dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count);
 RETURN jsonb_build_object('enabled',(SELECT enabled FROM dfc_private.cup_feature_control WHERE id=1),'total_points',v_points,'available_points',v_points-coalesce((select sum(points) from dfc_private.cup_exchanges where user_id=uid),0),'progress',CASE WHEN v_points<0 THEN v_points ELSE v_points%10000 END,'completed_cups',greatest(v_points,0)/10000,
 'vip',least(10,greatest(v_points,0)/10000),'target',10000,'cup_reward',cfg.cup_reward,'cup_currency',cfg.cup_currency,'cup_claims_enabled',cfg.cup_claims_enabled,
 'pending_rewards',rewards,'vip_bonus_enabled',cfg.vip_bonus_enabled,'vip_bonus',cfg.vip_bonus,'vip_currency',cfg.vip_currency,
 'vip_bonus_due',CASE WHEN isfinite(due) THEN due END,
 'vip_bonus_claimable',v_points>=100000 AND cfg.vip_bonus_enabled AND due<=statement_timestamp());
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_shop_status()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
select to_jsonb(c)||jsonb_build_object('available_points',dfc_private.cup_effective_points_candidate(auth.uid())-coalesce((select sum(points) from dfc_private.cup_exchanges where user_id=auth.uid()),0)) from dfc_private.cup_shop_config c where id=1 and auth.uid() is not null $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_shop_exchange(p_request uuid, p_points bigint, p_package_id uuid, p_expected_diamonds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid();c dfc_private.cup_shop_config%rowtype;r dfc_private.cup_exchanges%rowtype;d int;bal numeric;total bigint;
begin
 if u is null or p_request is null or p_points is null or p_expected_diamonds is null then raise exception 'Solicitud incompleta';end if;
 perform dfc_private.cup_user_lock_candidate(u);
 total:=dfc_private.cup_effective_points_candidate(u);
 select * into r from dfc_private.cup_exchanges where user_id=u and request_id=p_request;
 if found then
 if r.points<>p_points or r.package_id is distinct from p_package_id or r.diamonds<>p_expected_diamonds then raise exception 'Solicitud reutilizada';end if;
 else
 select * into strict c from dfc_private.cup_shop_config where id=1 for share;
 if not c.enabled then raise exception 'Tienda desactivada';end if;
 if p_points<c.minimum_points or p_points>total-coalesce((select sum(points) from dfc_private.cup_exchanges where user_id=u),0) then raise exception 'Revisa mínimo y saldo de puntos';end if;
 if p_package_id is null then
 if p_points%c.points_per_diamond<>0 then raise exception 'Importe inválido';end if;
 d:=p_points/c.points_per_diamond;
 else
 select (value->>'diamonds')::int into d from jsonb_array_elements(c.packages) where (value->>'id')::uuid=p_package_id and (value->>'points')::bigint=p_points;
 end if;
 if d is distinct from p_expected_diamonds or d not between 1 and 1000000 then raise exception 'Precio cambiado. Actualiza la tienda';end if;
 insert into dfc_private.cup_exchanges(user_id,request_id,package_id,points,diamonds) values(u,p_request,p_package_id,p_points,d) returning * into r;
 update public.dfc_z15_admin_diamond_vault set balance=balance-d,updated_at=clock_timestamp() where id=1 and balance>=d returning balance into bal;
 if not found then raise exception 'Reserva administrativa insuficiente';end if;
 insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id) values('shop:'||r.id,-d,bal,'CANJE_COPA',u);
 end if;
 return to_jsonb(r)||jsonb_build_object('available_points',total-coalesce((select sum(points) from dfc_private.cup_exchanges where user_id=u),0));
end $function$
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
   IF v_points<100000 THEN RAISE EXCEPTION 'Debes alcanzar VIP 10'; END IF;
   SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1 FOR SHARE;
   IF NOT cfg.vip_bonus_enabled OR dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count)>clock_timestamp() THEN RAISE EXCEPTION 'La bonificación todavía no está disponible'; END IF;
   card:=dfc_private.cup_pay_reward(uid,cfg.vip_bonus,cfg.vip_currency,'DFC-CUP-VIP:'||uid||':'||p_request,cfg.updated_by);
   INSERT INTO dfc_private.cup_vip_bonus_claims(user_id,request_id,amount,currency,gift_id) VALUES(uid,p_request,cfg.vip_bonus,cfg.vip_currency,card) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'amount',r.amount,'currency',r.currency,'gift_id',r.gift_id,'claimed_at',r.claimed_at);
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_cup_claim_cycle(p_cycle bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_reward_config%rowtype; r dfc_private.cup_cycle_rewards%rowtype; card uuid;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RAISE EXCEPTION 'Copa todavía no disponible'; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(uid);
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
CREATE OR REPLACE FUNCTION dfc_private.prepare_tournament_copa_receipts_candidate(p_event uuid)
 RETURNS void LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE ev_state text; locked_user uuid;
BEGIN
 SELECT state INTO STRICT ev_state FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF ev_state NOT IN ('settlement_pending','settled') THEN RAISE EXCEPTION 'Torneo no liquidado'; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=p_event)
 THEN RAISE EXCEPTION 'Torneo no migrado al sistema de Copa'; END IF;
 IF EXISTS(
  SELECT 1 FROM public.dfc_z39_tournament_tables t
  JOIN public.rf_domino_hands h ON h.table_id=t.engine_table_id
  JOIN dfc_private.cup_score_events e ON e.source_kind='hand' AND e.source_id=h.id::text AND e.game_mode='tournament'
  WHERE t.tournament_id=p_event
 ) THEN RAISE EXCEPTION 'Hay puntos personales anteriores: conciliar antes de liquidar'; END IF;
 IF EXISTS(
  SELECT 1 FROM public.dfc_z37_tournament_players p
  LEFT JOIN dfc_private.tournament_copa_final_snapshot_candidate s ON s.tournament_id=p.tournament_id AND s.user_id=p.user_id
  WHERE p.tournament_id=p_event AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL
  AND (p.final_position IS NULL OR s.user_id IS NULL)
 ) OR EXISTS(
  SELECT 1 FROM dfc_private.tournament_copa_final_snapshot_candidate s
  JOIN public.dfc_z37_tournament_players p ON p.tournament_id=s.tournament_id AND p.user_id=s.user_id
  WHERE s.tournament_id=p_event AND (p.signup_cancelled_at IS NOT NULL OR p.entry_confirmed_at IS NULL OR p.final_position IS NULL)
 ) THEN RAISE EXCEPTION 'Faltan resultados definitivos o existen participantes inválidos'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_personal_receipt_candidate r
  JOIN dfc_private.tournament_copa_final_snapshot_candidate s USING(tournament_id,user_id)
  WHERE r.tournament_id=p_event AND (r.net_points<>s.net_points OR s.is_bot))
 THEN RAISE EXCEPTION 'La liquidación no coincide con el recibo anterior'; END IF;
 FOR locked_user IN SELECT s.user_id FROM dfc_private.tournament_copa_final_snapshot_candidate s WHERE s.tournament_id=p_event AND NOT s.is_bot ORDER BY s.user_id LOOP
  PERFORM dfc_private.cup_user_lock_candidate(locked_user);
 END LOOP;
 INSERT INTO dfc_private.tournament_copa_personal_receipt_candidate(tournament_id,user_id,net_points,applied_at,visual_seen_at)
 SELECT s.tournament_id,s.user_id,s.net_points,
  CASE WHEN s.net_points<=0 THEN clock_timestamp() END,
  CASE WHEN s.net_points=0 THEN clock_timestamp() END
 FROM dfc_private.tournament_copa_final_snapshot_candidate s
 WHERE s.tournament_id=p_event AND NOT s.is_bot
 ON CONFLICT(tournament_id,user_id) DO NOTHING;
END;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.claim_tournament_copa_receipt_candidate(p_event uuid)
 RETURNS jsonb LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid(); r dfc_private.tournament_copa_personal_receipt_candidate%rowtype;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(uid);
 SELECT * INTO STRICT r FROM dfc_private.tournament_copa_personal_receipt_candidate
 WHERE tournament_id=p_event AND user_id=uid FOR UPDATE;
 IF r.net_points>0 AND r.applied_at IS NULL THEN
  UPDATE dfc_private.tournament_copa_personal_receipt_candidate SET applied_at=clock_timestamp()
  WHERE tournament_id=p_event AND user_id=uid RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('tournament_id',p_event,'net_points',r.net_points,'applied_at',r.applied_at);
END;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_copa_notice_open_candidate(p_event uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid();r dfc_private.tournament_copa_personal_receipt_candidate%rowtype;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(uid);
 SELECT * INTO STRICT r FROM dfc_private.tournament_copa_personal_receipt_candidate
 WHERE tournament_id=p_event AND user_id=uid FOR UPDATE;
 IF r.net_points>0 AND r.applied_at IS NULL THEN PERFORM dfc_private.claim_tournament_copa_receipt_candidate(p_event); END IF;
 UPDATE dfc_private.tournament_copa_personal_receipt_candidate
 SET notice_read_at=coalesce(notice_read_at,clock_timestamp())
 WHERE tournament_id=p_event AND user_id=uid RETURNING * INTO r;
 RETURN jsonb_build_object('tournament_id',r.tournament_id,'net_points',r.net_points::text,'applied_at',r.applied_at,'notice_read_at',r.notice_read_at);
END;
$function$;

REVOKE ALL ON FUNCTION dfc_private.cup_credit_score(uuid,text,text,text,integer),dfc_private.cup_snapshot_cycles() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_cup_score_status(),public.dfc_cup_shop_status(),public.dfc_cup_shop_exchange(uuid,bigint,uuid,integer),public.dfc_cup_claim_cycle(bigint),public.dfc_cup_claim_vip(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_cup_score_status(),public.dfc_cup_shop_status(),public.dfc_cup_shop_exchange(uuid,bigint,uuid,integer),public.dfc_cup_claim_cycle(bigint),public.dfc_cup_claim_vip(uuid) TO authenticated;
COMMIT;
