-- Stage F: current Points actual passes + existing settlement.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.fixture_points_gate(enabled bool not null);
INSERT INTO dfc_private.fixture_points_gate VALUES(false);
CREATE TABLE dfc_private.fixture_points_fee(match_id uuid PRIMARY KEY REFERENCES public.dfc_z37_points_matches,fc_fee numeric(18,3) NOT NULL CHECK(fc_fee>=0),
 diamond_pass_fee numeric(18,3) NOT NULL CHECK(diamond_pass_fee>0));
CREATE TRIGGER fixture_points_fee_frozen BEFORE UPDATE OR DELETE ON dfc_private.fixture_points_fee
FOR EACH ROW EXECUTE FUNCTION dfc_private.fixture_dual_terms_frozen();
CREATE TABLE dfc_private.fixture_points_float(match_id uuid NOT NULL REFERENCES public.dfc_z37_points_matches,
 actor uuid NOT NULL, ticket uuid NOT NULL, seat uuid NOT NULL, amount numeric(18,3) NOT NULL CHECK(amount>0),
 PRIMARY KEY(match_id,actor,ticket));
REVOKE ALL ON dfc_private.fixture_points_gate,dfc_private.fixture_points_fee,dfc_private.fixture_points_float FROM PUBLIC;
CREATE FUNCTION dfc_private.fixture_points_fund_diamonds(p_match uuid,p_actor uuid,p_ticket uuid,p_amount numeric)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE m public.dfc_z37_points_matches; s public.rf_domino_seats; old_event dfc_private.fixture_points_float; ev text;
BEGIN
 IF NOT(SELECT enabled FROM dfc_private.fixture_points_gate) OR p_amount IS NULL OR p_amount<=0 OR round(p_amount,3)<>p_amount
 THEN RAISE EXCEPTION 'BAD_POINTS_FLOAT';END IF;
 SELECT * INTO STRICT m FROM public.dfc_z37_points_matches WHERE id=p_match AND state='waiting' FOR UPDATE;
 SELECT * INTO STRICT s FROM public.rf_domino_seats WHERE table_id=m.engine_table_id AND user_id=p_actor AND state='active' FOR UPDATE;
 SELECT * INTO old_event FROM dfc_private.fixture_points_float WHERE match_id=p_match AND actor=p_actor AND ticket=p_ticket;
 IF FOUND THEN
   IF (old_event.amount,old_event.seat) IS DISTINCT FROM (p_amount,s.id) THEN RAISE EXCEPTION 'POINTS_FLOAT_REFERENCE_CONFLICT';END IF;
   RETURN;
 END IF;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=p_match) OR
    NOT EXISTS(SELECT FROM public.dfc_z37_points_participants WHERE match_id=p_match AND user_id=p_actor AND charged)
 THEN RAISE EXCEPTION 'POINTS_FLOAT_NOT_ADMITTED';END IF;
 ev:='fixture-points-float:'||p_match||':'||p_actor||':'||p_ticket;
 IF NOT public.dfc_z9_diamond_transfer(p_actor,null,p_amount,ev,'FIXTURE_POINTS_PASS_FLOAT',true,jsonb_build_object('seat',s.id))
 OR NOT public.dfc_z16_table_delta(s.id,p_amount,ev,'FIXTURE_POINTS_PASS_FLOAT') THEN
  RAISE EXCEPTION 'POINTS_FLOAT_DUPLICATE';
 END IF;
 INSERT INTO dfc_private.fixture_points_float VALUES(p_match,p_actor,p_ticket,s.id,p_amount);
