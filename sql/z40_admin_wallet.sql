
-- Z40.2: cartera administrativa compartida, sin modificar saldos históricos.
CREATE TABLE dfc_private.z40_wallet_config (
 id integer PRIMARY KEY CHECK(id=1),
 fc_daily boolean NOT NULL DEFAULT false,
 diamond_daily boolean NOT NULL DEFAULT true,
 fc_amount numeric(18,3) NOT NULL DEFAULT 0.100 CHECK(fc_amount>0),
 cutoff date NOT NULL DEFAULT ((now() AT TIME ZONE 'America/Santo_Domingo')::date+1),
 updated_by uuid,
 updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO dfc_private.z40_wallet_config(id) VALUES(1);
CREATE TABLE dfc_private.z40_funded_campaign (
 campaign_id uuid PRIMARY KEY REFERENCES public.dfc_z31_gift_campaigns(id),
 funded numeric(18,3) NOT NULL CHECK(funded>0)
);
CREATE TABLE dfc_private.z40_daily_diamond (
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id),
 day date NOT NULL,
 PRIMARY KEY(user_id,day)
);
CREATE TABLE dfc_private.z40_daily_run (
 day date NOT NULL, currency text NOT NULL CHECK(currency IN ('fc','diamond')),
 recipient_count bigint NOT NULL, PRIMARY KEY(day,currency)
);
CREATE TABLE dfc_private.z40_wallet_operation (
 request_id uuid PRIMARY KEY, actor uuid NOT NULL, payload jsonb NOT NULL, result jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE dfc_private.z40_wallet_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.z40_funded_campaign ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.z40_daily_diamond ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.z40_daily_run ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.z40_wallet_operation ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.z40_wallet_config,dfc_private.z40_funded_campaign,dfc_private.z40_daily_diamond,dfc_private.z40_daily_run,dfc_private.z40_wallet_operation FROM PUBLIC,anon,authenticated;

CREATE FUNCTION dfc_private.z40_fund_campaign() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;
CREATE TRIGGER z40_fund_campaign AFTER INSERT ON public.dfc_z31_gift_campaigns
FOR EACH ROW EXECUTE FUNCTION dfc_private.z40_fund_campaign();

CREATE FUNCTION dfc_private.z40_refund_cards() RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE c record; remaining numeric; n integer:=0;
BEGIN
 FOR c IN SELECT g.id,g.amount,g.recipient_id,g.campaign_id FROM public.dfc_z31_gift_cards g
 JOIN dfc_private.z40_funded_campaign f ON f.campaign_id=g.campaign_id
 WHERE g.redeemed_at IS NULL AND g.refund_at IS NULL AND g.expires_at<=now()
 ORDER BY g.id FOR UPDATE OF g SKIP LOCKED LIMIT 500 LOOP
 UPDATE public.rf_admin_wallet SET balance=balance+c.amount,updated_at=now()
 WHERE id=1 RETURNING balance INTO STRICT remaining;
 UPDATE public.dfc_z31_gift_cards SET refund_at=now(),expired_at=coalesce(expired_at,now()) WHERE id=c.id;
 INSERT INTO public.rf_admin_wallet_ledger(delta,balance_after,movement_type,reference,target_user_id)
 VALUES(c.amount,remaining,'DEVOLUCION_COFRE_VENCIDO','Z40-REFUND:'||c.id,c.recipient_id);
 n:=n+1;
 END LOOP;
 RETURN n;
END $$;
CREATE FUNCTION dfc_private.z40_diamond_eligible(p_user uuid,p_day date) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT p_day < (SELECT cutoff FROM dfc_private.z40_wallet_config WHERE id=1)
 OR EXISTS(SELECT 1 FROM dfc_private.z40_daily_diamond d WHERE d.user_id=p_user AND d.day=p_day)
$$;

CREATE FUNCTION dfc_private.z40_daily_distribute() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;
REVOKE ALL ON FUNCTION dfc_private.z40_fund_campaign(),dfc_private.z40_refund_cards(),dfc_private.z40_diamond_eligible(uuid,date),dfc_private.z40_daily_distribute() FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.dfc_lab_gift_redeem_v008(p_gift_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_user uuid:=auth.uid(); v_card public.dfc_z31_gift_cards%rowtype;
 v_balance numeric; v_ref text;
begin
 if v_user is null then raise exception 'Debes iniciar sesión'; end if;
 select * into v_card from public.dfc_z31_gift_cards
 where id=p_gift_id and recipient_id=v_user for update;
 if not found then raise exception 'Tarjeta no encontrada'; end if;
 if v_card.redeemed_at is not null then
  return jsonb_build_object('ok',false,'gift_id',v_card.id,'already_redeemed',true);
 end if;
 if v_card.refund_at is not null or (v_card.expires_at is not null and v_card.expires_at <= clock_timestamp()) then
   update public.dfc_z31_gift_cards
   set expired_at=coalesce(expired_at,clock_timestamp()),
       expired_acknowledged_at=coalesce(expired_acknowledged_at,clock_timestamp())
   where id=v_card.id;
   return jsonb_build_object('ok',false,'gift_id',v_card.id,
    'expired',true,'message','Esta tarjeta FlashCoin ha vencido por caducidad.');
 end if;
 update public.rf_profiles set balance=balance+v_card.amount,updated_at=now()
 where id=v_user returning balance into v_balance;
 if not found then raise exception 'Perfil inexistente'; end if;
 update public.dfc_z31_gift_cards set redeemed_at=now() where id=v_card.id;
 v_ref:='DFC-Z31-CARD:'||v_card.id::text;
 insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
 values(v_user,v_card.amount,v_balance,'REGALO_TARJETA_FLASHCOIN',v_ref,
 (select administrator_id from public.dfc_z31_gift_campaigns where id=v_card.campaign_id));
 return jsonb_build_object('ok',true,'gift_id',v_card.id,'amount',v_card.amount,
 'balance_after',v_balance,'message','Tarjeta FlashCoin acreditada');
end $function$;
CREATE OR REPLACE FUNCTION public.dfc_diamond_flashcards_pending_v1()
 RETURNS TABLE(created_on date, amount numeric, origin text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); first_date date; last_date date;
begin
 if uid is null or exists(select 1 from public.rf_domino_bot_claims_v17 where user_id=uid) then return; end if;
 select first_day,last_day into first_date,last_date from public.dfc_z9_card_window(uid);
 return query select d::date,10.000::numeric,'Recompensa diaria'::text
 from generate_series(first_date::timestamp,last_date::timestamp,interval '1 day') d
 where dfc_private.z40_diamond_eligible(uid,d::date) and not exists(select 1 from public.dfc_diamond_cards_z9 c where c.user_id=uid and c.claim_day=d::date)
 order by d limit 100;
end $function$;
CREATE OR REPLACE FUNCTION public.dfc_diamond_flashcard_claim_v1(p_created_on date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); first_date date; last_date date;
begin
 if uid is null or exists(select 1 from public.rf_domino_bot_claims_v17 where user_id=uid) then
   raise exception 'Debes iniciar sesión con una cuenta de jugador';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text||':diamondcards',0));
 select first_day,last_day into first_date,last_date from public.dfc_z9_card_window(uid);
 if p_created_on is null or p_created_on not between first_date and last_date or not dfc_private.z40_diamond_eligible(uid,p_created_on) then
   raise exception 'La fecha no corresponde a una tarjeta disponible';
 end if;
 insert into public.dfc_diamond_cards_z9(user_id,claim_day) values(uid,p_created_on)
 on conflict do nothing;
 if not found then return jsonb_build_object('redeemed',false); end if;
 perform public.dfc_z9_diamond_transfer(null,uid,10.000,
 'flashcard:'||uid::text||':'||p_created_on::text,'TARJETA_DIARIA',false,jsonb_build_object('claim_day',p_created_on));
 return jsonb_build_object('redeemed',true,'amount',10.000);
