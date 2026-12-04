begin;

create table dfc_private.tournament_finals (
  tournament_id uuid primary key references public.dfc_z37_tournaments(id),
  hand_id bigint references public.rf_domino_hands(id),
  place_in_play integer,
  last_winner uuid
);
create table dfc_private.tournament_finalists (
  tournament_id uuid not null references dfc_private.tournament_finals(tournament_id),
  user_id uuid not null,
  diamonds bigint not null,
  competed_for integer,
  final_position integer,
  primary key (tournament_id,user_id),
  unique (tournament_id,final_position),
  foreign key (tournament_id,user_id) references public.dfc_z37_tournament_players(tournament_id,user_id)
);
alter table dfc_private.tournament_finals enable row level security;
alter table dfc_private.tournament_finalists enable row level security;
revoke all on dfc_private.tournament_finals,dfc_private.tournament_finalists from public,anon,authenticated;

create function dfc_private.deal_tournament_tiebreak(p_tournament uuid,p_players uuid[])
returns bigint
language plpgsql set search_path = ''
as $function$
declare
  v_engine bigint;
  v_table uuid;
  v_hand bigint;
  v_seat record;
begin
  if cardinality(p_players) not between 2 and 4 then raise exception 'Cupo de desempate inválido'; end if;
  if exists(
    select 1 from public.rf_domino_seats s where s.user_id=any(p_players) and not exists(
      select 1 from public.dfc_z39_tournament_tables t
      where t.tournament_id=p_tournament and t.engine_table_id=s.table_id
    )
  ) then raise lock_not_available; end if;

  insert into public.rf_domino_tables(config_id,table_no)
  select 30000,coalesce(max(table_no),0)+1 from public.rf_domino_tables where config_id=30000
  returning id into v_engine;
  insert into public.rf_domino_012o_table_modes(table_id,game_mode,is_visible) values(v_engine,'normal',false);
  insert into public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id)
  select p_tournament,coalesce(max(table_no),0)+1,v_engine
  from public.dfc_z39_tournament_tables where tournament_id=p_tournament returning id into v_table;
  update public.dfc_z37_tournament_players set seat_table_id=v_table
   where tournament_id=p_tournament and user_id=any(p_players);

  for v_seat in select user_id,seat_no from unnest(p_players) with ordinality s(user_id,seat_no)
  loop
    update public.rf_domino_seats set table_id=v_engine,seat_no=v_seat.seat_no,state='active',is_ready=true
      where user_id=v_seat.user_id;
    if not found then
      insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,is_ready,last_seen_at)
      values(v_engine,v_seat.user_id,v_seat.seat_no,0,true,clock_timestamp());
    end if;
  end loop;
  insert into public.rf_domino_hands(table_id,status,pot,commission,play_starts_at)
  values(v_engine,'shuffling',0,0,clock_timestamp()+interval '14 seconds') returning id into v_hand;
  insert into public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles)
  select v_hand,user_id,seat_no,'[]'::jsonb from unnest(p_players) with ordinality s(user_id,seat_no);
  return v_hand;
end;
$function$;

create function dfc_private.advance_tournament_final(p_event uuid)
returns void
language plpgsql set search_path = ''
as $function$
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

create function dfc_private.advance_tournament_finals()
returns void
language plpgsql security definer set search_path = ''
as $function$
declare v_event uuid;
begin
  for v_event in
    select t.id from public.dfc_z37_tournaments t
    where t.state='settlement_pending' or (t.state='running' and
      (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id
        and p.status in ('playing','rebuy_window'))<=t.paid_places)
    order by t.starts_at,t.id
  loop
    begin
      perform dfc_private.advance_tournament_final(v_event);
    exception when others then
      raise warning 'Avance del cierre del torneo % [%]: %',v_event,sqlstate,sqlerrm;
    end;
  end loop;
end;
$function$;

revoke all on function dfc_private.deal_tournament_tiebreak(uuid,uuid[]) from public,anon,authenticated;
revoke all on function dfc_private.advance_tournament_final(uuid) from public,anon,authenticated;
revoke all on function dfc_private.advance_tournament_finals() from public,anon,authenticated;

do $migration$
declare
  v_patch record;
  v_sql text;
