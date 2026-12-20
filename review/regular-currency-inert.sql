
-- Review-only inert schema, not a production migration. No hooks, publication, real
-- tables or users, nor balance changes. The new mode switch is structurally OFF.
DO $safety$ BEGIN
 IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Review database required'; END IF;
END $safety$;

CREATE SCHEMA dfc_regular_money_v1;
REVOKE ALL ON SCHEMA dfc_regular_money_v1 FROM PUBLIC;

CREATE TYPE dfc_regular_money_v1.currency_mode AS ENUM ('free','flashcoin','diamonds','both');
CREATE TYPE dfc_regular_money_v1.event_kind AS ENUM ('admit','reserve','pass','settle','cancel','return_seat');
CREATE TYPE dfc_regular_money_v1.terminal_kind AS ENUM ('settle','cancel_all_exit');
CREATE TABLE dfc_regular_money_v1.rollout(
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 enabled boolean NOT NULL DEFAULT false CHECK(NOT enabled)
);
INSERT INTO dfc_regular_money_v1.rollout DEFAULT VALUES;

-- The table ID and config ID are genuine engine IDs, but binding may only be
-- provisioned by a future private new-table constructor in the same transaction.
-- This candidate provides no constructor and seeds NO bindings.
CREATE TABLE dfc_regular_money_v1.binding(
 table_id bigint PRIMARY KEY REFERENCES public.rf_domino_tables(id),
 config_id smallint NOT NULL UNIQUE REFERENCES public.rf_domino_configs(id),
 created_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 created_by uuid NOT NULL,
 active_revision bigint NOT NULL DEFAULT 1 CHECK(active_revision>0),
 UNIQUE(table_id,config_id)
);
CREATE TABLE dfc_regular_money_v1.policy(
 table_id bigint NOT NULL REFERENCES dfc_regular_money_v1.binding(table_id),
 revision bigint NOT NULL CHECK(revision>0),
 mode dfc_regular_money_v1.currency_mode NOT NULL,
 min_fc numeric(18,3) NOT NULL, stake_fc numeric(18,3) NOT NULL, pass_fc numeric(18,3) NOT NULL,
 min_dia numeric(18,3) NOT NULL, stake_dia numeric(18,3) NOT NULL, pass_dia numeric(18,3) NOT NULL,
 commission_dia_pct numeric(6,3) NOT NULL CHECK(commission_dia_pct BETWEEN 0 AND 50),
 authored_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 authored_by uuid NOT NULL,
 PRIMARY KEY(table_id,revision),
 CHECK(min_fc BETWEEN 0 AND 1000000 AND stake_fc BETWEEN 0 AND min_fc AND pass_fc BETWEEN 0 AND 1000000
   AND min_dia BETWEEN 0 AND 1000000 AND stake_dia BETWEEN 0 AND min_dia AND pass_dia BETWEEN 0 AND 1000000),
 CHECK((mode IN('diamonds','both') AND stake_dia>0 AND pass_dia>0) OR
       (mode IN('flashcoin','free') AND min_dia=0 AND stake_dia=0 AND pass_dia=0 AND commission_dia_pct=0)),
 CHECK((mode IN('flashcoin','both') AND min_fc>0 AND pass_fc>0) OR
       (mode IN('diamonds','free') AND min_fc=0 AND stake_fc=0 AND pass_fc=0))
);
ALTER TABLE dfc_regular_money_v1.binding ADD FOREIGN KEY(table_id,active_revision)
 REFERENCES dfc_regular_money_v1.policy(table_id,revision) DEFERRABLE INITIALLY DEFERRED;

