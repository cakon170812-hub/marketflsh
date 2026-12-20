-- Disposable contract evidence only. Never a production RPC.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.fixture_api_gate(enabled boolean NOT NULL DEFAULT false);
INSERT INTO dfc_private.fixture_api_gate DEFAULT VALUES;
CREATE TABLE dfc_private.fixture_api_policy(config_id uuid NOT NULL, table_id bigint PRIMARY KEY, match_id uuid UNIQUE NOT NULL REFERENCES public.dfc_z37_points_matches, revision bigint NOT NULL CHECK(revision>0));
CREATE TABLE dfc_private.fixture_api_quote(
 token uuid PRIMARY KEY DEFAULT gen_random_uuid(),actor uuid NOT NULL, config_id uuid NOT NULL,table_id bigint NOT NULL,
 match_id uuid NOT NULL,revision bigint NOT NULL,terms jsonb NOT NULL,expires_at timestamptz NOT NULL);
CREATE TABLE dfc_private.fixture_api_receipt(
 actor uuid NOT NULL,request uuid NOT NULL,quote_token uuid NOT NULL REFERENCES dfc_private.fixture_api_quote(token),
 fc_float numeric(18,3) NOT NULL,diamond_float numeric(18,3) NOT NULL, result jsonb NOT NULL,
 PRIMARY KEY(actor,request));
REVOKE ALL ON dfc_private.fixture_api_gate,dfc_private.fixture_api_policy,dfc_private.fixture_api_quote,dfc_private.fixture_api_receipt FROM PUBLIC;
ALTER TABLE dfc_private.fixture_api_gate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.fixture_api_policy ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.fixture_api_quote ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.fixture_api_receipt ENABLE ROW LEVEL SECURITY;

CREATE FUNCTION dfc_private.fixture_api_terms(g public.dfc_z37_points_matches,t dfc_private.fixture_points_fee)
RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $f$
 SELECT dfc_private.points_terms(g.players,g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,g.pass_fee_fc,g.scoring_mode)
 || pg_catalog.jsonb_build_object('candidate_fc_pass_fee',t.fc_fee,'diamond_pass_fee',t.diamond_pass_fee)
$f$;
CREATE FUNCTION public.fixture_api_points_quote(p_config uuid,p_table bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); pol dfc_private.fixture_api_policy; g public.dfc_z37_points_matches; fee dfc_private.fixture_points_fee;
 token_val uuid; exp timestamptz; pot_fc numeric; pot_dia numeric;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'API_AUTH';END IF;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_api_gate WHERE enabled) THEN RETURN pg_catalog.jsonb_build_object('state','not_available');END IF;
 IF p_config IS NULL OR p_table IS NULL THEN RAISE EXCEPTION 'API_EXACT_TABLE';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_config::text,37));
 SELECT * INTO pol FROM dfc_private.fixture_api_policy WHERE config_id=p_config AND table_id=p_table;
 IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object('state','not_available');END IF;
 SELECT * INTO g FROM public.dfc_z37_points_matches WHERE id=pol.match_id AND config_id=p_config AND engine_table_id=p_table AND state='waiting';
 IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object('state','not_available');END IF;
 SELECT * INTO STRICT fee FROM dfc_private.fixture_points_fee WHERE match_id=g.id;
 exp:=pg_catalog.clock_timestamp()+interval '2 minutes';
 INSERT INTO dfc_private.fixture_api_quote(actor,config_id,table_id,match_id,revision,terms,expires_at)
 VALUES(a,p_config,p_table,g.id,pol.revision,dfc_private.fixture_api_terms(g,fee),exp) RETURNING token INTO token_val;
 SELECT coalesce(sum(amount),0) INTO pot_fc FROM public.dfc_z37_points_fc_reserves WHERE match_id=g.id AND status='reserved';
 SELECT coalesce(sum(amount),0) INTO pot_dia FROM public.dfc_z37_points_diamond_reserves WHERE match_id=g.id AND state='reserved';
 RETURN pg_catalog.jsonb_build_object('state','quote','exact_table_id',p_table,'match_id',g.id,'revision',pol.revision,'quote_token',token_val,'expires_at',exp,
  'quote',pg_catalog.jsonb_build_object('mode','both','scoring_mode',g.scoring_mode,'players',g.players,'target_points',g.target_points,
   'entry_fc',g.entry_fc,'entry_diamonds',g.entry_diamonds,'pass_fee_fc',fee.fc_fee,'diamond_pass_fee',fee.diamond_pass_fee,
   'min_pass_fc',fee.fc_fee,'min_pass_diamonds',fee.diamond_pass_fee,'fc_admin_pct',g.admin_pct,'diamond_admin_pct',g.diamond_admin_pct),
  'confirmed_pots',pg_catalog.jsonb_build_object('fc',pot_fc,'diamonds',pot_dia));
END $f$;
CREATE FUNCTION public.fixture_api_points_join(p_token uuid,p_request uuid,p_fc_float numeric,p_dia_float numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); q dfc_private.fixture_api_quote; pol dfc_private.fixture_api_policy; g public.dfc_z37_points_matches;
 fee dfc_private.fixture_points_fee; prior dfc_private.fixture_api_receipt; r jsonb;
