\set ON_ERROR_STOP on
-- Run only against an isolated, disposable Postgres database.
CREATE SCHEMA dfc_private;
CREATE SCHEMA auth;
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('test.uid',true),'')::uuid $$;
CREATE FUNCTION public.rf_is_leader(u uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT CASE u WHEN '00000000-0000-0000-0000-000000000001'::uuid THEN true
               WHEN '00000000-0000-0000-0000-000000000002'::uuid THEN false
               ELSE null END
$$;
CREATE TABLE public.rf_profiles(id uuid PRIMARY KEY, public_id text, role text);
INSERT INTO public.rf_profiles VALUES
 ('00000000-0000-0000-0000-000000000001','111111','leader'),
 ('00000000-0000-0000-0000-000000000002','222222','user'),
 ('00000000-0000-0000-0000-000000000003','333333','user');
CREATE TABLE public.rf_domino_bot_claims_v17(user_id uuid PRIMARY KEY);
INSERT INTO public.rf_domino_bot_claims_v17 VALUES ('00000000-0000-0000-0000-000000000003');
CREATE TABLE public.rf_admin_wallet(id integer PRIMARY KEY,balance numeric NOT NULL,updated_at timestamptz);
INSERT INTO public.rf_admin_wallet VALUES (1,1000,now());
CREATE TABLE public.dfc_z15_admin_diamond_vault(id integer PRIMARY KEY,balance numeric NOT NULL,updated_at timestamptz);
INSERT INTO public.dfc_z15_admin_diamond_vault VALUES (1,1000,now());
CREATE TABLE public.rf_admin_wallet_ledger(id bigint GENERATED ALWAYS AS IDENTITY,delta numeric,balance_after numeric,movement_type text,reference text,actor_user_id uuid,created_at timestamptz DEFAULT now());
CREATE TABLE public.dfc_z15_admin_diamond_ledger(id bigint GENERATED ALWAYS AS IDENTITY,event_key text,delta numeric,balance_after numeric,movement_type text,actor_id uuid,created_at timestamptz DEFAULT now());
CREATE TABLE public.dfc_z31_gift_campaigns(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), request_id uuid,administrator_id uuid, amount numeric,audience_all boolean,audience_ids text[],recipient_count integer);
CREATE TABLE public.dfc_z31_gift_cards(campaign_id uuid,recipient_id uuid,amount numeric,origin_name text,origin_detail text);
CREATE TABLE dfc_private.z40_wallet_config(id integer PRIMARY KEY,fc_daily boolean NOT NULL,diamond_daily boolean NOT NULL,fc_amount numeric NOT NULL,updated_by uuid,updated_at timestamptz,cutoff date NOT NULL);
INSERT INTO dfc_private.z40_wallet_config VALUES(1,true,true,2,'00000000-0000-0000-0000-000000000001',now(),'2026-01-01');
CREATE TABLE dfc_private.z40_daily_run(day date,currency text CHECK(currency IN ('fc','diamond')),recipient_count integer,PRIMARY KEY(day,currency));
CREATE TABLE dfc_private.z40_funded_campaign(campaign_id uuid PRIMARY KEY,total numeric);
CREATE TABLE dfc_private.z40_daily_diamond(user_id uuid,day date,PRIMARY KEY(user_id,day));
CREATE FUNCTION public.check_true(result boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF result IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %',label; END IF; END;
$$;
CREATE OR REPLACE FUNCTION dfc_private.z40_fund_campaign()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE total numeric; remaining numeric;
BEGIN
 IF NEW.administrator_id IS NULL THEN RETURN NEW; END IF;
 total:=NEW.amount*NEW.recipient_count;
 UPDATE public.rf_admin_wallet SET balance=balance-total,updated_at=now()
 WHERE id=1 AND balance>=total RETURNING balance INTO remaining;
 IF NOT FOUND THEN RAISE EXCEPTION 'Saldo administrativo Flash Coin insuficiente'; END IF;
 INSERT INTO dfc_private.z40_funded_campaign VALUES(NEW.id,total);
 INSERT INTO public.rf_admin_wallet_ledger(delta,balance_after,movement_type,reference,actor_user_id)
 VALUES(-total,remaining,'RESERVA_COFRES','Z40-CAMPAIGN:'||NEW.id,NEW.administrator_id);
 RETURN NEW;
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z40_wallet_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE cfg dfc_private.z40_wallet_config%rowtype;
BEGIN
 IF auth.uid() IS NULL OR NOT public.rf_is_leader(auth.uid()) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.z40_wallet_config WHERE id=1;
 RETURN jsonb_build_object('fc',(SELECT balance FROM public.rf_admin_wallet WHERE id=1),
 'diamonds',(SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1),
 'fc_daily',cfg.fc_daily,'diamond_daily',cfg.diamond_daily,'fc_amount',cfg.fc_amount,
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
BEGIN
 IF auth.uid() IS NULL OR NOT public.rf_is_leader(auth.uid()) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_fc IS NULL OR p_diamond IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR p_amount<>round(p_amount,3) THEN RAISE EXCEPTION 'Configuración inválida'; END IF;
 UPDATE dfc_private.z40_wallet_config SET fc_daily=p_fc,diamond_daily=p_diamond,fc_amount=p_amount,updated_by=auth.uid(),updated_at=now() WHERE id=1;
 RETURN public.dfc_z40_wallet_status();
END $function$;
CREATE OR REPLACE FUNCTION dfc_private.z40_daily_distribute()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE cfg dfc_private.z40_wallet_config%rowtype; d date:=(now() AT TIME ZONE 'America/Santo_Domingo')::date;
 ids uuid[]; pids text[]; n integer; leader uuid; cid uuid; remaining numeric;
BEGIN
 SELECT * INTO STRICT cfg FROM dfc_private.z40_wallet_config WHERE id=1 FOR UPDATE;
 SELECT p.id INTO leader FROM public.rf_profiles p WHERE p.role='leader' ORDER BY (p.id=cfg.updated_by) DESC NULLS LAST,p.id LIMIT 1;
 IF leader IS NULL THEN RETURN; END IF;
 SELECT array_agg(p.id ORDER BY p.id),array_agg(p.public_id::text ORDER BY p.id)
 INTO ids,pids FROM public.rf_profiles p WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=p.id);
 n:=coalesce(cardinality(ids),0);
 IF n=0 THEN RETURN; END IF;
 IF cfg.fc_daily AND NOT EXISTS(SELECT 1 FROM dfc_private.z40_daily_run WHERE day=d AND currency='fc')
 AND (SELECT balance FROM public.rf_admin_wallet WHERE id=1)>=cfg.fc_amount*n THEN
 INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
 VALUES(gen_random_uuid(),leader,cfg.fc_amount,true,'{}',n) RETURNING id INTO cid;
 INSERT INTO public.dfc_z31_gift_cards(campaign_id,recipient_id,amount,origin_name,origin_detail)
 SELECT cid,u,cfg.fc_amount,'Recompensa diaria','Cofre Flash Coin diario' FROM unnest(ids) u;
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
CREATE TRIGGER z40_fund_campaign AFTER INSERT ON public.dfc_z31_gift_campaigns FOR EACH ROW EXECUTE FUNCTION dfc_private.z40_fund_campaign();
REVOKE ALL ON FUNCTION dfc_private.z40_daily_distribute() FROM PUBLIC;
\ir dfc-regalos-semanales.sql
SELECT set_config('test.uid','00000000-0000-0000-0000-000000000001',false);
SELECT public.check_true(public.dfc_z40_wallet_status()->>'fc_schedule'='daily','existing daily survives migration');
SELECT public.check_true((public.dfc_z40_wallet_status()->>'diamond_daily')::boolean,'diamonds stay enabled');
SELECT public.check_true((SELECT count(*)=0 FROM dfc_private.z40_daily_run),'migration itself does not issue rewards');
SELECT public.check_true(has_function_privilege('authenticated','public.dfc_z40_wallet_schedule_config(text,boolean,numeric)','execute') AND NOT has_function_privilege('anon','public.dfc_z40_wallet_schedule_config(text,boolean,numeric)','execute'), 'new endpoint ACL');
SELECT public.check_true(NOT has_function_privilege('authenticated','dfc_private.z40_gifts_distribute_at(timestamptz)','execute'), 'test clock not publicly callable');
SELECT set_config('test.uid','00000000-0000-0000-0000-000000000002',false);
DO $$BEGIN
 BEGIN
  PERFORM public.dfc_z40_wallet_schedule_config('weekly',true,2);
  RAISE EXCEPTION 'ordinary user must be denied';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL;END;
END$$;
SELECT set_config('test.uid','00000000-0000-0000-0000-000000000099',false);
DO $$BEGIN
 BEGIN
  PERFORM public.dfc_z40_wallet_schedule_config('weekly',true,2);
  RAISE EXCEPTION 'NULL role check must be denied';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL;END;
END$$;
SELECT set_config('test.uid','00000000-0000-0000-0000-000000000001',false);
DO $$BEGIN
 BEGIN
  PERFORM public.dfc_z40_wallet_schedule_config('other',true,2);
  RAISE EXCEPTION 'invalid schedule succeeded';
 EXCEPTION WHEN SQLSTATE 'P0001' THEN IF SQLERRM<>'Configuración inválida' THEN RAISE; END IF;END;
END$$;
SELECT public.dfc_z40_wallet_schedule_config('weekly',true,3);
SELECT dfc_private.z40_gifts_distribute_at('2026-12-21 03:59:00+00'); -- Sunday RD
SELECT public.check_true((SELECT count(*)=0 FROM public.dfc_z31_gift_cards),'no weekly FC in Sunday RD');
SELECT public.check_true((SELECT count(*)=2 FROM dfc_private.z40_daily_diamond),'diamonds keep daily and omit bots');
SELECT dfc_private.z40_gifts_distribute_at('2026-12-21 04:00:00+00'); -- Monday RD
SELECT dfc_private.z40_gifts_distribute_at('2026-12-21 04:05:00+00');
SELECT public.check_true((SELECT count(*)=2 FROM public.dfc_z31_gift_cards WHERE origin_detail='Cofre Flash Coin semanal' AND amount=3),'one weekly campaign; recipients omit bots');
SELECT public.check_true((SELECT balance=994 FROM public.rf_admin_wallet WHERE id=1),'real campaign trigger debits just once');
SELECT public.dfc_z40_wallet_config(false,false,3); -- old UI can change diamonds only
SELECT public.check_true(public.dfc_z40_wallet_status()->>'fc_schedule'='weekly','old client preserves weekly');
DO $$BEGIN
 BEGIN
  PERFORM public.dfc_z40_wallet_config(true,false,4);
  RAISE EXCEPTION 'legacy client silently changed weekly';
 EXCEPTION WHEN SQLSTATE 'P0001' THEN IF SQLERRM NOT LIKE 'Abre el nuevo panel%' THEN RAISE; END IF;END;
END$$;
SELECT public.dfc_z40_wallet_schedule_config('daily',false,3);
SELECT dfc_private.z40_gifts_distribute_at('2026-12-21 20:00:00+00');
SELECT public.check_true((SELECT count(*)=1 FROM dfc_private.z40_daily_run WHERE currency='fc'),'mode switch cannot duplicate Monday payout');
SELECT dfc_private.z40_gifts_distribute_at('2026-12-22 04:00:00+00');
SELECT public.check_true((SELECT count(*)=2 FROM public.dfc_z31_gift_cards WHERE origin_detail='Cofre Flash Coin diario'),'daily resumes on Tuesday');
SELECT public.dfc_z40_wallet_schedule_config('weekly',false,1000);
SELECT dfc_private.z40_gifts_distribute_at('2026-12-28 04:00:00+00');
SELECT public.check_true((SELECT count(*)=2 FROM dfc_private.z40_daily_run WHERE currency='fc'),'insufficient FC leaves period retryable');
SELECT public.dfc_z40_wallet_schedule_config('weekly',false,4);
SELECT dfc_private.z40_gifts_distribute_at('2026-12-28 05:00:00+00');
SELECT public.check_true((SELECT balance=980 FROM public.rf_admin_wallet WHERE id=1),'another Monday credits once after adequate budget');
SELECT public.dfc_z40_wallet_schedule_config('off',false,4);
SELECT dfc_private.z40_gifts_distribute_at('2027-01-04 04:00:00+00');
SELECT public.check_true((SELECT count(*)=3 FROM dfc_private.z40_daily_run WHERE currency='fc'),'off preserves totals');
INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
 VALUES(gen_random_uuid(),'00000000-0000-0000-0000-000000000001',5,false,'{222222}',1);
SELECT public.check_true((SELECT balance=975 FROM public.rf_admin_wallet WHERE id=1),'manual funding remains independent');
SELECT 'PASS: programación semanal RD, idempotencia, saldo, compatibilidad y permisos' AS result;
