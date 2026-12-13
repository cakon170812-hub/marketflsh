-- Z40.32 · tienda virtual de diamantes de Copa VIP.
-- Borrador de migración incremental: ejecutar solo tras validar el esquema vivo
-- y las pruebas. La tienda queda desactivada por defecto. Sin alterar saldos previos.
BEGIN;
CREATE TABLE dfc_private.cup_shop_config(
 id integer PRIMARY KEY CHECK(id=1),
 enabled boolean NOT NULL DEFAULT false,
 points_per_diamond bigint NOT NULL DEFAULT 1000 CHECK(points_per_diamond BETWEEN 1 AND 1000000000),
 minimum_points bigint NOT NULL DEFAULT 1000 CHECK(minimum_points BETWEEN 1 AND 1000000000),
 packages jsonb NOT NULL DEFAULT '[]'::jsonb CHECK(jsonb_typeof(packages)='array'),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_by uuid REFERENCES public.rf_profiles(id)
);
INSERT INTO dfc_private.cup_shop_config(id) VALUES(1);
CREATE TABLE dfc_private.cup_shop_exchanges(
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id),
 request_id uuid NOT NULL,
 points bigint NOT NULL CHECK(points>0),
 diamonds bigint NOT NULL CHECK(diamonds>0),
 package_id uuid,
 card_id uuid NOT NULL UNIQUE REFERENCES public.dfc_z37_points_diamond_cards(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(user_id,request_id)
);
ALTER TABLE dfc_private.cup_shop_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.cup_shop_exchanges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.cup_shop_config,dfc_private.cup_shop_exchanges FROM PUBLIC,anon,authenticated;
-- A shop chest has no game match. The established pending/redeem/history
-- functions already enumerate by card id and user, not by match_id.
ALTER TABLE public.dfc_z37_points_diamond_cards ALTER COLUMN match_id DROP NOT NULL;
CREATE FUNCTION dfc_private.cup_shop_available(p_user uuid)
RETURNS bigint LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce((SELECT total_points FROM dfc_private.cup_score_totals WHERE user_id=p_user),0)
 - coalesce((SELECT sum(points)::bigint FROM dfc_private.cup_shop_exchanges WHERE user_id=p_user),0)
$$;
REVOKE ALL ON FUNCTION dfc_private.cup_shop_available(uuid) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.dfc_cup_shop_status()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_shop_config%ROWTYPE;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_shop_config WHERE id=1;
 RETURN jsonb_build_object('enabled',cfg.enabled AND EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled),
 'available_points',dfc_private.cup_shop_available(uid),'points_per_diamond',cfg.points_per_diamond,'minimum_points',cfg.minimum_points,'packages',cfg.packages);
END $$;
CREATE FUNCTION public.dfc_cup_shop_exchange(p_request uuid,p_points bigint,p_package_id uuid,p_expected_diamonds bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_shop_config%ROWTYPE; r dfc_private.cup_shop_exchanges%ROWTYPE;
 pack jsonb; diamonds bigint; card uuid; new_balance numeric; ev text;
BEGIN
 IF uid IS NULL OR p_request IS NULL OR p_points IS NULL OR p_expected_diamonds IS NULL THEN RAISE EXCEPTION 'Solicitud inválida'; END IF;
 -- Lock the SAME row updated by the idempotent cup scoring trigger. Every
 -- purchase for this account is serialized with points earned and other purchases.
 PERFORM 1 FROM dfc_private.cup_score_totals WHERE user_id=uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'No tienes puntos disponibles'; END IF;
 SELECT * INTO r FROM dfc_private.cup_shop_exchanges WHERE user_id=uid AND request_id=p_request;
 IF FOUND THEN
   IF r.points<>p_points OR r.diamonds<>p_expected_diamonds OR r.package_id IS DISTINCT FROM p_package_id THEN RAISE EXCEPTION 'Solicitud ya utilizada'; END IF;
   RETURN jsonb_build_object('ok',true,'card_id',r.card_id,'points',r.points,'diamonds',r.diamonds,'available_points',dfc_private.cup_shop_available(uid));
 END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_shop_config WHERE id=1 FOR SHARE;
 IF NOT cfg.enabled OR NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RAISE EXCEPTION 'Tienda desactivada'; END IF;
 IF p_points<cfg.minimum_points OR p_points>1000000000 OR p_points>dfc_private.cup_shop_available(uid) THEN RAISE EXCEPTION 'Importe inválido o puntos insuficientes'; END IF;
 IF p_package_id IS NULL THEN
   IF p_points%cfg.points_per_diamond<>0 THEN RAISE EXCEPTION 'El importe no coincide con el precio actual'; END IF;
   diamonds:=p_points/cfg.points_per_diamond;
 ELSE
   SELECT value INTO pack FROM jsonb_array_elements(cfg.packages) WHERE (value->>'id')::uuid=p_package_id;
   IF pack IS NULL OR (pack->>'points')::bigint<>p_points THEN RAISE EXCEPTION 'El paquete cambió; actualiza los precios'; END IF;
   diamonds:=(pack->>'diamonds')::bigint;
 END IF;
 IF diamonds<1 OR diamonds>1000000 OR diamonds<>p_expected_diamonds THEN RAISE EXCEPTION 'El precio cambió; actualiza los precios'; END IF;
 card:=gen_random_uuid();ev:='DFC-CUP-SHOP:'||uid||':'||p_request;
 -- Reserve existing administrative diamonds now, not on opening the card.
 UPDATE public.dfc_z15_admin_diamond_vault SET balance=balance-diamonds,updated_at=clock_timestamp()
 WHERE id=1 AND balance>=diamonds RETURNING balance INTO new_balance;
 IF NOT FOUND THEN RAISE EXCEPTION 'Diamantes administrativos insuficientes; no se descontaron puntos'; END IF;
 INSERT INTO public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id)
 VALUES(ev,-diamonds,new_balance,'COPA_CANJE_DIAMANTES',uid);
 INSERT INTO public.dfc_z37_points_diamond_cards(id,match_id,user_id,amount,origin)
 VALUES(card,NULL,uid,diamonds,'Canje Copa Flash Coin · '||p_points||' puntos');
 INSERT INTO dfc_private.cup_shop_exchanges(user_id,request_id,points,diamonds,package_id,card_id)
 VALUES(uid,p_request,p_points,diamonds,p_package_id,card);
 RETURN jsonb_build_object('ok',true,'card_id',card,'points',p_points,'diamonds',diamonds,'available_points',dfc_private.cup_shop_available(uid));