-- Stable policy revision and sources; read-only design tables are not a second
-- wallet. Legacy cents/diamonds and canonical ledger procedures remain authoritative.
CREATE TABLE dfc_regular_money_v1.hand_policy(
 hand_id bigint PRIMARY KEY REFERENCES public.rf_domino_hands(id),
 table_id bigint NOT NULL, revision bigint NOT NULL,
 seats smallint NOT NULL CHECK(seats BETWEEN 2 AND 4),
 recorded_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 UNIQUE(hand_id,table_id,revision),
 FOREIGN KEY(table_id,revision) REFERENCES dfc_regular_money_v1.policy(table_id,revision)
);
CREATE TABLE dfc_regular_money_v1.reserve(
 hand_id bigint NOT NULL REFERENCES dfc_regular_money_v1.hand_policy(hand_id),
 user_id uuid NOT NULL, seat_id uuid NOT NULL,
 fc numeric(18,3) NOT NULL CHECK(fc>=0), diamonds numeric(18,3) NOT NULL CHECK(diamonds>=0),
 PRIMARY KEY(hand_id,user_id), UNIQUE(hand_id,seat_id)
);
-- Events only receipt a canonical movement; cents and diamonds are never added together.
-- Signed amounts live in respective existing asset ledgers, not in this receipt table.
CREATE TABLE dfc_regular_money_v1.event(
 kind dfc_regular_money_v1.event_kind NOT NULL, event_id text NOT NULL CHECK(length(event_id) BETWEEN 1 AND 200),
 table_id bigint NOT NULL, revision bigint NOT NULL,
 hand_id bigint REFERENCES dfc_regular_money_v1.hand_policy(hand_id), actor uuid,
 result jsonb NOT NULL CHECK(jsonb_typeof(result)='object'),
 posted_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(kind,event_id), UNIQUE(kind,event_id,hand_id),
 FOREIGN KEY(hand_id,table_id,revision) REFERENCES dfc_regular_money_v1.hand_policy(hand_id,table_id,revision),
 FOREIGN KEY(table_id,revision) REFERENCES dfc_regular_money_v1.policy(table_id,revision),
 CHECK((kind IN('admit','return_seat')) OR hand_id IS NOT NULL)
);
CREATE TABLE dfc_regular_money_v1.terminal(
 hand_id bigint PRIMARY KEY REFERENCES dfc_regular_money_v1.hand_policy(hand_id),
 kind dfc_regular_money_v1.terminal_kind NOT NULL, winner uuid,
 event_kind dfc_regular_money_v1.event_kind NOT NULL, event_id text NOT NULL,
 FOREIGN KEY(event_kind,event_id,hand_id) REFERENCES dfc_regular_money_v1.event(kind,event_id,hand_id),
 CHECK((kind='settle' AND winner IS NOT NULL AND event_kind='settle') OR
       (kind='cancel_all_exit' AND winner IS NULL AND event_kind='cancel'))
);

CREATE FUNCTION dfc_regular_money_v1.immutable_row() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
BEGIN RAISE EXCEPTION 'REGULAR_MONEY_IMMUTABLE'; END $body$;
CREATE TRIGGER validate_policy_immutability BEFORE UPDATE OR DELETE ON dfc_regular_money_v1.policy
 FOR EACH ROW EXECUTE FUNCTION dfc_regular_money_v1.immutable_row();
CREATE TRIGGER validate_hand_policy_immutability BEFORE UPDATE OR DELETE ON dfc_regular_money_v1.hand_policy
 FOR EACH ROW EXECUTE FUNCTION dfc_regular_money_v1.immutable_row();
CREATE TRIGGER validate_reserve_immutability BEFORE UPDATE OR DELETE ON dfc_regular_money_v1.reserve
 FOR EACH ROW EXECUTE FUNCTION dfc_regular_money_v1.immutable_row();
CREATE TRIGGER validate_event_immutability BEFORE UPDATE OR DELETE ON dfc_regular_money_v1.event
 FOR EACH ROW EXECUTE FUNCTION dfc_regular_money_v1.immutable_row();
CREATE TRIGGER validate_terminal_immutability BEFORE UPDATE OR DELETE ON dfc_regular_money_v1.terminal
 FOR EACH ROW EXECUTE FUNCTION dfc_regular_money_v1.immutable_row();

-- Matches reviewed regular ingress ordering. Recheck binding AFTER locks.
-- Dedicated new-only configs exclude the legacy shortcut of selecting any table.
CREATE FUNCTION dfc_regular_money_v1.lock_exact(p_table bigint)
RETURNS dfc_regular_money_v1.binding LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE b dfc_regular_money_v1.binding; c smallint;
BEGIN
 SELECT config_id INTO c FROM dfc_regular_money_v1.binding WHERE table_id=p_table;
 IF c IS NULL THEN RAISE EXCEPTION 'REGULAR_MONEY_NO_BINDING'; END IF;
 PERFORM pg_advisory_xact_lock(1242000000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+c);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table);
 PERFORM 1 FROM public.rf_domino_tables t JOIN public.rf_domino_configs cfg ON cfg.id=t.config_id
 WHERE t.id=p_table AND t.config_id=c AND cfg.mode IN ('normal','paid_pass') FOR UPDATE OF t;
 IF NOT FOUND OR EXISTS(SELECT FROM public.dfc_z39_tournament_tables WHERE engine_table_id=p_table)
 OR EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table)
 OR EXISTS(SELECT FROM public.rf_domino_012n_matches WHERE table_id=p_table AND status='active')
 THEN RAISE EXCEPTION 'REGULAR_MONEY_NOT_CLASSIC_EXACT'; END IF;
 SELECT * INTO b FROM dfc_regular_money_v1.binding WHERE table_id=p_table AND config_id=c FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'REGULAR_MONEY_BINDING_CHANGED'; END IF;
 RETURN b;
