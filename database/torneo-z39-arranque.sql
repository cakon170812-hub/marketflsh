-- A private engine configuration shares the dealer, moves and timer, with
-- monetary transfers restricted to the tournament's own signup accounting.
insert into public.rf_domino_configs (
  id, name, mode, active, min_entry, hand_stake, commission_pct, pass_fee,
  min_continue_balance, turn_seconds, shuffle_seconds
) values (30000, 'Torneo Flash Coin', 'normal', false, 0.001, 0, 0, 0, 0, 15, 4);

create or replace function public.rf_domino_012p_guard_new_seat()
returns trigger
language plpgsql security definer set search_path = ''
as $function$
declare v_tournament uuid;
begin
  perform pg_advisory_xact_lock(1242900000::bigint + new.table_id);
  if tg_op = 'UPDATE' and old.table_id = new.table_id and old.user_id = new.user_id
     and (old.state = 'active' or new.state <> 'active') then
    return new;
  end if;

  select tournament_id into v_tournament from public.dfc_z39_tournament_tables
   where engine_table_id = new.table_id;
  if found then
    if exists (
      select 1 from public.dfc_z37_tournament_players p
      join public.dfc_z37_tournaments t on t.id = p.tournament_id
      join public.dfc_z39_tournament_tables assigned on assigned.tournament_id = p.tournament_id
        and assigned.id = p.seat_table_id
      where p.user_id = new.user_id and p.tournament_id = v_tournament and t.state in ('locked', 'running')
        and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
        and p.status in ('registered', 'playing', 'rebuy_window')
        and (assigned.engine_table_id = new.table_id or
          (tg_op = 'UPDATE' and old.user_id = new.user_id and assigned.engine_table_id = old.table_id))
    ) then return new; end if;
    raise exception 'Esta mesa está reservada para jugadores del torneo';
  end if;

  if exists (
    select 1 from public.rf_domino_012o_table_modes m
    where m.table_id = new.table_id and m.is_visible = false
  ) then raise exception 'Esta mesa está desactivada por administración'; end if;
  return new;
end;
$function$;

create function dfc_private.start_tournament_hand(p_table bigint)
returns jsonb
language plpgsql set search_path = ''
as $function$
declare v_hand bigint; v_players integer;
begin
  -- The main dealer holds the config and table locks and has checked the
  -- active hand, the result display interval and the pending tournament merge.
  select count(*) into v_players from public.rf_domino_seats s
  join public.dfc_z39_tournament_tables t on t.engine_table_id = s.table_id
  join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
  join public.dfc_z37_tournament_players p
    on p.tournament_id = t.tournament_id and p.seat_table_id = t.id and p.user_id = s.user_id
  where s.table_id = p_table and s.state = 'active' and p.status = 'playing';
  if v_players not between 2 and 4 then
    return jsonb_build_object('ok', true, 'started', false, 'status', 'waiting_ready', 'ready_players', v_players);
  end if;

  insert into public.rf_domino_hands(table_id, status, pot, commission, play_starts_at)
  values (p_table, 'shuffling', 0, 0, clock_timestamp() + interval '14 seconds') returning id into v_hand;
  insert into public.rf_domino_hand_players(hand_id, user_id, seat_no, tiles)
  select v_hand, s.user_id, s.seat_no, '[]'::jsonb from public.rf_domino_seats s
  join public.dfc_z39_tournament_tables t on t.engine_table_id = s.table_id
  join public.dfc_z37_tournament_players p
    on p.tournament_id = t.tournament_id and p.seat_table_id = t.id and p.user_id = s.user_id
  where s.table_id = p_table and s.state = 'active' and p.status = 'playing'
  order by s.seat_no;
  if (select count(*) from public.rf_domino_hand_players where hand_id = v_hand) <> v_players then
    raise exception 'Cambió el grupo de la mesa de torneo';
  end if;
  return jsonb_build_object('ok', true, 'started', true, 'status', 'shuffling', 'hand_id', v_hand);
end;
$function$;

