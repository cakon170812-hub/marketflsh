CREATE OR REPLACE FUNCTION public.rf_domino_resume_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  v_live boolean:=false;
begin
  -- Active tournament seats are assigned by the server before a hand starts.
  if uid is not null then
    update public.rf_domino_seats s set last_seen_at=clock_timestamp()
    from public.dfc_z39_tournament_tables t join public.dfc_z37_tournaments ev on ev.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where s.table_id=p_table_id and s.user_id=uid and s.state='active' and t.engine_table_id=s.table_id
      and ev.state='running' and p.user_id=uid and p.status in ('playing','rebuy_window')
      and p.signup_cancelled_at is null;
    if found then return; end if;
  end if;
  select exists(
    select 1
    from public.rf_domino_hands dh
    join public.rf_domino_hand_players hp
      on hp.hand_id=dh.id
     and hp.user_id=uid
    where dh.table_id=p_table_id
      and dh.status in ('shuffling','playing')
  )
  into v_live;

  if not v_live then
    raise exception 'La mano ya terminó y el asiento fue liberado';
  end if;

  update public.rf_domino_seats
  set state='active',
      last_seen_at=now()
  where table_id=p_table_id
    and user_id=uid
    and state='leave_after_hand';

  if not found then
    raise exception 'Ese asiento ya no está disponible';
  end if;
end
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
    order by p.diamonds_remaining,hp.seat_no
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
        'order',v_next_order,'reason',v_reason));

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
      and status in ('playing','rebuy_window'))<=v_event.paid_places;
exception when lock_not_available then
  return true;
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

CREATE OR REPLACE FUNCTION dfc_private.assign_tournament_tables(p_tournament uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
  if not found or exists (select 1 from public.dfc_z39_tournament_tables where tournament_id = p_tournament and engine_table_id is not null) then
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
    values (p_tournament, v_table_no) on conflict(tournament_id,table_no) do update set table_no=excluded.table_no returning id into v_table_id;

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
        where waiting.tournament_id=event.id and waiting.status='rebuy_window')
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

CREATE OR REPLACE FUNCTION public.dfc_z39_buy_tournament_rebuy(p_tournament uuid, p_packs integer, p_request uuid, p_expected_used integer, p_unit_fc numeric, p_unit_diamonds bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_t public.dfc_z37_tournaments%rowtype;
  v_p public.dfc_z37_tournament_players%rowtype;
  v_prior public.dfc_z37_financial_events%rowtype;
  v_total numeric;
  v_diamonds bigint;
  v_wallet_balance numeric;
  v_receipt jsonb;
begin
  if v_user is null then
    raise exception 'Inicia sesión para recomprar' using errcode = '42501';
  end if;
  if p_request is null or p_packs is null or p_packs not between 1 and 2
     or p_expected_used is null or p_expected_used not between 0 and 2 then
    raise exception 'Elige uno o dos paquetes disponibles';
  end if;

  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found then raise exception 'El torneo no está disponible'; end if;
  select * into v_p from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and user_id = v_user for update;
  if not found or v_p.entry_confirmed_at is null or v_p.signup_cancelled_at is not null then
    raise exception 'La recompra está disponible para participantes confirmados' using errcode = '42501';
  end if;

  -- A repeated request returns its receipt even after the tournament closes.
  select * into v_prior from public.dfc_z37_financial_events where external_request_id = p_request;
  if found then
    if v_prior.tournament_id is distinct from p_tournament or v_prior.user_id is distinct from v_user
       or v_prior.event_type <> 'rebuy' or v_prior.metadata->>'packs' is distinct from p_packs::text
       or v_prior.metadata->>'previous_used' is distinct from p_expected_used::text
       or (v_prior.metadata->>'unit_fc')::numeric is distinct from p_unit_fc
       or (v_prior.metadata->>'unit_diamonds')::bigint is distinct from p_unit_diamonds then
      raise exception 'La referencia de recompra ya está en uso';
    end if;
    return v_prior.metadata->'receipt';
  end if;

  if v_t.state <> 'running' or v_p.status not in ('playing', 'rebuy_window')
     or exists(select 1 from dfc_private.tournament_finals where tournament_id=v_t.id)
     or (v_p.status = 'rebuy_window' and coalesce(v_p.rebuy_deadline, '-infinity'::timestamptz) <= clock_timestamp()) then
    raise exception 'La recompra ya no está disponible' using errcode = 'DF011';
  end if;
  if not exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.rf_domino_seats s on s.table_id = t.engine_table_id and s.user_id = v_user
      and s.state = 'active'
    where t.tournament_id = p_tournament and t.id = v_p.seat_table_id
  ) then raise exception 'Vuelve a tu mesa para recomprar' using errcode = 'DF011'; end if;
  if v_p.rebuys_used <> p_expected_used or v_p.rebuys_used + p_packs > v_t.rebuy_max then
    raise exception 'Cambió tu cupo de recompras. Revisa los paquetes disponibles' using errcode = 'DF011';
  end if;
  if v_t.rebuy_diamonds <= 0 or v_t.rebuy_fc is distinct from p_unit_fc
     or v_t.rebuy_diamonds is distinct from p_unit_diamonds then
    raise exception 'Cambió el precio o el contenido del paquete' using errcode = 'DF011';
  end if;

  v_total := v_t.rebuy_fc * p_packs;
  v_diamonds := v_t.rebuy_diamonds * p_packs;
  if v_total > 0 then
    update public.rf_profiles set balance = balance - v_total, updated_at = now()
    where id = v_user and balance >= v_total returning balance into v_wallet_balance;
    if not found then raise exception 'Saldo Flash Coin insuficiente'; end if;

    insert into public.rf_wallet_ledger(user_id, delta, balance_after, movement_type, reference)
    values (v_user, -v_total, v_wallet_balance, 'TORNEO_RECOMPRA',
      'DFC_TOURNAMENT_REBUY:' || p_request);
  end if;

  update public.dfc_z37_tournament_players
     set rebuys_used = rebuys_used + p_packs, diamonds_remaining = diamonds_remaining + v_diamonds,
         status = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           then 'playing' else status end,
         rebuy_deadline = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           then null else rebuy_deadline end
   where tournament_id = p_tournament and user_id = v_user
   returning * into strict v_p;
  update public.dfc_z37_tournament_funds
     set fc_rebuy_gross = fc_rebuy_gross + v_total, diamond_issued_total = diamond_issued_total + v_diamonds,
         updated_at = now()
   where tournament_id = p_tournament;
  if not found then raise exception 'Faltan los fondos del torneo'; end if;

  v_receipt := jsonb_build_object(
    'packs', p_packs, 'charged_fc', v_total, 'diamonds_added', v_diamonds,
    'diamonds', v_p.diamonds_remaining, 'used', v_p.rebuys_used,
    'left', v_t.rebuy_max - v_p.rebuys_used
  );
  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, fc_delta, diamond_delta, metadata
  ) values (
    p_tournament, v_user, p_request, 'rebuy', -v_total, v_diamonds,
    jsonb_build_object('packs',p_packs,'previous_used',p_expected_used,
      'unit_fc',v_t.rebuy_fc,'unit_diamonds',v_t.rebuy_diamonds,'receipt',v_receipt)
  );
  return v_receipt;
end;
$function$;
