-- Draft stage 2: requires cup_vip_scoring.sql. No production deployment.
CREATE TABLE dfc_private.cup_reward_config (
 id integer PRIMARY KEY CHECK(id=1),
 cup_reward numeric(18,3) NOT NULL DEFAULT 5 CHECK(cup_reward BETWEEN 0.001 AND 1000000),
 cup_currency text NOT NULL DEFAULT 'diamonds' CHECK(cup_currency IN ('diamonds','fc','fc_chest')),
 cup_claims_enabled boolean NOT NULL DEFAULT true,
 vip_bonus_enabled boolean NOT NULL DEFAULT false,
 vip_currency text NOT NULL DEFAULT 'diamonds' CHECK(vip_currency IN ('diamonds','fc','fc_chest')),
 vip_bonus numeric(18,3) NOT NULL DEFAULT 5 CHECK(vip_bonus BETWEEN 0.001 AND 1000000),
 interval_unit text NOT NULL DEFAULT 'day' CHECK(interval_unit IN ('day','week','month')),
 interval_count integer NOT NULL DEFAULT 1 CHECK(interval_count BETWEEN 1 AND 365),
 updated_by uuid REFERENCES public.rf_profiles(id) ON DELETE SET NULL,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
INSERT INTO dfc_private.cup_reward_config(id) VALUES(1);
CREATE TABLE dfc_private.cup_cycle_rewards (
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id) ON DELETE CASCADE,
 cycle_no bigint NOT NULL CHECK(cycle_no>0),
 amount numeric(18,3) NOT NULL CHECK(amount>0),
 currency text NOT NULL CHECK(currency IN ('diamonds','fc','fc_chest')),
 sponsor_id uuid REFERENCES public.rf_profiles(id) ON DELETE SET NULL,
 gift_id uuid REFERENCES public.dfc_z31_gift_cards(id) ON DELETE SET NULL,
 earned_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 claimed_at timestamptz,
 PRIMARY KEY(user_id,cycle_no)
);
CREATE TABLE dfc_private.cup_vip_bonus_claims (
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id) ON DELETE CASCADE,
 request_id uuid NOT NULL,
 amount numeric(18,3) NOT NULL CHECK(amount>0),
 currency text NOT NULL CHECK(currency IN ('diamonds','fc','fc_chest')),
 gift_id uuid REFERENCES public.dfc_z31_gift_cards(id) ON DELETE SET NULL,
 claimed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(user_id,request_id)
);
CREATE INDEX cup_vip_bonus_last_idx ON dfc_private.cup_vip_bonus_claims(user_id,claimed_at DESC);
ALTER TABLE dfc_private.cup_reward_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.cup_cycle_rewards ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.cup_vip_bonus_claims ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.cup_reward_config,dfc_private.cup_cycle_rewards,dfc_private.cup_vip_bonus_claims FROM PUBLIC,anon,authenticated;

-- Snapshot earned rewards, independent of later admin edits.
CREATE FUNCTION dfc_private.cup_snapshot_cycles() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_old bigint:=0; cfg dfc_private.cup_reward_config%rowtype;
BEGIN
 IF TG_OP='UPDATE' THEN v_old:=OLD.total_points/10000; END IF;
 IF NEW.total_points/10000<=v_old THEN RETURN NEW; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 INSERT INTO dfc_private.cup_cycle_rewards(user_id,cycle_no,amount,currency,sponsor_id)
 SELECT NEW.user_id,c,cfg.cup_reward,cfg.cup_currency,cfg.updated_by FROM generate_series(v_old+1,NEW.total_points/10000) c
 ON CONFLICT DO NOTHING;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_snapshot_cycles() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER cup_snapshot_cycles AFTER INSERT OR UPDATE OF total_points ON dfc_private.cup_score_totals
FOR EACH ROW EXECUTE FUNCTION dfc_private.cup_snapshot_cycles();

-- One atomic transfer: lock personal wallet first then debit the shared vault.
CREATE FUNCTION dfc_private.cup_pay_diamonds(p_user uuid,p_amount numeric,p_event text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_after numeric;
BEGIN
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(p_user) ON CONFLICT DO NOTHING;
 PERFORM 1 FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_user FOR UPDATE;
 UPDATE public.dfc_z15_admin_diamond_vault SET balance=balance-p_amount,updated_at=clock_timestamp()
 WHERE id=1 AND balance>=p_amount RETURNING balance INTO v_after;
 IF NOT FOUND THEN RAISE EXCEPTION 'Premio pendiente: saldo administrativo insuficiente'; END IF;
 IF NOT public.dfc_z9_diamond_transfer(NULL,p_user,p_amount,p_event,'COPA_FLASH_COIN',false,jsonb_build_object('source','cup_vip')) THEN
   RAISE EXCEPTION 'Referencia de premio duplicada';
 END IF;
 INSERT INTO public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id)
 VALUES(p_event,-p_amount,v_after,'COPA_FLASH_COIN',p_user);
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_pay_diamonds(uuid,numeric,text) FROM PUBLIC,anon,authenticated;

