alter table public.dfc_z39_tournament_tables add column last_balance_hand_id bigint;

create function dfc_private.tournament_balance_too_low(p_balance bigint, p_minimum bigint)
returns boolean
language sql immutable set search_path = ''
as $function$
  select p_balance <= 0 or p_balance < p_minimum
$function$;

-- Returns true while another hand must wait. Locks match the shared dealer;
-- the tournament row serializes ranking, purchases and table consolidation.
create function dfc_private.finish_tournament_table_round(p_table bigint)
returns boolean
language plpgsql set search_path = ''
as $function$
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

  if not pg_try_advisory_xact_lock(1241000000::bigint + p_table)
     or not pg_try_advisory_xact_lock(1242900000::bigint + p_table) then
    raise lock_not_available;
  end if;
  if exists (select 1 from public.rf_domino_hands where table_id = p_table and status in ('shuffling', 'playing')) then
    return false;
  end if;

  select id, settled_at into v_hand, v_settled_at from public.rf_domino_hands
   where table_id = p_table and status = 'settled' order by id desc limit 1;
  if v_hand is null then return false; end if;

  select * into v_event from public.dfc_z37_tournaments
   where id = v_table.tournament_id and state = 'running' for update skip locked;
  if not found then
    raise lock_not_available;
  end if;
  v_now := clock_timestamp();
  if v_settled_at is null or v_now < v_settled_at + interval '10 seconds' then return true; end if;

  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum)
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
      when v_player.rebuys_used >= v_event.rebuy_max or v_event.rebuy_diamonds <= 0 then 'rebuy_unavailable'
      when not v_player.has_active_seat then 'seat_released'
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
  return v_waiting or dfc_private.tournament_merge_pending(p_table);
exception when lock_not_available then
  return true;
end;
$function$;

do $migration$
declare patch record; v_definition text;
begin
  for patch in select * from (values
    ('dfc_private.advance_tournament_engine()',
      $$      perform public.rf_domino_tick_v11(v_engine);$$,
      $$      if not dfc_private.finish_tournament_table_round(v_engine) then
        perform public.rf_domino_tick_v11(v_engine);
      end if;$$),
    ('dfc_private.start_tournament_hand(bigint)',
      $$  select count(*) into v_players from public.rf_domino_seats s$$,
      $$  if dfc_private.finish_tournament_table_round(p_table) then
    return jsonb_build_object('ok',true,'started',false,'status','tournament_round_pending');
  end if;
  select count(*) into v_players from public.rf_domino_seats s$$),
    ('dfc_private.tournament_merge_pending(bigint)',
      $$      and count(live.id) = 4$$,
      $$      and count(live.id) = 4 and bool_and(p.status <> 'rebuy_window')$$),
    ('dfc_private.move_tournament_engine_seats(uuid,uuid)',
      $$  -- Require one real, active seat for each of the four surviving players$$,
      $$  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    cross join lateral (
      select id from public.rf_domino_hands where table_id=t.engine_table_id and status='settled'
       order by id desc limit 1
    ) last_hand
    where t.tournament_id=p_tournament and t.last_balance_hand_id is distinct from last_hand.id
  ) then return false; end if;

  -- Require one real, active seat for each of the four surviving players$$),
    ('public.dfc_z39_buy_tournament_rebuy(uuid,integer,uuid,integer,numeric,bigint)',
      $$     set rebuys_used = rebuys_used + p_packs, diamonds_remaining = diamonds_remaining + v_diamonds$$,
      $$     set rebuys_used = rebuys_used + p_packs, diamonds_remaining = diamonds_remaining + v_diamonds,
         status = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           then 'playing' else status end,
         rebuy_deadline = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           then null else rebuy_deadline end$$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$  if not exists($$,
      $$  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where t.engine_table_id=p_table_id and p.user_id=v_uid and p.status='eliminated'
  ) then
    return jsonb_build_object('me',v_uid,'seats','[]'::jsonb,'tournament_eliminated',true);
  end if;
  if not exists($$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$        'rebuys_used',p.rebuys_used,'rebuys_left',greatest(0,event.rebuy_max-p.rebuys_used),$$,
      $$        'rebuys_used',p.rebuys_used,'rebuys_left',greatest(0,event.rebuy_max-p.rebuys_used),
        'rebuy_deadline',p.rebuy_deadline,'player_status',p.status,$$),
    ('public.dfc_z39_tournament_entry_catalog()',
      $$    'entry_confirmed_at', p.entry_confirmed_at,$$,
      $$    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_eliminated_at', p.eliminated_at,$$)
  ) as patches(signature, anchor, replacement)
  loop
    v_definition := pg_get_functiondef(to_regprocedure(patch.signature));
    if v_definition is null or
       (length(v_definition) - length(replace(v_definition,patch.anchor,''))) <> length(patch.anchor) then
      raise exception 'El punto de integración cambió: %', patch.signature;
    end if;
    execute replace(v_definition,patch.anchor,patch.replacement);
  end loop;
end;
$migration$;

revoke all on function dfc_private.tournament_balance_too_low(bigint,bigint) from public, anon, authenticated;
revoke all on function dfc_private.finish_tournament_table_round(bigint) from public, anon, authenticated;