end $function$;
CREATE OR REPLACE FUNCTION public.dfc_z9_claim_cards(p_all boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid();v_first date;v_today date;v_rows integer;v_balance numeric(18,3);
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión';END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 WHERE user_id=v_uid) THEN
   RAISE EXCEPTION 'Las tarjetas son solo para usuarios reales';END IF;
 SELECT first_day,last_day INTO v_first,v_today FROM public.dfc_z9_card_window(v_uid);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text||':diamondcards',0));
 INSERT INTO public.dfc_diamond_cards_z9(user_id,claim_day)
 SELECT v_uid,d::date FROM generate_series(v_first,v_today,interval '1 day') AS d
 WHERE dfc_private.z40_diamond_eligible(v_uid,d::date) AND NOT EXISTS (SELECT 1 FROM public.dfc_diamond_cards_z9 c WHERE c.user_id=v_uid AND c.claim_day=d::date)
 ORDER BY d ASC LIMIT CASE WHEN p_all THEN 10000 ELSE 1 END
 ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS v_rows=ROW_COUNT;
 IF v_rows>0 THEN
   PERFORM public.dfc_z9_diamond_transfer(NULL,v_uid,10.000*v_rows,
     'cards:'||gen_random_uuid()::text,'TARJETA_DIARIA',false,jsonb_build_object('cards',v_rows));
 END IF;
 SELECT balance INTO v_balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=v_uid;
 RETURN jsonb_build_object('ok',true,'cards',v_rows,'amount',10.000*v_rows,'balance',v_balance);
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z9_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid();v_balance numeric;v_peak numeric;v_vip record;
v_first date;v_today date;v_total integer;v_taken integer;v_history jsonb;
v_role text;v_bot_balance numeric;v_target numeric;v_claimed boolean;v_day date;
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión';END IF;
 SELECT balance,high_water INTO v_balance,v_peak FROM public.dfc_diamond_wallet_z9 WHERE user_id=v_uid;
 SELECT level,progress,lifetime_diamonds INTO v_vip FROM public.rf_domino_012x_vip WHERE user_id=v_uid;
 SELECT role INTO v_role FROM public.rf_profiles WHERE id=v_uid;
 SELECT first_day,last_day INTO v_first,v_today FROM public.dfc_z9_card_window(v_uid);
 SELECT count(*) INTO v_total FROM generate_series(v_first::timestamp,v_today::timestamp,interval '1 day') d WHERE dfc_private.z40_diamond_eligible(v_uid,d::date);
 SELECT count(*) INTO v_taken FROM public.dfc_diamond_cards_z9 WHERE user_id=v_uid AND claim_day BETWEEN v_first AND v_today;
 SELECT coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb) INTO v_history FROM (
  SELECT id,category,amount,created_at,
    CASE WHEN sender=v_uid THEN -amount ELSE amount END AS delta,
    CASE WHEN sender=v_uid THEN (SELECT public_id FROM public.rf_profiles p WHERE id=d.recipient)
         ELSE (SELECT public_id FROM public.rf_profiles p WHERE id=d.sender) END AS other_public_id,
    event_key AS reference
  FROM public.dfc_diamond_moves_z9 d WHERE sender=v_uid OR recipient=v_uid
  ORDER BY id DESC LIMIT 60) q;
 v_day:=(now() AT TIME ZONE 'America/Santo_Domingo')::date;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_012x_vip_daily WHERE user_id=v_uid AND claim_day=v_day) INTO v_claimed;
 SELECT balance INTO v_bot_balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1;
 v_target := (ARRAY[5000,6000,7000,8000,10000]::numeric[])[least(5,coalesce(v_vip.level,0)+1)];
 RETURN jsonb_build_object('ok',true,'balance',coalesce(v_balance,0),'debt',greatest(0,-coalesce(v_balance,0)),
   'peak',coalesce(v_peak,0),'level',coalesce(v_vip.level,0),'progress',coalesce(v_vip.progress,0),
   'target',CASE WHEN coalesce(v_vip.level,0)>=5 THEN 0 ELSE v_target END,
   'cards_pending',greatest(0,v_total-v_taken),'cards_value',10*greatest(0,v_total-v_taken),
   'fc_week_allowed',public.dfc_z9_fc_week_allowed(v_uid),
   'vip5_daily_claimable',coalesce(v_vip.level,0)=5 AND NOT v_claimed AND public.dfc_z9_fc_week_allowed(v_uid),
   'history',v_history,'is_leader',v_role='leader',
   'bots_vault',CASE WHEN v_role='leader' THEN v_bot_balance ELSE NULL END);
