-- Stage H.4: candidate replay consent; fixture-only, default OFF.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.fixture_replay_offer_gate(enabled boolean not null);
INSERT INTO dfc_private.fixture_replay_offer_gate VALUES(false);
CREATE TABLE dfc_private.fixture_replay_offer(
 old_match uuid PRIMARY KEY REFERENCES public.dfc_z37_points_matches,
 state text NOT NULL CHECK(state IN ('pending','closed','complete')), successor uuid REFERENCES public.dfc_z37_points_matches,
 CHECK ((state='complete')=(successor IS NOT NULL)));
CREATE TABLE dfc_private.fixture_replay_intent(
 old_match uuid REFERENCES dfc_private.fixture_replay_offer, actor uuid NOT NULL, request uuid NOT NULL,
 quote jsonb NOT NULL, add_fc numeric(18,3) NOT NULL CHECK(add_fc>=0), add_dia numeric(18,3) NOT NULL CHECK(add_dia>=0),
 PRIMARY KEY(old_match,actor),UNIQUE(actor,request));
REVOKE ALL ON dfc_private.fixture_replay_offer_gate,dfc_private.fixture_replay_offer,dfc_private.fixture_replay_intent FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_replay_abort_on_exit(p_match uuid,p_actor uuid)
RETURNS void LANGUAGE plpgsql SET search_path='' AS $f$
BEGIN
 IF EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=p_match) AND
    EXISTS(SELECT FROM public.dfc_z37_points_participants WHERE match_id=p_match AND user_id=p_actor)
 THEN
  INSERT INTO dfc_private.fixture_replay_offer VALUES(p_match,'closed',NULL)
  ON CONFLICT(old_match) DO UPDATE SET state='closed' WHERE fixture_replay_offer.state='pending';
 END IF;
END $f$;
REVOKE ALL ON FUNCTION dfc_private.fixture_replay_abort_on_exit(uuid,uuid) FROM PUBLIC;

