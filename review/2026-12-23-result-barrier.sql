-- REVIEW ONLY: one authoritative result barrier for every physical table and
-- tournament move. Legacy/absent clients retain a bounded fallback, not a new charge.
BEGIN;
CREATE TABLE dfc_private.domino_result_ack_candidate(
 hand_id bigint NOT NULL REFERENCES public.rf_domino_hands(id),
 user_id uuid NOT NULL,
 seen_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(hand_id,user_id),
 FOREIGN KEY(hand_id,user_id) REFERENCES public.rf_domino_hand_players(hand_id,user_id)
);
ALTER TABLE dfc_private.domino_result_ack_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.domino_result_ack_candidate FROM PUBLIC,anon,authenticated;

-- Determine only real human viewers in the just-settled hand. Bots, auto-mode,
-- spectators and deliberately absent seats must not hold the table hostage.
CREATE FUNCTION dfc_private.domino_result_viewers_candidate(h bigint,at_time timestamptz)
 RETURNS TABLE(user_id uuid) LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT hp.user_id FROM public.rf_domino_hand_players hp
 JOIN public.rf_domino_hands hand ON hand.id=hp.hand_id
 JOIN public.rf_domino_seats s ON s.table_id=hand.table_id AND s.user_id=hp.user_id AND s.state='active'
 WHERE hp.hand_id=h
 AND (s.last_seen_at IS NULL OR s.last_seen_at>=at_time-interval '30 seconds')
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=hp.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=hp.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z11_seat_control a WHERE a.table_id=hand.table_id AND a.user_id=hp.user_id AND a.auto_mode);
$$;
CREATE FUNCTION dfc_private.domino_result_waiting_candidate(h bigint,at_time timestamptz)
 RETURNS boolean LANGUAGE plpgsql STABLE SET search_path='' AS $$
DECLARE hand public.rf_domino_hands%rowtype; deadline interval; total int; pending int;
BEGIN
 SELECT * INTO hand FROM public.rf_domino_hands WHERE id=h;
 IF NOT FOUND OR hand.status<>'settled' THEN RETURN false; END IF;
 IF hand.settled_at IS NULL OR at_time IS NULL THEN RETURN true;END IF;
 deadline:=CASE WHEN coalesce(hand.winner_reason,'') ILIKE '%TRANQUE%' OR
  EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=hand.table_id)
  THEN interval '30 seconds' ELSE interval '25 seconds' END;
 IF at_time>=hand.settled_at+deadline THEN RETURN false;END IF;
 -- Minimum presentation window, even if a modified client sends an early acknowledgement.
 IF at_time<hand.settled_at+interval '8 seconds' THEN RETURN true;END IF;
 SELECT count(*),count(*) FILTER(WHERE a.user_id IS NULL) INTO total,pending
 FROM dfc_private.domino_result_viewers_candidate(h,at_time) v
 LEFT JOIN dfc_private.domino_result_ack_candidate a ON a.hand_id=h AND a.user_id=v.user_id;
 IF total=0 THEN RETURN at_time<hand.settled_at+interval '18 seconds';END IF;
 RETURN pending>0;
END $$;
REVOKE ALL ON FUNCTION dfc_private.domino_result_viewers_candidate(bigint,timestamptz),
 dfc_private.domino_result_waiting_candidate(bigint,timestamptz) FROM PUBLIC,anon,authenticated;