create function dfc_private.activate_tournament_engine(p_tournament uuid)
returns text
language plpgsql set search_path = ''
as $function$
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

  select count(*) into v_count
  from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and entry_confirmed_at is not null
    and signup_cancelled_at is null and status = 'registered';
  if v_count < v_event.min_players then
    return dfc_private.close_tournament_registration(p_tournament);
  end if;

  -- A confirmed player may still own a seat in a different game. Leave that
  -- seat and its settlement to its existing mode, then retry.
  if exists (
    select 1 from public.dfc_z37_tournament_players p
    join public.rf_domino_seats s on s.user_id = p.user_id
    where p.tournament_id = p_tournament and p.entry_confirmed_at is not null
      and p.signup_cancelled_at is null and p.status = 'registered'
  ) then return 'waiting_for_seats'; end if;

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

  insert into public.rf_domino_seats(table_id, user_id, seat_no, table_balance, is_ready, last_seen_at)
  select t.engine_table_id, p.user_id,
    row_number() over (partition by t.id order by p.entry_confirmed_at, p.registered_at, p.user_id),
    0, true, clock_timestamp()
  from public.dfc_z37_tournament_players p
  join public.dfc_z39_tournament_tables t on t.tournament_id = p.tournament_id and t.id = p.seat_table_id
  where p.tournament_id = p_tournament and p.entry_confirmed_at is not null
    and p.signup_cancelled_at is null and p.status = 'registered'
  order by t.table_no, p.entry_confirmed_at, p.registered_at, p.user_id
  on conflict (user_id) do nothing;
  get diagnostics v_inserted = row_count;
  if v_inserted <> v_count then raise lock_not_available; end if;

  update public.dfc_z37_tournament_players set status = 'playing', diamonds_remaining = v_event.diamond_initial
   where tournament_id = p_tournament and entry_confirmed_at is not null
     and signup_cancelled_at is null and status = 'registered';
  update public.dfc_z37_tournament_funds
     set diamond_issued_total = diamond_issued_total + v_event.diamond_initial * v_count, updated_at = now()
   where tournament_id = p_tournament;
  if not found then raise exception 'Faltan los fondos del torneo %', p_tournament; end if;

  update public.dfc_z37_tournaments set state = 'running', updated_at = now() where id = p_tournament;
  return 'running';
exception when lock_not_available then
  return 'busy';
end;
$function$;

create function dfc_private.advance_tournament_engine()
returns void
language plpgsql set search_path = ''
as $function$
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

  for v_engine in
    select t.engine_table_id from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
    where t.engine_table_id is not null
      and exists (select 1 from public.rf_domino_seats s where s.table_id = t.engine_table_id and s.state = 'active')
    order by t.engine_table_id
  loop
    begin
      -- Server tick takes the move lock, then the dealer may request the
      -- configuration lock. Try the configuration lock first to avoid cycles.
      if not pg_try_advisory_xact_lock(1242990000::bigint + 30000) or
         not pg_try_advisory_xact_lock(1241000000::bigint + v_engine) then
        raise lock_not_available;
      end if;
      perform public.rf_domino_tick_v11(v_engine);
    exception when lock_not_available then
      null;
    when others then
      raise warning 'Avance de la mesa de torneo % [%]: %', v_engine, sqlstate, sqlerrm;
    end;
  end loop;
end;
$function$;

-- Keep the deployed definitions for the other game modes. Each guarded
-- splice must match exactly once or the migration rolls back.
do $migration$
declare
  patch record;
  v_definition text;
