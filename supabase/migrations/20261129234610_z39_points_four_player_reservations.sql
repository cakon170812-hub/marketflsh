-- A free seat in a flexible four-player match is reserved for its replay.
-- The current participants, score, and funds are untouched until rotation.
alter table dfc_private.points_spectator_seats
  drop constraint points_spectator_seats_seat_no_check,
  add constraint points_spectator_seats_seat_no_check check (seat_no between 1 and 4);

CREATE OR REPLACE FUNCTION dfc_private.points_spectator_terms(g dfc_z37_points_matches)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select dfc_private.points_terms(coalesce(g.flexible_capacity,g.players)::int,
    g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,
    coalesce(g.pass_fee_fc,c.pass_fee_fc))
  from public.dfc_z37_points_configs c
  where c.id=g.config_id and c.enabled and c.archived_at is null
    and ((c.players=3 and coalesce(g.flexible_capacity,g.players)=3)
      or (c.players=4 and c.allow_short_start and g.flexible_capacity=4))
$function$;

create or replace function dfc_private.points_spectator_position(p_table bigint)
returns table(seat_no smallint,timing text)
language sql stable set search_path='' as $$
  select n::smallint,
    case when coalesce(g.flexible_capacity,g.players)=4 or s.id is not null
      then 'next_match' else 'next_hand' end
  from public.dfc_z37_points_matches g
  cross join lateral generate_series(1,coalesce(g.flexible_capacity,g.players)) n
  left join public.rf_domino_seats s on s.table_id=p_table and s.seat_no=n
  left join public.rf_domino_bot_instances_v18 b on b.table_id=p_table and b.user_id=s.user_id
  where g.engine_table_id=p_table and g.state='playing'
    and dfc_private.points_spectator_terms(g) is not null
    and (s.id is null or (coalesce(g.flexible_capacity,g.players)=3 and b.user_id is not null))
    and not exists(select 1 from dfc_private.points_spectator_seats r
      where r.table_id=p_table and r.seat_no=n and r.status='pending')
  order by (s.id is not null),n limit 1
$$;

