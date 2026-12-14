-- Z40.42: reliable closure events, shared presentation windows, own confirmed diamond activity.
CREATE OR REPLACE FUNCTION public.dfc_z37_record_points_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_match public.dfc_z37_points_matches%rowtype;
  v_team smallint;
  v_points integer;
  v_total integer;
  v_bonus integer:=0;
  v_bonus_reason text;
  v_side text;
  v_tile jsonb;
begin
  if new.status <> 'settled' or old.status is not distinct from new.status
     or new.winner_user_id is null
     or coalesce(new.winner_reason,'') not in ('ULTIMA_FICHA','CAPICUA','TRANQUE_MENOS_PUNTOS') then
    return new;
  end if;

  select m.* into v_match
  from public.dfc_z37_points_matches m
  where m.engine_table_id=new.table_id and m.state='playing'
  for update;
  if not found then return new; end if;

  select p.team into v_team
  from public.dfc_z37_points_participants p
  where p.match_id=v_match.id and p.user_id=new.winner_user_id and p.charged;
  if not found then return new; end if;

  select coalesce(sum(public.rf_domino_tiles_pips_v11(hp.tiles)),0)
  into v_points
  from public.rf_domino_hand_players hp
  join public.dfc_z37_points_participants p
    on p.match_id=v_match.id and p.user_id=hp.user_id and p.charged
  where hp.hand_id=new.id
    and (new.winner_reason='TRANQUE_MENOS_PUNTOS' or p.team<>v_team);

  if new.winner_reason='TRANQUE_MENOS_PUNTOS' then
    v_bonus_reason:='blocked_hand';
  elsif new.winner_reason='CAPICUA' then
    v_bonus_reason:='different_ends_required';
  end if;

  if new.winner_reason in ('ULTIMA_FICHA','CAPICUA') and jsonb_array_length(new.board)>1 then
    select p.points_individual into v_total from public.dfc_z37_points_participants p
    where p.match_id=v_match.id and p.user_id=new.winner_user_id;
    if v_match.players<>3 and v_match.scoring_mode<>'individual' then
      v_total:=case v_team when 1 then v_match.team_a_points else v_match.team_b_points end;
    end if;
    select m.side,m.tile into v_side,v_tile from public.rf_domino_moves m
    where m.hand_id=new.id and m.user_id=new.winner_user_id and m.action in ('PLAY','AUTO_PLAY')
    order by m.id desc limit 1;
    -- The last move stores the tile in board order. The other end did not change.
    if (
       (v_side='right' and new.open_left=(v_tile->>1)::int and new.open_left<>(v_tile->>0)::int)
       or (v_side='left' and new.open_right=(v_tile->>0)::int and new.open_right<>(v_tile->>1)::int)
    ) then
      if v_total+30<v_match.target_points then
        v_bonus:=30;
      else
        v_bonus_reason:='target_reached';
      end if;
    end if;
  end if;
  v_points:=v_points+v_bonus;

  insert into public.dfc_z37_points_events
    (match_id,external_request_id,user_id,team,event_type,points,engine_hand_id,bonus_points,bonus_reason)
  values(v_match.id,pg_catalog.gen_random_uuid(),new.winner_user_id,v_team,
    case when new.winner_reason='TRANQUE_MENOS_PUNTOS' then 'trancazo' when v_bonus>0 then 'capicua' else 'domino' end,
    v_points,new.id,case when v_bonus>0 or v_bonus_reason is not null then v_bonus end,
    case when v_bonus=0 then v_bonus_reason end)
  on conflict (engine_hand_id) do nothing;
  if not found or v_points<=0 then return new; end if;

  update public.dfc_z37_points_participants
  set points_individual=points_individual+v_points
  where match_id=v_match.id and user_id=new.winner_user_id;

  if v_match.players=3 or v_match.scoring_mode='individual' then
    select p.points_individual into strict v_total
    from public.dfc_z37_points_participants p
    where p.match_id=v_match.id and p.user_id=new.winner_user_id;
  else
    v_total:=(case v_team when 1 then v_match.team_a_points else v_match.team_b_points end)+v_points;
  end if;

  update public.dfc_z37_points_matches
  set team_a_points=team_a_points+case when v_team=1 then v_points else 0 end,
      team_b_points=team_b_points+case when v_team=2 then v_points else 0 end,
      winner_team=case when v_total>=target_points then v_team else winner_team end,
      state=case when v_total>=target_points then 'settled' else state end,
      settled_at=case when v_total>=target_points then now() else settled_at end
  where id=v_match.id;
  return new;
