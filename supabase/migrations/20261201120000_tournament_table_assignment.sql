begin;

create table dfc_private.tournament_tables (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.dfc_z37_tournaments(id),
  table_no integer not null check (table_no > 0),
  active boolean not null default true,
  hand_no bigint not null default 0,
  hand_active boolean not null default false,
  unique (tournament_id, table_no),
  unique (tournament_id, id),
  check (not hand_active or (active and hand_no > 0))
);

alter table dfc_private.tournament_tables enable row level security;
revoke all on dfc_private.tournament_tables from public, anon, authenticated;

alter table public.dfc_z37_tournament_players
  add foreign key (tournament_id, seat_table_id)
    references dfc_private.tournament_tables (tournament_id, id);

create index dfc_z39_tournament_player_table
  on public.dfc_z37_tournament_players (tournament_id, seat_table_id)
  where seat_table_id is not null;

-- Serialize seating, hand boundaries and eliminations on the tournament row.
-- False means existing hands must finish before the proposed redistribution.
create function dfc_private.tournament_reseat(p_id uuid)
returns boolean language plpgsql set search_path = ''
as $$
declare
  players uuid[];
  player_count integer;
  table_count integer;
  assigned_count integer;
  has_singleton boolean;
  room_count integer;
  room_size integer;
  room_id uuid;
  first_player integer := 1;
begin
  perform 1 from public.dfc_z37_tournaments
  where id = p_id and state = 'running' for update;
  if not found then return false; end if;

  select array_agg(p.user_id order by t.table_no nulls last, p.registered_at, p.user_id)
  into players
  from public.dfc_z37_tournament_players p
  left join dfc_private.tournament_tables t on t.id = p.seat_table_id
  where p.tournament_id = p_id and p.checked_in_at is not null and p.refunded_at is null
    and p.status in ('registered', 'playing');

  player_count := coalesce(cardinality(players), 0);
  select count(*)::integer, coalesce(sum(n), 0)::integer, coalesce(bool_or(n = 1), false)
    into table_count, assigned_count, has_singleton
  from (
    select seat_table_id, count(*) n
    from public.dfc_z37_tournament_players
    where tournament_id = p_id and user_id = any(players) and seat_table_id is not null
    group by seat_table_id
  ) assigned;

  if player_count > 1 and assigned_count = player_count and not has_singleton
      and (table_count = 1 or player_count > 4) then
    return true;
  end if;

  if exists (select 1 from dfc_private.tournament_tables
             where tournament_id = p_id and hand_active) then
    return false;
  end if;

  if player_count <= 1 then
    update public.dfc_z37_tournament_players
    set status = 'champion', seat_table_id = null
    where tournament_id = p_id and user_id = any(players);
    update dfc_private.tournament_tables set active = false where tournament_id = p_id and active;
    update public.dfc_z37_tournaments
    set state = 'settlement_pending', updated_at = clock_timestamp() where id = p_id;
    return false;
  end if;

  room_count := (player_count + 3) / 4;
  for room in 1..room_count loop
    room_size := least(4, player_count - first_player + 1);
    -- A remainder of five is split 3 + 2 so every player has an opponent.
    if player_count - first_player + 1 = 5 then room_size := 3; end if;

    insert into dfc_private.tournament_tables (tournament_id, table_no)
    values (p_id, room)
    on conflict (tournament_id, table_no) do update set active = true
    returning id into room_id;

    update public.dfc_z37_tournament_players set seat_table_id = room_id, status = 'playing'
    where tournament_id = p_id
      and user_id = any(players[first_player:first_player + room_size - 1]);
    first_player := first_player + room_size;
  end loop;

  update dfc_private.tournament_tables set active = false
  where tournament_id = p_id and table_no > room_count and active;
  return true;
end;
$$;

create function dfc_private.tournament_assign_after_checkin()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  update public.dfc_z37_tournaments
  set state = 'running', updated_at = clock_timestamp() where id = new.id and state = 'locked';
  perform dfc_private.tournament_reseat(new.id);
  return null;
end;
$$;

create trigger dfc_z39_tournament_assign_after_checkin
after update of checkin_closed_at on public.dfc_z37_tournaments
for each row
when (old.checkin_closed_at is null and new.checkin_closed_at is not null and new.state = 'locked')
execute function dfc_private.tournament_assign_after_checkin();

-- Pick up any tournament that closed check-in before this migration.
do $$
declare
  tournament uuid;
begin
  for tournament in
    update public.dfc_z37_tournaments set state = 'running', updated_at = clock_timestamp()
    where state = 'locked' and checkin_closed_at is not null returning id
  loop
    perform dfc_private.tournament_reseat(tournament);
  end loop;
end;
$$;

-- Contract for the game engine. Both operations must run in the transaction
-- that starts or settles the corresponding game hand.
create function dfc_private.tournament_begin_hand(p_table uuid)
returns bigint language plpgsql set search_path = ''
as $$
declare
  board dfc_private.tournament_tables%rowtype;
