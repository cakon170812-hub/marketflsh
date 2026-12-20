
-- Loopback-only integration harness layered atop real normal engine fixtures.
DO $guard$ BEGIN
 IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not a disposable engine fixture'; END IF;
 IF EXISTS(SELECT FROM dfc_regular_money_v1.rollout WHERE enabled)
 THEN RAISE EXCEPTION 'Review may not open the production-shaped gate'; END IF;
END $guard$;
CREATE ROLE dfc_fixture_regular_client NOLOGIN;
CREATE TABLE dfc_private.fixture_normal_api_gate(enabled boolean NOT NULL);
INSERT INTO dfc_private.fixture_normal_api_gate VALUES(false);
CREATE TABLE dfc_private.fixture_normal_api_quotes(
 token uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 actor uuid NOT NULL, table_id bigint NOT NULL, config_id smallint NOT NULL,
 revision bigint NOT NULL, mode text NOT NULL CHECK(mode IN ('diamond','both')),
 expires timestamptz NOT NULL DEFAULT clock_timestamp()+interval '5 minutes',
 request uuid UNIQUE
);
REVOKE ALL ON dfc_private.fixture_normal_api_quotes,dfc_private.fixture_normal_api_gate FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_normal_api_actor() RETURNS uuid
LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE u uuid:=auth.uid();
BEGIN
 IF current_database()<>'engine_guard_fixture' OR NOT EXISTS(SELECT FROM dfc_private.fixture_normal_api_gate WHERE enabled)
 THEN RAISE EXCEPTION 'REGULAR_API_DISABLED'; END IF;
 IF u IS NULL THEN RAISE EXCEPTION 'REGULAR_API_ACTOR_REQUIRED'; END IF;
 RETURN u;
END $body$;

CREATE FUNCTION public.fixture_normal_quote(
 p_table bigint,p_config smallint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $quote$
DECLARE u uuid:=dfc_private.fixture_normal_api_actor(); c public.rf_domino_configs; t dfc_private.fixture_exact_terms; id uuid;
BEGIN
 SELECT cfg.* INTO c FROM public.rf_domino_tables tbl JOIN public.rf_domino_configs cfg ON cfg.id=tbl.config_id
 WHERE tbl.id=p_table AND cfg.id=p_config AND cfg.mode IN('normal','paid_pass');
 IF c.id IS NULL OR NOT dfc_private.z4014_public_regular_table(p_table)
 THEN RAISE EXCEPTION 'REGULAR_API_EXACT_TABLE';END IF;
 SELECT * INTO t FROM dfc_private.fixture_exact_terms WHERE table_id=p_table;
 IF NOT FOUND THEN RAISE EXCEPTION 'REGULAR_API_EXACT_TABLE'; END IF;
 INSERT INTO dfc_private.fixture_normal_api_quotes(actor,table_id,config_id,revision,mode)
 VALUES(u,p_table,c.id,t.revision,t.mode) RETURNING token INTO id;
 RETURN jsonb_build_object('state','quoted','token',id,'table_id',p_table,'config_id',c.id,
   'revision',t.revision,'mode',t.mode,'game_mode',c.mode,
   'minimum_fc',CASE WHEN t.mode='diamond' THEN 0 ELSE c.min_entry END,'minimum_diamonds',t.min_diamond,
   'hand_stake_fc',CASE WHEN t.mode='diamond' THEN 0 ELSE c.hand_stake END,'hand_stake_diamonds',t.stake_diamond,
   'pass_fc',t.pass_fc,'pass_diamonds',t.pass_dia);
END $quote$;

CREATE FUNCTION public.fixture_normal_admit(
 p_token uuid,p_request uuid,p_fc numeric,p_diamonds numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $join$
DECLARE u uuid:=dfc_private.fixture_normal_api_actor(); q dfc_private.fixture_normal_api_quotes;
 c smallint; t dfc_private.fixture_exact_terms; result jsonb;
BEGIN
 IF p_request IS NULL OR p_token IS NULL OR p_fc IS NULL OR p_diamonds IS NULL
 THEN RAISE EXCEPTION 'REGULAR_API_INVALID_INPUT'; END IF;
 SELECT * INTO q FROM dfc_private.fixture_normal_api_quotes WHERE token=p_token AND actor=u FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'REGULAR_API_QUOTE_NOT_OWNED'; END IF;
 IF q.request IS NOT NULL AND q.request IS DISTINCT FROM p_request THEN RAISE EXCEPTION 'REGULAR_API_QUOTE_USED'; END IF;
 IF q.request IS NULL AND q.expires<=clock_timestamp() THEN RAISE EXCEPTION 'REGULAR_API_QUOTE_EXPIRED'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fixture-exact-admission:'||p_request::text,0));
 PERFORM pg_advisory_xact_lock(1242000000::bigint+q.config_id);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+q.config_id);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+q.table_id);
 SELECT config_id INTO c FROM public.rf_domino_tables WHERE id=q.table_id FOR UPDATE;
 SELECT * INTO t FROM dfc_private.fixture_exact_terms WHERE table_id=q.table_id;
 IF c IS DISTINCT FROM q.config_id OR t.revision IS DISTINCT FROM q.revision OR t.mode IS DISTINCT FROM q.mode
 OR NOT dfc_private.z4014_public_regular_table(q.table_id)
 THEN RAISE EXCEPTION 'REGULAR_API_TERMS_STALE'; END IF;
 IF EXISTS(SELECT FROM dfc_private.fixture_normal_api_quotes WHERE request=p_request AND token<>p_token)
 THEN RAISE EXCEPTION 'REGULAR_API_REQUEST_CONFLICT'; END IF;
 result:=dfc_private.fixture_exact_dual_join(q.table_id,p_fc,p_diamonds,p_request,q.revision);
 IF result->>'status'='joined' THEN
   UPDATE dfc_private.fixture_normal_api_quotes SET request=p_request WHERE token=p_token;
 END IF;
 RETURN result || jsonb_build_object('mode',q.mode,'revision',q.revision);
