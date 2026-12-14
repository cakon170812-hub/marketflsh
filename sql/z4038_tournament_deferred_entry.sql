-- A confirmed player keeps their entry while finishing a previous game.
CREATE OR REPLACE FUNCTION dfc_private.release_tournament_previous_seat(p_user uuid)
RETURNS boolean LANGUAGE plpgsql SET search_path TO '' AS $$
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
   AND settled_at>clock_timestamp()-CASE WHEN coalesce(winner_reason,'') ILIKE '%TRANQUE%' THEN interval '25 seconds' ELSE interval '18 seconds' END) THEN RETURN false; END IF;
 PERFORM 1 FROM public.rf_domino_seats WHERE id=oldseat.id AND user_id=p_user FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user); END IF;
 -- A waiting points match has not started: its normal delete triggers refund contributions.
 IF game.state='waiting' THEN
   DELETE FROM public.dfc_z37_points_participants WHERE match_id=game.id AND user_id=p_user;
 END IF;
 -- The original settled-points payout and wallet triggers execute on departure.
 PERFORM public.rf_domino_return_seat_v11(oldseat.id,'Entrada confirmada al torneo tras finalizar partida');
 RETURN NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user);
END $$;
REVOKE ALL ON FUNCTION dfc_private.release_tournament_previous_seat(uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.admit_waiting_tournament_players(p_tournament uuid)
RETURNS integer LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE event public.dfc_z37_tournaments%rowtype; p record; slot integer; inserted integer; total integer:=0;
BEGIN
 IF NOT pg_try_advisory_xact_lock(1242990000::bigint+30000) THEN RETURN 0; END IF;
 SELECT * INTO event FROM public.dfc_z37_tournaments WHERE id=p_tournament AND state='running' FOR UPDATE SKIP LOCKED;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM dfc_private.tournament_finals WHERE tournament_id=p_tournament) THEN RETURN 0; END IF;
 FOR p IN
   SELECT pl.user_id,pl.seat_table_id,t.engine_table_id
   FROM public.dfc_z37_tournament_players pl JOIN public.dfc_z39_tournament_tables t ON t.id=pl.seat_table_id AND t.tournament_id=pl.tournament_id
   WHERE pl.tournament_id=p_tournament AND pl.status='registered' AND pl.entry_confirmed_at IS NOT NULL AND pl.signup_cancelled_at IS NULL AND t.engine_table_id IS NOT NULL
   ORDER BY pl.entry_confirmed_at,pl.registered_at,pl.user_id FOR UPDATE OF pl SKIP LOCKED
 LOOP
   IF NOT dfc_private.release_tournament_previous_seat(p.user_id) THEN CONTINUE; END IF;
   IF NOT pg_try_advisory_xact_lock(1241000000::bigint+p.engine_table_id)
      OR NOT pg_try_advisory_xact_lock(1242900000::bigint+p.engine_table_id) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM public.rf_domino_hands WHERE table_id=p.engine_table_id AND status IN ('playing','shuffling')) THEN CONTINUE; END IF;
   SELECT n INTO slot FROM generate_series(1,4) n WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE table_id=p.engine_table_id AND seat_no=n) ORDER BY n LIMIT 1;
   IF slot IS NULL THEN CONTINUE; END IF;
   INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
   VALUES(p.engine_table_id,p.user_id,slot,0,'active',true,clock_timestamp()) ON CONFLICT(user_id) DO NOTHING;
   GET DIAGNOSTICS inserted=ROW_COUNT;
   IF inserted=0 THEN CONTINUE; END IF;
   UPDATE public.dfc_z37_tournament_players SET status='playing',diamonds_remaining=event.diamond_initial
   WHERE tournament_id=p_tournament AND user_id=p.user_id AND status='registered';
   IF NOT FOUND THEN RAISE EXCEPTION 'No se confirmó el asiento del torneo'; END IF;
   total:=total+1;
 END LOOP;
 IF total>0 THEN
   UPDATE public.dfc_z37_tournament_funds SET diamond_issued_total=diamond_issued_total+event.diamond_initial*total,updated_at=now() WHERE tournament_id=p_tournament;
   IF NOT FOUND THEN RAISE EXCEPTION 'Faltan fondos del torneo'; END IF;
 END IF;
 RETURN total;
