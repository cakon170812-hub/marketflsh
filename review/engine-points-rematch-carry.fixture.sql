-- Stage H.3: private continuation primitive, NOT wired to public replay.
-- Caller in test supplies explicit synthetic confirmations and same-mode terms.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.fixture_replay_carry_event(
 old_match uuid NOT NULL REFERENCES public.dfc_z37_points_matches,
 new_match uuid NOT NULL REFERENCES public.dfc_z37_points_matches, actor uuid NOT NULL, old_seat uuid NOT NULL,
 new_seat uuid NOT NULL, diamond_float numeric(18,3) NOT NULL,fc_float numeric(18,3) NOT NULL,
 PRIMARY KEY(old_match,actor),UNIQUE(old_seat),UNIQUE(new_seat));
REVOKE ALL ON dfc_private.fixture_replay_carry_event FROM PUBLIC;
CREATE FUNCTION dfc_private.fixture_points_carry_confirmed_match(p_old uuid,p_new uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $carry$
DECLARE g public.dfc_z37_points_matches; n public.dfc_z37_points_matches; old_terms dfc_private.fixture_points_fee; next_terms dfc_private.fixture_points_fee;
 r record; wd public.dfc_z16_table_diamond_wallet; new_seat uuid; table_key bigint; tally integer:=0;
BEGIN
 SELECT * INTO STRICT g FROM public.dfc_z37_points_matches WHERE id=p_old;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(g.config_id::text,37));
 PERFORM 1 FROM public.dfc_z37_points_matches WHERE id IN(p_old,p_new) ORDER BY id FOR UPDATE;
 SELECT * INTO STRICT g FROM public.dfc_z37_points_matches WHERE id=p_old;
 SELECT * INTO STRICT n FROM public.dfc_z37_points_matches WHERE id=p_new;
 IF EXISTS(SELECT FROM dfc_private.fixture_replay_carry_event WHERE old_match=p_old) THEN
   IF EXISTS(SELECT FROM dfc_private.fixture_replay_carry_event WHERE old_match=p_old AND new_match<>p_new) OR
      (SELECT count(*) FROM dfc_private.fixture_replay_carry_event WHERE old_match=p_old AND new_match=p_new)<>g.players
   THEN RAISE EXCEPTION 'POINTS_REPLAY_RECEIPT_CONFLICT'; END IF;
   RETURN false;
 END IF;
 SELECT * INTO STRICT old_terms FROM dfc_private.fixture_points_fee WHERE match_id=p_old;
 SELECT * INTO STRICT next_terms FROM dfc_private.fixture_points_fee WHERE match_id=p_new;
 IF NOT(SELECT enabled FROM dfc_private.fixture_points_gate) OR g.state<>'settled' OR g.engine_table_id IS NULL OR n.engine_table_id IS NOT NULL OR n.state<>'waiting'
 OR n.replay_from IS DISTINCT FROM p_old OR
 (g.config_id,g.players,g.scoring_mode,g.entry_fc,g.entry_diamonds,old_terms.fc_fee,old_terms.diamond_pass_fee)
 IS DISTINCT FROM (n.config_id,n.players,n.scoring_mode,n.entry_fc,n.entry_diamonds,next_terms.fc_fee,next_terms.diamond_pass_fee)
 THEN RAISE EXCEPTION 'POINTS_REPLAY_TERMS_CONFLICT'; END IF;
 table_key:=g.engine_table_id;
 PERFORM pg_catalog.pg_advisory_xact_lock(1242900000::bigint+table_key);
 IF (SELECT count(*) FROM public.dfc_z37_points_participants WHERE match_id=p_new AND charged)<>n.players OR
 (SELECT count(*) FROM public.dfc_z37_points_participants a
  JOIN public.dfc_z37_points_participants b USING(user_id)
  WHERE a.match_id=p_old AND b.match_id=p_new AND a.replay_confirmed_at IS NOT NULL AND b.charged)<>n.players
 OR EXISTS(SELECT FROM public.dfc_z37_points_participants p
  LEFT JOIN public.dfc_z37_points_fc_reserves f ON f.match_id=p.match_id AND f.user_id=p.user_id AND f.status='reserved'
  LEFT JOIN public.dfc_z37_points_diamond_reserves d ON d.match_id=p.match_id AND d.user_id=p.user_id AND d.state='reserved'
  WHERE p.match_id=p_new AND (coalesce(f.amount,0)<>n.entry_fc OR coalesce(d.amount,0)<>n.entry_diamonds))
 THEN RAISE EXCEPTION 'POINTS_REPLAY_INCOMPLETE_CONFIRMATION';END IF;
 -- Preflight all rows before the first close. Funds are not MATCH stakes.
 FOR r IN
  SELECT s.id,s.user_id,s.seat_no,s.table_balance FROM public.rf_domino_seats s
  JOIN public.dfc_z37_points_participants p ON p.match_id=p_new AND p.user_id=s.user_id AND p.charged
  WHERE s.table_id=table_key AND s.state='active' ORDER BY s.id FOR UPDATE OF s
 LOOP
   SELECT * INTO STRICT wd FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=r.id AND user_id=r.user_id AND table_id=table_key FOR UPDATE;
   IF r.table_balance<next_terms.fc_fee OR wd.balance<next_terms.diamond_pass_fee THEN RAISE EXCEPTION 'POINTS_REPLAY_FLOAT_INSUFFICIENT';END IF;
   tally:=tally+1;
 END LOOP;
 IF tally<>n.players THEN RAISE EXCEPTION 'POINTS_REPLAY_MISSING_CUSTODY';END IF;
 FOR r IN
  SELECT s.id,s.user_id,s.seat_no,s.table_balance FROM public.rf_domino_seats s
  JOIN public.dfc_z37_points_participants p ON p.match_id=p_new AND p.user_id=s.user_id AND p.charged
  WHERE s.table_id=table_key AND s.state='active' ORDER BY s.id FOR UPDATE OF s
 LOOP
   SELECT * INTO STRICT wd FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=r.id AND user_id=r.user_id AND table_id=table_key FOR UPDATE;
   -- Move only seat float, never its settled prize or old MATCH stake.
   -- Zero old seat under original delta before close to avoid principal
   -- cash-out/high-water re-award on money still staying at the table.
   IF NOT public.dfc_z16_table_delta(r.id,-wd.balance,'fixture-replay:'||p_old||':'||r.user_id||':hold','FIXTURE_POINTS_REPLAY_HOLD')
   THEN RAISE EXCEPTION 'POINTS_REPLAY_DUPLICATE_HOLD';END IF;
   PERFORM public.rf_domino_return_seat_v11(r.id,'fixture Points replay close');
   IF EXISTS(SELECT FROM public.rf_domino_seats WHERE id=r.id) THEN RAISE EXCEPTION 'POINTS_REPLAY_CANNOT_RELEASE';END IF;
   IF r.table_balance<>0 THEN
     PERFORM dfc_private.settle_pass_wallet(r.user_id,-r.table_balance);
     PERFORM public.rf_add_ledger(r.user_id,-r.table_balance,'FIXTURE_POINTS_REPLAY_CARRY','fixture replay '||p_old,r.user_id);
   END IF;
   INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready)
   VALUES(table_key,r.user_id,r.seat_no,r.table_balance,'active',true) RETURNING id INTO new_seat;
   IF NOT public.dfc_z16_table_delta(new_seat,wd.balance,'fixture-replay:'||p_old||':'||r.user_id||':new','FIXTURE_POINTS_REPLAY_ATTACH')
   THEN RAISE EXCEPTION 'POINTS_REPLAY_DUPLICATE_ATTACH';END IF;
   INSERT INTO dfc_private.fixture_replay_carry_event VALUES(p_old,p_new,r.user_id,r.id,new_seat,wd.balance,r.table_balance);
 END LOOP;
 UPDATE public.dfc_z37_points_matches SET engine_table_id=NULL WHERE id=p_old;
 UPDATE public.dfc_z37_points_matches SET engine_table_id=table_key,replay_from=NULL,starts_at=clock_timestamp() WHERE id=p_new;
 RETURN true;