CREATE OR REPLACE FUNCTION dfc_private.points_spectator_state(p_table bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'spectator_terms',a.terms,
    'spectator_admission',case when a.terms is not null and g.state='playing'
      then (select pos.timing from dfc_private.points_spectator_position(p_table) pos) end,
    'spectator_request',(select jsonb_build_object('status',r.status,'timing',r.timing,'seat_no',r.seat_no)
      from dfc_private.points_spectator_seats r
      where r.table_id=p_table and r.user_id=auth.uid() and
        (r.match_id=g.id or (r.status='seated' and exists(
          select 1 from public.rf_domino_seats s where s.table_id=p_table and s.user_id=r.user_id and s.state='active')))
      order by r.created_at desc limit 1),
    'reserved_profiles',coalesce((select jsonb_agg(jsonb_build_object('seat',r.seat_no,'timing',r.timing,
      'name',coalesce(nullif(trim(concat_ws(' ',p.first_name,p.last_name)),''),'Jugador'),
      'avatar_url',p.avatar_url))
      from dfc_private.points_spectator_seats r join public.rf_profiles p on p.id=r.user_id
      where r.table_id=p_table and r.match_id=g.id and r.status='pending' and (r.timing='next_hand' or g.flexible_capacity=4)),'[]'::jsonb)
  )
  from public.dfc_z37_points_matches g
  cross join lateral (select dfc_private.points_spectator_terms(g) as terms) a
  where g.engine_table_id=p_table and auth.uid() is not null
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_activate_spectator_seats(p_table bigint, p_previous uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  g public.dfc_z37_points_matches%rowtype;
  r dfc_private.points_spectator_seats%rowtype;
  current_terms jsonb;
  pos smallint;
  selected_team smallint;
  minimum numeric;
  seated integer;
begin
  select * into g from public.dfc_z37_points_matches where engine_table_id=p_table;
  if not found or (p_previous is null and g.state<>'playing') or
    (p_previous is not null and g.state<>'waiting') or not exists(
      select 1 from dfc_private.points_spectator_seats pending
      where pending.match_id=coalesce(p_previous,g.id) and pending.status='pending'
        and (p_previous is not null or pending.timing='next_hand')
    ) then return; end if;
  -- The dealer already holds its engine lock. Do not wait for a points
  -- transaction that might be holding the configuration lock while it deals.
  if not pg_try_advisory_xact_lock(hashtextextended(g.config_id::text,37)) then
    raise sqlstate 'DF006' using message='Admisión de asiento pendiente';
  end if;
  select * into g from public.dfc_z37_points_matches where id=g.id and engine_table_id=p_table for update;
  if not found or (p_previous is null and g.state<>'playing') or
     (p_previous is not null and g.state<>'waiting') then return; end if;
  if exists(select 1 from public.rf_domino_hands where table_id=p_table and status in ('playing','shuffling'))
  then return; end if;
  if g.state='playing' and g.players<>(
    select count(*) from public.dfc_z37_points_participants p
    join public.rf_domino_seats s on s.user_id=p.user_id and s.table_id=p_table and s.state='active'
    where p.match_id=g.id and p.charged
  ) then return; end if;
  current_terms:=dfc_private.points_spectator_terms(g);
  select c.min_pass_balance_fc into strict minimum from public.dfc_z37_points_configs c where c.id=g.config_id;

  for r in select * from dfc_private.points_spectator_seats
    where match_id=coalesce(p_previous,g.id) and status='pending'
      and (p_previous is not null or timing='next_hand')
    order by created_at,seat_no for update
  loop
    -- Each admission is atomic on its own. Losing funds or taking another
    -- table while waiting must not stop the remaining players from dealing.
    begin
      if r.terms is distinct from current_terms or r.pass_balance<minimum or
         exists(select 1 from public.rf_domino_seats s where s.user_id=r.user_id) then
        raise sqlstate 'DF004';
      end if;
      select n::smallint into pos from generate_series(1,coalesce(g.flexible_capacity,g.players)) n
      where not exists(select 1 from public.rf_domino_seats s where s.table_id=p_table and s.seat_no=n)
        and not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=g.id and p.seat_number=n)
      order by (n<>r.seat_no),n limit 1;
      if pos is null then raise sqlstate 'DF004'; end if;
      if g.state='playing' then
        select n::smallint into selected_team from generate_series(1,3) n
          where not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=g.id and p.team=n)
          limit 1;
        if selected_team is null or g.players>=3 then raise sqlstate 'DF004'; end if;
      else
        selected_team:=1;
      end if;
      perform dfc_private.points_require_entry_funds(r.user_id,g.entry_fc+r.pass_balance,g.entry_diamonds);
      insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
        values(p_table,r.user_id,pos,r.pass_balance,'active',true,clock_timestamp());
      if r.pass_balance>0 then
        update public.rf_profiles set balance=balance-r.pass_balance,updated_at=now()
          where id=r.user_id and balance>=r.pass_balance;
        if not found then raise sqlstate 'DF004'; end if;
        perform public.rf_add_ledger(r.user_id,-r.pass_balance,'DOMINO_PUNTOS_SALDO_PASES','Mesa por puntos '||p_table,r.user_id);
      end if;
      insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
        values(g.id,r.user_id,pos,selected_team,true);
      if g.state='playing' then
        update public.dfc_z37_points_matches set players=3 where id=g.id;
        g.players:=3;
      end if;
      update dfc_private.points_spectator_seats set status='seated',seat_no=pos,match_id=g.id
        where user_id=r.user_id and request_id=r.request_id;
    exception when sqlstate 'DF004' or unique_violation then
      update dfc_private.points_spectator_seats set status='failed',match_id=g.id
        where user_id=r.user_id and request_id=r.request_id;
    end;
  end loop;

  if g.state='waiting' then
    select count(*) into seated from public.dfc_z37_points_participants where match_id=g.id and charged;
    if seated>=2 then
      update public.dfc_z37_points_matches
      set starts_at=dfc_private.points_start_time(p_table,g.players,seated,starts_at) where id=g.id;
    end if;
  end if;
end
$function$;