end;
$function$;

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

  if dfc_private.tournament_merge_pending(p_table_id) then
    return jsonb_build_object('ok',true,'started',false,'status','tournament_reorganizing');
  end if;

  -- 0.12F: dar a todos los teléfonos tiempo de ver la última ficha,
  -- la celebración y la llegada visual de monedas al saldo.
  if exists (
    select 1 from public.rf_domino_hands last_hand
    where last_hand.table_id=p_table_id and last_hand.status='settled'
      and not exists (select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id
        and m.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' and m.state='playing' and last_hand.settled_at<m.created_at)
      and (
        (not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table_id and m.state='playing')
         and last_hand.settled_at > clock_timestamp() - (CASE WHEN coalesce(last_hand.winner_reason,'') ILIKE '%TRANQUE%' THEN interval '30 seconds' ELSE interval '25 seconds' END))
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
$function$;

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
   AND settled_at>clock_timestamp()-CASE WHEN coalesce(winner_reason,'') ILIKE '%TRANQUE%' THEN interval '30 seconds' ELSE interval '25 seconds' END) THEN RETURN false; END IF;
 PERFORM 1 FROM public.rf_domino_seats WHERE id=oldseat.id AND user_id=p_user FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user); END IF;
 -- A waiting points match has not started: its normal delete triggers refund contributions.
 IF game.state='waiting' THEN
   DELETE FROM public.dfc_z37_points_participants WHERE match_id=game.id AND user_id=p_user;
 END IF;
 -- The original settled-points payout and wallet triggers execute on departure.
 PERFORM public.rf_domino_return_seat_v11(oldseat.id,'Entrada confirmada al torneo tras finalizar partida');
 RETURN NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user);
END $function$;