-- Existing client contract: authenticate, accept only a current settled hand
-- and its active participant, store once, request dealer only after all viewers finish.
CREATE FUNCTION public.dfc_acknowledge_domino_result(p_table_id bigint,p_hand_id bigint)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg smallint; hand public.rf_domino_hands%rowtype; ev uuid;
BEGIN
 IF uid IS NULL OR p_table_id IS NULL OR p_hand_id IS NULL THEN RETURN false;END IF;
 SELECT config_id INTO cfg FROM public.rf_domino_tables WHERE id=p_table_id;
 IF NOT FOUND THEN RETURN false;END IF;
 IF NOT pg_try_advisory_xact_lock(1242990000::bigint+cfg) OR NOT pg_try_advisory_xact_lock(1242900000::bigint+p_table_id) THEN RETURN false;END IF;
 SELECT * INTO hand FROM public.rf_domino_hands WHERE id=p_hand_id AND table_id=p_table_id AND status='settled';
 IF NOT FOUND OR hand.settled_at IS NULL OR clock_timestamp()<hand.settled_at+interval '8 seconds'
 OR p_hand_id IS DISTINCT FROM (SELECT max(id) FROM public.rf_domino_hands WHERE table_id=p_table_id)
 OR NOT EXISTS(SELECT 1 FROM dfc_private.domino_result_viewers_candidate(p_hand_id,clock_timestamp()) v WHERE v.user_id=uid)
 THEN RETURN false;END IF;
 INSERT INTO dfc_private.domino_result_ack_candidate(hand_id,user_id) VALUES(p_hand_id,uid) ON CONFLICT DO NOTHING;
 IF NOT dfc_private.domino_result_waiting_candidate(p_hand_id,clock_timestamp()) THEN
  BEGIN
   SELECT t.tournament_id INTO ev FROM public.dfc_z39_tournament_tables t JOIN dfc_private.tournament_finals f ON f.tournament_id=t.tournament_id
   WHERE t.engine_table_id=p_table_id AND f.hand_id=p_hand_id;
   IF FOUND THEN PERFORM dfc_private.advance_tournament_final(ev);
   ELSE PERFORM public.rf_domino_try_start_v189(p_table_id);END IF;
  EXCEPTION WHEN others THEN RAISE WARNING 'Reintento de barajeo tras importe % [%]',p_table_id,SQLSTATE;
  END;
 END IF;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION public.dfc_acknowledge_domino_result(bigint,bigint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_acknowledge_domino_result(bigint,bigint) TO authenticated;
CREATE OR REPLACE FUNCTION public.rf_domino_try_start_v189(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_cfg public.rf_domino_configs;
  v_config_id smallint;
  v_rec record;
  v_count integer:=0;
  v_hand_id bigint;
  v_existing_hand bigint;
  v_deck jsonb;
  v_player_count integer:=0;
  v_offset integer:=0;
  v_j integer;
  v_hand_tiles jsonb;
  v_stake numeric(18,3):=0;
  v_commission numeric(18,3):=0;
  v_start_user uuid;
  v_best_double integer:=-1;
  v_best_sum integer:=-1;
  v_tile jsonb;
  v_a integer;
  v_b integer;
  v_debited integer:=0;
  v_players_dealt integer:=0;
  v_tiles_dealt integer:=0;
  v_unique_tiles integer:=0;
  v_points_mode boolean:=false;
  v_existing_match public.rf_domino_012n_matches%rowtype;
  v_roster jsonb;
  v_match_target integer;
  v_match_capicua integer;
  v_match_round integer;
  v_entry_stake numeric(18,3);
  v_is_visible boolean;
  v_table_commission_pct numeric(7,3);
  v_points_seats_target integer:=4;
  v_new_match_id bigint;
  v_escrow_count integer:=0;
  v_new_roster jsonb:='[]'::jsonb;
  v_new_count integer:=0;
  v_old_count integer:=0;
  v_auto_row record;
  v_z37_match_id uuid;
  v_z37_players integer;
begin
  IF auth.uid() IS NULL AND session_user <> 'postgres' THEN RAISE EXCEPTION 'Debes iniciar sesión'; END IF;
  if p_table_id is null then
    return jsonb_build_object(
      'ok',false,'started',false,'status','invalid_table','error','Mesa inválida'
    );
  end if;

  select dt.config_id
  into v_config_id
  from public.rf_domino_tables dt
  where dt.id=p_table_id;

  if v_config_id is null then
    return jsonb_build_object(
      'ok',false,'started',false,'status','table_not_found','error','La mesa no existe'
    );
  end if;

  perform pg_advisory_xact_lock(1242990000::bigint+v_config_id::bigint);
  perform pg_advisory_xact_lock(1242900000::bigint+p_table_id);

  if exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state in ('settled','cancelled')) then
    return jsonb_build_object('ok',true,'started',false,'status','points_target_reached');
  end if;

  select h.id
  into v_existing_hand
  from public.rf_domino_hands h
  where h.table_id=p_table_id
    and h.status in ('shuffling','playing')
  order by h.id desc
  limit 1;

  if v_existing_hand is not null then
    return jsonb_build_object(
      'ok',true,'started',false,'status','already_live','hand_id',v_existing_hand
    );
  end if;

  if not dfc_private.solo_allowed(p_table_id)
  and not exists(select 1 from public.dfc_z37_points_matches where engine_table_id=p_table_id and state='playing')
  and not exists(select 1 from public.rf_domino_012n_matches where table_id=p_table_id and finished_at is null)
  and exists(select 1 from public.rf_domino_seats s join public.rf_domino_bot_instances_v18 b on b.user_id=s.user_id where s.table_id=p_table_id)
  and not exists(select 1 from public.rf_domino_seats s where s.table_id=p_table_id and s.state='active' and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id))
  then return jsonb_build_object('ok',true,'started',false,'status','waiting_for_human'); end if;
  if dfc_private.tournament_merge_pending(p_table_id) then
    return jsonb_build_object('ok',true,'started',false,'status','tournament_reorganizing');
  end if;

  -- 0.12F: dar a todos los teléfonos tiempo de ver la última ficha,
  -- la celebración y la llegada visual de monedas al saldo.
  if exists (
    select 1 from public.rf_domino_hands last_hand
    where last_hand.table_id=p_table_id and last_hand.status='settled'
      and last_hand.id=(select max(h.id) from public.rf_domino_hands h where h.table_id=p_table_id and h.status='settled')
      and not exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id
        and m.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' and m.state='playing' and last_hand.settled_at<m.created_at)
      and (
        (not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state='playing')
         and dfc_private.domino_result_waiting_candidate(last_hand.id,clock_timestamp()))
        or (last_hand.settled_at > clock_timestamp()-interval '25 seconds' and exists(
          select 1 from public.dfc_z37_points_matches m
          join public.dfc_z37_points_events e on e.match_id=m.id and e.engine_hand_id=last_hand.id
          where m.engine_table_id=p_table_id and m.state='playing' and not exists(
            select 1 from dfc_private.points_panel_closures c where c.match_id=m.id
              and c.hand_id=last_hand.id and c.phase='hand' and c.completed_at is not null)))
      )
  ) then
    return jsonb_build_object('ok',true,'started',false,'status','celebration_pending');
  end if;

  if exists (select 1 from public.dfc_z39_tournament_tables where engine_table_id = p_table_id) then
    return dfc_private.start_tournament_hand(p_table_id);
  end if;

  -- Do not start another normal hand for a player with a confirmed tournament entry.
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table_id AND state='playing')
    AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012n_matches WHERE table_id=p_table_id AND status='active') THEN
    FOR v_rec IN SELECT ds.user_id FROM public.rf_domino_seats ds WHERE ds.table_id=p_table_id AND EXISTS (SELECT 1 FROM public.dfc_z37_tournament_players tp JOIN public.dfc_z37_tournaments te ON te.id=tp.tournament_id WHERE tp.user_id=ds.user_id AND tp.status='registered' AND tp.entry_confirmed_at IS NOT NULL AND tp.signup_cancelled_at IS NULL AND te.state IN ('open','locked','running')) LOOP
      IF NOT dfc_private.release_tournament_previous_seat(v_rec.user_id) THEN
        RETURN jsonb_build_object('ok',true,'started',false,'status','tournament_transfer_pending');
      END IF;
    END LOOP;
  END IF;
  begin
    select dc.*
    into v_cfg
    from public.rf_domino_tables dt
    join public.rf_domino_configs dc on dc.id=dt.config_id
    where dt.id=p_table_id;

    if not found or (not v_cfg.active and not exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state='playing')) then
      return jsonb_build_object(
        'ok',false,'started',false,'status','config_unavailable',
        'error','Configuración de Dominó no disponible'
      );
    end if;

    BEGIN
      PERFORM dfc_private.points_activate_spectator_seats(p_table_id);
    EXCEPTION WHEN SQLSTATE 'DF006' THEN
      RETURN jsonb_build_object('ok',true,'started',false,'status','celebration_pending');
    END;
    SELECT m.id,m.players INTO v_z37_match_id,v_z37_players
    FROM public.dfc_z37_points_matches m
    WHERE m.engine_table_id=p_table_id AND m.state='playing'
    ORDER BY m.created_at DESC LIMIT 1;

    -- 0.12O: la modalidad pertenece al ID físico de mesa, nunca a toda la categoría.
    SELECT (coalesce(m.game_mode,'normal')='points'),
      coalesce(m.points_target,100),coalesce(m.capicua_bonus,30),
      coalesce(m.pass_round_bonus,20)
      INTO v_points_mode,v_match_target,v_match_capicua,v_match_round
    FROM public.rf_domino_tables t
      LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
    WHERE t.id=p_table_id;
    IF v_points_mode THEN
      SELECT coalesce(points_seats_target,4) INTO v_points_seats_target
      FROM public.rf_domino_012o_table_modes WHERE table_id=p_table_id;
      SELECT * INTO v_existing_match FROM public.rf_domino_012n_matches
      WHERE table_id=p_table_id AND status='active' FOR UPDATE;
    END IF;
    -- 0.12P: un aporte fijo POR PARTIDA de puntos, no por mano.
    SELECT coalesce(m.is_visible,true),greatest(v_cfg.min_entry,coalesce(m.entry_stake,v_cfg.hand_stake)),m.commission_pct
      INTO v_is_visible,v_entry_stake,v_table_commission_pct
    FROM public.rf_domino_012o_table_modes m WHERE m.table_id=p_table_id;
    IF coalesce(v_is_visible,true)=false AND (NOT v_points_mode OR v_existing_match.id IS NULL) THEN
      RETURN jsonb_build_object('ok',true,'started',false,'status','table_hidden');
    END IF;
    IF v_points_mode THEN
      v_cfg.hand_stake:=coalesce(v_entry_stake,greatest(v_cfg.min_entry,v_cfg.hand_stake));
      v_cfg.min_continue_balance:=v_cfg.hand_stake;
    END IF;

    IF v_z37_match_id IS NOT NULL THEN
      UPDATE public.rf_domino_seats ds
      SET is_ready=(ds.state='active' AND EXISTS (
        SELECT 1 FROM public.dfc_z37_points_participants p
        WHERE p.match_id=v_z37_match_id AND p.user_id=ds.user_id AND p.charged))
      WHERE ds.table_id=p_table_id;
      SELECT count(*) INTO v_count FROM public.rf_domino_seats ds
      WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready;
      IF v_count<>v_z37_players THEN
        RETURN jsonb_build_object('ok',true,'started',false,'status','waiting_ready','ready_players',v_count);
      END IF;
    ELSE
    -- 1.9.9: antes de cobrar/repartir, conservar un asiento libre para la próxima persona.
    -- Si una mano está en curso el reconciliador NO mueve ningún asiento.
    IF NOT v_points_mode THEN
      perform public.rf_domino_bot_reconcile_idle_v199(p_table_id);
    END IF;

    -- 0.12Z: rearmar el aporte de una NUEVA partida por puntos de modo
    -- ATÓMICO y solo desde saldo ya transferido a la mesa, nunca del principal.
    -- El clic original «Sentarme» consiente esta continuidad; no repetir comisión.
    IF v_points_mode AND v_existing_match.id IS NULL THEN
      FOR v_auto_row IN
       SELECT ds.id AS seat_id,ds.user_id,e.amount
       FROM public.rf_domino_seats ds
       JOIN public.rf_domino_012r_escrow e ON e.table_id=ds.table_id AND e.user_id=ds.user_id
       JOIN public.rf_domino_012z_auto_consent a ON a.table_id=ds.table_id AND a.user_id=ds.user_id
       WHERE ds.table_id=p_table_id AND ds.state='active' AND e.status IN('paid','refunded')
         AND ds.table_balance>=e.amount AND e.amount>0
       ORDER BY ds.seat_no FOR UPDATE OF ds,e
      LOOP
       UPDATE public.rf_domino_seats ds
         SET table_balance=table_balance-v_auto_row.amount,is_ready=true
         WHERE ds.id=v_auto_row.seat_id AND ds.table_balance>=v_auto_row.amount;
       IF NOT FOUND THEN RAISE EXCEPTION 'Reserva automática concurrente: reintentar'; END IF;
       UPDATE public.rf_domino_012r_escrow e SET status='reserved',match_id=NULL,updated_at=now()
        WHERE e.table_id=p_table_id AND e.user_id=v_auto_row.user_id AND e.status IN('paid','refunded');
       IF NOT FOUND THEN RAISE EXCEPTION 'El aporte ya fue reservado en otra operación';END IF;
      END LOOP;
    END IF;
    -- 0.12Z: la segunda confirmación fue eliminada; preparar asientos aptos.
    IF v_points_mode THEN
      UPDATE public.rf_domino_seats ds SET is_ready=true
      WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready=false
       AND EXISTS(SELECT 1 FROM public.rf_domino_012r_escrow e
        WHERE e.table_id=p_table_id AND e.user_id=ds.user_id AND
         ((v_existing_match.id IS NULL AND e.status='reserved') OR
          (v_existing_match.id IS NOT NULL AND
           ((e.status='committed' AND e.match_id=v_existing_match.id) OR e.status='reserved'))));
    ELSE
      UPDATE public.rf_domino_seats ds SET is_ready=true
       WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready=false
        AND ds.table_balance>=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake);
    END IF;

    -- 0.12J: No expulsar al jugador con saldo bajo. Mantener su asiento,
    -- pausar su confirmación y ofrecer la transferencia personal→mesa.
    -- Los jugadores con saldo suficiente sí pueden iniciar la siguiente mano.
    IF NOT v_points_mode THEN
    update public.rf_domino_seats ds set is_ready=false
      where ds.table_id=p_table_id and ds.state='active'
        and ds.table_balance<greatest(v_cfg.min_continue_balance,v_cfg.hand_stake)
        and ds.is_ready is distinct from false;
    END IF;
    -- Los asientos ya abandonados siguen las reglas originales de salida.
    for v_rec in
      select ds.id from public.rf_domino_seats ds
      where ds.table_id=p_table_id and ds.state<>'active' for update
    loop
      perform public.rf_domino_return_seat_v11(v_rec.id,'Salida antes de nueva mano');
    end loop;

    select count(*)
    into v_count
    from public.rf_domino_seats ds
    where ds.table_id=p_table_id
      and ds.state='active'
      and ds.is_ready=true
      and ((v_points_mode AND EXISTS(
          SELECT 1 FROM public.rf_domino_012r_escrow e
          WHERE e.table_id=ds.table_id AND e.user_id=ds.user_id
          AND ((v_existing_match.id IS NULL AND e.status='reserved') OR
               (v_existing_match.id IS NOT NULL AND ((e.status='committed' AND e.match_id=v_existing_match.id) OR e.status='reserved')))
       )) OR
           (NOT v_points_mode AND ds.table_balance>=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake)));

    if v_count<2 then
      return jsonb_build_object(
        'ok',true,'started',false,'status','waiting_ready','ready_players',v_count
      );
    end if;

    if v_count>4 then
      raise exception 'Cantidad inválida de jugadores confirmados: %',v_count;
    end if;

    -- Se permiten 2,3 o 4 jugadores según el cupo máximo de la mesa.
    IF v_points_mode AND v_count>v_points_seats_target THEN
      RAISE EXCEPTION 'Superado cupo de mesa por puntos';END IF;
    IF v_points_mode AND v_existing_match.id IS NOT NULL THEN
      -- Los participantes originales mantienen sus puntos y participaciones;
      -- los nuevos aparecen SOLO desde este siguiente reparto.
      SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',ds.user_id,'seat_no',ds.seat_no)
        ORDER BY ds.seat_no),'[]'::jsonb),count(*)
        INTO v_new_roster,v_new_count
      FROM public.rf_domino_seats ds
      JOIN public.rf_domino_012r_escrow e ON e.table_id=ds.table_id AND e.user_id=ds.user_id
      WHERE ds.table_id=p_table_id AND ds.state='active' AND ds.is_ready=true
        AND e.status='reserved';
      v_old_count:=jsonb_array_length(v_existing_match.roster);
      IF v_old_count+v_new_count>v_points_seats_target THEN
        RETURN jsonb_build_object('ok',true,'started',false,'status','points_capacity_reached');END IF;
      -- Deben mantenerse en la mesa 2 participantes aptos como mínimo.
    END IF;
    v_player_count:=v_count;
    v_stake:=CASE WHEN v_points_mode AND v_existing_match.id IS NOT NULL
       THEN coalesce((SELECT sum(e.amount) FROM public.rf_domino_012r_escrow e
           WHERE e.table_id=p_table_id AND e.status='reserved'
             AND EXISTS(SELECT 1 FROM public.rf_domino_seats ds WHERE ds.table_id=e.table_id
               AND ds.user_id=e.user_id AND ds.state='active' AND ds.is_ready=true)),0)
       ELSE round(v_cfg.hand_stake*v_count,3) END;
    IF v_points_mode AND v_existing_match.id IS NULL THEN
      SELECT count(*),coalesce(sum(e.amount),0) INTO v_escrow_count,v_stake
      FROM public.rf_domino_012r_escrow e
      JOIN public.rf_domino_seats ds ON ds.table_id=e.table_id AND ds.user_id=e.user_id
      WHERE e.table_id=p_table_id AND e.status='reserved'
       AND ds.state='active' AND ds.is_ready=true;
      IF v_escrow_count<>v_count THEN RAISE EXCEPTION 'Faltan aportes reservados'; END IF;
    END IF;
    v_commission:=round(v_stake*coalesce(v_table_commission_pct,v_cfg.commission_pct)/100,3);

    IF NOT v_points_mode THEN
    update public.rf_domino_seats ds
    set table_balance=ds.table_balance-v_cfg.hand_stake
    where ds.table_id=p_table_id
      and ds.state='active'
      and ds.is_ready=true
      and ds.table_balance>=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake);

    get diagnostics v_debited = row_count;

    if v_debited<>v_count then
      raise exception 'No se pudo reservar la apuesta de todos los jugadores (%/%).',
        v_debited,v_count;
    end if;

    END IF;

    END IF;

    insert into public.rf_domino_hands(
      table_id,status,pot,commission,play_starts_at
    )
    values(
      p_table_id,'shuffling',v_stake,v_commission,
      now()+interval '14 seconds'
    )
    returning id into v_hand_id;

    -- Stage 1: persist the roster but NOT any actual tile. No user owns a tile during shuffle.
    insert into public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles)
    select v_hand_id,ds.user_id,ds.seat_no,'[]'::jsonb
    from public.rf_domino_seats ds
    where ds.table_id=p_table_id and ds.state='active' and ds.is_ready=true
    order by ds.seat_no;
    IF v_z37_match_id IS NULL AND v_points_mode AND v_existing_match.id IS NULL THEN
      SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',hp.user_id,'seat_no',hp.seat_no)
        ORDER BY hp.seat_no),'[]'::jsonb) INTO v_roster
      FROM public.rf_domino_hand_players hp WHERE hp.hand_id=v_hand_id;
      INSERT INTO public.rf_domino_012n_matches(table_id,config_id,roster,target,
        capicua_bonus,pass_round_bonus,stake_pot,commission)
      VALUES(p_table_id,v_config_id,v_roster,v_match_target,
        v_match_capicua,v_match_round,v_stake,v_commission) RETURNING id INTO v_new_match_id;
      UPDATE public.rf_domino_012r_escrow e SET status='committed',match_id=v_new_match_id,updated_at=now()
      FROM public.rf_domino_hand_players hp
      WHERE hp.hand_id=v_hand_id AND e.table_id=p_table_id AND e.user_id=hp.user_id AND e.status='reserved';
      GET DIAGNOSTICS v_debited=ROW_COUNT;
      IF v_debited<>v_count THEN RAISE EXCEPTION 'No se confirmó el bote completo'; END IF;
    END IF;
    IF v_points_mode AND v_existing_match.id IS NOT NULL AND v_new_count>0 THEN
       IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_new_roster) j
         WHERE EXISTS(SELECT 1 FROM jsonb_array_elements(v_existing_match.roster) prior
         WHERE (j->>'user_id')=prior->>'user_id' OR (j->>'seat_no')=prior->>'seat_no'))
       THEN RAISE EXCEPTION 'Jugador o asiento duplicado en la partida por puntos';END IF;
       UPDATE public.rf_domino_012n_matches m
        SET roster=m.roster||v_new_roster,stake_pot=m.stake_pot+v_stake,
            commission=m.commission+v_commission
        WHERE m.id=v_existing_match.id AND m.status='active';
       UPDATE public.rf_domino_012r_escrow e SET status='committed',
         match_id=v_existing_match.id,updated_at=now()
       FROM public.rf_domino_hand_players hp WHERE hp.hand_id=v_hand_id
         AND e.table_id=p_table_id AND e.user_id=hp.user_id AND e.status='reserved';
       GET DIAGNOSTICS v_debited=ROW_COUNT;
       IF v_debited<>v_new_count THEN RAISE EXCEPTION 'Aporte nuevo no comprometido';END IF;
    END IF;
    v_players_dealt:=0;v_tiles_dealt:=0;v_unique_tiles:=0;
    -- Stage 2 is triggered by rf_domino_finish_shuffle_v012d, only after 7 real seconds.
    if v_commission>0 then
      perform public.rf_domino_credit_admin_v11(
        v_commission,
        'DOMINO_COMISION',
        'Comisión de mano · Mesa '||p_table_id||' · Mano '||v_hand_id,
        null
      );
    end if;

    return jsonb_build_object(
      'ok',true,
      'started',true,
      'status','started',
      'hand_id',v_hand_id,
      'ready_players',v_count,
      'players_dealt',v_players_dealt,
      'tiles_dealt',v_tiles_dealt,
      'unique_tiles',v_unique_tiles
    );

  exception when others then
    return jsonb_build_object(
      'ok',false,
      'started',false,
      'status','start_error',
      'error',sqlerrm,
      'sqlstate',sqlstate,
      'table_id',p_table_id
    );
  end;