END $carry$;
REVOKE ALL ON FUNCTION dfc_private.fixture_points_carry_confirmed_match(uuid,uuid) FROM PUBLIC;
SELECT set_config('fixture.verify_rematch_carry','on',true);

CREATE FUNCTION dfc_private.fixture_assert_replay_carry(p_old uuid,p_winner uuid,p_other uuid)
RETURNS void LANGUAGE plpgsql SET search_path='' AS $test$
DECLARE nxt uuid:='50000000-0000-0000-0000-000000000031'; old_row public.dfc_z37_points_matches; k uuid; started boolean;
BEGIN
 SELECT * INTO STRICT old_row FROM public.dfc_z37_points_matches WHERE id=p_old;
 BEGIN
   INSERT INTO public.dfc_z37_points_matches(id,config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,replay_from,pass_fee_fc,scoring_mode)
   VALUES(nxt,old_row.config_id,old_row.players,old_row.target_points,old_row.entry_fc,old_row.entry_diamonds,old_row.admin_pct,old_row.diamond_admin_pct,'waiting',p_old,old_row.pass_fee_fc,old_row.scoring_mode);
   INSERT INTO dfc_private.fixture_points_fee VALUES(nxt,0.325,2.500);
   -- Explicit fixture approval of both players; no public transport invented.
   UPDATE public.dfc_z37_points_participants SET replay_confirmed_at=pg_catalog.clock_timestamp() WHERE match_id=p_old;
   INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
   SELECT nxt,user_id,seat_number,team,true FROM public.dfc_z37_points_participants WHERE match_id=p_old;
   BEGIN
     PERFORM dfc_private.fixture_points_carry_confirmed_match(p_old,nxt);
     RAISE EXCEPTION 'expected second actor cannot continue with existing diamond float';
   EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'POINTS_REPLAY_FLOAT_INSUFFICIENT' THEN RAISE;END IF;END;
   IF EXISTS(SELECT FROM dfc_private.fixture_replay_carry_event WHERE old_match=p_old) OR
      EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=p_old AND paid_at IS NOT NULL)
   THEN RAISE EXCEPTION 'refused carry caused old custody payout';END IF;
   SELECT id INTO STRICT k FROM public.rf_domino_seats WHERE table_id=old_row.engine_table_id AND user_id=p_other;
   -- Synthetic explicit top-up; proves the deficit is in float, not MATCH stakes.
   IF NOT public.dfc_z9_diamond_transfer(p_other,NULL,1,'fixture-replay-topup','FIXTURE_POINTS_REPLAY_TOPUP',true,'{}')
   OR NOT public.dfc_z16_table_delta(k,1,'fixture-replay-topup:seat','FIXTURE_POINTS_REPLAY_TOPUP')
   THEN RAISE EXCEPTION 'test top-up failed';END IF;
   IF NOT dfc_private.fixture_points_carry_confirmed_match(p_old,nxt) THEN RAISE EXCEPTION 'first replay carry missing'; END IF;
   IF dfc_private.fixture_points_carry_confirmed_match(p_old,nxt) THEN RAISE EXCEPTION 'same replay reference carried twice';END IF;
   IF EXISTS(SELECT FROM public.rf_domino_seats WHERE id=k) OR
   (SELECT count(*) FROM dfc_private.fixture_replay_carry_event WHERE old_match=p_old AND new_match=nxt)<>2 OR
   NOT EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=p_old AND user_id=p_winner AND paid_at IS NOT NULL AND fc_card_issued) OR
   (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=41 AND user_id=p_winner)<>6.520 OR
   (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=41 AND user_id=p_other)<>2.500 OR
   (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=41 AND user_id=p_winner)<>1.325 OR
   (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=41 AND user_id=p_other)<>0.675 OR
   (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_winner)<>11 OR
   (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_other)<>5 OR
   (SELECT sum(amount) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=nxt AND state='reserved')<>10
   THEN RAISE EXCEPTION 'rematch carry leaked balance or award timing';END IF;
   -- Existing result intermission genuinely gates the new hand. Advance only
   -- the disposable clock value to avoid sleeping in the test.
   UPDATE public.rf_domino_hands SET settled_at=pg_catalog.clock_timestamp()-interval '60 seconds' WHERE table_id=41 AND status='settled';
   started:=dfc_private.start_waiting_points_match(old_row.config_id,41);
   IF started IS DISTINCT FROM true
    OR NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id=nxt AND state='playing')
    OR NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=41 AND status='shuffling')
   THEN RAISE EXCEPTION 'confirmed private continuation: started %, successor %, holds %', started,
     (SELECT jsonb_build_array(state,starts_at,engine_table_id) FROM public.dfc_z37_points_matches WHERE id=nxt),
     (SELECT count(*) FROM public.rf_domino_hands WHERE table_id=41 AND status='shuffling');END IF;
   -- Preserve the other test branch that rejects public rematch and claims
   -- the old match's awards after a normal exit.
   RAISE SQLSTATE 'P6601';
 EXCEPTION WHEN SQLSTATE 'P6601' THEN NULL;END;
END $test$;
REVOKE ALL ON FUNCTION dfc_private.fixture_assert_replay_carry(uuid,uuid,uuid) FROM PUBLIC;