CREATE OR REPLACE FUNCTION public.dfc_points_close_panel(p_match_id uuid, p_hand_id bigint, p_phase text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  uid uuid:=auth.uid();
  g public.dfc_z37_points_matches%rowtype;
  latest_hand bigint;
  hand_settled timestamptz;
  begins_at timestamptz;
  ends_at timestamptz;
  closed uuid[];
  finished timestamptz;
begin
  if uid is null or p_phase is null or p_phase not in ('hand','victory') then return false; end if;
  select * into g from public.dfc_z37_points_matches where id=p_match_id;
  if not found then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended(g.config_id::text,37));
  select * into g from public.dfc_z37_points_matches where id=p_match_id for update;
  if not found or g.engine_table_id is null or g.state not in ('playing','settled') or not exists (
    select 1 from public.dfc_z37_points_participants p
    join public.rf_domino_seats s on s.table_id=g.engine_table_id and s.user_id=p.user_id and s.state='active'
    where p.match_id=g.id and p.user_id=uid
      and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=uid)
  ) then return false; end if;

  IF p_phase='victory' AND EXISTS (SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=g.id) THEN
    IF g.state<>'settled' OR p_hand_id IS DISTINCT FROM 0 THEN RETURN false; END IF;
    UPDATE dfc_private.points_final_players
    SET continued_at=coalesce(continued_at,clock_timestamp())
    WHERE match_id=g.id AND user_id=uid AND NOT auto_mode;
    RETURN found;
  END IF;

  if p_phase='hand' then
    select h.id,h.settled_at into latest_hand,hand_settled
    from public.dfc_z37_points_events e
    join public.rf_domino_hands h on h.id=e.engine_hand_id and h.status='settled'
    where e.match_id=g.id order by h.id desc limit 1;
    if latest_hand is null or p_hand_id is distinct from latest_hand then return false; end if;
    if exists(select 1 from public.rf_domino_hands h where h.table_id=g.engine_table_id
        and h.id>latest_hand and h.status in ('playing','shuffling')) then return false; end if;
    ends_at:=coalesce(g.settled_at,hand_settled)+interval '25 seconds';
  else
    if g.state<>'settled' or p_hand_id is distinct from 0 then return false; end if;
    begins_at:=dfc_private.points_victory_opens(g);
    ends_at:=begins_at+interval '10 seconds';
  end if;
  if ends_at is null or clock_timestamp()>=ends_at or clock_timestamp()<begins_at then return false; end if;

  insert into dfc_private.points_panel_closures as c(match_id,hand_id,phase,closed_by,is_final)
  values(g.id,p_hand_id,p_phase,array[uid],g.state='settled')
  on conflict (match_id,hand_id,phase) do update
  set closed_by=case when uid=any(c.closed_by) then c.closed_by else array_append(c.closed_by,uid) end,
      is_final=c.is_final or excluded.is_final
  returning c.closed_by,c.completed_at into closed,finished;
  if finished is not null then return true; end if;

  if not exists(
    select 1 from public.dfc_z37_points_participants p
    join public.rf_domino_seats s on s.table_id=g.engine_table_id and s.user_id=p.user_id and s.state='active'
    where p.match_id=g.id and not (p.user_id=any(closed))
      and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=p.user_id)
  ) then
    update dfc_private.points_panel_closures set completed_at=clock_timestamp()
    where match_id=g.id and hand_id=p_hand_id and phase=p_phase;
    if p_phase='hand' and g.state='playing' then
      begin
        perform public.rf_domino_try_start_v189(g.engine_table_id);
      exception when others then
        raise warning 'Reintento de barajeo Por puntos %: %', g.engine_table_id, SQLSTATE;
      end;
    end if;
  end if;
  return true;
end;
$function$;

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
  if v_hand is not null and (v_settled_at is null or v_now < v_settled_at + interval '30 seconds') then return true; end if;

  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and (not coalesce(s.state='active',false) or (hp.user_id is not null and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-dfc_private.tournament_next_hand_fee(p_table)< -v_event.max_negative_diamonds))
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
        'order',v_next_order,'level',case when v_event.hand_fee_start=0 then 1 else
          1+least(greatest(0,(v_event.hand_fee_cap-v_event.hand_fee_start+v_event.hand_fee_step-1)/v_event.hand_fee_step),
          greatest(0, ((select count(*) from public.rf_domino_hands h where h.table_id=p_table and h.status='settled')-
          case when v_player.seat_no is not null and v_hand is not null then 1 else 0 end))/v_event.hand_fee_every) end,'reason',v_reason));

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
      and status in ('playing','rebuy_window','registered') and entry_confirmed_at is not null and signup_cancelled_at is null)<=v_event.paid_places;
exception when lock_not_available then
  return true;