end
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.finish_tournament_table_round(p_table bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_table public.dfc_z39_tournament_tables%rowtype;
  v_event public.dfc_z37_tournaments%rowtype;
  v_hand bigint;
  v_settled_at timestamptz;
  v_now timestamptz;
  v_player record;
  v_next_order bigint;
  v_reason text;
  v_waiting boolean := false;
begin
  select * into v_table from public.dfc_z39_tournament_tables where engine_table_id = p_table;
  if not found then return false; end if;
  if exists(select 1 from dfc_private.tournament_finals where tournament_id=v_table.tournament_id) then return true; end if;

  if not pg_try_advisory_xact_lock(1241000000::bigint + p_table)
     or not pg_try_advisory_xact_lock(1242900000::bigint + p_table) then
    raise lock_not_available;
  end if;
  if exists (select 1 from public.rf_domino_hands where table_id = p_table and status in ('shuffling', 'playing')) then
    return false;
  end if;

  select id, settled_at into v_hand, v_settled_at from public.rf_domino_hands
   where table_id = p_table and status = 'settled' order by id desc limit 1;


  select * into v_event from public.dfc_z37_tournaments
   where id = v_table.tournament_id and state = 'running' for update skip locked;
  if not found then
    raise lock_not_available;
  end if;
  v_now := clock_timestamp();
  if v_hand is not null and (dfc_private.domino_result_waiting_candidate(v_hand,v_now)) then return true; end if;

  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and (not coalesce(s.state='active',false) or (s.state='active' and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-dfc_private.tournament_next_hand_fee(p_table)< 0))
    order by p.diamonds_remaining,hp.seat_no,p.registered_at,p.user_id
    for update of p
  loop
    if v_player.has_active_seat and v_player.rebuys_used < v_event.rebuy_max and v_event.rebuy_diamonds > 0 then
      if v_player.status = 'playing' then
        update public.dfc_z37_tournament_players set status='rebuy_window',rebuy_deadline=v_now + interval '30 seconds'
         where tournament_id=v_event.id and user_id=v_player.user_id;
        v_waiting := true;
        continue;
      elsif v_player.rebuy_deadline > v_now then
        v_waiting := true;
        continue;
      end if;
    end if;

    v_reason := case
      when not v_player.has_active_seat then 'seat_released'
      when v_player.rebuys_used >= v_event.rebuy_max or v_event.rebuy_diamonds <= 0 then 'rebuy_unavailable'
      else 'rebuy_expired' end;
    select coalesce(max(elimination_order),0)+1 into v_next_order
    from public.dfc_z37_tournament_players where tournament_id=v_event.id;
    update public.dfc_z37_tournament_players set status='eliminated', eliminated_at=v_now,
      elimination_order=v_next_order,rebuy_deadline=null
     where tournament_id=v_event.id and user_id=v_player.user_id;
    insert into public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,metadata)
    values(v_event.id,v_player.user_id,md5('DFC-Z39-ELIMINATION:'||v_event.id||':'||v_player.user_id)::uuid,
      'diamond_elimination',jsonb_build_object('hand_id',v_hand,'balance',v_player.diamonds_remaining,
        'order',v_next_order,
        'required_diamonds',case when v_reason in ('rebuy_expired','rebuy_unavailable') then
          greatest(v_event.diamond_minimum,dfc_private.tournament_next_hand_fee(p_table)) end,
        'next_hand_fee',case when v_player.has_active_seat then dfc_private.tournament_next_hand_fee(p_table) end,
        'level',case when v_event.hand_fee_start=0 then 1 else
          1+least(greatest(0,(v_event.hand_fee_cap-v_event.hand_fee_start+v_event.hand_fee_step-1)/v_event.hand_fee_step),
          greatest(0, ((select count(*) from public.rf_domino_hands h where h.table_id=p_table and h.status='settled')-
          case when v_player.seat_no is not null and v_hand is not null then 1 else 0 end))/v_event.hand_fee_every) end,'reason',v_reason));

    update public.dfc_z37_tournament_funds set diamond_elimination_reserve=diamond_elimination_reserve+v_player.diamonds_remaining,updated_at=now() where tournament_id=v_event.id;
    if not found then raise exception 'Faltan fondos del torneo'; end if;
    if v_player.seat_id is not null then
      perform public.rf_domino_return_seat_v11(v_player.seat_id,'Eliminación del torneo por saldo');
      if exists(select 1 from public.rf_domino_seats where id=v_player.seat_id) then
        raise exception 'No se pudo liberar el asiento del jugador eliminado';
      end if;
    end if;
  end loop;

  update public.dfc_z39_tournament_tables set last_balance_hand_id=v_hand
   where id=v_table.id and last_balance_hand_id is distinct from v_hand;
  return v_waiting or dfc_private.tournament_merge_pending(p_table) or
    (select count(*) from public.dfc_z37_tournament_players where tournament_id=v_event.id
      and status in ('playing','rebuy_window','registered') and entry_confirmed_at is not null and signup_cancelled_at is null)<=1;
