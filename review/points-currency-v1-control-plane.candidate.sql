-- REVIEW ONLY. Not placed in the migration directory. Do not deploy this
-- incomplete control-plane candidate. No runtime branch is enabled here.
-- Schema uses the application's existing private/public/auth namespaces.
BEGIN;
DO $preflight$
BEGIN
 IF pg_catalog.current_database()<>'engine_guard_fixture' OR pg_catalog.current_setting('fixture.review_control_plane',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'POINTS_CURRENCY_REVIEW_DATABASE_ONLY';
 END IF;
 IF pg_catalog.to_regprocedure('public.dfc_z37_points_join_with_balance(uuid,uuid,jsonb,bigint,numeric)') IS NULL
 OR pg_catalog.to_regprocedure('dfc_private.join_points_at_terms(uuid,uuid,jsonb,bigint)') IS NULL
 OR pg_catalog.to_regprocedure('public.rf_domino_pass_internal_v11(bigint,uuid,boolean)') IS NULL
 OR pg_catalog.to_regprocedure('public.rf_domino_012x_vip_moves()') IS NULL
 OR pg_catalog.to_regprocedure('public.dfc_z37_points_reserve_fc()') IS NULL
 OR pg_catalog.to_regprocedure('public.dfc_z37_points_reserve_diamonds()') IS NULL
 OR pg_catalog.to_regprocedure('public.dfc_z37_points_close_fc()') IS NULL
 OR pg_catalog.to_regprocedure('public.dfc_z37_points_process_diamonds()') IS NULL
 OR pg_catalog.to_regprocedure('public.dfc_points_replay_choice_with_balance(uuid,text,jsonb,numeric)') IS NULL
 OR pg_catalog.to_regprocedure('dfc_private.rotate_paid_points(bigint)') IS NULL
 OR pg_catalog.to_regprocedure('public.dfc_z16_table_delta(uuid,numeric,text,text)') IS NULL THEN
  RAISE EXCEPTION 'POINTS_CURRENCY_BASELINE_MISSING';
 END IF;
END $preflight$;

CREATE TABLE dfc_private.points_currency_release_v1 (
 singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
 enabled boolean NOT NULL DEFAULT false CHECK (NOT enabled)
);
-- Intentional hard stop: changing a flag cannot expose partial rollout.
INSERT INTO dfc_private.points_currency_release_v1 DEFAULT VALUES;

CREATE TABLE dfc_private.points_currency_table_policy_v1 (
 engine_table_id bigint PRIMARY KEY REFERENCES public.rf_domino_tables(id),
 config_id uuid NOT NULL REFERENCES public.dfc_z37_points_configs(id),
 revision bigint NOT NULL CHECK (revision>0),
 mode text NOT NULL CHECK (mode IN ('free','fc','diamonds','both')),
 entry_fc numeric(20,2) NOT NULL CHECK (entry_fc>=0),
 entry_diamonds bigint NOT NULL CHECK (entry_diamonds>=0),
 pass_fee_fc numeric(18,3) NOT NULL CHECK (pass_fee_fc>=0),
 diamond_pass_fee numeric(18,3) NOT NULL CHECK (diamond_pass_fee>=0),
 min_pass_fc numeric(18,3) NOT NULL CHECK (min_pass_fc>=pass_fee_fc),
 min_pass_diamonds numeric(18,3) NOT NULL CHECK (min_pass_diamonds>=diamond_pass_fee),
 changed_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 changed_by uuid NOT NULL,
 CHECK (
  CASE mode
   WHEN 'free' THEN entry_fc=0 AND entry_diamonds=0 AND min_pass_fc=0 AND min_pass_diamonds=0
   WHEN 'fc' THEN entry_fc>0 AND entry_diamonds=0 AND min_pass_diamonds=0
   WHEN 'diamonds' THEN entry_diamonds>0 AND entry_fc=0 AND min_pass_fc=0
   WHEN 'both' THEN entry_fc>0 AND entry_diamonds>0
  END)
);

CREATE TABLE dfc_private.points_currency_match_terms_v1 (
 match_id uuid PRIMARY KEY REFERENCES public.dfc_z37_points_matches(id),
 -- Historical table and configuration remain pinned even after replay
 -- rotates engine_table_id out of the public predecessor row.
 engine_table_id bigint NOT NULL REFERENCES public.rf_domino_tables(id),
 config_id uuid NOT NULL REFERENCES public.dfc_z37_points_configs(id),
 revision bigint NOT NULL CHECK (revision>0),
 mode text NOT NULL CHECK (mode IN ('free','fc','diamonds','both')),
 scoring_mode text NOT NULL CHECK (scoring_mode IN ('individual','unido')),
 players smallint NOT NULL CHECK (players BETWEEN 2 AND 4),
 target_points integer NOT NULL CHECK (target_points>0),
 entry_fc numeric(20,2) NOT NULL CHECK (entry_fc>=0),
 entry_diamonds bigint NOT NULL CHECK (entry_diamonds>=0),
 pass_fee_fc numeric(18,3) NOT NULL CHECK (pass_fee_fc>=0),
 diamond_pass_fee numeric(18,3) NOT NULL CHECK (diamond_pass_fee>=0),
 min_pass_fc numeric(18,3) NOT NULL CHECK (min_pass_fc>=pass_fee_fc),
 min_pass_diamonds numeric(18,3) NOT NULL CHECK (min_pass_diamonds>=diamond_pass_fee),
 fc_admin_pct numeric(5,2) NOT NULL CHECK (fc_admin_pct BETWEEN 0 AND 50),
 diamond_admin_pct numeric NOT NULL CHECK (diamond_admin_pct BETWEEN 0 AND 50),
 sealed_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 CHECK (
  CASE mode
   WHEN 'free' THEN entry_fc=0 AND entry_diamonds=0 AND min_pass_fc=0 AND min_pass_diamonds=0
   WHEN 'fc' THEN entry_fc>0 AND entry_diamonds=0 AND min_pass_diamonds=0
   WHEN 'diamonds' THEN entry_diamonds>0 AND entry_fc=0 AND min_pass_fc=0
   WHEN 'both' THEN entry_fc>0 AND entry_diamonds>0
  END)
);

CREATE FUNCTION dfc_private.points_currency_terms_immutable_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $body$
BEGIN
 RAISE EXCEPTION 'POINTS_CURRENCY_MATCH_TERMS_FROZEN';
END $body$;
CREATE TRIGGER points_currency_terms_frozen_v1 BEFORE UPDATE OR DELETE
 ON dfc_private.points_currency_match_terms_v1
 FOR EACH ROW EXECUTE FUNCTION dfc_private.points_currency_terms_immutable_v1();

CREATE TABLE dfc_private.points_currency_receipt_v1 (
 operation text NOT NULL CHECK (operation IN ('join','replay_confirm','replay_exit')),
 actor uuid NOT NULL, request_id uuid NOT NULL,
 match_id uuid NOT NULL REFERENCES dfc_private.points_currency_match_terms_v1(match_id),
 quote jsonb NOT NULL CHECK (pg_catalog.jsonb_typeof(quote)='object'),
 fc_float numeric(18,3) NOT NULL CHECK (fc_float>=0),
 diamond_float numeric(18,3) NOT NULL CHECK (diamond_float>=0),
 status text NOT NULL CHECK (status IN ('pending','committed','closed')),
 response jsonb,
 created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
 PRIMARY KEY(operation,actor,request_id)
);

CREATE TABLE dfc_private.points_currency_replay_v1 (
 predecessor uuid PRIMARY KEY REFERENCES dfc_private.points_currency_match_terms_v1(match_id),
 successor uuid UNIQUE REFERENCES dfc_private.points_currency_match_terms_v1(match_id),
 state text NOT NULL CHECK (state IN ('pending','closed','committed')),
 closes_at timestamptz NOT NULL,
 CHECK ((state='committed')=(successor IS NOT NULL)),
 CHECK (successor IS DISTINCT FROM predecessor)
);
CREATE TABLE dfc_private.points_currency_replay_consent_v1 (
 predecessor uuid REFERENCES dfc_private.points_currency_replay_v1(predecessor),
 actor uuid NOT NULL, request_id uuid NOT NULL,
 quote jsonb NOT NULL CHECK (pg_catalog.jsonb_typeof(quote)='object'),
 add_fc numeric(18,3) NOT NULL CHECK (add_fc>=0),
 add_diamonds numeric(18,3) NOT NULL CHECK (add_diamonds>=0),
 PRIMARY KEY(predecessor,actor), UNIQUE(actor,request_id)
);

CREATE TABLE dfc_private.points_currency_carry_v1 (
 predecessor uuid NOT NULL REFERENCES dfc_private.points_currency_replay_v1(predecessor),
 successor uuid NOT NULL REFERENCES dfc_private.points_currency_match_terms_v1(match_id),
 actor uuid NOT NULL,
 old_seat uuid NOT NULL, old_generation integer NOT NULL,
 new_seat uuid NOT NULL, new_generation integer NOT NULL,
 fc_float numeric(18,3) NOT NULL CHECK (fc_float>=0),
 diamond_float numeric(18,3) NOT NULL CHECK (diamond_float>=0),
 PRIMARY KEY(predecessor,actor), UNIQUE(old_seat,old_generation), UNIQUE(new_seat,new_generation),
 CHECK (old_seat<>new_seat), CHECK(old_generation>=0 AND new_generation>=0), CHECK(predecessor<>successor)
);
-- Intentionally NOT a spendable wallet and NOT a replacement MATCH escrow.
-- The legacy ledger, seat wallets, reserves and cards remain authoritative.

-- Preview contract only. No live write RPC is supplied until its whole path
-- can be verified, so there is no incomplete public mutation entry point.
CREATE FUNCTION public.dfc_points_currency_quote_v1(p_config uuid,p_table bigint,p_match uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $body$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'POINTS_AUTH_REQUIRED'; END IF;
 IF p_config IS NULL OR p_table IS NULL THEN RAISE EXCEPTION 'POINTS_EXACT_TABLE_REQUIRED'; END IF;
 RETURN pg_catalog.jsonb_build_object('state','not_available','reason','currency_release_disabled');
END $body$;

ALTER TABLE dfc_private.points_currency_release_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.points_currency_table_policy_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.points_currency_match_terms_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.points_currency_receipt_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.points_currency_replay_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.points_currency_replay_consent_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.points_currency_carry_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.points_currency_release_v1,dfc_private.points_currency_table_policy_v1,
 dfc_private.points_currency_match_terms_v1,dfc_private.points_currency_receipt_v1,
 dfc_private.points_currency_replay_v1,dfc_private.points_currency_replay_consent_v1,dfc_private.points_currency_carry_v1 FROM PUBLIC;
REVOKE ALL ON FUNCTION public.dfc_points_currency_quote_v1(uuid,bigint,uuid),dfc_private.points_currency_terms_immutable_v1() FROM PUBLIC;
-- Cancel explicit owner-default grants on these new objects only, without
-- changing any legacy grant or schema defaults. Future grants via review.
DO $acl$
DECLARE r name;
BEGIN
 FOR r IN SELECT rolname FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated','service_role')
 LOOP
  EXECUTE pg_catalog.format('REVOKE ALL ON dfc_private.points_currency_release_v1,dfc_private.points_currency_table_policy_v1,dfc_private.points_currency_match_terms_v1,dfc_private.points_currency_receipt_v1,dfc_private.points_currency_replay_v1,dfc_private.points_currency_replay_consent_v1,dfc_private.points_currency_carry_v1 FROM %I',r);
  EXECUTE pg_catalog.format('REVOKE ALL ON FUNCTION public.dfc_points_currency_quote_v1(uuid,bigint,uuid),dfc_private.points_currency_terms_immutable_v1() FROM %I',r);
 END LOOP;
END $acl$;
COMMIT;