begin
  select * into board from dfc_private.tournament_tables where id = p_table;
  if not found then return null; end if;
  perform 1 from public.dfc_z37_tournaments
  where id = board.tournament_id and state = 'running' for update;
  if not found then return null; end if;

  select * into strict board from dfc_private.tournament_tables where id = p_table;
  if board.hand_active then return board.hand_no; end if;
  if not dfc_private.tournament_reseat(board.tournament_id) then return null; end if;

  update dfc_private.tournament_tables
  set hand_active = true, hand_no = hand_no + 1
  where id = p_table and active
    and (select count(*) from public.dfc_z37_tournament_players
         where tournament_id = board.tournament_id and seat_table_id = p_table and status = 'playing') >= 2
  returning hand_no into board.hand_no;
  return board.hand_no;
end;
$$;

create function dfc_private.tournament_finish_hand(p_table uuid, p_hand_no bigint, p_eliminated uuid[])
returns boolean language plpgsql set search_path = ''
as $$
declare
  board dfc_private.tournament_tables%rowtype;
begin
  select * into board from dfc_private.tournament_tables where id = p_table;
  if not found then return false; end if;
  perform 1 from public.dfc_z37_tournaments
  where id = board.tournament_id and state = 'running' for update;
  if not found then return false; end if;

  update dfc_private.tournament_tables set hand_active = false
  where id = p_table and hand_active and hand_no = p_hand_no;
  if not found then return false; end if;

  if exists (
    select 1 from unnest(p_eliminated) as e(user_id)
    where not exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id = board.tournament_id and p.seat_table_id = p_table
        and p.status = 'playing' and p.user_id = e.user_id
    )
  ) then raise exception 'El jugador eliminado no pertenece a la mesa de esta mano'; end if;

  update public.dfc_z37_tournament_players
  set status = 'eliminated', seat_table_id = null, eliminated_at = clock_timestamp()
  where tournament_id = board.tournament_id and seat_table_id = p_table
    and user_id = any(p_eliminated);

  update dfc_private.tournament_tables set active = false
  where id = p_table and not exists (
    select 1 from public.dfc_z37_tournament_players
    where tournament_id = board.tournament_id and seat_table_id = p_table
  );

  perform dfc_private.tournament_reseat(board.tournament_id);
  return true;
end;
$$;

revoke all on function dfc_private.tournament_reseat(uuid),
  dfc_private.tournament_assign_after_checkin(),
  dfc_private.tournament_begin_hand(uuid),
  dfc_private.tournament_finish_hand(uuid, bigint, uuid[])
from public, anon, authenticated;

create or replace function public.dfc_z39_tournament_catalog()
returns setof jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(to_jsonb(c), jsonb_build_object(
    'id', t.id, 'name', t.name, 'description', t.description, 'artwork_key', t.artwork_key,
    'starts_at', t.starts_at, 'entry_fc', t.entry_fc, 'diamond_initial', t.diamond_initial,
    'diamond_pass_cost', t.diamond_pass_cost, 'diamond_minimum', t.diamond_minimum,
    'rebuy_fc', t.rebuy_fc, 'rebuy_diamonds', t.rebuy_diamonds, 'paid_places', t.paid_places
  )) || jsonb_build_object(
    'state', case when t.state = 'draft' then 'scheduled' else t.state end,
    'entry_diamonds', t.entry_diamonds,
    'registration_closes_at', t.registration_closes_at,
    'checkin_minutes', t.checkin_minutes,
    'checkin_ends_at', t.starts_at + make_interval(mins => t.checkin_minutes),
    'checkin_closed_at', t.checkin_closed_at,
    'registered_count', (
      select count(*) from public.dfc_z37_tournament_players active
      where active.tournament_id = t.id and active.refunded_at is null
    ),
    'registered', p.user_id is not null,
    'checked_in', p.checked_in_at is not null,
    'assigned_table_no', board.table_no,
    'assigned_table_players', (
      select count(*) from public.dfc_z37_tournament_players seated
      where seated.tournament_id = t.id and seated.seat_table_id = board.id and seated.status = 'playing'
    ),
    'participant_status', p.status,
    'refunded', p.refunded_at is not null,
    'paid_fc', p.paid_fc,
    'paid_diamonds', p.paid_diamonds,
    'server_now', statement_timestamp()
  )
  from public.dfc_z37_tournaments t
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join dfc_private.tournament_tables board
    on board.id = p.seat_table_id and board.tournament_id = t.id and board.active and p.status = 'playing'
  left join public.dfc_z37_public_tournaments() c on c.id = t.id
  where t.visible and (c.id is not null or (t.state = 'settlement_pending' and p.user_id is not null))
  union all
  select jsonb_build_object(
    'id', t.id, 'name', t.name, 'description', t.description, 'artwork_key', t.artwork_key,
    'state', t.state, 'starts_at', t.starts_at, 'entry_fc', t.entry_fc,
    'entry_diamonds', t.entry_diamonds, 'registered', true, 'checked_in', p.checked_in_at is not null,
    'refunded', p.refunded_at is not null, 'paid_fc', p.paid_fc, 'paid_diamonds', p.paid_diamonds
  )
  from public.dfc_z37_tournaments t
  join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  where t.state = 'cancelled'
    and t.starts_at > now() - interval '7 days';
$$;

commit;