BEGIN
 IF a IS NULL OR p_token IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'API_AUTH_OR_REQUEST';END IF;
 IF p_fc_float IS NULL OR p_dia_float IS NULL OR p_fc_float<0 OR p_dia_float<0 OR p_fc_float>10000 OR p_dia_float>10000
 OR round(p_fc_float,3)<>p_fc_float OR round(p_dia_float,3)<>p_dia_float THEN RAISE EXCEPTION 'API_FLOAT';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,38));
 -- Receipt stays readable after rollout is disabled or this quote expires/settles.
 SELECT * INTO prior FROM dfc_private.fixture_api_receipt WHERE actor=a AND request=p_request;
 IF FOUND THEN
  IF (prior.quote_token,prior.fc_float,prior.diamond_float) IS DISTINCT FROM (p_token,p_fc_float,p_dia_float) THEN RAISE EXCEPTION 'API_REQUEST_CONFLICT';END IF;
  RETURN prior.result;
 END IF;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_api_gate WHERE enabled) THEN RAISE EXCEPTION 'API_GATE_DISABLED';END IF;
 SELECT * INTO q FROM dfc_private.fixture_api_quote WHERE token=p_token AND actor=a;
 IF NOT FOUND THEN RAISE EXCEPTION 'API_QUOTE_NOT_OWNED';END IF;
 IF q.expires_at<=pg_catalog.clock_timestamp() THEN RAISE EXCEPTION 'API_QUOTE_EXPIRED';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(q.config_id::text,37));
 SELECT * INTO g FROM public.dfc_z37_points_matches WHERE id=q.match_id AND config_id=q.config_id AND engine_table_id=q.table_id AND state='waiting' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'API_QUOTE_BOARD_CHANGED';END IF;
 SELECT * INTO STRICT pol FROM dfc_private.fixture_api_policy WHERE config_id=q.config_id AND table_id=q.table_id FOR UPDATE;
 SELECT * INTO STRICT fee FROM dfc_private.fixture_points_fee WHERE match_id=g.id;
 IF q.expires_at<=pg_catalog.clock_timestamp() THEN RAISE EXCEPTION 'API_QUOTE_EXPIRED';END IF;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_api_gate WHERE enabled) THEN RAISE EXCEPTION 'API_GATE_DISABLED';END IF;
 IF (pol.revision,pol.match_id) IS DISTINCT FROM (q.revision,q.match_id) OR q.terms IS DISTINCT FROM dfc_private.fixture_api_terms(g,fee)
 THEN RAISE EXCEPTION 'API_QUOTE_REVISION_CHANGED';END IF;
 r:=public.fixture_points_join_both(q.config_id,p_request,q.table_id,q.terms,p_fc_float,p_dia_float)
 || pg_catalog.jsonb_build_object('request_id',p_request,'exact_table_id',q.table_id,'match_id',q.match_id,'revision',q.revision);
 INSERT INTO dfc_private.fixture_api_receipt VALUES(a,p_request,p_token,p_fc_float,p_dia_float,r);
 RETURN r;
END $f$;
CREATE FUNCTION public.fixture_api_points_receipt(p_request uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); r jsonb;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'API_AUTH';END IF;
 SELECT result INTO r FROM dfc_private.fixture_api_receipt WHERE actor=a AND request=p_request;
 RETURN coalesce(r,pg_catalog.jsonb_build_object('state','not_found'));
END $f$;
REVOKE ALL ON FUNCTION dfc_private.fixture_api_terms(public.dfc_z37_points_matches,dfc_private.fixture_points_fee),
 public.fixture_api_points_quote(uuid,bigint),public.fixture_api_points_join(uuid,uuid,numeric,numeric),public.fixture_api_points_receipt(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_api_points_quote(uuid,bigint),public.fixture_api_points_join(uuid,uuid,numeric,numeric),public.fixture_api_points_receipt(uuid) TO dfc_fixture_points_client;

INSERT INTO auth.users VALUES('51000000-0000-0000-0000-000000000001'),('51000000-0000-0000-0000-000000000002');
INSERT INTO public.rf_profiles(id,public_id,balance) VALUES('51000000-0000-0000-0000-000000000001','000511',20),('51000000-0000-0000-0000-000000000002','000512',20);
INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES('51000000-0000-0000-0000-000000000001',20,100),('51000000-0000-0000-0000-000000000002',20,100);
INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,commission_pct,min_continue_balance) VALUES(51,'Synthetic contract Points','normal',false,0,0,0);
INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(51,51,1),(52,51,2);
INSERT INTO public.dfc_z37_points_configs(id,name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,scoring_mode,enabled)
VALUES('51000000-0000-0000-0000-000000000010','Synthetic contract Points',2,10,0.50,5,0,10,0.125,'individual',true);
INSERT INTO public.dfc_z37_points_matches(id,config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,scoring_mode)
VALUES('51000000-0000-0000-0000-000000000011','51000000-0000-0000-0000-000000000010',2,10,0.50,5,0,10,'waiting',51,0.125,'individual');
INSERT INTO dfc_private.fixture_points_fee VALUES('51000000-0000-0000-0000-000000000011',0.325,2.500);
INSERT INTO dfc_private.fixture_api_policy VALUES('51000000-0000-0000-0000-000000000010',51,'51000000-0000-0000-0000-000000000011',1);
UPDATE dfc_private.fixture_points_gate SET enabled=true;
