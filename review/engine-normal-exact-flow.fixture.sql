-- Composition adapter: settlement snapshot 7548ab6b, using admission ledger/seat trigger already installed.
-- Stage D; never run outside the named disposable database and same transaction.
\set ON_ERROR_STOP on
DO $guard$ BEGIN
 IF current_database() <> 'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;
END $guard$;
ALTER TABLE public.dfc_z37_points_matches ADD CONSTRAINT dfc_z37_points_matches_pkey PRIMARY KEY (id);
CREATE TABLE public.dfc_z37_points_participants (
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "seat_number" smallint NOT NULL,
  "team" smallint NOT NULL,
  "points_individual" integer DEFAULT 0 NOT NULL,
  "charged" boolean DEFAULT false NOT NULL,
  "joined_at" timestamp with time zone DEFAULT now() NOT NULL,
  "replay_confirmed_at" timestamp with time zone,
  "absent_at" timestamp with time zone
);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_match_id_seat_number_key" UNIQUE (match_id, seat_number);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_pkey" PRIMARY KEY (match_id, user_id);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_points_individual_check" CHECK (points_individual >= 0);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_seat_number_check" CHECK (seat_number >= 1 AND seat_number <= 4);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_team_check" CHECK (team >= 1 AND team <= 4);
ALTER TABLE public.dfc_z37_points_participants ADD CONSTRAINT "dfc_z37_points_participants_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id);
CREATE OR REPLACE FUNCTION dfc_private.settle_pass_wallet(p_user uuid, p_delta numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 insert into dfc_private.flashcoin_pass_debit_context values(txid_current());
 update public.rf_profiles set balance=balance+p_delta,updated_at=now() where id=p_user;
 delete from dfc_private.flashcoin_pass_debit_context where transaction_id=txid_current();
end $function$
;
CREATE OR REPLACE FUNCTION public.rf_add_ledger(p_user uuid, p_delta numeric, p_type text, p_reference text DEFAULT NULL::text, p_created_by uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
    b numeric(18,3);
begin
    select balance into b from public.rf_profiles where id = p_user;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
    values(p_user,p_delta,b,p_type,p_reference,p_created_by);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_return_seat_v11(p_seat_id uuid, p_reason text DEFAULT 'Salida de mesa'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.rf_domino_seats;
begin
  select * into s from public.rf_domino_seats where id=p_seat_id for update;
  if not found then return; end if;
  if exists(select 1 from public.dfc_z37_points_matches where engine_table_id=s.table_id and state='playing') then
    return;
  end if;
  -- Confirmed entrants keep their seats until the tournament engine changes their status.
  if exists (select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments e on e.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=e.id and p.user_id=s.user_id
    where t.engine_table_id=s.table_id and e.state='running' and p.seat_table_id=t.id
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
      and p.status in ('playing','rebuy_window')) then return; end if;
  if s.table_balance<>0 then
    perform dfc_private.settle_pass_wallet(s.user_id,s.table_balance);
    perform public.rf_add_ledger(s.user_id,s.table_balance,case when s.table_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,p_reason,auth.uid());
  end if;
  delete from public.rf_domino_seats where id=s.id;
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z16_table_diamond_close(p_seat_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.dfc_z16_table_diamond_wallet%ROWTYPE;
  v_main numeric(18,3);v_peak numeric(18,3);v_final numeric(18,3);
  v_increase numeric(18,3);v_key text;
BEGIN
 IF p_seat_id IS NULL THEN RETURN;END IF;
 SELECT * INTO w FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id FOR UPDATE;
 IF NOT FOUND THEN RETURN;END IF;
 v_key:='z16:seat-close:'||p_seat_id::text||':'||w.generation::text;
 IF EXISTS(SELECT 1 FROM public.dfc_z16_table_diamond_ledger WHERE event_key=v_key) THEN
   DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id;
   RETURN;
 END IF;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(w.user_id) ON CONFLICT DO NOTHING;
 SELECT balance,high_water INTO v_main,v_peak FROM public.dfc_diamond_wallet_z9
 WHERE user_id=w.user_id FOR UPDATE;
 v_final:=v_main+w.balance;
 UPDATE public.dfc_diamond_wallet_z9
 SET balance=v_final,high_water=greatest(high_water,v_final),updated_at=now()
 WHERE user_id=w.user_id;
 INSERT INTO public.dfc_z16_table_diamond_ledger
   (event_key,seat_id,user_id,table_id,delta,balance_after,category)
 VALUES(v_key,w.seat_id,w.user_id,w.table_id,-w.balance,0,'LIQUIDACION_AL_SALIR');
 -- El nivel VIP progresa solo si al cerrar hay un máximo realmente nuevo.
 v_increase:=greatest(v_final-v_peak,0);
 IF v_increase>0 THEN
  PERFORM public.dfc_z9_level_progress(w.user_id,v_increase);
 END IF;
 DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id;
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z16_table_diamond_seat_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_generation integer := 0;
begin
  if tg_op = 'INSERT' then
    insert into public.dfc_z16_table_diamond_wallet(seat_id, user_id, table_id)
    values (new.id, new.user_id, new.table_id) on conflict (seat_id) do nothing;
    return new;
  elsif tg_op = 'DELETE' then
    perform public.dfc_z16_table_diamond_close(old.id);
    return old;
  elsif new.table_id is distinct from old.table_id then
    if exists (
      select 1 from public.dfc_z39_tournament_tables a
      join public.dfc_z39_tournament_tables b using (tournament_id)
      where a.engine_table_id = old.table_id and b.engine_table_id = new.table_id
    ) then
      update public.dfc_z16_table_diamond_wallet set table_id = new.table_id, updated_at = now()
       where seat_id = old.id;
      return new;
    end if;
    select generation into v_generation from public.dfc_z16_table_diamond_wallet where seat_id = old.id;
    perform public.dfc_z16_table_diamond_close(old.id);
    insert into public.dfc_z16_table_diamond_wallet(seat_id, user_id, table_id, generation)
    values (new.id, new.user_id, new.table_id, coalesce(v_generation, -1) + 1)
    on conflict (seat_id) do update set user_id = excluded.user_id, table_id = excluded.table_id,
      generation = excluded.generation, balance = 0, updated_at = now();
  end if;
  return new;
end;
$function$
;

CREATE TABLE dfc_private.fixture_dual_stakes(
 h bigint not null references public.rf_domino_hands, actor uuid not null, seat uuid not null, amount numeric(18,3) not null check(amount>0), primary key(h,actor));
CREATE TABLE dfc_private.fixture_dual_pots(
 h bigint primary key references public.rf_domino_hands,
 gross numeric(18,3) not null check(gross>0), fee numeric(18,3) not null check(fee>=0 and fee<=gross),
 paid_winner uuid, paid_partner uuid);
REVOKE ALL ON dfc_private.fixture_dual_stakes,dfc_private.fixture_dual_pots FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_dual_reserve(p_h bigint,p_stake numeric,p_fee numeric)
 RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE hd public.rf_domino_hands; x record; cnt integer; saved dfc_private.fixture_dual_pots;
BEGIN
 IF NOT (SELECT enabled FROM dfc_private.fixture_dual_gate) THEN RAISE EXCEPTION 'DUAL_RESERVE_DISABLED'; END IF;
 SELECT * INTO STRICT hd FROM public.rf_domino_hands WHERE id=p_h AND status='playing' FOR UPDATE;
 IF NOT EXISTS(SELECT FROM dfc_private.fixture_dual_terms WHERE h=p_h AND table_id=hd.table_id) THEN RAISE EXCEPTION 'NOT_DUAL_HAND'; END IF;
 IF p_stake IS NULL OR p_stake<=0 OR round(p_stake,3)<>p_stake
 OR p_fee IS NULL OR p_fee<0 OR round(p_fee,3)<>p_fee THEN RAISE EXCEPTION 'INVALID_DUAL_RESERVE';END IF;
 SELECT * INTO saved FROM dfc_private.fixture_dual_pots WHERE h=p_h;
 IF FOUND THEN
   IF saved.fee IS DISTINCT FROM p_fee OR EXISTS(SELECT FROM dfc_private.fixture_dual_stakes WHERE h=p_h AND amount<>p_stake) THEN
     RAISE EXCEPTION 'DUAL_RESERVE_CONFLICT';
   END IF;
   RETURN;
 END IF;
 SELECT count(*) INTO cnt FROM public.rf_domino_hand_players WHERE hand_id=p_h AND NOT left_table;
 IF cnt NOT BETWEEN 2 AND 4 THEN RAISE EXCEPTION 'SYNTHETIC_ROSTER';END IF;
 INSERT INTO dfc_private.fixture_dual_pots(h,gross,fee) VALUES(p_h,p_stake*cnt,p_fee);
 FOR x IN SELECT hp.user_id,s.id,w.balance
  FROM public.rf_domino_hand_players hp JOIN public.rf_domino_seats s ON s.user_id=hp.user_id AND s.table_id=hd.table_id
  JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id AND w.table_id=s.table_id AND w.user_id=s.user_id
  WHERE hp.hand_id=p_h AND NOT hp.left_table AND s.state='active'
  ORDER BY s.id FOR UPDATE OF s,w
 LOOP
  IF x.balance<p_stake OR NOT public.dfc_z16_table_delta(x.id,-p_stake,'fixture-pot:'||p_h||':reserve:'||x.id,'FIXTURE_POT_RESERVE') THEN
    RAISE EXCEPTION 'DUAL_RESERVE_INSUFFICIENT';
  END IF;
  INSERT INTO dfc_private.fixture_dual_stakes VALUES(p_h,x.user_id,x.id,p_stake);
 END LOOP;
 IF (SELECT count(*) FROM dfc_private.fixture_dual_stakes WHERE h=p_h)<>cnt THEN RAISE EXCEPTION 'DUAL_RESERVE_CUSTODY_MISSING';END IF;
END
$body$;

CREATE FUNCTION dfc_private.fixture_dual_settle_reserve(p_h bigint,p_winner uuid)
 RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $body$
DECLARE t dfc_private.fixture_dual_pots; hd public.rf_domino_hands; pay record;
 win_seat smallint; partner uuid; other_share numeric(18,3):=0; net numeric(18,3); v_vault numeric(18,3);
BEGIN
 SELECT * INTO t FROM dfc_private.fixture_dual_pots WHERE h=p_h FOR UPDATE;
 IF NOT FOUND THEN
   IF (SELECT enabled FROM dfc_private.fixture_dual_gate) AND EXISTS(SELECT FROM dfc_private.fixture_dual_terms WHERE h=p_h)
   THEN RAISE EXCEPTION 'DUAL_RESERVE_MISSING'; END IF;
   RETURN;
 END IF;
 IF NOT (SELECT enabled FROM dfc_private.fixture_dual_gate) THEN RAISE EXCEPTION 'DUAL_PENDING_CLOSE_BLOCKED'; END IF;
 IF t.paid_winner IS NOT NULL THEN
   IF t.paid_winner<>p_winner THEN RAISE EXCEPTION 'DUAL_WINNER_CONFLICT';END IF;
   RETURN;
 END IF;
 SELECT * INTO STRICT hd FROM public.rf_domino_hands WHERE id=p_h AND status='playing';
 SELECT hp.seat_no INTO STRICT win_seat FROM public.rf_domino_hand_players hp WHERE hp.hand_id=p_h AND hp.user_id=p_winner;
 IF EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE engine_table_id=hd.table_id AND state='playing') OR
    EXISTS(SELECT FROM public.dfc_z39_tournament_tables WHERE engine_table_id=hd.table_id) THEN
     RAISE EXCEPTION 'OUTSIDE_REGULAR_FIXTURE';
 END IF;
 IF (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=p_h)=4 THEN
   SELECT hp.user_id INTO STRICT partner FROM public.rf_domino_hand_players hp
   WHERE hp.hand_id=p_h AND hp.seat_no=CASE win_seat WHEN 1 THEN 3 WHEN 3 THEN 1 WHEN 2 THEN 4 ELSE 2 END;
 END IF;
 -- Preserve the known regular partner identity; keep per-unit rounding conservative.
 net:=t.gross-t.fee;
 IF partner IS NOT NULL THEN other_share:=trunc(net/2,3); END IF;
 -- No invented main-wallet fallback. If the live seat holder disappeared, fail
 -- closed before settlement; detached-seat reconciliation is not wired here.
 IF (SELECT count(*) FROM public.rf_domino_hand_players hp
  JOIN dfc_private.fixture_dual_stakes ds ON ds.h=p_h AND ds.actor=hp.user_id
  JOIN public.rf_domino_seats s ON s.id=ds.seat AND s.table_id=hd.table_id AND s.user_id=hp.user_id
  JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id AND w.table_id=hd.table_id AND w.user_id=s.user_id
  WHERE hp.hand_id=p_h AND NOT hp.left_table AND s.state IN('active','leave_after_hand'))
  <> (SELECT count(*) FROM public.rf_domino_hand_players WHERE hand_id=p_h)
 THEN RAISE EXCEPTION 'DUAL_FINAL_CUSTODY_NOT_WIRED';END IF;
 FOR pay IN SELECT ds.seat,ds.actor,CASE WHEN ds.actor=p_winner THEN net-other_share ELSE other_share END AS prize
   FROM dfc_private.fixture_dual_stakes ds WHERE ds.h=p_h AND ds.actor IN(p_winner,partner) ORDER BY ds.seat
 LOOP
   IF pay.prize>0 AND NOT public.dfc_z16_table_delta(pay.seat,pay.prize,'fixture-pot:'||p_h||':win:'||pay.actor,'FIXTURE_POT_WIN')
   THEN RAISE EXCEPTION 'DUPLICATE_DUAL_POT_WIN';END IF;
 END LOOP;
 IF t.fee>0 THEN
  UPDATE public.dfc_z15_admin_diamond_vault SET balance=balance+t.fee,updated_at=clock_timestamp()
    WHERE id=1 RETURNING balance INTO STRICT v_vault;
  INSERT INTO public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,actor_id,target_id)
    VALUES('fixture-pot:'||p_h||':house',t.fee,v_vault,'FIXTURE_POT_HOUSE',auth.uid(),p_winner);
 END IF;
 UPDATE dfc_private.fixture_dual_pots SET paid_winner=p_winner,paid_partner=partner WHERE h=p_h;
END
$body$;
REVOKE EXECUTE ON FUNCTION dfc_private.fixture_dual_reserve(bigint,numeric,numeric),dfc_private.fixture_dual_settle_reserve(bigint,uuid) FROM PUBLIC;
CREATE OR REPLACE FUNCTION public.rf_domino_settle_v11(p_hand_id bigint, p_winner uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hand public.rf_domino_hands;
  v_cfg public.rf_domino_configs;
  v_win_seat integer;
  v_player_count integer;
  v_prize numeric(18,3);
  v_share numeric(18,3);
  v_rec record;
  v_partner_seat integer;
  v_credit numeric(18,3);
  v_balance_after numeric(18,3);
begin
  IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
    JOIN public.rf_domino_012n_matches m ON m.table_id=h.table_id AND m.status='active'
    WHERE h.id=p_hand_id) THEN
    PERFORM public.rf_domino_012n_settle_points(p_hand_id,p_winner,p_reason);
    RETURN;
  END IF;
  select dh.*
  into v_hand
  from public.rf_domino_hands dh
  where dh.id=p_hand_id
    and dh.status<>'settled'
  for update;

  if not found then
    return;
  end if;

  select dc.*
  into v_cfg
  from public.rf_domino_tables dt
  join public.rf_domino_configs dc on dc.id=dt.config_id
  where dt.id=v_hand.table_id;

  select hp.seat_no
  into v_win_seat
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id
    and hp.user_id=p_winner;

  select count(*)
  into v_player_count
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id;

  v_prize:=round(greatest(v_hand.pot-v_hand.commission,0),3);

  if v_player_count=4 and not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=v_hand.table_id and m.state='playing' and m.scoring_mode='individual') then
    v_partner_seat:=case
      v_win_seat
      when 1 then 3
      when 3 then 1
      when 2 then 4
      else 2
    end;
    v_share:=round(v_prize/2,3);

    for v_rec in
      select hp.user_id,hp.seat_no,hp.left_table
      from public.rf_domino_hand_players hp
      where hp.hand_id=v_hand.id
        and hp.seat_no in (v_win_seat,v_partner_seat)
    loop
      if v_rec.left_table or not exists(
        select 1
        from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id
      ) then
        update public.rf_profiles p
        set balance=p.balance+v_share,
            updated_at=now()
        where p.id=v_rec.user_id
        returning p.balance into v_balance_after;

        perform public.rf_add_ledger(
          v_rec.user_id,
          v_share,
          'DOMINO_PREMIO',
          'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
          auth.uid()
        );
      else
        update public.rf_domino_seats ds
        set table_balance=ds.table_balance+v_share
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id;
      end if;
    end loop;

    -- Redondeo de 0.001, si existiera, queda para el ganador principal.
    if v_share*2<v_prize then
      v_credit:=v_prize-v_share*2;
      if exists(
        select 1 from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id and ds.user_id=p_winner
      ) then
        update public.rf_domino_seats
        set table_balance=table_balance+v_credit
        where table_id=v_hand.table_id and user_id=p_winner;
      else
        update public.rf_profiles
        set balance=balance+v_credit,updated_at=now()
        where id=p_winner;
        perform public.rf_add_ledger(
          p_winner,v_credit,'DOMINO_PREMIO',
          'Ajuste de premio Dominó · Mano '||v_hand.id,auth.uid()
        );
      end if;
    end if;
  else
    if exists(
      select 1
      from public.rf_domino_seats ds
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner
    ) then
      update public.rf_domino_seats ds
      set table_balance=ds.table_balance+v_prize
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner;
    else
      update public.rf_profiles p
      set balance=p.balance+v_prize,
          updated_at=now()
      where p.id=p_winner
      returning p.balance into v_balance_after;

      perform public.rf_add_ledger(
        p_winner,
        v_prize,
        'DOMINO_PREMIO',
        'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
        auth.uid()
      );
    end if;
  end if;

  PERFORM dfc_private.fixture_dual_settle_reserve(v_hand.id,p_winner);

  -- Devuelve el saldo de mesa en custodia a todo jugador que salió,
  -- gane o pierda. El premio se maneja arriba por separado.
  for v_rec in
    select hp.user_id,hp.detached_balance
    from public.rf_domino_hand_players hp
    where hp.hand_id=v_hand.id
      and hp.left_table=true
      and hp.detached_balance<>0
  loop
    perform dfc_private.settle_pass_wallet(v_rec.user_id,v_rec.detached_balance);

    perform public.rf_add_ledger(
      v_rec.user_id,
      v_rec.detached_balance,
      case when v_rec.detached_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,
      'Saldo liquidado al finalizar mano · Mano '||v_hand.id,
      auth.uid()
    );

    update public.rf_domino_hand_players hp
    set detached_balance=0
    where hp.hand_id=v_hand.id
      and hp.user_id=v_rec.user_id;
  end loop;

  update public.rf_domino_hands dh
  set status='settled',
      winner_user_id=p_winner,
      winner_reason=p_reason,
      settled_at=now(),
      turn_user_id=null,
      turn_deadline=null
  where dh.id=v_hand.id;

  insert into public.rf_domino_moves(hand_id,user_id,action,amount)
  values(v_hand.id,p_winner,'WIN',v_prize);

  -- Atrás/Dejar la mano conserva su semántica anterior:
  -- sale al lobby y devuelve saldo al finalizar la mano.
  for v_rec in
    select ds.id
    from public.rf_domino_seats ds
    where ds.table_id=v_hand.table_id
      and (ds.state='leave_after_hand' or (
        ds.table_balance<0 and not exists(
          select 1 from public.dfc_z37_points_matches m
          where m.engine_table_id=v_hand.table_id and m.state in ('playing','settled')
            and exists(select 1 from public.dfc_z37_points_participants p
              where p.match_id=m.id and p.user_id=ds.user_id)
        )
      ))
  loop
    perform public.rf_domino_return_seat_v11(
      v_rec.id,
      'Salida después de mano de dominó'
    );
  end loop;
end
$function$
;
REVOKE EXECUTE ON FUNCTION public.rf_domino_settle_v11(bigint,uuid,text), public.rf_domino_return_seat_v11(uuid,text), public.dfc_z16_table_diamond_close(uuid), public.dfc_z16_table_diamond_seat_trigger() FROM PUBLIC;


DO $exact_flow$
DECLARE v_h bigint; w uuid; l uuid;
BEGIN
 SELECT id,turn_user_id INTO STRICT v_h,w FROM public.rf_domino_hands WHERE table_id=7002 AND status='playing';
 SELECT user_id INTO STRICT l FROM public.rf_domino_hand_players WHERE hand_id=v_h AND user_id<>w;
 -- Same established high water as settlement fixture; new level progression is outside this custody scenario.
 UPDATE public.dfc_diamond_wallet_z9 SET high_water=100 WHERE user_id IN(w,l);
 UPDATE dfc_private.fixture_dual_gate SET enabled=true;
 -- Current candidate's documented manual reserve hook; not yet called by production start.
 PERFORM dfc_private.fixture_dual_reserve(v_h,1,0.333);
 -- Fix legal hands for a deterministic real opening, forced pass and game-ending play.
 UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=w THEN '[[6,6],[5,6]]'::jsonb
 ELSE '[[1,2],[2,3]]'::jsonb END WHERE hand_id=v_h;
 PERFORM public.rf_domino_play_internal_v11(v_h,w,0,'right',false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,l,false);
 PERFORM public.rf_domino_pass_internal_v11(v_h,l,false);
 IF (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='PASS' AND amount=0.450)<>1
 OR (SELECT table_balance FROM public.rf_domino_seats WHERE table_id=7002 AND user_id=l)<>2.600
 OR (SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE table_id=7002 AND user_id=l)<>5.600
 THEN RAISE EXCEPTION 'exact admitted pass failed'; END IF;
 UPDATE public.rf_domino_seats SET state='leave_after_hand' WHERE table_id=7002;
 PERFORM public.rf_domino_play_internal_v11(v_h,w,0,'right',false);
 PERFORM public.rf_domino_settle_v11(v_h,w,'FIXTURE_REPLAY');
 IF NOT EXISTS(SELECT FROM public.rf_domino_hands WHERE id=v_h AND status='settled' AND winner_user_id=w)
 OR (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=v_h AND action='WIN')<>1
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id IN(7001,7002))
 OR EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id IN(7001,7002))
 OR (SELECT balance FROM public.rf_profiles WHERE id=w)<>15.600
 OR (SELECT balance FROM public.rf_profiles WHERE id=l)<>14.400
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w)<>25.187
 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l)<>18.500
 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>0.333
 THEN RAISE EXCEPTION 'exact admitted settlement/return mismatch: FC %, %; diamonds %, %',
 (SELECT balance FROM public.rf_profiles WHERE id=w),(SELECT balance FROM public.rf_profiles WHERE id=l),
 (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=w),(SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=l); END IF;
 UPDATE dfc_private.fixture_dual_gate SET enabled=false;
END $exact_flow$;
