begin;

create function dfc_private.plan_tournament_seat_moves(p_tournament uuid)
returns table (seat_id uuid,player_id uuid,from_engine bigint,to_engine bigint,to_table uuid,to_seat integer)
language sql stable set search_path = ''
as $function$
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
        where waiting.tournament_id=event.id and waiting.status='rebuy_window')
  ), tables as (
    select tournament_table,engine_table_id,table_no,count(*)::integer as players,
      sum(count(*)) over () as total
    from seated group by tournament_table,engine_table_id,table_no
  ), capacity as (
    select t.*,case when total<=4 or players=1 then players else greatest(players-2,0) end as available
    from tables t
  ), destination as (
    select a.*,least(a.total,4)-a.players as vacancies
    from capacity a
    where a.players<least(a.total,4)
      and (select count(*) from public.rf_domino_seats s where s.table_id=a.engine_table_id and s.seat_no between 1 and 4)
        =a.players
      and (select sum(b.available) from capacity b where b.table_no>a.table_no)>=least(a.total,4)-a.players
    order by a.table_no limit 1
  ), donors as (
    select s.*,row_number() over(partition by s.tournament_table order by s.seat_no desc,s.user_id) as donor_order
    from seated s join destination d on s.table_no>d.table_no
  ), moves as (
    select s.*,row_number() over(order by s.table_no desc,s.donor_order) as ordinal
    from donors s join capacity c on c.tournament_table=s.tournament_table
    where s.donor_order<=c.available
  ), free_seats as (
    select d.engine_table_id,d.tournament_table,i.seat_no,row_number() over(order by i.seat_no) as ordinal
    from destination d cross join generate_series(1,4) i(seat_no)
    where not exists(select 1 from public.rf_domino_seats s where s.table_id=d.engine_table_id and s.seat_no=i.seat_no)
  )
  select m.id,m.user_id,m.engine_table_id,f.engine_table_id,f.tournament_table,f.seat_no
  from moves m join free_seats f using(ordinal) cross join destination d where m.ordinal<=d.vacancies
$function$;

create or replace function dfc_private.tournament_merge_pending(p_engine_table bigint)
returns boolean
language sql stable set search_path = ''
as $function$
  select exists (
    select 1 from public.dfc_z39_tournament_tables t
    cross join lateral dfc_private.plan_tournament_seat_moves(t.tournament_id) plan
    where t.engine_table_id=p_engine_table and p_engine_table in (plan.from_engine,plan.to_engine)
  )
$function$;

create or replace function dfc_private.consolidate_tournament_tables(p_tournament uuid)
returns boolean
language plpgsql set search_path = ''
as $function$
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
       h.status in ('playing','shuffling') or (h.status='settled' and h.settled_at>clock_timestamp()-interval '10 seconds')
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

create or replace function dfc_private.consolidate_due_tournament_tables()
returns void
language sql set search_path = ''
as $function$
  select dfc_private.consolidate_tournament_tables(t.id)
  from public.dfc_z37_tournaments t
  where t.state='running' and t.entry_closed_at is not null
    and exists(select 1 from dfc_private.plan_tournament_seat_moves(t.id))
  order by t.id
$function$;

revoke all on function dfc_private.plan_tournament_seat_moves(uuid) from public,anon,authenticated;

commit;
