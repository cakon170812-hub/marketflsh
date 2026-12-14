-- Z40.42: preserve closing display while consolidating tournament tables.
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
       h.status in ('playing','shuffling') or (h.status='settled' and h.settled_at>clock_timestamp()-interval '30 seconds')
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
$function$;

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
      (h.status = 'settled' and h.settled_at > clock_timestamp() - interval '30 seconds')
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
$function$;