exception when lock_not_available then
  return true;
end;
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.consolidate_tournament_tables(p_tournament uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_tables bigint[];
  v_table bigint;
  v_moves jsonb;
  v_count integer;
begin
  if not pg_try_advisory_xact_lock(1242990000::bigint+30000) then return false; end if;
  perform 1 from public.dfc_z37_tournaments where id=p_tournament and state='running' for update skip locked;
  if not found then return false; end if;
  select array_agg(engine_id order by engine_id) into v_tables from (
    select from_engine as engine_id from dfc_private.plan_tournament_seat_moves(p_tournament)
    union
    select to_engine from dfc_private.plan_tournament_seat_moves(p_tournament)
  ) tables;
  if v_tables is null then return false; end if;

  foreach v_table in array v_tables loop
    if not pg_try_advisory_xact_lock(1241000000::bigint+v_table)
       or not pg_try_advisory_xact_lock(1242900000::bigint+v_table) then raise lock_not_available; end if;
  end loop;
  if exists(select 1 from public.rf_domino_hands h where h.table_id=any(v_tables) and (
       h.status in ('playing','shuffling') or (h.status='settled' and h.id=(select max(x.id) from public.rf_domino_hands x where x.table_id=h.table_id and x.status='settled') and dfc_private.domino_result_waiting_candidate(h.id,clock_timestamp()))
     )) or exists (
       select 1 from public.dfc_z39_tournament_tables t
       cross join lateral (select id from public.rf_domino_hands h where h.table_id=t.engine_table_id and h.status='settled'
         order by id desc limit 1) last_hand
       where t.engine_table_id=any(v_tables) and t.last_balance_hand_id is distinct from last_hand.id
     ) then return false; end if;

  select jsonb_agg(to_jsonb(plan)) into v_moves from dfc_private.plan_tournament_seat_moves(p_tournament) plan;
  if v_moves is null or exists (
    select 1 from jsonb_to_recordset(v_moves) m(from_engine bigint,to_engine bigint)
    where m.from_engine<>all(v_tables) or m.to_engine<>all(v_tables)
  ) then return false; end if;
  update public.dfc_z37_tournament_players p set seat_table_id=m.to_table
  from jsonb_to_recordset(v_moves) m(player_id uuid,to_table uuid)
  where p.tournament_id=p_tournament and p.user_id=m.player_id;
  update public.rf_domino_seats s set table_id=m.to_engine,seat_no=m.to_seat,is_ready=true
  from jsonb_to_recordset(v_moves) m(seat_id uuid,from_engine bigint,to_engine bigint,to_seat integer)
  where s.id=m.seat_id and s.table_id=m.from_engine and s.state='active';
  get diagnostics v_count = row_count;
  if v_count<>jsonb_array_length(v_moves) then raise exception 'Cambió el cupo durante el traslado del torneo'; end if;
  return v_count>0;
exception when lock_not_available then
  return false;
end;
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.move_tournament_engine_seats(p_tournament uuid, p_destination uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_destination bigint;
  v_engine_tables bigint[];
  v_config smallint;
  v_table bigint;
  v_expected integer;
  v_moved integer;
begin
  select engine_table_id into v_destination
  from public.dfc_z39_tournament_tables
  where tournament_id = p_tournament and id = p_destination;
  if v_destination is null or not dfc_private.tournament_merge_pending(v_destination) then return false; end if;

  select array_agg(w.engine_table_id order by w.engine_table_id) into v_engine_tables
  from public.dfc_z39_tournament_tables w
  where w.tournament_id = p_tournament and w.engine_table_id is not null;
  for v_config in
    select distinct config_id from public.rf_domino_tables where id = any(v_engine_tables) order by config_id
  loop
    if not pg_try_advisory_xact_lock(1242990000::bigint + v_config) then
      raise lock_not_available;
    end if;
  end loop;
  foreach v_table in array v_engine_tables loop
    if not pg_try_advisory_xact_lock(1241000000::bigint + v_table)
       or not pg_try_advisory_xact_lock(1242900000::bigint + v_table) then
      raise lock_not_available;
    end if;
  end loop;
  if exists (
    select 1 from public.rf_domino_hands h
    where h.table_id = any(v_engine_tables) and (
      h.status in ('shuffling', 'playing') or
      (h.status = 'settled' and h.id=(select max(x.id) from public.rf_domino_hands x where x.table_id=h.table_id and x.status='settled') and dfc_private.domino_result_waiting_candidate(h.id,clock_timestamp()))
    )
  ) then return false; end if;

  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    cross join lateral (
      select id from public.rf_domino_hands where table_id=t.engine_table_id and status='settled'
       order by id desc limit 1
    ) last_hand
    where t.tournament_id=p_tournament and t.last_balance_hand_id is distinct from last_hand.id
  ) then return false; end if;

  -- Require one real, active seat for each of the four surviving players
  -- and no other occupied seats on the destination before changing anything.
  if (
    select count(*) from public.dfc_z37_tournament_players p
    join public.dfc_z39_tournament_tables t on t.tournament_id = p.tournament_id and t.id = p.seat_table_id
    join public.rf_domino_seats s on s.table_id = t.engine_table_id and s.user_id = p.user_id
      and s.state = 'active'
    where p.tournament_id = p_tournament and p.signup_cancelled_at is null
      and p.status in ('playing', 'rebuy_window')
  ) <> 4 or (
    select count(*) from public.rf_domino_seats where table_id = any(v_engine_tables)
  ) <> 4 then return false; end if;

  select count(*) into v_expected
  from public.rf_domino_seats
  where table_id = any(v_engine_tables) and table_id <> v_destination;

  with movers as (
    select s.id, row_number() over (order by t.table_no, s.seat_no) as ordinal
    from public.rf_domino_seats s
    join public.dfc_z39_tournament_tables t on t.engine_table_id = s.table_id
    where t.tournament_id = p_tournament and t.id <> p_destination
  ), free_seats as (
    select x.seat_no, row_number() over (order by x.seat_no) as ordinal
    from generate_series(1, 4) x(seat_no)
    where not exists (
      select 1 from public.rf_domino_seats s where s.table_id = v_destination and s.seat_no = x.seat_no
    )
  )
  update public.rf_domino_seats s
     set table_id = v_destination, seat_no = f.seat_no, is_ready = true
    from movers m join free_seats f using (ordinal)
   where s.id = m.id;
  get diagnostics v_moved = row_count;
  if v_moved <> v_expected then raise exception 'Cambió el cupo durante el traslado del torneo'; end if;
  return v_moved > 0;
exception when lock_not_available then
  return false;
end;
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.release_tournament_previous_seat(p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE oldseat public.rf_domino_seats%rowtype; cfg smallint; game public.dfc_z37_points_matches%rowtype;
BEGIN
 SELECT * INTO oldseat FROM public.rf_domino_seats WHERE user_id=p_user;
 IF NOT FOUND THEN RETURN true; END IF;
 -- Never cancel or detach a player from another tournament.
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=oldseat.table_id) THEN RETURN false; END IF;
 SELECT config_id INTO cfg FROM public.rf_domino_tables WHERE id=oldseat.table_id;
 IF cfg IS NULL OR NOT pg_try_advisory_xact_lock(1242990000::bigint+cfg)
 OR NOT pg_try_advisory_xact_lock(1241000000::bigint+oldseat.table_id)
 OR NOT pg_try_advisory_xact_lock(1242900000::bigint+oldseat.table_id)
 OR NOT pg_try_advisory_xact_lock(1243000000::bigint+oldseat.table_id) THEN RETURN false; END IF;
 SELECT * INTO game FROM public.dfc_z37_points_matches WHERE engine_table_id=oldseat.table_id;
 IF FOUND THEN
   IF NOT pg_try_advisory_xact_lock(hashtextextended(game.config_id::text,37)) THEN RETURN false; END IF;
   SELECT * INTO game FROM public.dfc_z37_points_matches WHERE engine_table_id=oldseat.table_id FOR UPDATE;
   IF game.state='playing' THEN RETURN false; END IF;
 END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_012n_matches WHERE table_id=oldseat.table_id AND status='active') THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands WHERE table_id=oldseat.table_id AND status IN ('playing','shuffling')) THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands WHERE table_id=oldseat.table_id AND status='settled'
   AND id=(select max(h.id) from public.rf_domino_hands h where h.table_id=oldseat.table_id and h.status='settled') AND dfc_private.domino_result_waiting_candidate(id,clock_timestamp())) THEN RETURN false; END IF;
 PERFORM 1 FROM public.rf_domino_seats WHERE id=oldseat.id AND user_id=p_user FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user); END IF;
 -- A waiting points match has not started: its normal delete triggers refund contributions.
 IF game.state='waiting' THEN
   DELETE FROM public.dfc_z37_points_participants WHERE match_id=game.id AND user_id=p_user;
 END IF;
 -- The original settled-points payout and wallet triggers execute on departure.
 PERFORM public.rf_domino_return_seat_v11(oldseat.id,'Entrada confirmada al torneo tras finalizar partida');
 RETURN NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user);