CREATE FUNCTION public.fixture_points_replay_choice(p_match uuid,p_action text,p_request uuid DEFAULT NULL,
 p_quote jsonb DEFAULT NULL,p_add_fc numeric DEFAULT 0,p_add_dia numeric DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_actor uuid:=auth.uid(); g public.dfc_z37_points_matches; t dfc_private.fixture_points_fee;
 offer dfc_private.fixture_replay_offer; saved dfc_private.fixture_replay_intent;
 q jsonb; ends_at timestamptz; r record; nxt uuid; n_seen int:=0; bank_fc numeric; bank_dia numeric; v_required int;
BEGIN
 IF v_actor IS NULL OR p_match IS NULL OR p_action IS NULL OR p_action NOT IN('quote','confirm','decline','timeout') THEN
  RAISE EXCEPTION 'POINTS_REPLAY_AUTH_OR_ACTION'; END IF;
 SELECT * INTO STRICT g FROM public.dfc_z37_points_matches WHERE id=p_match;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(g.config_id::text,37));
 SELECT * INTO STRICT g FROM public.dfc_z37_points_matches WHERE id=p_match AND state='settled' FOR UPDATE;
 SELECT * INTO STRICT t FROM dfc_private.fixture_points_fee WHERE match_id=p_match;
 IF NOT EXISTS(SELECT FROM public.dfc_z37_points_participants WHERE match_id=p_match AND user_id=v_actor AND charged) THEN RAISE EXCEPTION 'POINTS_REPLAY_NOT_MEMBER';END IF;
 SELECT * INTO offer FROM dfc_private.fixture_replay_offer WHERE old_match=p_match FOR UPDATE;
 IF offer.state='complete' THEN
  SELECT * INTO saved FROM dfc_private.fixture_replay_intent WHERE old_match=p_match AND actor=v_actor;
  IF p_action='confirm' AND (saved.request,saved.quote,saved.add_fc,saved.add_dia) IS DISTINCT FROM (p_request,p_quote,p_add_fc,p_add_dia) THEN
   RAISE EXCEPTION 'POINTS_REPLAY_CONFIRMATION_CONFLICT'; END IF;
  RETURN pg_catalog.jsonb_build_object('state','complete','successor',offer.successor);
 END IF;
 IF offer.state='closed' THEN RETURN pg_catalog.jsonb_build_object('state','closed');END IF;
 IF g.engine_table_id IS NULL THEN RAISE EXCEPTION 'POINTS_REPLAY_SEAT_STALE';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(1242900000::bigint+g.engine_table_id);
 -- Review-only duration. No assumption that the real UI uses this window.
 ends_at:=g.settled_at+interval '30 seconds';
 IF p_action='decline' OR (p_action='timeout' AND pg_catalog.clock_timestamp()>=ends_at) THEN
   PERFORM dfc_private.fixture_replay_abort_on_exit(p_match,v_actor);
   RETURN public.dfc_points_replay_choice_with_balance(p_match,'exit','{}',0);
 END IF;
 IF p_action='timeout' THEN RETURN pg_catalog.jsonb_build_object('state','pending');END IF;
 IF NOT(SELECT enabled FROM dfc_private.fixture_replay_offer_gate) THEN RAISE EXCEPTION 'POINTS_REPLAY_GATE_DISABLED';END IF;
 IF pg_catalog.clock_timestamp()>=ends_at THEN RAISE EXCEPTION 'POINTS_REPLAY_OFFER_EXPIRED';END IF;
 IF NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=g.engine_table_id AND user_id=v_actor AND state='active') THEN
   RAISE EXCEPTION 'POINTS_REPLAY_SEAT_STALE';END IF;
 q:=pg_catalog.jsonb_build_object('match',g.id,'table',g.engine_table_id,'players',g.players,'target',g.target_points,
 'scoring_mode',g.scoring_mode,'entry_fc',g.entry_fc,'entry_diamonds',g.entry_diamonds,'admin_pct',g.admin_pct,'diamond_admin_pct',g.diamond_admin_pct,
 'pass_fee_fc',t.fc_fee,'diamond_pass_fee',t.diamond_pass_fee,'deadline',ends_at);
 IF p_action='quote' THEN RETURN pg_catalog.jsonb_build_object('state','quote','terms',q);END IF;
 IF p_quote IS DISTINCT FROM q OR p_request IS NULL OR p_add_fc IS NULL OR p_add_dia IS NULL OR
    p_add_fc<0 OR p_add_dia<0 OR p_add_fc>10000 OR p_add_dia>10000 OR
    round(p_add_fc,3)<>p_add_fc OR round(p_add_dia,3)<>p_add_dia OR (t.fc_fee=0 AND p_add_fc<>0)
 THEN RAISE EXCEPTION 'POINTS_REPLAY_CONFIRMATION_CONFLICT';END IF;
 INSERT INTO dfc_private.fixture_replay_offer VALUES(p_match,'pending',NULL) ON CONFLICT(old_match) DO NOTHING;
 SELECT * INTO saved FROM dfc_private.fixture_replay_intent WHERE old_match=p_match AND actor=v_actor FOR UPDATE;
 IF FOUND AND (saved.request,saved.quote,saved.add_fc,saved.add_dia) IS DISTINCT FROM (p_request,p_quote,p_add_fc,p_add_dia) THEN
   RAISE EXCEPTION 'POINTS_REPLAY_CONFIRMATION_CONFLICT'; END IF;
 INSERT INTO dfc_private.fixture_replay_intent VALUES(p_match,v_actor,p_request,q,p_add_fc,p_add_dia) ON CONFLICT(old_match,actor) DO NOTHING;
 IF (SELECT count(*) FROM dfc_private.fixture_replay_intent WHERE old_match=p_match)<>g.players THEN
  RETURN pg_catalog.jsonb_build_object('state','pending');
 END IF;
 -- Lock all authoritative source wallets deterministically. No earlier reserve.
 PERFORM 1 FROM public.rf_profiles p JOIN dfc_private.fixture_replay_intent i ON i.actor=p.id
 WHERE i.old_match=p_match ORDER BY p.id FOR UPDATE OF p;
 PERFORM 1 FROM public.dfc_diamond_wallet_z9 d JOIN dfc_private.fixture_replay_intent i ON i.actor=d.user_id
 WHERE i.old_match=p_match ORDER BY d.user_id FOR UPDATE OF d;
 FOR r IN SELECT i.*,s.id seat,s.table_balance,d.balance float_dia,p.balance fc_wallet,w.balance dia_wallet
  FROM dfc_private.fixture_replay_intent i JOIN public.rf_domino_seats s ON s.user_id=i.actor AND s.table_id=g.engine_table_id
  JOIN public.dfc_z16_table_diamond_wallet d ON d.seat_id=s.id AND d.user_id=i.actor AND d.table_id=g.engine_table_id
  JOIN public.rf_profiles p ON p.id=i.actor JOIN public.dfc_diamond_wallet_z9 w ON w.user_id=i.actor
  WHERE i.old_match=p_match AND s.state='active' ORDER BY s.id FOR UPDATE OF s,d
 LOOP
  IF r.table_balance+r.add_fc<t.fc_fee OR r.float_dia+r.add_dia<t.diamond_pass_fee OR
     r.fc_wallet<g.entry_fc+r.add_fc OR r.dia_wallet<g.entry_diamonds+r.add_dia OR r.quote IS DISTINCT FROM q
  THEN RAISE EXCEPTION 'POINTS_REPLAY_AGGREGATE_FUNDS_UNAVAILABLE';END IF;
  n_seen:=n_seen+1;
 END LOOP;
 IF n_seen<>g.players THEN RAISE EXCEPTION 'POINTS_REPLAY_CUSTODY_CHANGED';END IF;
 INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,
  admin_pct,diamond_admin_pct,state,replay_from,pass_fee_fc,scoring_mode)
 VALUES(g.config_id,g.players,g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,'waiting',g.id,g.pass_fee_fc,g.scoring_mode)
 RETURNING id INTO nxt;
 INSERT INTO dfc_private.fixture_points_fee VALUES(nxt,t.fc_fee,t.diamond_pass_fee);
 INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
 SELECT nxt,p.user_id,p.seat_number,p.team,true FROM public.dfc_z37_points_participants p
 WHERE p.match_id=p_match AND EXISTS(SELECT FROM dfc_private.fixture_replay_intent i WHERE i.old_match=p_match AND i.actor=p.user_id)
 ORDER BY p.user_id;
 FOR r IN SELECT i.*,s.id seat FROM dfc_private.fixture_replay_intent i
 JOIN public.rf_domino_seats s ON s.user_id=i.actor AND s.table_id=g.engine_table_id
 WHERE i.old_match=p_match ORDER BY s.id
 LOOP
  IF r.add_fc>0 THEN
    UPDATE public.rf_profiles SET balance=balance-r.add_fc WHERE id=r.actor AND balance>=r.add_fc;
    IF NOT FOUND THEN RAISE EXCEPTION 'POINTS_REPLAY_TOPUP_FC_RACE';END IF;
    UPDATE public.rf_domino_seats SET table_balance=table_balance+r.add_fc WHERE id=r.seat;
    PERFORM public.rf_add_ledger(r.actor,-r.add_fc,'FIXTURE_POINTS_REPLAY_TOPUP_FC','fixture replay '||nxt,r.actor);
  END IF;
  IF r.add_dia>0 AND (NOT public.dfc_z9_diamond_transfer(r.actor,null,r.add_dia,'fixture-replay-confirm:'||nxt||':'||r.actor,'FIXTURE_POINTS_REPLAY_TOPUP_DIA',true,'{}')
    OR NOT public.dfc_z16_table_delta(r.seat,r.add_dia,'fixture-replay-confirm:'||nxt||':'||r.actor,'FIXTURE_POINTS_REPLAY_TOPUP_DIA'))
  THEN RAISE EXCEPTION 'POINTS_REPLAY_TOPUP_DIA_DUPLICATE';END IF;
 END LOOP;
 UPDATE public.dfc_z37_points_participants p SET replay_confirmed_at=clock_timestamp() WHERE p.match_id=p_match
 AND EXISTS(SELECT FROM dfc_private.fixture_replay_intent i WHERE i.old_match=p_match AND i.actor=p.user_id);
 IF NOT dfc_private.fixture_points_carry_confirmed_match(p_match,nxt) THEN RAISE EXCEPTION 'POINTS_REPLAY_CARRY_MISSING';END IF;
 UPDATE dfc_private.fixture_replay_offer SET state='complete',successor=nxt WHERE old_match=p_match;
 -- Start is scheduled by original readiness scheduler, preserving intermission.
 RETURN pg_catalog.jsonb_build_object('state','complete','successor',nxt);
