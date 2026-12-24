-- REVIEW ONLY. No Auth users are created by this migration.
BEGIN;
CREATE TABLE dfc_private.tournament_bot_provision_requests_candidate (
 request_id uuid PRIMARY KEY, actor_id uuid NOT NULL REFERENCES auth.users(id),
 quantity integer NOT NULL CHECK(quantity BETWEEN 1 AND 10), created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE dfc_private.tournament_bot_provision_items_candidate (
 request_id uuid NOT NULL REFERENCES dfc_private.tournament_bot_provision_requests_candidate(request_id),
 ordinal integer NOT NULL CHECK(ordinal BETWEEN 1 AND 10),
 user_id uuid NOT NULL UNIQUE REFERENCES dfc_private.tournament_bot_account_pool_candidate(user_id),
 completed_at timestamptz NOT NULL DEFAULT clock_timestamp(), PRIMARY KEY(request_id,ordinal)
);
ALTER TABLE dfc_private.tournament_bot_provision_requests_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_bot_provision_items_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.tournament_bot_provision_requests_candidate,dfc_private.tournament_bot_provision_items_candidate FROM PUBLIC,anon,authenticated;
CREATE FUNCTION dfc_private.tournament_bot_email_candidate(r uuid,i integer) RETURNS text LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT 'tournament-bot-'||r::text||'-'||i::text||'@example.invalid'
$$;
-- This lookup runs inside the nested profile AFTER INSERT trigger while
-- GoTrue's auth.users INSERT is still executing. STABLE would use the
-- outer statement's snapshot and miss the just-created identity.
-- VOLATILE takes a fresh snapshot and sees the trusted app_metadata.
CREATE FUNCTION dfc_private.is_tournament_bot_auth_candidate(u uuid) RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM auth.users WHERE id=u AND raw_app_meta_data->>'dfc_tournament_bot'='true')
$$;
-- GoTrue may write app_metadata only after the auth.users INSERT trigger.
-- At profile creation, recognize the exact reserved, non-deliverable email
-- of a service-authorized request. This exception controls welcome GIFTS only:
-- it never authorizes a bot, transfers funds, or grants any account privilege.
CREATE FUNCTION dfc_private.is_reserved_tournament_bot_signup_candidate(u uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE address text; parts text[];
BEGIN
 SELECT email INTO address FROM auth.users WHERE id=u;
 parts:=regexp_match(address,'^tournament-bot-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})-([1-9]|10)@example[.]invalid$');
 IF parts IS NULL THEN RETURN false;END IF;
 RETURN EXISTS(SELECT 1 FROM dfc_private.tournament_bot_provision_requests_candidate r
  WHERE request_id=parts[1]::uuid AND parts[2]::int BETWEEN 1 AND quantity
  AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_provision_items_candidate i WHERE i.request_id=r.request_id AND i.ordinal=parts[2]::int));
END $$;
-- Preserve the verified live welcome-card trigger for humans. A trusted
-- app_metadata marker or exact service-reserved email: no user_metadata trust.
CREATE OR REPLACE FUNCTION public.rf_012n_credit_new_profile() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
BEGIN
 IF dfc_private.is_tournament_bot_auth_candidate(NEW.id) OR dfc_private.is_reserved_tournament_bot_signup_candidate(NEW.id) THEN RETURN NEW;END IF;
 IF EXISTS(SELECT 1 FROM public.rf_wallet_ledger WHERE user_id=NEW.id AND movement_type='BONO_REGISTRO_012N') THEN RETURN NEW;END IF;
 WITH new_campaigns AS (
 INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
 SELECT md5('dfc-welcome-z32:'||NEW.id::text||':'||slot::text)::uuid,NULL,0.100,false,ARRAY[NEW.public_id::text],1
 FROM generate_series(1,3) AS cards(slot) ON CONFLICT(request_id) DO NOTHING RETURNING id,amount
 )
 INSERT INTO public.dfc_z31_gift_cards(campaign_id,recipient_id,amount)
 SELECT id,NEW.id,amount FROM new_campaigns;
 RETURN NEW;
END $$;
-- Defense in depth against legacy manual table-bot assignment.
CREATE FUNCTION dfc_private.reject_tournament_bot_in_ordinary_pool_candidate() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF dfc_private.is_tournament_bot_auth_candidate(NEW.user_id) THEN RAISE EXCEPTION 'Identidad exclusiva de torneo';END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER dfc_exclusive_tournament_bot_agent_candidate BEFORE INSERT OR UPDATE OF user_id ON public.rf_domino_bot_agents_v17 FOR EACH ROW EXECUTE FUNCTION dfc_private.reject_tournament_bot_in_ordinary_pool_candidate();
CREATE TRIGGER dfc_exclusive_tournament_bot_instance_candidate BEFORE INSERT OR UPDATE OF user_id ON public.rf_domino_bot_instances_v18 FOR EACH ROW EXECUTE FUNCTION dfc_private.reject_tournament_bot_in_ordinary_pool_candidate();
CREATE FUNCTION dfc_private.check_tournament_bot_provision_actor_candidate(a uuid) RETURNS void LANGUAGE plpgsql STABLE SET search_path='' AS $$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' OR NOT EXISTS(SELECT 1 FROM public.rf_profiles WHERE id=a AND role IN('leader','admin')) THEN
 RAISE EXCEPTION 'Solo servicio autorizado de Administración' USING ERRCODE='42501';END IF;