begin
  for v_patch in select * from (values
    ('dfc_private.finish_tournament_table_round(bigint)',
      $$  if not found then return false; end if;$$,
      $$  if not found then return false; end if;
  if exists(select 1 from dfc_private.tournament_finals where tournament_id=v_table.tournament_id) then return true; end if;$$),
    ('dfc_private.finish_tournament_table_round(bigint)',
      $$  return v_waiting or dfc_private.tournament_merge_pending(p_table);$$,
      $$  return v_waiting or dfc_private.tournament_merge_pending(p_table) or
    (select count(*) from public.dfc_z37_tournament_players where tournament_id=v_event.id
      and status in ('playing','rebuy_window'))<=v_event.paid_places;$$),
    ('dfc_private.tournament_merge_pending(bigint)',
      $$    where t.engine_table_id = p_engine_table and event.state = 'running'$$,
      $$    where t.engine_table_id = p_engine_table and event.state = 'running'
      and not exists(select 1 from dfc_private.tournament_finals where tournament_id=event.id)$$),
    ('public.dfc_z39_buy_tournament_rebuy(uuid,integer,uuid,integer,numeric,bigint)',
      $$  if v_t.state <> 'running' or v_p.status not in ('playing', 'rebuy_window')$$,
      $$  if v_t.state <> 'running' or v_p.status not in ('playing', 'rebuy_window')
     or exists(select 1 from dfc_private.tournament_finals where tournament_id=v_t.id)$$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$  v_movej jsonb;$$,
      $$  v_movej jsonb;
  v_final_result jsonb;$$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$begin
  if exists ($$,
      $$begin
  select jsonb_build_object('state',event.state,'place',p.final_position,'amount_fc',prize.fc_amount)
    into v_final_result
  from public.dfc_z39_tournament_tables t
  join public.dfc_z37_tournaments event on event.id=t.tournament_id
  join public.dfc_z37_tournament_players p on p.tournament_id=event.id and p.user_id=v_uid
  left join public.dfc_z37_tournament_prizes prize on prize.tournament_id=event.id and prize.user_id=v_uid
  where t.engine_table_id=p_table_id and event.state in ('settlement_pending','settled')
    and p.seat_table_id=t.id and p.final_position is not null and p.status<>'eliminated';
  if v_final_result is not null then
    return jsonb_build_object('me',v_uid,'seats','[]'::jsonb,'tournament_result',v_final_result);
  end if;
  if exists ($$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$        'can_rebuy',event.state='running' and event.rebuy_diamonds>0 and$$,
      $$        'is_tiebreak',exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id and f.hand_id=v_hand.id),
        'can_rebuy',event.state='running' and event.rebuy_diamonds>0 and
          not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id) and$$),
    ('public.dfc_z39_tournament_entry_catalog()',
      $$    'entry_eliminated_at', p.eliminated_at,$$,
      $$    'entry_eliminated_at', p.eliminated_at,
    'final_position', p.final_position,
    'my_prize_fc', (select award.fc_amount from public.dfc_z37_tournament_prizes award
      where award.tournament_id=t.id and award.user_id=p.user_id),$$),
    ('public.dfc_z39_admin_open_tournament(uuid)',
      $$  if v_t.entry_diamonds>0 then raise exception 'Configura una inscripción en Flash Coin o gratis'; end if;$$,
      $$  if v_t.entry_diamonds>0 then raise exception 'Configura una inscripción en Flash Coin o gratis'; end if;
  if v_t.min_players<v_t.paid_places then
    raise exception 'El mínimo de jugadores debe cubrir todos los puestos premiados';
  end if;$$)
  ) as patches(signature,anchor,replacement)
  loop
    v_sql:=pg_get_functiondef(to_regprocedure(v_patch.signature));
    if v_sql is null or (length(v_sql)-length(replace(v_sql,v_patch.anchor,'')))<>length(v_patch.anchor) then
      raise exception 'Cambió el punto de integración: %',v_patch.signature;
    end if;
    execute replace(v_sql,v_patch.anchor,v_patch.replacement);
  end loop;
end;
$migration$;

select cron.schedule('dfc-z39-tournament-finals','3 seconds','select dfc_private.advance_tournament_finals()');

commit;