END $function$;
CREATE FUNCTION public.dfc_z40_wallet_status() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
END $$;
CREATE FUNCTION public.dfc_z40_wallet_config(p_fc boolean,p_diamond boolean,p_amount numeric) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.rf_is_leader(auth.uid()) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_fc IS NULL OR p_diamond IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR p_amount<>round(p_amount,3) THEN RAISE EXCEPTION 'Configuración inválida'; END IF;
 UPDATE dfc_private.z40_wallet_config SET fc_daily=p_fc,diamond_daily=p_diamond,fc_amount=p_amount,updated_by=auth.uid(),updated_at=now() WHERE id=1;
 RETURN public.dfc_z40_wallet_status();
END $$;
CREATE FUNCTION public.dfc_z40_wallet_send(p_currency text,p_ids text[],p_all boolean,p_amount numeric,p_request_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); ids text[]; targets text[]; v_id text; prior dfc_private.z40_wallet_operation%rowtype; payload jsonb; result jsonb;
BEGIN
 IF actor IS NULL OR NOT public.rf_is_leader(actor) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_request_id IS NULL OR p_currency IS NULL OR p_currency NOT IN ('fc','diamond','chest') OR p_all IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>999999999999999.999 OR p_amount<>round(p_amount,3) THEN RAISE EXCEPTION 'Envío inválido'; END IF;
 SELECT coalesce(array_agg(DISTINCT trim(x) ORDER BY trim(x)),'{}') INTO ids FROM unnest(coalesce(p_ids,'{}')) x WHERE trim(x)<>'';
 IF p_all THEN ids:='{}'; END IF;
 payload:=jsonb_build_object('currency',p_currency,'ids',ids,'all',p_all,'amount',p_amount);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_request_id::text,40));
 SELECT * INTO prior FROM dfc_private.z40_wallet_operation WHERE request_id=p_request_id;
 IF FOUND THEN
 IF prior.actor<>actor OR prior.payload<>payload THEN RAISE EXCEPTION 'Referencia ya usada'; END IF;
 RETURN prior.result;
 END IF;
 SELECT array_agg(p.public_id::text ORDER BY p.id) INTO targets FROM public.rf_profiles p
 WHERE (p_all OR p.public_id=ANY(ids)) AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=p.id);
 IF coalesce(cardinality(targets),0)=0 OR (NOT p_all AND cardinality(targets)<>cardinality(ids)) THEN RAISE EXCEPTION 'Destinatario no válido'; END IF;
 IF p_currency='chest' THEN
 result:=public.dfc_z31_admin_send_cards(p_amount,false,targets,p_request_id);
 ELSE
 FOREACH v_id IN ARRAY targets LOOP
 IF p_currency='fc' THEN
 PERFORM public.rf_admin_wallet_send_fc_v08(v_id,p_amount);
 ELSE
 PERFORM public.dfc_z15_admin_send_diamonds_v2(v_id,p_amount,md5(p_request_id::text||':'||v_id)::uuid);
 END IF;
 END LOOP;
 result:=jsonb_build_object('ok',true,'recipient_count',cardinality(targets),'amount_each',p_amount,'total',p_amount*cardinality(targets));
 END IF;
 INSERT INTO dfc_private.z40_wallet_operation VALUES(p_request_id,actor,payload,result,now());
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.dfc_z40_wallet_status(),public.dfc_z40_wallet_config(boolean,boolean,numeric),public.dfc_z40_wallet_send(text,text[],boolean,numeric,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z40_wallet_status(),public.dfc_z40_wallet_config(boolean,boolean,numeric),public.dfc_z40_wallet_send(text,text[],boolean,numeric,uuid) TO authenticated;
SELECT cron.schedule('dfc-z40-admin-daily','*/5 * * * *','SELECT dfc_private.z40_daily_distribute()');
SELECT cron.schedule('dfc-z40-admin-refund','*/5 * * * *','SELECT dfc_private.z40_refund_cards()');

ALTER TABLE public.dfc_z31_gift_campaigns DROP CONSTRAINT dfc_z31_gift_campaigns_amount_check;
ALTER TABLE public.dfc_z31_gift_campaigns ADD CONSTRAINT dfc_z31_gift_campaigns_amount_check CHECK(amount>0 AND amount=round(amount,3));
CREATE OR REPLACE FUNCTION public.dfc_z31_admin_send_cards(p_amount numeric, p_all boolean, p_public_ids text[], p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_admin uuid:=auth.uid(); v_campaign uuid; v_count integer;
 v_ids text[]; v_recipients uuid[]; v_old public.dfc_z31_gift_campaigns%ROWTYPE;
BEGIN
 IF v_admin IS NULL OR NOT EXISTS(SELECT 1 FROM public.rf_profiles
 WHERE id=v_admin AND role='leader') THEN RAISE EXCEPTION 'Acceso administrativo denegado'; END IF;
 IF p_request_id IS NULL THEN RAISE EXCEPTION 'Falta identificador único de operación'; END IF;
 IF p_amount IS NULL OR p_amount<=0 OR p_amount>999999999999999.999 OR p_amount<>round(p_amount,3)
 THEN RAISE EXCEPTION 'Importe inválido: usa hasta tres decimales'; END IF;
 IF p_all IS NULL THEN RAISE EXCEPTION 'Indica el tipo de selección'; END IF;
 SELECT coalesce(array_agg(x ORDER BY x),'{}'::text[]) INTO v_ids
 FROM (SELECT DISTINCT trim(t) x FROM unnest(coalesce(p_public_ids,'{}'::text[])) t
       WHERE trim(t) <> '') z;
 IF NOT p_all AND (cardinality(v_ids)<1 OR cardinality(v_ids)>10000)
 THEN RAISE EXCEPTION 'Selecciona entre 1 y 10000 destinatarios'; END IF;
 IF NOT p_all AND EXISTS(SELECT 1 FROM unnest(v_ids) x WHERE x !~ '^[0-9]{6}$')
 THEN RAISE EXCEPTION 'Uno o más ID públicos no tienen seis dígitos'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_request_id::text,31));
 SELECT * INTO v_old FROM public.dfc_z31_gift_campaigns WHERE request_id=p_request_id;
 IF FOUND THEN
   IF v_old.administrator_id<>v_admin OR v_old.amount<>p_amount
      OR v_old.audience_all<>p_all
      OR v_old.audience_ids <> (CASE WHEN p_all THEN ARRAY[]::text[] ELSE v_ids END)
   THEN RAISE EXCEPTION 'Referencia reutilizada con otros datos'; END IF;
   RETURN jsonb_build_object('ok',true,'campaign_id',v_old.id,
      'recipient_count',v_old.recipient_count,'amount_each',v_old.amount,'replayed',true);
 END IF;
 IF NOT p_all AND (
 SELECT count(*) FROM public.rf_profiles p WHERE p.public_id=ANY(v_ids)
 )<>cardinality(v_ids)
 THEN RAISE EXCEPTION 'Alguno de los ID seleccionados no existe'; END IF;
 SELECT array_agg(p.id ORDER BY p.id) INTO v_recipients FROM public.rf_profiles p WHERE p_all OR p.public_id=ANY(v_ids);
 v_count:=coalesce(cardinality(v_recipients),0);
 IF v_count<1 OR v_count>10000 THEN
   RAISE EXCEPTION 'Cantidad de destinatarios no permitida: % (máximo 10000)',v_count;
 END IF;
 INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
 VALUES(p_request_id,v_admin,p_amount,p_all,CASE WHEN p_all THEN '{}'::text[] ELSE v_ids END,v_count)
 RETURNING id INTO v_campaign;
 INSERT INTO public.dfc_z31_gift_cards(campaign_id,recipient_id,amount)
 SELECT v_campaign,u,p_amount FROM unnest(v_recipients) u;
 RETURN jsonb_build_object('ok',true,'campaign_id',v_campaign,'recipient_count',v_count,
 'amount_each',p_amount,'total_fc',v_count*p_amount,'replayed',false);
END $function$;

CREATE FUNCTION public.dfc_z40_wallet_history(p_currency text,p_before bigint DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.rf_is_leader(auth.uid()) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_currency='fc' THEN
 RETURN (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.id DESC),'[]') FROM (SELECT id,delta,balance_after,movement_type,reference,created_at FROM public.rf_admin_wallet_ledger WHERE p_before IS NULL OR id<p_before ORDER BY id DESC LIMIT 100) q);
 ELSIF p_currency='diamond' THEN
 RETURN (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.id DESC),'[]') FROM (SELECT id,delta,balance_after,movement_type,event_key AS reference,created_at FROM public.dfc_z15_admin_diamond_ledger WHERE p_before IS NULL OR id<p_before ORDER BY id DESC LIMIT 100) q);
 ELSE RAISE EXCEPTION 'Moneda inválida'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.dfc_z40_wallet_history(text,bigint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z40_wallet_history(text,bigint) TO authenticated;