END $join$;

CREATE FUNCTION public.fixture_normal_board(p_table bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $board$
DECLARE u uuid:=dfc_private.fixture_normal_api_actor(); s record; h public.rf_domino_hands;
 t dfc_private.fixture_exact_terms; own jsonb:='[]'::jsonb; participants int:=0; hand_diamonds numeric:=0;
BEGIN
 SELECT ds.id,ds.table_balance,w.balance AS diamonds INTO s
 FROM public.rf_domino_seats ds JOIN public.dfc_z16_table_diamond_wallet w
 ON w.seat_id=ds.id AND w.table_id=ds.table_id AND w.user_id=ds.user_id
 WHERE ds.table_id=p_table AND ds.user_id=u AND ds.state IN('active','leave_after_hand')
 AND EXISTS(SELECT FROM dfc_private.fixture_exact_receipt r WHERE r.actor=u AND r.table_id=p_table AND r.receipt->>'seat_id'=ds.id::text);
 IF NOT FOUND THEN RAISE EXCEPTION 'REGULAR_API_BOARD_NOT_OWNED'; END IF;
 SELECT * INTO STRICT t FROM dfc_private.fixture_exact_terms WHERE table_id=p_table;
 SELECT * INTO h FROM public.rf_domino_hands WHERE table_id=p_table AND status IN('shuffling','playing') ORDER BY id DESC LIMIT 1;
 IF h.id IS NOT NULL THEN
   SELECT count(*) INTO participants FROM public.rf_domino_hand_players WHERE hand_id=h.id;
   SELECT gross INTO hand_diamonds FROM dfc_private.fixture_dual_pots WHERE fixture_dual_pots.h=h.id;
   IF h.status='playing' THEN SELECT tiles INTO own FROM public.rf_domino_hand_players WHERE hand_id=h.id AND user_id=u AND NOT left_table; END IF;
 END IF;
 RETURN jsonb_build_object('state',coalesce(h.status,'waiting'),'table_id',p_table,'hand_id',h.id,
  'seat_id',s.id,'mode',t.mode,'revision',t.revision,'participants',participants,
  'wallet_fc',s.table_balance,'wallet_diamonds',s.diamonds,
  'pot_fc',coalesce(h.pot,0),'pot_diamonds',coalesce(hand_diamonds,0),
  'board',coalesce(h.board,'[]'::jsonb),'your_tiles',coalesce(own,'[]'::jsonb));
END $board$;
REVOKE ALL ON FUNCTION dfc_private.fixture_normal_api_actor() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fixture_normal_quote(bigint,smallint), public.fixture_normal_admit(uuid,uuid,numeric,numeric), public.fixture_normal_board(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_normal_quote(bigint,smallint),public.fixture_normal_admit(uuid,uuid,numeric,numeric),public.fixture_normal_board(bigint) TO dfc_fixture_regular_client;

-- Only the fixture owner can simulate timer expiry. Real deal & state transition run unchanged.
CREATE FUNCTION dfc_private.fixture_normal_api_unlock_clock(p_table bigint) RETURNS void
LANGUAGE plpgsql SET search_path=pg_catalog AS $clock$
DECLARE id_ bigint; res jsonb; act uuid;
BEGIN
 IF current_database()<>'engine_guard_fixture' OR p_table NOT IN(7602,7702)
 OR NOT EXISTS(SELECT FROM dfc_private.fixture_normal_api_gate WHERE enabled)
 THEN RAISE EXCEPTION 'REGULAR_API_DISABLED'; END IF;
 SELECT id INTO STRICT id_ FROM public.rf_domino_hands WHERE table_id=p_table AND status='shuffling';
 SELECT user_id INTO act FROM public.rf_domino_hand_players WHERE hand_id=id_ ORDER BY seat_no LIMIT 1;
 PERFORM set_config('fixture.synthetic_actor',act::text,true);
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=id_;
 res:=public.rf_domino_finish_shuffle_v012h(id_);
 IF res->>'status'<>'assigned' THEN RAISE EXCEPTION 'REGULAR_API_REAL_DEAL_FAILED'; END IF;
 UPDATE public.rf_domino_hands SET play_starts_at=clock_timestamp()-interval '1s' WHERE id=id_;
 res:=public.rf_domino_progress_v012h(p_table);
 IF res->>'status'<>'playing' THEN RAISE EXCEPTION 'REGULAR_API_REAL_PROGRESS_FAILED'; END IF;
END $clock$;
REVOKE ALL ON FUNCTION dfc_private.fixture_normal_api_unlock_clock(bigint) FROM PUBLIC;

DO $seed$
BEGIN
 INSERT INTO auth.users SELECT dfc_private.fixture_join_uuid(n) FROM generate_series(31,35) n;
 INSERT INTO public.rf_profiles(id,public_id,balance)
 SELECT dfc_private.fixture_join_uuid(n),lpad((9700+n)::text,6,'0'),CASE WHEN n IN(33,34) THEN 0 ELSE 15 END FROM generate_series(31,35) n;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water)
 SELECT dfc_private.fixture_join_uuid(n),22,100 FROM generate_series(31,35) n;
 INSERT INTO public.rf_domino_configs(id,name,mode,min_entry,min_continue_balance,hand_stake,pass_fee,commission_pct,active)
 VALUES(9,'Pintintín fixture','paid_pass',.30,0,.240,.8,0,true),(10,'Por gane fixture','normal',.30,0,0,.275,0,true);
 INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(7601,9,1),(7602,9,2),(7701,10,1),(7702,10,2);
 INSERT INTO public.rf_domino_012o_table_modes(table_id,is_visible) VALUES(7601,false),(7602,true),(7701,false),(7702,true);
 INSERT INTO dfc_private.fixture_exact_terms VALUES
  (7602,1,6.500,.800,4.250,'both',1.500,12.500),(7702,1,6.500,0,3.750,'diamond',1,16.650);
 INSERT INTO dfc_private.fixture_normal_api_quotes(token,actor,table_id,config_id,revision,mode)
 VALUES('00000000-0333-0000-0000-000000000099',dfc_private.fixture_join_uuid(35),7602,9,99,'both');
 UPDATE dfc_private.fixture_exact_gate SET enabled=true;
 UPDATE dfc_private.fixture_dual_gate SET enabled=true;
 UPDATE dfc_private.fixture_normal_api_gate SET enabled=true;
END $seed$;