END
$body$;
REVOKE EXECUTE ON FUNCTION dfc_private.fixture_points_fund_diamonds(uuid,uuid,uuid,numeric) FROM PUBLIC;
CREATE OR REPLACE FUNCTION public.rf_domino_pass_internal_v11(p_hand_id bigint, p_user uuid, p_auto boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

DECLARE

  v_hand public.rf_domino_hands;

  v_hp public.rf_domino_hand_players;

  v_cfg public.rf_domino_configs;

  v_seat public.rf_domino_seats;

  v_source_seat public.rf_domino_seats;

  v_fee numeric(18,3) := 0;

  v_paid numeric(18,3) := 0;
  v_dual_dia numeric(18,3);
  v_explicit boolean;
  v_move_id bigint;

  v_source_user uuid;

  v_pass_count integer := 0;

  v_player_count integer := 0;

  v_next_user uuid;

  v_winner uuid;

  v_rec record;

  v_min_pips integer := 999999;

  v_pips integer;

  v_current_seat integer;



BEGIN

  SELECT dh.*

  INTO v_hand

  FROM public.rf_domino_hands dh

  WHERE
    dh.id = p_hand_id
    AND dh.status = 'playing'

  FOR UPDATE;


  IF NOT FOUND
     OR v_hand.turn_user_id <> p_user
  THEN
    RETURN;
  END IF;


  SELECT hp.*

  INTO v_hp

  FROM public.rf_domino_hand_players hp

  WHERE
    hp.hand_id = v_hand.id
    AND hp.user_id = p_user

  FOR UPDATE;


  IF NOT FOUND THEN
    RETURN;
  END IF;


  IF public.rf_domino_has_legal_v11(

    v_hp.tiles,

    v_hand.open_left,

    v_hand.open_right,

    jsonb_array_length(v_hand.board) = 0

  ) THEN

    RETURN;

  END IF;


  SELECT dc.*

  INTO v_cfg

  FROM public.rf_domino_tables dt

  JOIN public.rf_domino_configs dc

    ON dc.id = dt.config_id

  WHERE dt.id = v_hand.table_id;


  SELECT ds.*

  INTO v_seat

  FROM public.rf_domino_seats ds

  WHERE
    ds.table_id = v_hand.table_id
    AND ds.user_id = p_user

  FOR UPDATE;


  -- Penalizacion configurada
  -- para las modalidades aplicables.

  v_fee := GREATEST(
    COALESCE(v_cfg.pass_fee, 0),
    0
  );

  SELECT t.fc,t.dia INTO v_fee,v_dual_dia
    FROM dfc_private.fixture_dual_terms t CROSS JOIN dfc_private.fixture_dual_gate g
    WHERE g.enabled AND t.h=v_hand.id AND t.table_id=v_hand.table_id;
  v_explicit:=FOUND;
  IF NOT v_explicit THEN
    SELECT t.fc_fee,t.diamond_pass_fee INTO v_fee,v_dual_dia
    FROM dfc_private.fixture_points_fee t
    JOIN public.dfc_z37_points_matches m ON m.id=t.match_id
    CROSS JOIN dfc_private.fixture_points_gate g
    WHERE g.enabled AND m.state='playing' AND m.engine_table_id=v_hand.table_id;
    v_explicit:=FOUND;
  END IF;
  IF NOT v_explicit THEN v_fee:=greatest(coalesce(v_cfg.pass_fee,0),0); END IF;
  v_source_user := v_hand.last_play_user_id;


  IF v_fee > 0
     AND v_source_user IS NOT NULL
     AND v_source_user <> p_user

  THEN


    -- Comprobar destinatario existente.

    IF NOT EXISTS (

      SELECT 1

      FROM public.rf_domino_seats ds

      WHERE
        ds.table_id = v_hand.table_id
        AND ds.user_id = v_source_user

    )

    AND NOT EXISTS (

      SELECT 1

      FROM public.rf_domino_hand_players hp2

      WHERE
        hp2.hand_id = v_hand.id
        AND hp2.user_id = v_source_user

    )

    THEN

      RAISE EXCEPTION
        'Pase sin receptor valido, mano %',
        v_hand.id;

    END IF;


    v_paid := v_fee;


    IF v_paid > 0 THEN


      IF v_seat.id IS NOT NULL THEN

        perform dfc_private.debit_pass_seat(v_seat.id,v_paid);


      ELSE

        UPDATE public.rf_domino_hand_players hp

        SET detached_balance = hp.detached_balance - v_paid

        WHERE
          hp.hand_id = v_hand.id
          AND hp.user_id = p_user;

      END IF;


      SELECT ds.*

      INTO v_source_seat

      FROM public.rf_domino_seats ds

      WHERE
        ds.table_id = v_hand.table_id
        AND ds.user_id = v_source_user

      FOR UPDATE;


      IF v_source_seat.id IS NOT NULL THEN

        UPDATE public.rf_domino_seats ds

        SET table_balance =
          ds.table_balance + v_paid

        WHERE ds.id = v_source_seat.id;


      ELSE

        UPDATE public.rf_domino_hand_players hp

        SET detached_balance =
          hp.detached_balance + v_paid

        WHERE
          hp.hand_id = v_hand.id
          AND hp.user_id = v_source_user;

      END IF;

    END IF;

  END IF;


  IF v_explicit THEN
    INSERT INTO dfc_private.fixture_dual_context VALUES(txid_current(),v_hand.id,p_user);
  END IF;

  INSERT INTO public.rf_domino_moves(

    hand_id,

    user_id,

    action,

    amount

  )

  VALUES (

    v_hand.id,

    p_user,

    CASE
      WHEN p_auto THEN 'AUTO_PASS'
      ELSE 'PASS'
    END,

    v_paid

  ) RETURNING id INTO v_move_id;
  IF v_explicit THEN
    DELETE FROM dfc_private.fixture_dual_context WHERE tx=txid_current() AND h=v_hand.id AND actor=p_user;
    IF v_source_user IS NOT NULL AND v_source_user<>p_user THEN
      IF v_fee=0 THEN
        SELECT s.* INTO v_source_seat FROM public.rf_domino_seats s
        WHERE s.user_id=v_source_user AND s.table_id=v_hand.table_id AND s.state IN ('active','leave_after_hand')
        FOR UPDATE;
      END IF;
      PERFORM dfc_private.fixture_dual_post(v_move_id,v_hand.id,v_seat.id,v_source_seat.id,v_dual_dia);
    END IF;
  END IF;


  v_current_seat := v_hp.seat_no;


  UPDATE public.rf_domino_hands dh

  SET consecutive_passes =
    dh.consecutive_passes + 1

  WHERE dh.id = v_hand.id

  RETURNING dh.consecutive_passes
  INTO v_pass_count;


  SELECT COUNT(*)

  INTO v_player_count

  FROM public.rf_domino_hand_players hp

  WHERE hp.hand_id = v_hand.id;


  IF v_pass_count >= v_player_count THEN
    IF EXISTS (
      SELECT 1 FROM public.dfc_z37_points_matches m
      WHERE m.engine_table_id=v_hand.table_id AND m.state='playing'
    ) THEN
      v_winner := public.dfc_z37_points_blocked_winner(v_hand.id);
      PERFORM public.rf_domino_settle_v11(v_hand.id,v_winner,'TRANQUE_MENOS_PUNTOS');
      RETURN;
    END IF;


    FOR v_rec IN

      SELECT
        hp.user_id,
        hp.tiles

      FROM public.rf_domino_hand_players hp

      WHERE hp.hand_id = v_hand.id

    LOOP

      v_pips :=
        public.rf_domino_tiles_pips_v11(
          v_rec.tiles
        );


      IF v_pips < v_min_pips THEN

        v_min_pips := v_pips;

        v_winner := v_rec.user_id;

      END IF;

    END LOOP;


    PERFORM public.rf_domino_settle_v11(

      v_hand.id,

      v_winner,

      'TRANQUE_MENOS_PUNTOS'

    );

    RETURN;

  END IF;


  v_next_user :=
    public.rf_domino_next_user_v11(
      v_hand.id,
      v_current_seat
    );


  UPDATE public.rf_domino_hands dh

  SET
    turn_user_id = v_next_user,

    turn_deadline =
      NOW() +
      MAKE_INTERVAL(
        secs => v_cfg.turn_seconds
      )

  WHERE dh.id = v_hand.id;

END

$function$
;

REVOKE EXECUTE ON FUNCTION public.rf_domino_pass_internal_v11(bigint,uuid,boolean) FROM PUBLIC;

DO $points_candidate$
DECLARE cfg uuid; g uuid; v_h bigint; v_mode text; v_table integer:=30; i int; actor uuid; opener uuid; payer uuid; partner uuid; last_actor uuid;
 v_float_ticket uuid:='99999999-0000-0000-0000-000000000001';
 fc numeric; fc_float numeric; old_vault numeric; expected_points int; seats_back record;
BEGIN
 SELECT balance INTO STRICT old_vault FROM public.dfc_z15_admin_diamond_vault WHERE id=1;
 UPDATE dfc_private.fixture_points_gate SET enabled=true;
 FOREACH v_mode IN ARRAY ARRAY['individual','unido'] LOOP
   v_table:=v_table+1;
   fc:=CASE WHEN v_mode='individual' THEN 0.325 ELSE 0 END;
   fc_float:=CASE WHEN v_mode='individual' THEN 1 ELSE 0 END;
   INSERT INTO public.rf_domino_configs(id,name,mode,hand_stake,commission_pct) VALUES(v_table,'Candidate Points '||v_mode,'normal',0,0);
   INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(v_table,v_table,1);
   INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,scoring_mode)
   VALUES('Candidate '||v_mode,4,10,CASE WHEN v_mode='individual' THEN 0.50 ELSE 0 END,5,0,10,0.125,v_mode) RETURNING id INTO cfg;
   INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,scoring_mode)
   VALUES(cfg,4,10,CASE WHEN v_mode='individual' THEN 0.50 ELSE 0 END,5,0,10,'waiting',v_table,0.125,v_mode) RETURNING id INTO g;
   INSERT INTO dfc_private.fixture_points_fee VALUES(g,fc,2.500);
   FOR i IN 1..4 LOOP
      actor:=('00000000-0000-0000-0000-'||lpad((v_table*10+i)::text,12,'0'))::uuid;
      IF i=1 THEN opener:=actor; ELSIF i=2 THEN payer:=actor; ELSIF i=3 THEN partner:=actor; ELSIF i=4 THEN last_actor:=actor;END IF;
      INSERT INTO auth.users VALUES(actor);
      INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(actor,lpad((v_table*10+i)::text,6,'0'),20);
      INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES(actor,20,100);
      INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
      VALUES(g,actor,i,CASE WHEN v_mode='individual' THEN i ELSE 1+((i-1)%2) END,true);
      INSERT INTO public.rf_domino_seats(table_id,seat_no,user_id,table_balance) VALUES(v_table,i,actor,fc_float);
      INSERT INTO public.dfc_z16_table_diamond_wallet(seat_id,table_id,user_id)
      SELECT id,table_id,user_id FROM public.rf_domino_seats WHERE table_id=v_table AND user_id=actor;
      PERFORM dfc_private.fixture_points_fund_diamonds(g,actor,v_float_ticket,4);
      PERFORM dfc_private.fixture_points_fund_diamonds(g,actor,v_float_ticket,4);
   END LOOP;
   IF (SELECT count(*) FROM dfc_private.fixture_points_float WHERE match_id=g)<>4 OR
      (SELECT sum(amount) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=g)<>20
   THEN RAISE EXCEPTION 'entry stake and pass float not independently conserved';END IF;
   UPDATE public.dfc_z37_points_matches SET state='playing' WHERE id=g;
   INSERT INTO public.rf_domino_hands(table_id,status,turn_user_id)
   VALUES(v_table,'playing',opener) RETURNING id INTO v_h;
   INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles)
   SELECT v_h,user_id,seat_no,CASE seat_no WHEN 1 THEN '[[5,6],[1,6]]'::jsonb WHEN 2 THEN '[[3,4]]'::jsonb WHEN 3 THEN '[[2,3]]'::jsonb ELSE '[[1,2]]'::jsonb END
   FROM public.rf_domino_seats WHERE table_id=v_table;
   PERFORM public.rf_domino_play_internal_v11(v_h,opener,0,'right',false);
   -- In a rollback-only fault branch force permitted float below pass fee.
   -- Do not reopen a playing match or let the principal finance a failed pass.
   BEGIN
     UPDATE public.dfc_z16_table_diamond_wallet SET balance=1 WHERE table_id=v_table AND user_id=payer;
     BEGIN
       PERFORM public.rf_domino_pass_internal_v11(v_h,payer,false);
       RAISE EXCEPTION 'expected pass float unavailable';
     EXCEPTION WHEN raise_exception THEN IF sqlerrm<>'DUAL_DIAMONDS_UNAVAILABLE' THEN RAISE;END IF;END;
     IF (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=v_table AND user_id=payer)<>fc_float
       OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=v_table AND user_id=payer)<>1
       OR (SELECT turn_user_id FROM public.rf_domino_hands WHERE id=v_h) IS DISTINCT FROM payer
       OR EXISTS(SELECT FROM public.rf_domino_moves WHERE hand_id=v_h AND action='PASS')
     THEN RAISE EXCEPTION 'unaffordable Points pass mutated state';END IF;
     RAISE SQLSTATE 'P3415';
   EXCEPTION WHEN SQLSTATE 'P3415' THEN NULL;END;
   PERFORM public.rf_domino_pass_internal_v11(v_h,payer,false);
   PERFORM public.rf_domino_pass_internal_v11(v_h,payer,false);
   IF (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='PASS' AND amount=fc)<>1
   OR (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=v_table AND user_id=payer)<>fc_float-fc
   OR (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=v_table AND user_id=opener)<>fc_float+fc
   OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=v_table AND user_id=payer)<>1.5
   OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=v_table AND user_id=opener)<>6.5
   OR (SELECT sum(amount) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=g AND state='reserved')<>20
   OR (SELECT coalesce(sum(amount),0) FROM public.dfc_z37_points_fc_reserves WHERE match_id=g AND status='reserved')<>(CASE WHEN v_mode='individual' THEN 2.0 ELSE 0 END)
   OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>old_vault+(CASE WHEN v_mode='individual' THEN 0 ELSE 2 END)
   THEN RAISE EXCEPTION 'incorrect Points pass or legacy VIP fee for %',v_mode;END IF;
   -- In a four-seat hand the two other turns must resolve before the
   -- opener gets another legal turn; don't advance the turn by fixture SQL.
   PERFORM public.rf_domino_pass_internal_v11(v_h,partner,false);
   PERFORM public.rf_domino_pass_internal_v11(v_h,last_actor,false);
   IF (SELECT turn_user_id FROM public.rf_domino_hands WHERE id=v_h) IS DISTINCT FROM opener OR
      (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='PASS' AND amount=fc)<>3 OR
      (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=v_table AND user_id=opener)<>11.500 OR
      (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=v_table AND user_id=opener)<>fc_float+3*fc
   THEN RAISE EXCEPTION 'round of pass transfers did not return the true legal turn';END IF;
   PERFORM public.rf_domino_play_internal_v11(v_h,opener,0,'right',false);
   expected_points:=CASE WHEN v_mode='individual' THEN 15 ELSE 10 END;
   IF NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id=g AND state='settled' AND team_a_points=expected_points)
   OR (SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=g)<>(CASE WHEN v_mode='individual' THEN 1 ELSE 2 END)
   OR (SELECT sum(diamond_principal+diamond_profit) FROM public.dfc_z37_points_payouts WHERE match_id=g)<>18
   OR (SELECT sum(fc_principal+fc_profit) FROM public.dfc_z37_points_payouts WHERE match_id=g)<>(CASE WHEN v_mode='individual' THEN 2.0 ELSE 0 END)
   THEN RAISE EXCEPTION 'candidate %: match %, events %, payouts %',v_mode,
 (SELECT jsonb_build_array(state,team_a_points,winner_team) FROM public.dfc_z37_points_matches WHERE id=g),
 (SELECT coalesce(jsonb_agg(jsonb_build_array(points,event_type,bonus_points)), '[]') FROM public.dfc_z37_points_events WHERE engine_hand_id=v_h),
 (SELECT coalesce(jsonb_agg(jsonb_build_array(fc_principal,fc_profit,diamond_principal,diamond_profit)), '[]') FROM public.dfc_z37_points_payouts WHERE match_id=g);END IF;
   FOR seats_back IN SELECT id FROM public.rf_domino_seats WHERE table_id=v_table ORDER BY id LOOP
     PERFORM public.rf_domino_return_seat_v11(seats_back.id,'fixture Points pass float close');
     PERFORM public.rf_domino_return_seat_v11(seats_back.id,'fixture Points pass float replay');
   END LOOP;
   IF (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=opener)<>22.520
   OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=payer)<>12.500
   OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=v_table)
   OR EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=g AND paid_at IS NOT NULL)
   THEN RAISE EXCEPTION 'separate Points pass float return or paid payout state incorrect';END IF;
 END LOOP;
 UPDATE dfc_private.fixture_points_gate SET enabled=false;
END $points_candidate$;