-- FC direct and funded chest use the existing administrative wallet. Chest
-- creation delegates reservation to z40_fund_campaign; expiration uses z40_refund_cards.
CREATE FUNCTION dfc_private.cup_pay_reward(p_user uuid,p_amount numeric,p_currency text,p_event text,p_sponsor uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $
DECLARE v_after numeric; v_wallet numeric; v_card uuid; v_campaign uuid; v_public_id text;
BEGIN
 IF p_currency='diamonds' THEN
   PERFORM dfc_private.cup_pay_diamonds(p_user,p_amount,p_event);
   RETURN NULL;
 ELSIF p_currency='fc' THEN
   UPDATE public.rf_admin_wallet SET balance=balance-p_amount,updated_at=clock_timestamp()
   WHERE id=1 AND balance>=p_amount RETURNING balance INTO v_after;
   IF NOT FOUND THEN RAISE EXCEPTION 'Premio pendiente: saldo administrativo Flash Coin insuficiente'; END IF;
   UPDATE public.rf_profiles SET balance=balance+p_amount,updated_at=clock_timestamp()
   WHERE id=p_user RETURNING balance INTO STRICT v_wallet;
   INSERT INTO public.rf_admin_wallet_ledger(delta,balance_after,movement_type,reference,actor_user_id,target_user_id)
   VALUES(-p_amount,v_after,'COPA_FLASH_COIN',p_event,p_sponsor,p_user);
   INSERT INTO public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
   VALUES(p_user,p_amount,v_wallet,'COPA_FLASH_COIN',p_event,p_sponsor);
   RETURN NULL;
 ELSIF p_currency='fc_chest' THEN
   IF p_sponsor IS NULL THEN RAISE EXCEPTION 'Premio pendiente: falta el administrador que autoriza el cofre'; END IF;
   SELECT public_id::text INTO STRICT v_public_id FROM public.rf_profiles WHERE id=p_user;
   INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
   VALUES(md5(p_event||':campaign')::uuid,p_sponsor,p_amount,false,ARRAY[v_public_id],1) RETURNING id INTO v_campaign;
   -- The campaign trigger must have reserved the exact amount.
   IF NOT EXISTS(SELECT 1 FROM dfc_private.z40_funded_campaign WHERE campaign_id=v_campaign AND funded=p_amount)
   THEN RAISE EXCEPTION 'No se reservó el cofre desde la cartera administrativa'; END IF;
   v_card:=md5(p_event||':card')::uuid;
   INSERT INTO public.dfc_z31_gift_cards(id,campaign_id,recipient_id,amount,origin_name,origin_detail)
   VALUES(v_card,v_campaign,p_user,p_amount,'Copa Flash Coin VIP','Premio de Copa · '||CASE WHEN p_event LIKE 'DFC-CUP-VIP:%' THEN 'VIP 10' ELSE 'Copa completada' END);
   RETURN v_card;
 ELSE RAISE EXCEPTION 'Tipo de recompensa no permitido'; END IF;
END $;
REVOKE ALL ON FUNCTION dfc_private.cup_pay_reward(uuid,numeric,text,text,uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION dfc_private.cup_bonus_due(p_user uuid,p_unit text,p_count integer)
RETURNS timestamptz LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce(
   (max(claimed_at) AT TIME ZONE 'America/Santo_Domingo' +
    CASE p_unit WHEN 'month' THEN make_interval(months=>p_count)
      WHEN 'week' THEN make_interval(days=>7*p_count) ELSE make_interval(days=>p_count) END)
    AT TIME ZONE 'America/Santo_Domingo','-infinity'::timestamptz)
 FROM dfc_private.cup_vip_bonus_claims WHERE user_id=p_user
$$;
REVOKE ALL ON FUNCTION dfc_private.cup_bonus_due(uuid,text,integer) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.dfc_cup_claim_cycle(p_cycle bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_reward_config%rowtype; r dfc_private.cup_cycle_rewards%rowtype; card uuid;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT r FROM dfc_private.cup_cycle_rewards WHERE user_id=uid AND cycle_no=p_cycle FOR UPDATE;
 IF r.claimed_at IS NULL THEN
   SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1 FOR SHARE;
   IF NOT cfg.cup_claims_enabled THEN RAISE EXCEPTION 'Reclamos temporalmente desactivados'; END IF;
   card:=dfc_private.cup_pay_reward(uid,r.amount,r.currency,'DFC-CUP:'||uid||':'||p_cycle,coalesce(r.sponsor_id,cfg.updated_by));
   UPDATE dfc_private.cup_cycle_rewards SET claimed_at=clock_timestamp(),gift_id=card WHERE user_id=uid AND cycle_no=p_cycle RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'cycle',r.cycle_no,'amount',r.amount,'currency',r.currency,'gift_id',r.gift_id,'claimed_at',r.claimed_at);
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_claim_cycle(bigint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_cup_claim_cycle(bigint) TO authenticated;

CREATE FUNCTION public.dfc_cup_claim_vip(p_request uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_reward_config%rowtype; v_points bigint; r dfc_private.cup_vip_bonus_claims%rowtype; card uuid;
BEGIN
 IF uid IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'Solicitud inválida'; END IF;
 SELECT total_points INTO v_points FROM dfc_private.cup_score_totals WHERE user_id=uid FOR UPDATE;
 IF coalesce(v_points,0)<100000 THEN RAISE EXCEPTION 'Debes alcanzar VIP 10'; END IF;
 SELECT * INTO r FROM dfc_private.cup_vip_bonus_claims WHERE user_id=uid AND request_id=p_request;
 IF NOT FOUND THEN
   SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1 FOR SHARE;
   IF NOT cfg.vip_bonus_enabled OR dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count)>clock_timestamp() THEN RAISE EXCEPTION 'La bonificación todavía no está disponible'; END IF;
   card:=dfc_private.cup_pay_reward(uid,cfg.vip_bonus,cfg.vip_currency,'DFC-CUP-VIP:'||uid||':'||p_request,cfg.updated_by);
   INSERT INTO dfc_private.cup_vip_bonus_claims(user_id,request_id,amount,currency,gift_id) VALUES(uid,p_request,cfg.vip_bonus,cfg.vip_currency,card) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'amount',r.amount,'currency',r.currency,'gift_id',r.gift_id,'claimed_at',r.claimed_at);
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_claim_vip(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_cup_claim_vip(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.dfc_cup_score_status()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); v_points bigint; cfg dfc_private.cup_reward_config%rowtype; due timestamptz; rewards jsonb;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT total_points INTO v_points FROM dfc_private.cup_score_totals WHERE user_id=uid;
 v_points:=coalesce(v_points,0);
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.cycle_no),'[]'::jsonb) INTO rewards FROM
 (SELECT cycle_no,amount,currency,earned_at FROM dfc_private.cup_cycle_rewards WHERE user_id=uid AND claimed_at IS NULL ORDER BY cycle_no LIMIT 100) r;
 due:=dfc_private.cup_bonus_due(uid,cfg.interval_unit,cfg.interval_count);
 RETURN jsonb_build_object('total_points',v_points,'progress',v_points%10000,'completed_cups',v_points/10000,
 'vip',least(10,v_points/10000),'target',10000,'cup_reward',cfg.cup_reward,'cup_currency',cfg.cup_currency,'cup_claims_enabled',cfg.cup_claims_enabled,
 'pending_rewards',rewards,'vip_bonus_enabled',cfg.vip_bonus_enabled,'vip_bonus',cfg.vip_bonus,'vip_currency',cfg.vip_currency,
 'vip_bonus_due',CASE WHEN isfinite(due) THEN due END,
 'vip_bonus_claimable',v_points>=100000 AND cfg.vip_bonus_enabled AND due<=statement_timestamp());
END $$;

CREATE FUNCTION public.dfc_cup_admin_config(p_input jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE cfg dfc_private.cup_reward_config%rowtype; uid uuid:=auth.uid();
BEGIN
 IF uid IS NULL OR NOT public.rf_is_leader(uid) THEN RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE='42501'; END IF;
 IF p_input IS NOT NULL THEN
   UPDATE dfc_private.cup_reward_config SET
     cup_reward=coalesce((p_input->>'cup_reward')::numeric,cup_reward),
     cup_currency=coalesce(p_input->>'cup_currency',cup_currency),
     cup_claims_enabled=coalesce((p_input->>'cup_claims_enabled')::boolean,cup_claims_enabled),
     vip_bonus_enabled=coalesce((p_input->>'vip_bonus_enabled')::boolean,vip_bonus_enabled),
     vip_bonus=coalesce((p_input->>'vip_bonus')::numeric,vip_bonus),
     vip_currency=coalesce(p_input->>'vip_currency',vip_currency),
     interval_unit=coalesce(p_input->>'interval_unit',interval_unit),
     interval_count=coalesce((p_input->>'interval_count')::integer,interval_count),
     updated_by=uid,updated_at=clock_timestamp() WHERE id=1 RETURNING * INTO cfg;
 ELSE SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 END IF;
 RETURN to_jsonb(cfg);
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_admin_config(jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_cup_admin_config(jsonb) TO authenticated;
