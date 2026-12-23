-- REVIEW ONLY: tournament bot identities, independent from the four ordinary
-- engine slots. Do not deploy until provisioning, registration, funding,
-- redistribution, rebuys, cancellation and payout are connected atomically.
BEGIN;
CREATE TABLE dfc_private.tournament_bot_profiles_candidate (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 display_name text NOT NULL CHECK(length(btrim(display_name)) BETWEEN 1 AND 100),
 avatar_url text,
 difficulty smallint NOT NULL CHECK(difficulty BETWEEN 0 AND 100),
 enabled boolean NOT NULL DEFAULT true,
 created_by uuid NOT NULL REFERENCES auth.users(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE dfc_private.tournament_bot_account_pool_candidate (
 user_id uuid PRIMARY KEY REFERENCES public.rf_domino_bot_claims_v17(user_id),
 provisioned_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE dfc_private.tournament_bot_instances_candidate (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 bot_profile_id uuid NOT NULL REFERENCES dfc_private.tournament_bot_profiles_candidate(id),
 user_id uuid NOT NULL UNIQUE REFERENCES dfc_private.tournament_bot_account_pool_candidate(user_id),
 display_name text NOT NULL,
 avatar_url text,
 difficulty smallint NOT NULL CHECK(difficulty BETWEEN 0 AND 100),
 rebuy_enabled boolean NOT NULL DEFAULT false,
 rebuy_limit integer NOT NULL DEFAULT 0 CHECK(rebuy_limit>=0),
 reserved_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 withdrawn_at timestamptz,
 UNIQUE(tournament_id,user_id),
 CHECK(rebuy_enabled OR rebuy_limit=0)
);
CREATE UNIQUE INDEX active_tournament_bot_profile_candidate ON dfc_private.tournament_bot_instances_candidate(tournament_id,bot_profile_id) WHERE withdrawn_at IS NULL;
CREATE TABLE dfc_private.tournament_bot_funds_candidate (
 id uuid PRIMARY KEY,
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 user_id uuid NOT NULL,
 operation text NOT NULL CHECK(operation IN ('signup','rebuy','refund','prize')),
 fc_amount numeric(18,3) NOT NULL CHECK(fc_amount>=0),
 diamond_amount numeric(18,3) NOT NULL CHECK(diamond_amount>=0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(tournament_id,user_id) REFERENCES dfc_private.tournament_bot_instances_candidate(tournament_id,user_id)
);
ALTER TABLE dfc_private.tournament_bot_profiles_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_bot_account_pool_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_bot_instances_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_bot_funds_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE dfc_private.tournament_bot_profiles_candidate,
 dfc_private.tournament_bot_account_pool_candidate,dfc_private.tournament_bot_instances_candidate,
 dfc_private.tournament_bot_funds_candidate FROM PUBLIC,anon,authenticated;

-- Private identity reservation; by design it makes no signup or wallet movement.
-- Must be called inside the same transaction as the future authorized bot
-- registration, NOT as a standalone externally callable operation.
CREATE OR REPLACE FUNCTION dfc_private.reserve_tournament_bot_identity_candidate(
 p_tournament uuid,p_bot uuid,p_rebuy_enabled boolean,p_rebuy_limit integer
) RETURNS uuid LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE ev public.dfc_z37_tournaments%rowtype; cfg dfc_private.tournament_bot_profiles_candidate%rowtype;
 prior dfc_private.tournament_bot_instances_candidate%rowtype; uid uuid; bot_max integer; occupied bigint;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';
 END IF;
 SELECT * INTO STRICT ev FROM public.dfc_z37_tournaments WHERE id=p_tournament FOR UPDATE;
 IF ev.state<>'open' OR clock_timestamp()>=least(ev.registration_closes_at,ev.starts_at)
 THEN RAISE EXCEPTION 'Inscripción cerrada'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.tournament_bot_profiles_candidate WHERE id=p_bot AND enabled;
 IF p_rebuy_enabled IS NULL OR p_rebuy_limit IS NULL OR p_rebuy_limit<0
 OR p_rebuy_limit>ev.rebuy_max OR (NOT p_rebuy_enabled AND p_rebuy_limit<>0)
 THEN RAISE EXCEPTION 'Límite de recompra del bot inválido'; END IF;
 SELECT * INTO prior FROM dfc_private.tournament_bot_instances_candidate
 WHERE tournament_id=p_tournament AND bot_profile_id=p_bot AND withdrawn_at IS NULL;
 IF FOUND THEN
  IF prior.rebuy_enabled<>p_rebuy_enabled OR prior.rebuy_limit<>p_rebuy_limit THEN
   RAISE EXCEPTION 'Ya existe la instancia; cambia permisos con el flujo administrativo';
  END IF;
  RETURN prior.user_id;
 END IF;
 SELECT max_bots INTO bot_max FROM public.dfc_bot_plan WHERE tournament_id=p_tournament;
 IF bot_max IS NULL THEN RAISE EXCEPTION 'Configura el máximo de bots del torneo'; END IF;
 SELECT count(*) INTO occupied FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_tournament AND withdrawn_at IS NULL;
 IF occupied>=bot_max THEN RAISE EXCEPTION 'Máximo de bots alcanzado'; END IF;
 -- A dedicated account must have been provisioned securely by the trusted
 -- service. Never borrow an existing table bot or a human account.
 SELECT p.user_id INTO uid FROM dfc_private.tournament_bot_account_pool_candidate p
 JOIN public.rf_profiles f ON f.id=p.user_id AND f.role='user'
 WHERE NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 a WHERE a.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players t WHERE t.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_fund_v17 w WHERE w.receiver_user_id=p.user_id)
 ORDER BY p.provisioned_at,p.user_id LIMIT 1 FOR UPDATE OF p SKIP LOCKED;
 IF uid IS NULL THEN RAISE EXCEPTION 'No quedan identidades de bot de torneo aprovisionadas'; END IF;
 INSERT INTO dfc_private.tournament_bot_instances_candidate(tournament_id,bot_profile_id,user_id,display_name,avatar_url,difficulty,rebuy_enabled,rebuy_limit)
 VALUES(p_tournament,p_bot,uid,cfg.display_name,cfg.avatar_url,cfg.difficulty,p_rebuy_enabled,p_rebuy_limit);
 RETURN uid;
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.reserve_tournament_bot_identity_candidate(uuid,uuid,boolean,integer) FROM PUBLIC,anon,authenticated;
COMMIT;