END $f$;
REVOKE ALL ON FUNCTION public.fixture_points_replay_choice(uuid,text,uuid,jsonb,numeric,numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_points_replay_choice(uuid,text,uuid,jsonb,numeric,numeric) TO dfc_fixture_points_client;

CREATE FUNCTION dfc_private.fixture_assert_replay_offer(p_match uuid,a uuid,b uuid)
RETURNS void LANGUAGE plpgsql SET search_path='' AS $test$
DECLARE q jsonb; r jsonb; ia uuid:='50000000-0000-0000-0000-000000000041'; ib uuid:='50000000-0000-0000-0000-000000000042'; nxt uuid; rc int;
BEGIN
 PERFORM set_config('fixture.synthetic_actor',a::text,true);
 BEGIN
   PERFORM public.fixture_points_replay_choice(p_match,'quote');RAISE EXCEPTION 'expected default OFF';
 EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'POINTS_REPLAY_GATE_DISABLED' THEN RAISE;END IF;END;
 UPDATE dfc_private.fixture_replay_offer_gate SET enabled=true;
 q:=public.fixture_points_replay_choice(p_match,'quote')->'terms';
 IF q->>'scoring_mode'<>'individual' OR (q->>'pass_fee_fc')::numeric<>0.325 OR (q->>'diamond_pass_fee')::numeric<>2.500
 THEN RAISE EXCEPTION 'wrong bound replay quote: %',q;END IF;
 BEGIN
   r:=public.fixture_points_replay_choice(p_match,'confirm',ia,q,0,0);
   IF r->>'state'<>'pending' OR EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE replay_from=p_match)
      OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>18.500
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a)<>11
   THEN RAISE EXCEPTION 'first consent performed money movement';END IF;
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
   BEGIN
     PERFORM public.fixture_points_replay_choice(p_match,'confirm',ib,q,0,0);
     RAISE EXCEPTION 'expected second consent diamond shortage';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'POINTS_REPLAY_AGGREGATE_FUNDS_UNAVAILABLE' THEN RAISE;END IF;END;
   IF EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE replay_from=p_match) OR
      (SELECT count(*) FROM dfc_private.fixture_replay_intent WHERE old_match=p_match)<>1
   THEN RAISE EXCEPTION 'insufficient acceptance leaked successor funds';END IF;
   r:=public.fixture_points_replay_choice(p_match,'confirm',ib,q,0,1);
   IF r->>'state'<>'complete' THEN RAISE EXCEPTION 'second authorized choice did not carry: %',r;END IF;
   nxt:=(r->>'successor')::uuid;
   IF (public.fixture_points_replay_choice(p_match,'confirm',ib,q,0,1)->>'successor')::uuid IS DISTINCT FROM nxt
    OR (SELECT count(*) FROM dfc_private.fixture_replay_carry_event WHERE old_match=p_match AND new_match=nxt)<>2
    OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=41 AND user_id=a)<>6.520
    OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=41 AND user_id=b)<>2.500
   THEN RAISE EXCEPTION 'repeat purchased successor again or changed old float'; END IF;
   -- Once confirm wins, stale predecessor exit cannot remove the new seat.
   r:=public.dfc_points_replay_choice_with_balance(p_match,'exit','{}',0);
   IF r->>'state'<>'confirmed' OR (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=41)<>2
   THEN RAISE EXCEPTION 'stale predecessor exit removed a successor seat';END IF;
   -- Quote path only moves resources when all confirmations succeed.
   RAISE SQLSTATE 'P7701';
 EXCEPTION WHEN SQLSTATE 'P7701' THEN NULL;END;

 PERFORM set_config('fixture.synthetic_actor',a::text,true);
 BEGIN
   r:=public.fixture_points_replay_choice(p_match,'confirm',ia,q,0,0);
   IF r->>'state'<>'pending' THEN RAISE EXCEPTION 'expected pending before exit';END IF;
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
   r:=public.dfc_points_replay_choice_with_balance(p_match,'exit','{}',0);
   IF r->>'state'<>'left' THEN RAISE EXCEPTION 'legacy exit did not return the non-consenting seat: %',r;END IF;
   r:=public.fixture_points_replay_choice(p_match,'confirm',ib,q,0,1);
   IF r->>'state'<>'closed' OR EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE replay_from=p_match)
      OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>18.500
      OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=a)<>11
   THEN RAISE EXCEPTION 'competing exit failed to cancel pending replay safely';END IF;
   RAISE SQLSTATE 'P7702';
 EXCEPTION WHEN SQLSTATE 'P7702' THEN NULL;END;

 PERFORM set_config('fixture.synthetic_actor',a::text,true);
 BEGIN
   r:=public.fixture_points_replay_choice(p_match,'confirm',ia,q,0,0);
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
   r:=public.fixture_points_replay_choice(p_match,'timeout');
   IF r->>'state'<>'pending' THEN RAISE EXCEPTION 'closed prematurely';END IF;
   UPDATE public.dfc_z37_points_matches SET settled_at=clock_timestamp()-interval '60 seconds' WHERE id=p_match;
   r:=public.fixture_points_replay_choice(p_match,'timeout');
   IF r->>'state'<>'left' THEN RAISE EXCEPTION 'timeout did not exit';END IF;
   r:=public.fixture_points_replay_choice(p_match,'confirm',ib,q,0,1);
   IF r->>'state'<>'closed' OR EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE replay_from=p_match)
   THEN RAISE EXCEPTION 'expired candidate revived';END IF;
   RAISE SQLSTATE 'P7703';
 EXCEPTION WHEN SQLSTATE 'P7703' THEN NULL;END;
 PERFORM set_config('fixture.synthetic_actor',a::text,true);
 BEGIN
   r:=public.fixture_points_replay_choice(p_match,'confirm',ia,q,0,0);
   PERFORM set_config('fixture.synthetic_actor',b::text,true);
   r:=public.fixture_points_replay_choice(p_match,'decline');
   IF r->>'state'<>'left' THEN RAISE EXCEPTION 'decline did not return old seat and float'; END IF;
   PERFORM set_config('fixture.synthetic_actor',a::text,true);
   r:=public.fixture_points_replay_choice(p_match,'quote');
   IF r->>'state'<>'closed' OR EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE replay_from=p_match)
    OR (SELECT balance FROM public.rf_profiles WHERE id=a)<>18.500
   THEN RAISE EXCEPTION 'decline failed to close both consents without charge'; END IF;
   RAISE SQLSTATE 'P7704';
 EXCEPTION WHEN SQLSTATE 'P7704' THEN NULL; END;
 UPDATE dfc_private.fixture_replay_offer_gate SET enabled=false;
END $test$;
REVOKE ALL ON FUNCTION dfc_private.fixture_assert_replay_offer(uuid,uuid,uuid) FROM PUBLIC;
SELECT set_config('fixture.verify_rematch_confirm','on',true);