END $$;
CREATE FUNCTION public.dfc_service_tournament_bot_provision_begin_candidate(p_actor uuid,p_request uuid,p_count integer) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE prior dfc_private.tournament_bot_provision_requests_candidate%rowtype;
BEGIN
 PERFORM dfc_private.check_tournament_bot_provision_actor_candidate(p_actor);
 IF p_request IS NULL OR p_count IS NULL OR p_count NOT BETWEEN 1 AND 10 THEN RAISE EXCEPTION 'Lote inválido (1–10)';END IF;
 INSERT INTO dfc_private.tournament_bot_provision_requests_candidate(request_id,actor_id,quantity) VALUES(p_request,p_actor,p_count) ON CONFLICT DO NOTHING;
 SELECT * INTO STRICT prior FROM dfc_private.tournament_bot_provision_requests_candidate WHERE request_id=p_request;
 IF prior.actor_id<>p_actor OR prior.quantity<>p_count THEN RAISE EXCEPTION 'Solicitud en conflicto';END IF;
 RETURN (SELECT count(*)::int FROM dfc_private.tournament_bot_provision_items_candidate WHERE request_id=p_request);
END $$;
-- Look up the exact account following an interrupted Auth API call.
-- Never look up or claim ordinary accounts by email alone.
CREATE FUNCTION public.dfc_service_tournament_bot_provision_lookup_candidate(p_actor uuid,p_request uuid,p_ordinal integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid; complete boolean;
BEGIN
 PERFORM dfc_private.check_tournament_bot_provision_actor_candidate(p_actor);
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_provision_requests_candidate WHERE request_id=p_request AND actor_id=p_actor AND p_ordinal BETWEEN 1 AND quantity) THEN RAISE EXCEPTION 'Solicitud inválida';END IF;
 SELECT id INTO uid FROM auth.users WHERE email=dfc_private.tournament_bot_email_candidate(p_request,p_ordinal)
 AND raw_app_meta_data->>'dfc_tournament_bot'='true' AND raw_app_meta_data->>'provision_request'=p_request::text AND raw_app_meta_data->>'provision_ordinal'=p_ordinal::text;
 SELECT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_provision_items_candidate WHERE request_id=p_request AND ordinal=p_ordinal AND user_id=uid) INTO complete;
 RETURN jsonb_build_object('user_id',uid,'complete',complete);
END $$;
CREATE FUNCTION public.dfc_service_tournament_bot_provision_finalize_candidate(p_actor uuid,p_request uuid,p_ordinal integer,p_user uuid) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE f public.rf_profiles%rowtype; prior uuid;
BEGIN
 PERFORM dfc_private.check_tournament_bot_provision_actor_candidate(p_actor);
 PERFORM 1 FROM dfc_private.tournament_bot_provision_requests_candidate WHERE request_id=p_request AND actor_id=p_actor AND p_ordinal BETWEEN 1 AND quantity FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Solicitud inválida';END IF;
 IF NOT EXISTS(SELECT 1 FROM auth.users WHERE id=p_user AND email=dfc_private.tournament_bot_email_candidate(p_request,p_ordinal)
 AND raw_app_meta_data->>'dfc_tournament_bot'='true' AND raw_app_meta_data->>'provision_request'=p_request::text AND raw_app_meta_data->>'provision_ordinal'=p_ordinal::text
 AND coalesce(raw_app_meta_data->>'mf_bot','false')='false' AND banned_until>clock_timestamp()+interval '1 year') THEN RAISE EXCEPTION 'Identidad Auth no verificada o no bloqueada';END IF;
 SELECT user_id INTO prior FROM dfc_private.tournament_bot_provision_items_candidate WHERE request_id=p_request AND ordinal=p_ordinal;
 IF FOUND THEN IF prior<>p_user THEN RAISE EXCEPTION 'Identidad en conflicto';END IF;RETURN true;END IF;
 SELECT * INTO STRICT f FROM public.rf_profiles WHERE id=p_user FOR UPDATE;
 IF f.role<>'user' OR f.balance<>0 OR NOT f.registration_bonus_paid
 OR EXISTS(SELECT 1 FROM public.rf_wallet_ledger WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.dfc_z31_gift_cards WHERE recipient_id=p_user)
 OR EXISTS(SELECT 1 FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_user AND balance<>0)
 OR EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.rf_domino_bot_fund_v17 WHERE receiver_user_id=p_user)
 THEN RAISE EXCEPTION 'Identidad no está limpia; no se modificó ningún saldo';END IF;
 INSERT INTO public.rf_domino_bot_claims_v17(user_id) VALUES(p_user);
 INSERT INTO dfc_private.tournament_bot_account_pool_candidate(user_id) VALUES(p_user);
 INSERT INTO dfc_private.tournament_bot_provision_items_candidate(request_id,ordinal,user_id) VALUES(p_request,p_ordinal,p_user);
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION dfc_private.tournament_bot_email_candidate(uuid,integer),dfc_private.is_reserved_tournament_bot_signup_candidate(uuid),dfc_private.is_tournament_bot_auth_candidate(uuid),dfc_private.reject_tournament_bot_in_ordinary_pool_candidate(),dfc_private.check_tournament_bot_provision_actor_candidate(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_service_tournament_bot_provision_begin_candidate(uuid,uuid,integer),public.dfc_service_tournament_bot_provision_lookup_candidate(uuid,uuid,integer),public.dfc_service_tournament_bot_provision_finalize_candidate(uuid,uuid,integer,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_service_tournament_bot_provision_begin_candidate(uuid,uuid,integer),public.dfc_service_tournament_bot_provision_lookup_candidate(uuid,uuid,integer),public.dfc_service_tournament_bot_provision_finalize_candidate(uuid,uuid,integer,uuid) TO service_role;
COMMIT;
