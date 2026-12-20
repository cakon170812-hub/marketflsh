-- Flash Coin rewards: daily, weekly (Monday, Santo Domingo), or off.
-- Does not change current daily/off schedules, manual sends, or diamond rewards.
BEGIN;
ALTER TABLE dfc_private.z40_wallet_config ADD COLUMN fc_weekly boolean NOT NULL DEFAULT false;
ALTER TABLE dfc_private.z40_wallet_config ADD CONSTRAINT z40_wallet_config_one_fc_schedule CHECK (NOT (fc_daily AND fc_weekly));
CREATE OR REPLACE FUNCTION public.dfc_z40_wallet_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE cfg dfc_private.z40_wallet_config%rowtype;
BEGIN
 IF auth.uid() IS NULL OR public.rf_is_leader(auth.uid()) IS NOT TRUE THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.z40_wallet_config WHERE id=1;
 RETURN jsonb_build_object('fc',(SELECT balance FROM public.rf_admin_wallet WHERE id=1),
 'diamonds',(SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1),
 'fc_daily',cfg.fc_daily,'fc_schedule',CASE WHEN cfg.fc_weekly THEN 'weekly' WHEN cfg.fc_daily THEN 'daily' ELSE 'off' END,'diamond_daily',cfg.diamond_daily,'fc_amount',cfg.fc_amount,
 'real_users',(SELECT count(*) FROM public.rf_profiles p WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=p.id)),
 'fc_history',(SELECT coalesce(jsonb_agg(to_jsonb(q)),'[]') FROM (SELECT id,delta,balance_after,movement_type,reference,created_at FROM public.rf_admin_wallet_ledger ORDER BY id DESC LIMIT 100) q),
 'diamond_history',(SELECT coalesce(jsonb_agg(to_jsonb(q)),'[]') FROM (SELECT id,delta,balance_after,movement_type,event_key AS reference,created_at FROM public.dfc_z15_admin_diamond_ledger ORDER BY id DESC LIMIT 100) q));
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z40_wallet_config(p_fc boolean, p_diamond boolean, p_amount numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_cfg dfc_private.z40_wallet_config%rowtype;
BEGIN
 IF auth.uid() IS NULL OR public.rf_is_leader(auth.uid()) IS NOT TRUE THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_fc IS NULL OR p_diamond IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR p_amount<>round(p_amount,3) THEN RAISE EXCEPTION 'Configuración inválida'; END IF;
 -- The old on/off UI cannot represent weekly; it may still edit the diamond toggle.
 SELECT * INTO STRICT v_cfg FROM dfc_private.z40_wallet_config WHERE id=1 FOR UPDATE;
 IF v_cfg.fc_weekly AND (p_fc OR p_amount IS DISTINCT FROM v_cfg.fc_amount) THEN
   RAISE EXCEPTION 'Abre el nuevo panel de envíos para cambiar los regalos semanales';
 END IF;
 UPDATE dfc_private.z40_wallet_config SET fc_daily=CASE WHEN v_cfg.fc_weekly THEN false ELSE p_fc END,diamond_daily=p_diamond,fc_amount=p_amount,updated_by=auth.uid(),updated_at=now() WHERE id=1;
 RETURN public.dfc_z40_wallet_status();
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z40_wallet_schedule_config(p_fc_schedule text,p_diamond boolean,p_amount numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 IF auth.uid() IS NULL OR public.rf_is_leader(auth.uid()) IS NOT TRUE THEN
   RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE='42501';
 END IF;
 IF p_fc_schedule IS NULL OR p_fc_schedule NOT IN ('daily','weekly','off')
    OR p_diamond IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>1000000
    OR p_amount<>round(p_amount,3) THEN
   RAISE EXCEPTION 'Configuración inválida';
 END IF;
 UPDATE dfc_private.z40_wallet_config
 SET fc_daily=(p_fc_schedule='daily'),fc_weekly=(p_fc_schedule='weekly'),
     diamond_daily=p_diamond,fc_amount=p_amount,updated_by=auth.uid(),updated_at=now()
 WHERE id=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'Configuración no disponible'; END IF;
 RETURN public.dfc_z40_wallet_status();
END $function$;
REVOKE ALL ON FUNCTION public.dfc_z40_wallet_schedule_config(text,boolean,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_z40_wallet_schedule_config(text,boolean,numeric) TO authenticated;
CREATE OR REPLACE FUNCTION dfc_private.z40_gifts_distribute_at(p_at timestamptz)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE cfg dfc_private.z40_wallet_config%rowtype; d date:=(p_at AT TIME ZONE 'America/Santo_Domingo')::date;
 ids uuid[]; pids text[]; n integer; leader uuid; cid uuid; remaining numeric;
BEGIN
 IF p_at IS NULL THEN RAISE EXCEPTION 'Fecha de distribución inválida'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.z40_wallet_config WHERE id=1 FOR UPDATE;
 SELECT p.id INTO leader FROM public.rf_profiles p WHERE p.role='leader' ORDER BY (p.id=cfg.updated_by) DESC NULLS LAST,p.id LIMIT 1;
 IF leader IS NULL THEN RETURN; END IF;
 SELECT array_agg(p.id ORDER BY p.id),array_agg(p.public_id::text ORDER BY p.id)
 INTO ids,pids FROM public.rf_profiles p WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=p.id);
 n:=coalesce(cardinality(ids),0);
 IF n=0 THEN RETURN; END IF;
 -- A weekly run can only occur Monday (Santo Domingo). The existing local-day
 -- key also blocks repeats on Monday when switching to or from daily.
 IF (cfg.fc_daily OR (cfg.fc_weekly AND extract(isodow FROM d)=1)) AND NOT EXISTS(SELECT 1 FROM dfc_private.z40_daily_run WHERE day=d AND currency='fc')
 AND (SELECT balance FROM public.rf_admin_wallet WHERE id=1)>=cfg.fc_amount*n THEN
 INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
 VALUES(gen_random_uuid(),leader,cfg.fc_amount,true,'{}',n) RETURNING id INTO cid;
 INSERT INTO public.dfc_z31_gift_cards(campaign_id,recipient_id,amount,origin_name,origin_detail)
 SELECT cid,u,cfg.fc_amount,CASE WHEN cfg.fc_weekly THEN 'Recompensa semanal' ELSE 'Recompensa diaria' END,
  CASE WHEN cfg.fc_weekly THEN 'Cofre Flash Coin semanal' ELSE 'Cofre Flash Coin diario' END FROM unnest(ids) u;
 INSERT INTO dfc_private.z40_daily_run VALUES(d,'fc',n);
 END IF;
 IF cfg.diamond_daily AND d>=cfg.cutoff AND NOT EXISTS(SELECT 1 FROM dfc_private.z40_daily_run WHERE day=d AND currency='diamond') THEN
 UPDATE public.dfc_z15_admin_diamond_vault SET balance=balance-10*n,updated_at=now()
 WHERE id=1 AND balance>=10*n RETURNING balance INTO remaining;
 IF FOUND THEN
 INSERT INTO dfc_private.z40_daily_diamond SELECT u,d FROM unnest(ids) u;
 INSERT INTO public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,actor_id)
 VALUES('Z40-DAILY:'||d,-10*n,remaining,'RESERVA_DIAMANTES_DIARIOS',leader);
 INSERT INTO dfc_private.z40_daily_run VALUES(d,'diamond',n);
 END IF;
 END IF;
END $function$;
REVOKE ALL ON FUNCTION dfc_private.z40_gifts_distribute_at(timestamptz) FROM PUBLIC,anon,authenticated;
-- Keep the existing production cron command and interval; do not install another job.
CREATE OR REPLACE FUNCTION dfc_private.z40_daily_distribute()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 PERFORM dfc_private.z40_gifts_distribute_at(clock_timestamp());
END $function$;
COMMIT;