END $body$;

CREATE FUNCTION dfc_regular_money_v1.revise_hidden(
 p_table bigint,p_expected bigint,p_mode dfc_regular_money_v1.currency_mode,
 p_min_fc numeric,p_stake_fc numeric,p_pass_fc numeric,p_min_dia numeric,p_stake_dia numeric,
 p_pass_dia numeric,p_commission_dia_pct numeric
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $body$
DECLARE b dfc_regular_money_v1.binding; u uuid:=auth.uid();
BEGIN
 IF u IS NULL OR public.rf_is_leader(u) IS DISTINCT FROM true THEN RAISE EXCEPTION 'REGULAR_MONEY_LEADER_ONLY'; END IF;
 IF EXISTS(SELECT FROM unnest(ARRAY[p_min_fc,p_stake_fc,p_pass_fc,p_min_dia,p_stake_dia,p_pass_dia,p_commission_dia_pct]) a(v)
   WHERE v IS NULL OR v<0 OR v>1000000 OR v<>round(v,3)) THEN RAISE EXCEPTION 'REGULAR_MONEY_INVALID_TERMS'; END IF;
 b:=dfc_regular_money_v1.lock_exact(p_table);
 IF b.active_revision IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'REGULAR_MONEY_STALE_REVISION'; END IF;
 IF NOT EXISTS(SELECT FROM public.rf_domino_012o_table_modes WHERE table_id=p_table AND is_visible=false)
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table)
 OR EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=p_table AND status IN('playing','shuffling'))
 OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p_table)
 THEN RAISE EXCEPTION 'REGULAR_MONEY_NOT_EMPTY_HIDDEN_DRAFT'; END IF;
 INSERT INTO dfc_regular_money_v1.policy(table_id,revision,mode,min_fc,stake_fc,pass_fc,min_dia,stake_dia,pass_dia,commission_dia_pct,authored_by)
 VALUES(p_table,p_expected+1,p_mode,p_min_fc,p_stake_fc,p_pass_fc,p_min_dia,p_stake_dia,p_pass_dia,p_commission_dia_pct,u);
 UPDATE dfc_regular_money_v1.binding SET active_revision=p_expected+1 WHERE table_id=p_table;
 RETURN p_expected+1;
END $body$;

-- Intentionally unreachable until a separate reviewed release supplies safe
-- typed money methods. Authorizes an exact table and immutable mode/version,
-- never a generic config join or a caller-selected outcome.
CREATE FUNCTION dfc_regular_money_v1.authorize_start(
 p_table bigint,p_expected bigint,p_mode dfc_regular_money_v1.currency_mode
) RETURNS dfc_regular_money_v1.policy LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE b dfc_regular_money_v1.binding; p dfc_regular_money_v1.policy;
BEGIN
 IF NOT EXISTS(SELECT FROM dfc_regular_money_v1.rollout WHERE singleton AND enabled)
 THEN RAISE EXCEPTION 'REGULAR_MONEY_ROLLOUT_DISABLED'; END IF;
 b:=dfc_regular_money_v1.lock_exact(p_table);
 SELECT * INTO p FROM dfc_regular_money_v1.policy WHERE table_id=p_table AND revision=b.active_revision;
 IF NOT FOUND OR p.revision IS DISTINCT FROM p_expected OR p.mode IS DISTINCT FROM p_mode
 OR p.mode NOT IN ('diamonds','both')
 THEN RAISE EXCEPTION 'REGULAR_MONEY_STALE_OR_UNSUPPORTED_POLICY';END IF;
 IF NOT EXISTS(SELECT FROM public.rf_domino_012o_table_modes m JOIN public.rf_domino_configs c ON c.id=b.config_id
   WHERE m.table_id=p_table AND m.is_visible=true AND c.active=true)
 THEN RAISE EXCEPTION 'REGULAR_MONEY_TABLE_NOT_OPEN';END IF;
 RETURN p;
END $body$;

REVOKE ALL ON ALL TABLES IN SCHEMA dfc_regular_money_v1 FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA dfc_regular_money_v1 FROM PUBLIC;