begin
  for patch in select * from (values
    ('public.rf_domino_try_start_v189(bigint)',
      E'  begin\n    select dc.*',
      E'  if exists (select 1 from public.dfc_z39_tournament_tables where engine_table_id = p_table_id) then\n    return dfc_private.start_tournament_hand(p_table_id);\n  end if;\n\n  begin\n    select dc.*'),
    ('dfc_private.tournament_merge_pending(bigint)',
      'count(live.id) = 4 and bool_and(coalesce(mode.is_visible, true))',
      'count(live.id) = 4'),
    ('dfc_private.close_tournament_registration(uuid)',
      $$if not found or v_t.state <> 'open' then return 'unchanged'; end if;$$,
      $$if not found or (v_t.state <> 'open' and (v_t.state <> 'locked' or v_t.entry_closed_at is null)) then return 'unchanged'; end if;$$),
    ('dfc_private.close_tournament_registration(uuid)',
      $$if v_count >= v_t.min_players then$$,
      $$if v_count >= v_t.min_players and v_t.state = 'locked' then return 'locked'; end if;
  if v_count >= v_t.min_players then$$),
    ('dfc_private.z32_domino_card_on_settle()',
      $$ if new.status<>'settled' or old.status is not distinct from new.status or new.winner_user_id is null then return new; end if;$$,
      $$ if new.status<>'settled' or old.status is not distinct from new.status or new.winner_user_id is null then return new; end if;
 if exists (select 1 from public.dfc_z39_tournament_tables where engine_table_id = new.table_id) then return new; end if;$$),
    ('public.rf_domino_012x_vip_moves()',
      $$ IF NEW.user_id IS NULL OR NEW.hand_id IS NULL THEN RETURN NEW;END IF;$$,
      $$ IF NEW.user_id IS NULL OR NEW.hand_id IS NULL THEN RETURN NEW;END IF;
 IF EXISTS (
   SELECT 1 FROM public.rf_domino_hands h JOIN public.dfc_z39_tournament_tables t ON t.engine_table_id=h.table_id
   WHERE h.id=NEW.hand_id
 ) THEN RETURN NEW; END IF;$$),
    ('public.dfc_z16_table_diamond_move(numeric,uuid,text)',
      $$ IF s.id IS NULL THEN RAISE EXCEPTION 'Debes estar sentado en una mesa activa';END IF;$$,
      $$ IF s.id IS NULL THEN RAISE EXCEPTION 'Debes estar sentado en una mesa activa';END IF;
 IF p_action = 'deposit' AND EXISTS (
   SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id = s.table_id
 ) THEN RAISE EXCEPTION 'El torneo usa sus propios diamantes'; END IF;$$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$    'config',v_cfg,$$,
      $$    'config',v_cfg,
    'tournament', (
      select jsonb_build_object('name',event.name,'table_no',t.table_no,'diamonds',p.diamonds_remaining)
      from public.dfc_z39_tournament_tables t
      join public.dfc_z37_tournaments event on event.id = t.tournament_id
      join public.dfc_z37_tournament_players p on p.tournament_id = t.tournament_id
        and p.seat_table_id = t.id and p.user_id = v_uid
      where t.engine_table_id = p_table_id
    ),$$),
    ('public.dfc_z39_tournament_entry_catalog()',
      $$    'entry_engine_table_id', live.table_id,$$,
      $$    'entry_engine_table_id', live.table_id,
    'entry_other_table', t.state = 'locked' and t.entry_closed_at is not null
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
      and exists (select 1 from public.rf_domino_seats old_seat where old_seat.user_id = p.user_id),$$)
  ) as patches(signature, anchor, replacement)
  loop
    v_definition := pg_get_functiondef(to_regprocedure(patch.signature));
    if v_definition is null or
       (length(v_definition) - length(replace(v_definition, patch.anchor, ''))) <> length(patch.anchor) then
      raise exception 'El punto de integración cambió: %', patch.signature;
    end if;
    execute replace(v_definition, patch.anchor, patch.replacement);
  end loop;
end;
$migration$;

revoke all on function dfc_private.start_tournament_hand(bigint) from public, anon, authenticated;
revoke all on function dfc_private.activate_tournament_engine(uuid) from public, anon, authenticated;
revoke all on function dfc_private.advance_tournament_engine() from public, anon, authenticated;
select cron.schedule('dfc-z39-tournament-engine', '3 seconds',
  'select dfc_private.advance_tournament_engine()');