END $$;
CREATE FUNCTION public.dfc_cup_shop_admin(p_input jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_shop_config%ROWTYPE; packs jsonb; p jsonb; n integer; distinct_n integer;
BEGIN
 IF uid IS NULL OR NOT public.rf_is_leader(uid) THEN RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE='42501'; END IF;
 IF p_input IS NOT NULL THEN
  SELECT * INTO STRICT cfg FROM dfc_private.cup_shop_config WHERE id=1 FOR UPDATE;
  packs:=coalesce(p_input->'packages',cfg.packages);
  IF jsonb_typeof(packs)<>'array' OR jsonb_array_length(packs)>40 THEN RAISE EXCEPTION 'Paquetes inválidos; máximo 40'; END IF;
  FOR p IN SELECT value FROM jsonb_array_elements(packs) LOOP
   IF p->>'id' IS NULL OR p->>'points' IS NULL OR p->>'diamonds' IS NULL OR
    (p->>'points')::bigint NOT BETWEEN 1 AND 1000000000 OR (p->>'diamonds')::bigint NOT BETWEEN 1 AND 1000000
   THEN RAISE EXCEPTION 'Paquete inválido'; END IF;
   PERFORM (p->>'id')::uuid;
  END LOOP;
  SELECT count(*),count(DISTINCT (value->>'id')::uuid) INTO n,distinct_n FROM jsonb_array_elements(packs);
  IF n<>distinct_n THEN RAISE EXCEPTION 'Paquetes duplicados'; END IF;
  UPDATE dfc_private.cup_shop_config SET enabled=coalesce((p_input->>'enabled')::boolean,enabled),
   points_per_diamond=coalesce((p_input->>'points_per_diamond')::bigint,points_per_diamond),
   minimum_points=coalesce((p_input->>'minimum_points')::bigint,minimum_points),
   packages=packs,updated_at=clock_timestamp(),updated_by=uid WHERE id=1 RETURNING * INTO cfg;
 ELSE SELECT * INTO STRICT cfg FROM dfc_private.cup_shop_config WHERE id=1; END IF;
 RETURN to_jsonb(cfg);
END $$;
CREATE FUNCTION public.dfc_cup_shop_history()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); result jsonb;
BEGIN
 IF uid IS NULL OR NOT public.rf_is_leader(uid) THEN RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at DESC),'[]'::jsonb) INTO result FROM
 (SELECT user_id,points,diamonds,card_id,created_at FROM dfc_private.cup_shop_exchanges ORDER BY created_at DESC LIMIT 100) r;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_shop_status(),public.dfc_cup_shop_exchange(uuid,bigint,uuid,bigint),public.dfc_cup_shop_admin(jsonb),public.dfc_cup_shop_history() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_cup_shop_status(),public.dfc_cup_shop_exchange(uuid,bigint,uuid,bigint),public.dfc_cup_shop_admin(jsonb),public.dfc_cup_shop_history() TO authenticated;
COMMIT;