END $function$
;

CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_final(p_event uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_final dfc_private.tournament_finals%rowtype;
  v_hand public.rf_domino_hands%rowtype;
  v_table bigint;
  v_seat uuid;
  v_place integer;
  v_balance bigint; v_group bigint;
  v_candidates uuid[];
begin
  if not pg_try_advisory_xact_lock(1242990000::bigint+30000) then return; end if;
  select * into v_event from public.dfc_z37_tournaments
   where id=p_event and state in ('running','settlement_pending') for update skip locked;
  if not found then return; end if;
  if v_event.state='running' and exists(select 1 from public.dfc_z37_tournament_players
    where tournament_id=p_event and status='registered' and entry_confirmed_at is not null and signup_cancelled_at is null) then return; end if;

  for v_table in select engine_table_id from public.dfc_z39_tournament_tables
    where tournament_id=p_event and engine_table_id is not null order by engine_table_id
  loop
    if not pg_try_advisory_xact_lock(1241000000::bigint+v_table)
       or not pg_try_advisory_xact_lock(1242900000::bigint+v_table) then raise lock_not_available; end if;
  end loop;

  if exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_event) then
    if not dfc_private.advance_copa_ranking_candidate(p_event) then return; end if;
    begin
      perform dfc_private.settle_tournament_prizes(p_event);
      for v_seat in select s.id from public.rf_domino_seats s
        join public.dfc_z39_tournament_tables t on t.engine_table_id=s.table_id
        where t.tournament_id=p_event order by s.id
      loop
        perform public.rf_domino_return_seat_v11(v_seat,'Cierre del torneo');
        if exists(select 1 from public.rf_domino_seats where id=v_seat) then
          raise exception 'No se pudo liberar el asiento de torneo';
        end if;
      end loop;
    exception when others then
      raise warning 'Liquidación de Copa pendiente % [%]: %',p_event,sqlstate,sqlerrm;
    end;
    return;
  end if;

  if v_event.state='settlement_pending' then
    if not dfc_private.advance_copa_free_hand_review(p_event) then return; end if;
    begin
      perform dfc_private.settle_tournament_prizes(p_event);
      for v_seat in select s.id from public.rf_domino_seats s
        join public.dfc_z39_tournament_tables t on t.engine_table_id=s.table_id
        where t.tournament_id=p_event order by s.id
      loop
        perform public.rf_domino_return_seat_v11(v_seat,'Cierre del torneo');
        if exists(select 1 from public.rf_domino_seats where id=v_seat) then
          raise exception 'No se pudo liberar el asiento de torneo';
        end if;
      end loop;
    exception when others then
      raise warning 'Liquidación de torneo pendiente % [%]: %',p_event,sqlstate,sqlerrm;
    end;
    return;
  end if;

  select * into v_final from dfc_private.tournament_finals where tournament_id=p_event;
  if not found then
    if exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_event and status='rebuy_window')
       or (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_event and status='playing')>1
       or exists (
         select 1 from public.dfc_z39_tournament_tables t
         join public.rf_domino_hands h on h.table_id=t.engine_table_id
         where t.tournament_id=p_event and h.status in ('shuffling','playing')
       )
       or exists (
         select 1 from public.dfc_z39_tournament_tables t
         cross join lateral (
           select id, settled_at from public.rf_domino_hands where table_id=t.engine_table_id and status='settled'
           order by id desc limit 1
         ) last_hand
         where t.tournament_id=p_event and (t.last_balance_hand_id is distinct from last_hand.id or dfc_private.domino_result_waiting_candidate(last_hand.id,clock_timestamp()))
       ) then return; end if;
    insert into dfc_private.tournament_finals(tournament_id) values(p_event) returning * into v_final;
    insert into dfc_private.tournament_finalists(tournament_id,user_id,diamonds,exit_group)
    select p_event,p.user_id,p.diamonds_remaining,
      case when p.status='playing' then 9223372036854775807::bigint else
      max(p.elimination_order) over(partition by coalesce((e.metadata->>'hand_id')::bigint,-p.elimination_order)) end
    from public.dfc_z37_tournament_players p left join public.dfc_z37_financial_events e
    on e.tournament_id=p_event and e.user_id=p.user_id and e.event_type='diamond_elimination'
    where p.tournament_id=p_event and p.entry_confirmed_at is not null and p.signup_cancelled_at is null and p.status in ('playing','eliminated');
  end if;

  if v_final.hand_id is not null then
    select * into strict v_hand from public.rf_domino_hands where id=v_final.hand_id;
    if v_hand.status in ('shuffling','playing') then
      perform public.rf_domino_tick_v11(v_hand.table_id);
      return;
    end if;
    if v_hand.status='settled' and dfc_private.domino_result_waiting_candidate(v_hand.id,clock_timestamp()) then return; end if;
    if v_hand.status='settled' and exists(select 1 from public.rf_domino_hand_players
      where hand_id=v_hand.id and user_id=v_hand.winner_user_id) then
      update dfc_private.tournament_finalists f set competed_for=v_final.place_in_play
        from public.rf_domino_hand_players hp
        where hp.hand_id=v_hand.id and f.tournament_id=p_event and f.user_id=hp.user_id;
      v_final.last_winner:=v_hand.winner_user_id;
    end if;
    update dfc_private.tournament_finals set hand_id=null,last_winner=v_final.last_winner
      where tournament_id=p_event;
  end if;

  loop
    select max(exit_group) into v_group from dfc_private.tournament_finalists where tournament_id=p_event and final_position is null;
    select count(*) filter(where final_position is not null)+1,max(diamonds) filter(where final_position is null and exit_group=v_group)
      into v_place,v_balance from dfc_private.tournament_finalists where tournament_id=p_event;
    exit when v_balance is null;
    select array_agg(user_id order by priority,user_id) into v_candidates from (
      select user_id,case when user_id=v_final.last_winner then 0 else 1 end as priority
      from dfc_private.tournament_finalists
      where tournament_id=p_event and final_position is null and exit_group=v_group and diamonds=v_balance
        and (competed_for is distinct from v_place or user_id=v_final.last_winner)
      order by priority,user_id limit 4
    ) ready;
    if cardinality(v_candidates)>1 then
      if exists(select 1 from public.rf_domino_seats s where s.user_id=any(v_candidates) and not exists(select 1 from public.dfc_z39_tournament_tables t where t.tournament_id=p_event and t.engine_table_id=s.table_id)) then return; end if;
      update public.dfc_z37_tournament_players set status='playing' where tournament_id=p_event and user_id=any(v_candidates);
      update dfc_private.tournament_finals set hand_id=dfc_private.deal_tournament_tiebreak(p_event,v_candidates),
        place_in_play=v_place,last_winner=v_final.last_winner where tournament_id=p_event;
      return;
    end if;
    if cardinality(v_candidates) is distinct from 1 then raise exception 'Falta un finalista en el desempate'; end if;
    update dfc_private.tournament_finalists set final_position=v_place
      where tournament_id=p_event and user_id=v_candidates[1];
    v_final.last_winner:=null;
    update dfc_private.tournament_finals set last_winner=null where tournament_id=p_event;
  end loop;

  update public.dfc_z37_tournament_players p set final_position=f.final_position
    from dfc_private.tournament_finalists f where p.tournament_id=p_event and f.tournament_id=p_event and p.user_id=f.user_id;
  if not exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_event and final_position=1) then raise exception 'Falta campeón'; end if;
  update public.dfc_z37_tournament_funds f set diamond_elimination_reserve=f.diamond_elimination_reserve-p.diamonds_remaining
    from public.dfc_z37_tournament_players p where p.tournament_id=p_event and p.final_position=1 and p.elimination_order is not null and f.tournament_id=p_event;
  update public.dfc_z37_tournament_players set status=case when final_position=1 then 'champion' else 'eliminated' end,
   eliminated_at=case when final_position=1 then null else eliminated_at end,
   elimination_order=case when final_position=1 then null else elimination_order end
   where tournament_id=p_event and final_position is not null;
  update public.dfc_z37_tournaments set state='settlement_pending',updated_at=now() where id=p_event;
