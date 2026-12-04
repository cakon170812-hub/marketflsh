-- A move keeps the seat and its wallets. A tournament reuses the regular
-- table renderer and its existing "my_table" reconnection path.
create function dfc_private.tournament_merge_pending(p_engine_table bigint)
returns boolean
language sql stable set search_path = ''
as $function$
  select exists (
    select 1
    from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments event on event.id = t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id = t.tournament_id
    join public.dfc_z39_tournament_tables assigned on assigned.tournament_id = p.tournament_id
      and assigned.id = p.seat_table_id
    left join public.rf_domino_seats live on live.table_id = assigned.engine_table_id
      and live.user_id = p.user_id and live.state = 'active'
    left join public.rf_domino_012o_table_modes mode on mode.table_id = assigned.engine_table_id
    where t.engine_table_id = p_engine_table and event.state = 'running'
      and p.seat_table_id is not null and p.signup_cancelled_at is null
      and p.status in ('playing', 'rebuy_window')
    group by t.tournament_id
    having count(*) = 4 and count(distinct p.seat_table_id) > 1
      and count(live.id) = 4 and bool_and(coalesce(mode.is_visible, true))
      and (
        select count(*) from public.rf_domino_seats s
        join public.dfc_z39_tournament_tables engine on engine.engine_table_id = s.table_id
        where engine.tournament_id = t.tournament_id
      ) = 4
  )
$function$;

create function dfc_private.move_tournament_engine_seats(p_tournament uuid, p_destination uuid)
returns boolean
language plpgsql set search_path = ''
as $function$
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
      (h.status = 'settled' and h.settled_at > clock_timestamp() - interval '10 seconds')
    )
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
$function$;

create or replace function dfc_private.consolidate_tournament_tables(p_tournament uuid)
returns boolean
language plpgsql set search_path = ''
as $function$
declare
  v_state text;
  v_players integer;
  v_tables integer;
  v_destination uuid;
  v_linked boolean;
begin
  select state into v_state from public.dfc_z37_tournaments
   where id = p_tournament and state in ('locked', 'running') and entry_closed_at is not null
   for update skip locked;
  if not found then return false; end if;

  select exists (
    select 1 from public.dfc_z39_tournament_tables
    where tournament_id = p_tournament and engine_table_id is not null
  ) into v_linked;

  select count(*), count(distinct seat_table_id) into v_players, v_tables
  from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and seat_table_id is not null and signup_cancelled_at is null
    and status in ('registered', 'playing', 'rebuy_window');
  if v_players not between 2 and 4 or v_tables < 2 then return false; end if;
  if v_linked and (v_state <> 'running' or v_players <> 4) then return false; end if;

  select t.id into strict v_destination
  from public.dfc_z39_tournament_tables t
  join public.dfc_z37_tournament_players p on p.tournament_id = t.tournament_id and p.seat_table_id = t.id
  where t.tournament_id = p_tournament and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  group by t.id, t.table_no
  order by count(*) desc, t.table_no
  limit 1;
  if v_linked and not dfc_private.move_tournament_engine_seats(p_tournament, v_destination) then
    return false;
  end if;

  update public.dfc_z37_tournament_players set seat_table_id = v_destination
   where tournament_id = p_tournament and seat_table_id is not null
     and seat_table_id <> v_destination and signup_cancelled_at is null
     and status in ('registered', 'playing', 'rebuy_window');
  return true;
end;
$function$;

-- Preserve the table wallet across a transfer within the same tournament.
-- Other movements still run the original cash-out and wallet creation.
create or replace function public.dfc_z16_table_diamond_seat_trigger()
returns trigger
language plpgsql security definer set search_path = ''
as $function$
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
$function$;

-- The legacy dealer already takes the table lock here. Pause only its next
-- hand when this tournament can merge. Its existing current hand continues.
do $migration$
declare
  v_definition text := pg_get_functiondef('public.rf_domino_try_start_v189(bigint)'::regprocedure);
  v_anchor text := '  -- 0.12F: dar a todos los teléfonos tiempo de ver la última ficha,';
  v_guard text := $code$  if dfc_private.tournament_merge_pending(p_table_id) then
    return jsonb_build_object('ok',true,'started',false,'status','tournament_reorganizing');
  end if;

$code$;
begin
  if position(v_guard in v_definition) > 0 then return; end if;
  if position(v_anchor in v_definition) = 0 then raise exception 'El punto de integración del repartidor cambió'; end if;
  execute replace(v_definition, v_anchor, v_guard || v_anchor);
end;
$migration$;

create or replace function public.dfc_z39_tournament_entry_catalog()
returns setof jsonb
language sql stable security definer set search_path = ''
as $function$
  select to_jsonb(s) || jsonb_build_object(
    'entry_minutes', t.entry_minutes,
    'entry_deadline', t.starts_at + make_interval(mins => t.entry_minutes),
    'entry_closed_at', t.entry_closed_at,
    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_missed', p.signup_cancelled_at is not null and t.state <> 'cancelled',
    'entry_table_no', seat.table_no,
    'entry_engine_table_id', live.table_id,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z39_tournament_tables seat on seat.tournament_id = p.tournament_id
    and seat.id = p.seat_table_id and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  left join public.rf_domino_seats live on t.state = 'running'
    and live.table_id = seat.engine_table_id and live.user_id = p.user_id and live.state = 'active'
  order by t.starts_at, t.name
$function$;

revoke all on function dfc_private.tournament_merge_pending(bigint) from public, anon, authenticated;
revoke all on function dfc_private.move_tournament_engine_seats(uuid, uuid) from public, anon, authenticated;

-- Avoid waiting a full minute after both hands and their result displays finish.
select cron.schedule('dfc-z39-tournament-table-consolidation', '5 seconds',
  'select dfc_private.consolidate_due_tournament_tables()');