END $$;
REVOKE ALL ON FUNCTION dfc_private.admit_waiting_tournament_players(uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.refund_tournament_absent_entries(p_tournament uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
  v_player record;
  v_fc numeric := 0;
  v_diamonds numeric := 0;
begin
  -- The player confirmation RPC locks this same tournament before writing attendance.
  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found or v_t.state <> 'locked' then return 'unchanged'; end if;
  if clock_timestamp() < v_t.starts_at + make_interval(mins => v_t.entry_minutes) then return 'not_due'; end if;

  for v_player in
    select p.user_id, p.signup_currency, p.signup_amount, p.signup_both_diamonds from public.dfc_z37_tournament_players p
     where p.tournament_id = p_tournament and p.status = 'registered'
       and p.signup_cancelled_at is null
       and p.entry_confirmed_at is null
     order by p.user_id
  loop
    perform dfc_private.refund_tournament_signup(p_tournament, v_player.user_id, v_player.signup_currency, v_player.signup_amount);
    v_fc := v_fc + case when v_player.signup_currency IN ('fc','both') then v_player.signup_amount else 0 end;
    v_diamonds := v_diamonds + case when v_player.signup_currency = 'diamonds' then v_player.signup_amount when v_player.signup_currency='both' then v_player.signup_both_diamonds else 0 end;
    update public.dfc_z37_tournament_players set signup_cancelled_at=clock_timestamp()
     where tournament_id=p_tournament and user_id=v_player.user_id and signup_cancelled_at is null;
  end loop;

  update public.dfc_z37_tournament_funds set fc_signup_gross = fc_signup_gross - v_fc,
      diamond_signup_gross = diamond_signup_gross - v_diamonds, updated_at = now()
   where tournament_id = p_tournament
     and fc_signup_gross >= v_fc and diamond_signup_gross >= v_diamonds;
  if not found then raise exception 'Los fondos no concuerdan con las inscripciones ausentes del torneo %', p_tournament; end if;

  return 'refunded';
end
$function$;

CREATE OR REPLACE FUNCTION dfc_private.activate_tournament_engine(p_tournament uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_count integer;
  v_inserted integer;
  v_engine bigint;
  v_next_table integer;
  v_table record;
begin
  select * into v_event
  from public.dfc_z37_tournaments
  where id = p_tournament and state = 'locked' and entry_closed_at is not null
  for update skip locked;
  if not found then return 'unchanged'; end if;

  -- Repeat the attendance reconciliation in case a seat was taken concurrently after closing.
  perform dfc_private.refund_tournament_absent_entries(p_tournament);
  select count(*) into v_count
  from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and entry_confirmed_at is not null
    and signup_cancelled_at is null and status = 'registered';
  if v_count < v_event.min_players then
    return dfc_private.close_tournament_registration(p_tournament);
  end if;

  perform dfc_private.assign_tournament_tables(p_tournament);
  if not pg_try_advisory_xact_lock(1242990000::bigint + 30000) then return 'busy'; end if;

  select coalesce(max(table_no), 0) into v_next_table from public.rf_domino_tables where config_id = 30000;
  for v_table in
    select t.id, t.engine_table_id
    from public.dfc_z39_tournament_tables t
    where t.tournament_id = p_tournament and exists (
      select 1 from public.dfc_z37_tournament_players p where p.tournament_id = t.tournament_id
        and p.seat_table_id = t.id and p.entry_confirmed_at is not null
        and p.signup_cancelled_at is null and p.status = 'registered'
    )
    order by t.table_no
  loop
    if v_table.engine_table_id is null then
      v_next_table := v_next_table + 1;
      insert into public.rf_domino_tables(config_id, table_no) values (30000, v_next_table) returning id into v_engine;
      insert into public.rf_domino_012o_table_modes(table_id, game_mode, is_visible)
      values (v_engine, 'normal', false);
      update public.dfc_z39_tournament_tables set engine_table_id = v_engine where id = v_table.id;
    end if;
  end loop;

  update public.dfc_z37_tournaments set state='running',updated_at=now() where id=p_tournament;
  perform dfc_private.admit_waiting_tournament_players(p_tournament);
  return 'running';
exception when lock_not_available then
  return 'busy';
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_engine()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_event uuid; v_engine bigint;
begin
  for v_event in
    select id from public.dfc_z37_tournaments
    where state = 'locked' and entry_closed_at is not null order by starts_at, id
  loop
    begin
      perform dfc_private.activate_tournament_engine(v_event);
    exception when others then
      raise warning 'Arranque del torneo % [%]: %', v_event, sqlstate, sqlerrm;
    end;
  end loop;

  for v_event in select id from public.dfc_z37_tournaments t where state='running'
    and exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.status='registered' and p.entry_confirmed_at is not null and p.signup_cancelled_at is null)
  loop
    begin
      perform dfc_private.admit_waiting_tournament_players(v_event);
    exception when others then
      raise warning 'Ingreso diferido al torneo % [%]: %',v_event,sqlstate,sqlerrm;
    end;
  end loop;

  for v_engine in
    select t.engine_table_id from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
    where t.engine_table_id is not null
      and (exists (select 1 from public.rf_domino_seats s where s.table_id = t.engine_table_id and s.state = 'active')
        or exists (select 1 from public.rf_domino_hands h where h.table_id=t.engine_table_id and h.status in ('shuffling','playing'))
        or exists (select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.tournament_id and p.seat_table_id=t.id and p.status in ('playing','rebuy_window') and p.signup_cancelled_at is null))
    order by t.engine_table_id
  loop
    begin
      -- Server tick takes the move lock, then the dealer may request the
      -- configuration lock. Try the configuration lock first to avoid cycles.
      if not pg_try_advisory_xact_lock(1242990000::bigint + 30000) or
         not pg_try_advisory_xact_lock(1241000000::bigint + v_engine) then
        raise lock_not_available;
      end if;
      if not dfc_private.finish_tournament_table_round(v_engine) then
        perform public.rf_domino_tick_v11(v_engine);
      end if;
    exception when lock_not_available then
      null;
    when others then
      raise warning 'Avance de la mesa de torneo % [%]: %', v_engine, sqlstate, sqlerrm;
    end;
  end loop;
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
           select id from public.rf_domino_hands where table_id=t.engine_table_id and status='settled'
           order by id desc limit 1
         ) last_hand
         where t.tournament_id=p_event and t.last_balance_hand_id is distinct from last_hand.id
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
    if v_hand.status='settled' and v_hand.settled_at>clock_timestamp()-interval '10 seconds' then return; end if;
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
  if v_hand is not null and (v_settled_at is null or v_now < v_settled_at + interval '10 seconds') then return true; end if;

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

CREATE OR REPLACE FUNCTION dfc_private.plan_tournament_seat_moves(p_tournament uuid)
 RETURNS TABLE(seat_id uuid, player_id uuid, from_engine bigint, to_engine bigint, to_table uuid, to_seat integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with seated as (
    select s.id,s.user_id,s.seat_no,t.id as tournament_table,t.engine_table_id,t.table_no
    from public.dfc_z37_tournament_players p
    join public.dfc_z39_tournament_tables t on t.tournament_id=p.tournament_id and t.id=p.seat_table_id
    join public.rf_domino_seats s on s.table_id=t.engine_table_id and s.user_id=p.user_id and s.state='active'
    join public.dfc_z37_tournaments event on event.id=t.tournament_id
    where p.tournament_id=p_tournament and p.status='playing' and p.signup_cancelled_at is null
      and event.state='running' and event.entry_closed_at is not null
      and not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id)
      and not exists(select 1 from public.dfc_z37_tournament_players waiting
        where waiting.tournament_id=event.id and (waiting.status='rebuy_window' or (waiting.status='registered' and waiting.entry_confirmed_at is not null and waiting.signup_cancelled_at is null)))
  ), tables as (
    select tournament_table,engine_table_id,table_no,count(*)::integer as players,
      sum(count(*)) over ()::integer as total
    from seated group by tournament_table,engine_table_id,table_no
  ), valid as (
    select t.* from tables t where (select count(*) from public.rf_domino_seats s
      where s.table_id=t.engine_table_id)=t.players
  ), options as (
    -- Final group: join the largest table, so a pair is never split merely to move a singleton.
    select d.*,1 as priority,least(d.total,4)-d.players as needed,'final'::text as strategy
    from valid d where d.total<=4 and d.players<d.total
    union all
    -- A lone player can join any table with a vacancy; another singleton is also valid.
    select d.*,2,1,'singleton'
    from valid d where d.total>4 and d.players between 1 and 3
      and exists(select 1 from valid s where s.engine_table_id<>d.engine_table_id and s.players=1)
    union all
    -- If all other tables are full, move just one to the lone player (4+1 becomes 3+2).
    select d.*,3,1,'rescue'
    from valid d where d.total>4 and d.players=1
      and exists(select 1 from valid s where s.engine_table_id<>d.engine_table_id and s.players=4)
    union all
    -- Fill tables only from groups of three, retaining two in every donor table.
    select d.*,4,4-d.players,'fill'
    from valid d where d.total>4 and d.players between 2 and 3
      and (select count(*) from valid s where s.engine_table_id<>d.engine_table_id and s.players=3)>=4-d.players
  ), destination as (
    select * from options order by priority,players desc,table_no limit 1
  ), donors as (
    select s.*,v.players,row_number() over(partition by s.tournament_table order by s.seat_no desc,s.user_id) as donor_order
    from seated s join valid v using(tournament_table,engine_table_id,table_no)
    cross join destination d where s.engine_table_id<>d.engine_table_id and
      (d.strategy='final' or (d.strategy='singleton' and v.players=1)
       or (d.strategy='rescue' and v.players=4) or (d.strategy='fill' and v.players=3))
  ), moves as (
    select s.*,row_number() over(order by s.table_no,s.donor_order) as ordinal
    from donors s cross join destination d where d.strategy='final' or s.donor_order=1
  ), free_seats as (
    select d.engine_table_id,d.tournament_table,i.seat_no,row_number() over(order by i.seat_no) as ordinal
    from destination d cross join generate_series(1,4) i(seat_no)
    where not exists(select 1 from public.rf_domino_seats s where s.table_id=d.engine_table_id and s.seat_no=i.seat_no)
  )
  select m.id,m.user_id,m.engine_table_id,f.engine_table_id,f.tournament_table,f.seat_no
  from moves m join free_seats f using(ordinal) cross join destination d where m.ordinal<=d.needed
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_entry_catalog()
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select to_jsonb(s) || jsonb_build_object(
    'signup_mode',t.signup_mode,
    'my_signup_currency',p.signup_currency,
    'my_signup_amount',p.signup_amount,
    'my_signup_both_diamonds',p.signup_both_diamonds,
    'my_prize_diamonds',(select award.diamond_amount from public.dfc_z37_tournament_prizes award where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_minutes', t.entry_minutes,
    'archived_at', t.archived_at,
    'max_negative_diamonds', t.max_negative_diamonds,
    'rebuy_max', t.rebuy_max,
    'entry_deadline', t.starts_at + make_interval(mins => t.entry_minutes),
    'entry_closed_at', t.entry_closed_at,
    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_eliminated_at', p.eliminated_at,
    'final_position', p.final_position,
    'my_prize_fc', (select award.fc_amount from public.dfc_z37_tournament_prizes award
      where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_missed', p.signup_cancelled_at is not null and t.state <> 'cancelled',
    'entry_declined', p.signup_cancelled_at is not null and p.signup_cancelled_at < t.starts_at + make_interval(mins => t.entry_minutes) and t.state <> 'cancelled',
    'entry_table_no', seat.table_no,
    'entry_engine_table_id', live.table_id,
    'entry_other_table', (t.state in ('open','locked') and t.entry_closed_at is null and now()>=t.starts_at and now()<t.starts_at+make_interval(mins=>t.entry_minutes) OR t.state in ('locked','running') and p.entry_confirmed_at is not null)
      and p.status='registered' and p.signup_cancelled_at is null
      and exists (select 1 from public.rf_domino_seats old_seat where old_seat.user_id = p.user_id),
    'prize_pool', dfc_private.tournament_prize_snapshot(t.id),
    'rebuy_prizes', dfc_private.tournament_allocate_prizes(budget.bonus_fc,dfc_private.tournament_payout_effective_z40(t.id,'fc')->'prize_pct'),
    'rebuy_prizes_total_fc', budget.bonus_fc,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join lateral dfc_private.tournament_prize_budget(t.id) budget on true
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z39_tournament_tables seat on seat.tournament_id = p.tournament_id
    and seat.id = p.seat_table_id and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  left join public.rf_domino_seats live on t.state = 'running'
    and live.table_id = seat.engine_table_id and live.user_id = p.user_id and live.state = 'active'
  order by case when t.state in ('open','locked','running','settlement_pending') then 0 when t.state='draft' then 1 else 2 end,
    case when t.state in ('open','locked','running','settlement_pending','draft') then t.starts_at end,
    case when t.state in ('settled','cancelled') then t.starts_at end desc,t.id
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z40_tournament_invitation_status()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_build_object(
   'invitation',(select jsonb_build_object('id',t.id,'name',t.name)
     from public.dfc_z37_tournament_players p join public.dfc_z37_tournaments t on t.id=p.tournament_id
     where p.user_id=auth.uid() and p.status='registered' and p.signup_cancelled_at is null
       and p.entry_confirmed_at is null and t.state in ('open','locked') and t.entry_closed_at is null and now()>=t.starts_at
       and now()<t.starts_at+make_interval(mins=>t.entry_minutes)
     order by t.starts_at,t.id limit 1),
   'pending',(select jsonb_build_object('id',t.id,'name',t.name)
     from public.dfc_z37_tournament_players p join public.dfc_z37_tournaments t on t.id=p.tournament_id
     where p.user_id=auth.uid() and p.status='registered' and p.signup_cancelled_at is null
       and p.entry_confirmed_at is not null and t.state in ('open','locked','running')
     order by t.starts_at,t.id limit 1),
   'active',(select jsonb_build_object('id',t.id,'entry_engine_table_id',s.table_id,'prize_pool',dfc_private.tournament_prize_snapshot(t.id))
     from public.rf_domino_seats s join public.dfc_z39_tournament_tables tt on tt.engine_table_id=s.table_id
     join public.dfc_z37_tournaments t on t.id=tt.tournament_id and t.state='running'
     join public.dfc_z37_tournament_players p on p.tournament_id=t.id and p.user_id=s.user_id
     where s.user_id=auth.uid() and s.state='active' and p.status in ('playing','rebuy_window')
       and p.entry_confirmed_at is not null and p.signup_cancelled_at is null limit 1)
 ) WHERE auth.uid() IS NOT NULL
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_ranking_panel(p_id uuid, p_history boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ranking jsonb;
  v_eliminated bigint;
  v_participants bigint;
  v_history jsonb;
begin
  -- The existing leaderboard checks that the caller is still in this tournament.
  select coalesce(jsonb_agg(to_jsonb(r) - 'ordinality' order by r.ordinality), '[]'::jsonb)
    into v_ranking
  from public.dfc_z39_tournament_leaderboard(p_id) with ordinality r;

  select count(*) filter (where status = 'eliminated'), count(*)
    into v_eliminated, v_participants
  from public.dfc_z37_tournament_players
  where tournament_id = p_id and entry_confirmed_at is not null and signup_cancelled_at is null
    and status in ('registered','playing','rebuy_window','eliminated','champion');

  if p_history then
    select coalesce(jsonb_agg(jsonb_build_object(
      'position', coalesce(p.final_position::bigint, case when p.elimination_order between 1 and v_participants
        then v_participants - p.elimination_order + 1 end),
      'player_name', coalesce(nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''), 'Jugador'),
      'public_id', profile.public_id::text,
      'level', (select e.metadata->'level' from public.dfc_z37_financial_events e where e.tournament_id=p_id and e.user_id=p.user_id and e.event_type='diamond_elimination' limit 1),
      'avatar_url', profile.avatar_url
    ) order by p.elimination_order nulls last, p.eliminated_at, p.user_id), '[]'::jsonb)
      into v_history
    from public.dfc_z37_tournament_players p
    left join public.rf_profiles profile on profile.id = p.user_id
    where p.tournament_id = p_id and p.status = 'eliminated'
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null;
  end if;

  return jsonb_build_object('ranking', v_ranking, 'eliminated', v_eliminated, 'history', v_history,
    'prize_pool', dfc_private.tournament_prize_snapshot(p_id),
    'state',(select t.state from public.dfc_z37_tournaments t where t.id=p_id),
    'my_final_position',(select p.final_position from public.dfc_z37_tournament_players p where p.tournament_id=p_id and p.user_id=auth.uid()));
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
         and last_hand.settled_at > clock_timestamp() - (CASE WHEN coalesce(last_hand.winner_reason,'') ILIKE '%TRANQUE%' THEN interval '25 seconds' ELSE interval '18 seconds' END))
        or (last_hand.settled_at > clock_timestamp()-interval '19 seconds' and exists(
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
CREATE OR REPLACE FUNCTION dfc_private.rotate_paid_points(p_table bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare g public.dfc_z37_points_matches%rowtype; n uuid; s record; kept int; enabled boolean; cfg public.dfc_z37_points_configs%rowtype; next_game public.dfc_z37_points_matches%rowtype;
begin
 select * into g from public.dfc_z37_points_matches where engine_table_id=p_table and state='settled';
 if not found or not pg_try_advisory_xact_lock(hashtextextended(g.config_id::text,37)) then return; end if;
 select * into strict g from public.dfc_z37_points_matches where id=g.id for update;
 if g.engine_table_id is distinct from p_table or not dfc_private.points_replay_can_rotate(g) then return; end if;
 select * into strict cfg from public.dfc_z37_points_configs c where c.id=g.config_id;
 enabled:=cfg.enabled;
 select id into n from public.dfc_z37_points_matches where replay_from=g.id;

 -- Preserve the configuration when the settled match loses its board.
 insert into dfc_private.points_bot_catalog(user_id,config_id)
 select b.user_id,g.config_id from public.rf_domino_bot_instances_v18 b
 where b.table_id=p_table and b.user_id is not null
 on conflict(user_id) do update set config_id=excluded.config_id;

 if n is not null then
  select * into strict next_game from public.dfc_z37_points_matches where id=n;
 end if;

 for s in select id,user_id,state,seat_no,table_balance from public.rf_domino_seats where table_id=p_table order by seat_no for update loop
  if EXISTS (SELECT 1 FROM public.dfc_z37_tournament_players tp JOIN public.dfc_z37_tournaments te ON te.id=tp.tournament_id WHERE tp.user_id=s.user_id AND tp.status='registered' AND tp.entry_confirmed_at IS NOT NULL AND tp.signup_cancelled_at IS NULL AND te.state IN ('open','locked','running')) or not enabled or s.state<>'active'
     or exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id)
     or not exists(select 1 from public.dfc_z37_points_participants where match_id=n and user_id=s.user_id) then
   perform public.rf_domino_return_seat_v11(s.id,'Salida al terminar Por puntos');
  else
   -- Closing an old seat must still emit payouts, but its pass wallet belongs
   -- to the same user across paid-points replay. Reverse the automatic cash-out
   -- in the same transaction and carry the exact seat balance forward.
   perform public.rf_domino_return_seat_v11(s.id,'Cierre de partida Por puntos');
   if s.table_balance<>0 then
     perform dfc_private.settle_pass_wallet(s.user_id,-s.table_balance);
     perform public.rf_add_ledger(s.user_id,-s.table_balance,
       'DOMINO_PUNTOS_SALDO_TRASLADO','Saldo de pases conservado en revancha · Mesa '||p_table,s.user_id);
   end if;
   insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
   values(p_table,s.user_id,s.seat_no,0,'active',true,clock_timestamp());
   if s.table_balance>0 then
     update public.rf_domino_seats set table_balance=s.table_balance
     where table_id=p_table and user_id=s.user_id and state='active';
   elsif s.table_balance<0 then
     perform dfc_private.debit_pass_seat(
       (select id from public.rf_domino_seats where table_id=p_table and user_id=s.user_id and state='active'),
       -s.table_balance);
   end if;
  end if;
 end loop;
 if n is not null then
  delete from public.dfc_z37_points_participants p where p.match_id=n and (not enabled or not exists(
    select 1 from public.rf_domino_seats a where a.table_id=p_table and a.user_id=p.user_id and a.state='active'));
  select count(*) into kept from public.dfc_z37_points_participants where match_id=n;
  if kept=0 then update public.dfc_z37_points_matches set state='cancelled' where id=n;
  else
   update public.dfc_z37_points_matches set engine_table_id=null where id=g.id;
   update public.dfc_z37_points_matches set engine_table_id=p_table,replay_from=null where id=n;
   update public.dfc_z37_points_matches set
    starts_at=case when next_game.flexible_capacity is not null and kept<next_game.players
                        and kept>=2 then clock_timestamp()+interval '10 seconds'
                   when next_game.players in (3,4) then dfc_private.points_start_time(p_table,next_game.players,kept,null)
                   when kept>=2 then clock_timestamp() end where id=n;
   perform dfc_private.points_activate_spectator_seats(p_table,g.id);
   return;
  end if;
 end if;
 update public.dfc_z37_points_matches set engine_table_id=null where id=g.id;
 IF enabled AND ((g.flexible_capacity IS NOT NULL AND cfg.allow_short_start)
   OR (cfg.players IN (3,4) AND EXISTS(select 1 from dfc_private.points_spectator_seats r
     where r.match_id=g.id and r.status='pending'))) THEN
   INSERT INTO public.dfc_z37_points_matches
     (config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,engine_table_id)
   VALUES (cfg.id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,cfg.pass_fee_fc,p_table);
   perform dfc_private.points_activate_spectator_seats(p_table,g.id);
 ELSE
   update dfc_private.points_spectator_seats set status='failed' where match_id=g.id and status='pending';
 END IF;
end $function$
;