exception when lock_not_available then
  return;
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.freeze_tournament_copa_ranking_candidate(ev uuid) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE state_now text; active_count int; ids uuid[]; n int; expected int;
BEGIN
 SELECT state INTO STRICT state_now FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_ranking_run_candidate WHERE tournament_id=ev) THEN RETURN true; END IF;
 IF state_now<>'running' OR NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=ev) THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL AND status IN('registered','rebuy_window'))
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t JOIN public.rf_domino_hands h ON h.table_id=t.engine_table_id WHERE t.tournament_id=ev AND h.status IN('shuffling','playing'))
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t CROSS JOIN LATERAL(
  SELECT id,settled_at FROM public.rf_domino_hands WHERE table_id=t.engine_table_id AND status='settled' ORDER BY id DESC LIMIT 1
 ) h WHERE t.tournament_id=ev AND (t.last_balance_hand_id IS DISTINCT FROM h.id OR dfc_private.domino_result_waiting_candidate(h.id,clock_timestamp())))
 THEN RETURN false; END IF;
 SELECT count(*) FILTER(WHERE status='playing'),count(*) INTO active_count,expected
 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL;
 IF active_count>1 OR expected<2 THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL
   AND (status NOT IN('playing','eliminated') OR (status='playing' AND diamonds_remaining<=0) OR (status='eliminated' AND elimination_order IS NULL)))
 THEN RAISE EXCEPTION 'Falta resolver la eliminación o el saldo del jugador'; END IF;
 INSERT INTO dfc_private.tournament_copa_ranking_run_candidate(tournament_id,phase) VALUES(ev,'champion');
 WITH roster AS(
  SELECT p.user_id,p.diamonds_remaining,p.status,s.net_points,
   p.elimination_order,coalesce((e.metadata->>'hand_id')::bigint,-p.elimination_order) exit_hand
  FROM public.dfc_z37_tournament_players p JOIN dfc_private.tournament_copa_net_candidate(ev) s ON s.user_id=p.user_id
  LEFT JOIN LATERAL(SELECT metadata FROM public.dfc_z37_financial_events WHERE tournament_id=ev AND user_id=p.user_id AND event_type='diamond_elimination' ORDER BY created_at DESC,id DESC LIMIT 1)e ON true
  WHERE p.tournament_id=ev AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL
 ), grouped AS(
  SELECT *,max(elimination_order) OVER(PARTITION BY exit_hand) exit_group,max(elimination_order) OVER() last_exit FROM roster
 )
 INSERT INTO dfc_private.tournament_copa_ranking_player_candidate(tournament_id,user_id,initial_points,raw_diamonds,active,last_group)
 SELECT ev,user_id,net_points,diamonds_remaining,status='playing',coalesce(exit_group=last_exit,false) FROM grouped;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>expected THEN RAISE EXCEPTION 'Falta el resultado de un participante'; END IF;
 WITH eligible AS(
  SELECT user_id,initial_points,greatest(raw_diamonds,0) diamonds FROM dfc_private.tournament_copa_ranking_player_candidate
  WHERE tournament_id=ev AND ((active_count=1 AND active) OR (active_count=0 AND last_group))
 ), ranked AS(SELECT *,rank() OVER(ORDER BY initial_points DESC,diamonds DESC) r FROM eligible)
 SELECT array_agg(user_id ORDER BY random()) INTO ids FROM ranked WHERE r=1;
 IF coalesce(cardinality(ids),0)=0 THEN RAISE EXCEPTION 'Falta candidato al primer lugar'; END IF;
 IF cardinality(ids)=1 THEN
  UPDATE dfc_private.tournament_copa_ranking_run_candidate SET champion=ids[1],phase='placements' WHERE tournament_id=ev;
 ELSE
  INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants) VALUES(ev,1,1,ids);
 END IF;
 -- Stops the old round scheduler. All free hands are explicitly tagged.
 INSERT INTO dfc_private.tournament_finals(tournament_id) VALUES(ev) ON CONFLICT DO NOTHING;
 -- Existing UI already exposes its tie waiting panel in this state. Payout is
 -- held by the candidate final ranking guard until the full ranking is ready.
 UPDATE public.dfc_z37_tournaments SET state='settlement_pending',updated_at=now() WHERE id=ev;
 RETURN true;
