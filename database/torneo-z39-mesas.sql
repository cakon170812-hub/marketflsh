create table public.dfc_z39_tournament_tables (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.dfc_z37_tournaments(id),
  table_no integer not null check (table_no > 0),
  engine_table_id bigint unique references public.rf_domino_tables(id),
  unique (tournament_id, table_no),
  unique (tournament_id, id)
);

alter table public.dfc_z39_tournament_tables enable row level security;
revoke all on public.dfc_z39_tournament_tables from public, anon, authenticated;

alter table public.dfc_z37_tournament_players
  add constraint dfc_z39_tournament_player_table_fk
  foreign key (tournament_id, seat_table_id)
  references public.dfc_z39_tournament_tables(tournament_id, id);

create index dfc_z39_tournament_players_table_idx
  on public.dfc_z37_tournament_players(tournament_id, seat_table_id);

create function dfc_private.assign_tournament_tables(p_tournament uuid)
returns void
language plpgsql set search_path = ''
as $function$
declare
  v_players integer;
  v_tables integer;
  v_table_no integer;
  v_table_id uuid;
  v_offset integer := 0;
  v_size integer;
begin
  perform 1 from public.dfc_z37_tournaments
   where id = p_tournament and state = 'locked' and entry_closed_at is not null
   for update;
  if not found or exists (select 1 from public.dfc_z39_tournament_tables where tournament_id = p_tournament) then
    return;
  end if;

  select count(*) into v_players from public.dfc_z37_tournament_players
   where tournament_id = p_tournament and status = 'registered'
     and entry_confirmed_at is not null and signup_cancelled_at is null;
  if v_players < 2 then return; end if;

  v_tables := (v_players + 3) / 4;
  for v_table_no in 1..v_tables loop
    v_size := v_players / v_tables + case when v_table_no <= v_players % v_tables then 1 else 0 end;
    insert into public.dfc_z39_tournament_tables(tournament_id, table_no)
    values (p_tournament, v_table_no) returning id into v_table_id;

    update public.dfc_z37_tournament_players p set seat_table_id = v_table_id
    where p.tournament_id = p_tournament and p.user_id in (
      select user_id from public.dfc_z37_tournament_players
       where tournament_id = p_tournament and status = 'registered'
         and entry_confirmed_at is not null and signup_cancelled_at is null
       order by entry_confirmed_at, registered_at, user_id
       offset v_offset limit v_size
    );
    v_offset := v_offset + v_size;
  end loop;
end;
$function$;

create function dfc_private.assign_tournament_tables_on_entry_close()
returns trigger
language plpgsql security definer set search_path = ''
as $function$
begin
  perform dfc_private.assign_tournament_tables(new.id);
  return null;
end;
$function$;

create trigger dfc_z39_assign_tournament_tables_on_entry_close
after update of entry_closed_at on public.dfc_z37_tournaments
for each row
when (old.entry_closed_at is null and new.entry_closed_at is not null and new.state = 'locked')
execute function dfc_private.assign_tournament_tables_on_entry_close();

create function dfc_private.consolidate_tournament_tables(p_tournament uuid)
returns boolean
language plpgsql set search_path = ''
as $function$
declare
  v_players integer;
  v_tables integer;
  v_destination uuid;
begin
  perform 1 from public.dfc_z37_tournaments
   where id = p_tournament and state in ('locked', 'running') and entry_closed_at is not null
   for update;
  if not found then return false; end if;

  select count(*), count(distinct seat_table_id) into v_players, v_tables
  from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and seat_table_id is not null
    and signup_cancelled_at is null and status in ('registered', 'playing', 'rebuy_window');
  if v_players not between 2 and 4 or v_tables < 2 then return false; end if;

  -- Let the gameplay adapter finish any live hands and move engine seats
  -- in the same transaction before enabling consolidation for those tables.
  if exists (
    select 1 from public.dfc_z39_tournament_tables
    where tournament_id = p_tournament and engine_table_id is not null
  ) then return false; end if;

  select t.id into strict v_destination
  from public.dfc_z39_tournament_tables t
  join public.dfc_z37_tournament_players p
    on p.tournament_id = t.tournament_id and p.seat_table_id = t.id
  where t.tournament_id = p_tournament and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  group by t.id, t.table_no
  order by count(*) desc, t.table_no
  limit 1;

  update public.dfc_z37_tournament_players
     set seat_table_id = v_destination
   where tournament_id = p_tournament and seat_table_id is not null
     and seat_table_id <> v_destination and signup_cancelled_at is null
     and status in ('registered', 'playing', 'rebuy_window');
  return true;
end;
$function$;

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
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z39_tournament_tables seat on seat.tournament_id = p.tournament_id
    and seat.id = p.seat_table_id and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  order by s.starts_at, s.name
$function$;

revoke all on function dfc_private.assign_tournament_tables(uuid) from public, anon, authenticated;
revoke all on function dfc_private.assign_tournament_tables_on_entry_close() from public, anon, authenticated;
revoke all on function dfc_private.consolidate_tournament_tables(uuid) from public, anon, authenticated;
revoke all on function public.dfc_z39_tournament_entry_catalog() from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_entry_catalog() to anon, authenticated;

create function dfc_private.consolidate_due_tournament_tables()
returns void
language sql set search_path = ''
as $function$
  select dfc_private.consolidate_tournament_tables(t.id)
  from public.dfc_z37_tournaments t
  where t.state in ('locked', 'running') and t.entry_closed_at is not null
    and exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id = t.id and p.status = 'eliminated' and p.seat_table_id is not null
    )
  order by t.id
$function$;

revoke all on function dfc_private.consolidate_due_tournament_tables() from public, anon, authenticated;
select cron.schedule('dfc-z39-tournament-table-consolidation', '* * * * *',
  'select dfc_private.consolidate_due_tournament_tables()');

-- Reconcile tournaments whose entry closed before this migration.
select dfc_private.assign_tournament_tables(id)
from public.dfc_z37_tournaments
where state = 'locked' and entry_closed_at is not null
order by id;