end;
$function$;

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
  v_balance bigint;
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

  if v_event.state='settlement_pending' then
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
       or (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_event and status='playing')>v_event.paid_places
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
         where t.tournament_id=p_event and (t.last_balance_hand_id is distinct from last_hand.id or last_hand.settled_at>clock_timestamp()-interval '30 seconds')
       ) then return; end if;
    insert into dfc_private.tournament_finals(tournament_id) values(p_event) returning * into v_final;
    insert into dfc_private.tournament_finalists(tournament_id,user_id,diamonds)
    select p_event,user_id,diamonds_remaining from public.dfc_z37_tournament_players
    where tournament_id=p_event and entry_confirmed_at is not null and signup_cancelled_at is null and status='playing';
  end if;

  if v_final.hand_id is not null then
    select * into strict v_hand from public.rf_domino_hands where id=v_final.hand_id;
    if v_hand.status in ('shuffling','playing') then
      perform public.rf_domino_tick_v11(v_hand.table_id);
      return;
    end if;
    if v_hand.status='settled' and v_hand.settled_at>clock_timestamp()-interval '30 seconds' then return; end if;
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
    select count(*) filter(where final_position is not null)+1,max(diamonds) filter(where final_position is null)
      into v_place,v_balance from dfc_private.tournament_finalists where tournament_id=p_event;
    exit when v_balance is null;
    select array_agg(user_id order by priority,user_id) into v_candidates from (
      select user_id,case when user_id=v_final.last_winner then 0 else 1 end as priority
      from dfc_private.tournament_finalists
      where tournament_id=p_event and final_position is null and diamonds=v_balance
        and (competed_for is distinct from v_place or user_id=v_final.last_winner)
      order by priority,user_id limit 4
    ) ready;
    if cardinality(v_candidates)>1 then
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
  with eligible as (
    select count(*) as total from public.dfc_z37_tournament_players
    where tournament_id=p_event and entry_confirmed_at is not null and signup_cancelled_at is null
      and status in ('playing','eliminated')
  )
  update public.dfc_z37_tournament_players set final_position=(eligible.total-elimination_order+1)::integer
  from eligible where tournament_id=p_event and status='eliminated' and signup_cancelled_at is null
    and entry_confirmed_at is not null and elimination_order between 1 and eligible.total;
  update public.dfc_z37_tournaments set state='settlement_pending',updated_at=now() where id=p_event;
exception when lock_not_available then
  return;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_domino_closed_hand_scene(p_table_id bigint, p_hand_id bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'hand_id', h.id::text,
    'board', h.board,
    'move', case when h.winner_reason in ('ULTIMA_FICHA', 'CAPICUA')
      then jsonb_build_object('tile', m.tile, 'side', m.side) end,
    'rows', public.dfc_domino_closed_hand_tiles(p_table_id, p_hand_id),
    'my_diamond_activity', case when exists(select 1 from public.rf_domino_hand_players hp where hp.hand_id=h.id and hp.user_id=auth.uid()) then (
       select jsonb_build_object('received',coalesce(sum(l.delta) filter(where l.delta>0),0),'net',coalesce(sum(l.delta),0),'entries',count(*))
       from public.rf_domino_moves dm join public.dfc_z16_table_diamond_ledger l on l.table_id=h.table_id and l.user_id=auth.uid()
         and l.event_key in ('z15-pass:'||dm.id||':table:recipient','z15-pass:'||dm.id||':table:sender','z15-pass:'||dm.id||':table:admin','last-tile:'||dm.id||':table')
       where dm.hand_id=h.id
    ) end
  )
  from public.rf_domino_hands h
  join public.rf_domino_tables t on t.id = h.table_id
  join public.rf_domino_configs c on c.id = t.config_id
  left join lateral (
    select dm.tile, dm.side
    from public.rf_domino_moves dm
    where dm.hand_id = h.id and dm.action in ('PLAY', 'AUTO_PLAY')
    order by dm.id desc limit 1
  ) m on h.winner_reason in ('ULTIMA_FICHA', 'CAPICUA')
  where auth.uid() is not null
    and h.id = p_hand_id and h.table_id = p_table_id
    and h.status = 'settled'
    and h.winner_reason in ('ULTIMA_FICHA', 'CAPICUA', 'TRANQUE_MENOS_PUNTOS')
    and h.settled_at between statement_timestamp() - interval '35 seconds' and statement_timestamp()
    and (c.active or exists (
      select 1 from public.rf_domino_hand_players hp
      where hp.hand_id = h.id and hp.user_id = auth.uid()
    ));
$function$;