END $$;

CREATE OR REPLACE FUNCTION dfc_private.advance_copa_rank_band_candidate(ev uuid) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE b record; f record; g uuid[]; low uuid[]; high uuid[]; losers uuid[]:='{}'; part record;
 at_seat int:=1; slot_no int:=0; group_size int; remain int; n int; known int; distinct_n int; min_n int; ordered uuid[]; scores jsonb;
BEGIN
 SELECT * INTO b FROM dfc_private.tournament_copa_rank_band_candidate
 WHERE tournament_id=ev AND NOT done ORDER BY root_place,first_place,id LIMIT 1 FOR UPDATE;
 IF NOT FOUND THEN RETURN true; END IF;
 n:=cardinality(b.entrants);
 IF n=1 THEN
  INSERT INTO dfc_private.tournament_copa_rank_result_candidate VALUES(ev,b.root_place,b.first_place,b.entrants[1]);
  UPDATE dfc_private.tournament_copa_rank_band_candidate SET done=true WHERE id=b.id; RETURN false;
 END IF;
 WHILE at_seat<=n LOOP
  remain:=n-at_seat+1;group_size:=CASE WHEN remain=5 THEN 3 ELSE least(remain,4) END;
  slot_no:=slot_no+1;g:=b.entrants[at_seat:at_seat+group_size-1];at_seat:=at_seat+group_size;
  SELECT r.*,h.status,h.table_id,h.settled_at INTO f FROM dfc_private.tournament_copa_rank_hand_candidate r
  JOIN public.rf_domino_hands h ON h.id=r.hand_id WHERE r.band_id=b.id AND r.slot=slot_no ORDER BY r.attempt DESC LIMIT 1;
  IF NOT FOUND THEN PERFORM dfc_private.deal_copa_rank_hand_candidate(b.id,slot_no,1,g);RETURN false;END IF;
  IF f.status IN('shuffling','playing') THEN PERFORM public.rf_domino_tick_v11(f.table_id);RETURN false;END IF;
  IF f.status='settled' AND dfc_private.domino_result_waiting_candidate(f.hand_id,clock_timestamp()) THEN RETURN false;END IF;
  IF f.status<>'settled' OR f.settled_at IS NULL OR f.entrants IS DISTINCT FROM g
  OR (SELECT array_agg(user_id ORDER BY user_id) FROM public.rf_domino_hand_players WHERE hand_id=f.hand_id)
  IS DISTINCT FROM (SELECT array_agg(id ORDER BY id) FROM unnest(g) id) THEN RAISE EXCEPTION 'Resultado incompleto de desempate';END IF;
  WITH cumulative AS(
   SELECT s.user_id,sum(s.net_points)::bigint points FROM dfc_private.tournament_copa_rank_hand_candidate r
   CROSS JOIN LATERAL dfc_private.tournament_free_hand_signed_candidate(r.hand_id) s WHERE r.band_id=b.id AND r.slot=slot_no GROUP BY s.user_id
  )
  SELECT count(*),count(DISTINCT points),count(*) FILTER(WHERE points=(SELECT min(points) FROM cumulative)),
   array_agg(user_id ORDER BY points DESC,user_id),jsonb_agg(jsonb_build_object('id',user_id,'points',points))
  INTO known,distinct_n,min_n,ordered,scores FROM cumulative;
  IF known<>group_size OR NOT ordered @> g THEN RAISE EXCEPTION 'Faltan puntos firmados del desempate'; END IF;
  IF (n<=4 AND distinct_n=1) OR (n>4 AND min_n<>1) THEN
   PERFORM dfc_private.deal_copa_rank_hand_candidate(b.id,slot_no,f.attempt+1,g);RETURN false;
  END IF;
  IF n>4 THEN losers:=array_append(losers,ordered[known]);END IF;
 END LOOP;
 IF n<=4 THEN
  -- Only the still-tied subset plays again; fixed positions remain fixed.
  FOR part IN WITH rank_rows AS(SELECT id,points,rank() OVER(ORDER BY points DESC) r FROM jsonb_to_recordset(scores) x(id uuid,points bigint))
  SELECT r,array_agg(id ORDER BY array_position(b.entrants,id)) ids FROM rank_rows GROUP BY r ORDER BY r LOOP
   IF cardinality(part.ids)=1 THEN INSERT INTO dfc_private.tournament_copa_rank_result_candidate VALUES(ev,b.root_place,b.first_place+part.r::integer-1,part.ids[1]);
   ELSE INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants)
     VALUES(ev,b.root_place,b.first_place+part.r::integer-1,part.ids); END IF;
  END LOOP;
 ELSE
  SELECT array_agg(id ORDER BY k) FILTER(WHERE id=ANY(losers)),array_agg(id ORDER BY k) FILTER(WHERE NOT id=ANY(losers))
  INTO low,high FROM unnest(b.entrants) WITH ORDINALITY x(id,k);
  INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants)
  VALUES(ev,b.root_place,b.first_place,high),(ev,b.root_place,b.first_place+cardinality(high),low);
 END IF;
 UPDATE dfc_private.tournament_copa_rank_band_candidate SET done=true WHERE id=b.id;
 RETURN false;
END $$;
COMMIT;
