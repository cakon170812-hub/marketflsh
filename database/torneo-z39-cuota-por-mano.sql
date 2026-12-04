begin;

alter table public.dfc_z37_tournaments
  add column hand_fee_start bigint not null default 0,
  add column hand_fee_cap bigint not null default 0,
  add column hand_fee_step bigint not null default 1,
  add column hand_fee_every integer not null default 5,
  add constraint dfc_z39_hand_fee_settings check (
    hand_fee_start between 0 and 1000000000 and hand_fee_cap between hand_fee_start and 1000000000
    and hand_fee_step between 1 and 1000000000 and hand_fee_every between 1 and 1000000
    and hand_fee_start<=diamond_initial and (hand_fee_start>0 or hand_fee_cap=0)
  );

create table dfc_private.tournament_hand_fees (
  hand_id bigint primary key references public.rf_domino_hands(id),
  tournament_id uuid not null references public.dfc_z37_tournaments(id),
  amount bigint not null check(amount>0),
  players uuid[] not null check(cardinality(players) between 2 and 4),
  winner_id uuid,
  settled_at timestamptz
);
alter table dfc_private.tournament_hand_fees enable row level security;
revoke all on dfc_private.tournament_hand_fees from public,anon,authenticated;

create function dfc_private.tournament_next_hand_fee(p_table bigint)
returns bigint
language sql stable set search_path = ''
as $function$
  select case when event.hand_fee_start=0 then 0 else least(event.hand_fee_cap,
    event.hand_fee_start+(select count(*) from public.rf_domino_hands h
      where h.table_id=p_table and h.status='settled')/event.hand_fee_every*event.hand_fee_step) end
  from public.dfc_z39_tournament_tables t join public.dfc_z37_tournaments event on event.id=t.tournament_id
  where t.engine_table_id=p_table
$function$;

create function dfc_private.charge_tournament_hand_fee(p_hand bigint,p_table bigint)
returns void
language plpgsql set search_path = ''
as $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_fee bigint := coalesce(dfc_private.tournament_next_hand_fee(p_table),0);
  v_players uuid[];
  v_count integer;
begin
  if v_fee=0 then return; end if;
  select e.* into strict v_event from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments e on e.id=t.tournament_id where t.engine_table_id=p_table;
  select array_agg(hp.user_id order by hp.user_id) into v_players
    from public.rf_domino_hand_players hp where hp.hand_id=p_hand;
  insert into dfc_private.tournament_hand_fees(hand_id,tournament_id,amount,players)
    values(p_hand,v_event.id,v_fee,v_players) on conflict(hand_id) do nothing;
  if not found then return; end if;

  perform 1 from public.dfc_z37_tournament_players
    where tournament_id=v_event.id and user_id=any(v_players) order by user_id for update;
  if exists(select 1 from public.dfc_z37_tournament_players where tournament_id=v_event.id
    and user_id=any(v_players) and diamonds_remaining::numeric-v_fee < -v_event.max_negative_diamonds) then
    raise exception 'Un jugador no puede cubrir la cuota de la mano';
  end if;
  update public.dfc_z37_tournament_players set diamonds_remaining=diamonds_remaining-v_fee
    where tournament_id=v_event.id and user_id=any(v_players);
  get diagnostics v_count = row_count;
  if v_count<>cardinality(v_players) then raise exception 'No se encontró a todos los jugadores de la mano'; end if;
end;
$function$;

create function dfc_private.pay_tournament_hand_fee()
returns trigger
language plpgsql security definer set search_path = ''
as $function$
declare v_fee dfc_private.tournament_hand_fees%rowtype;
begin
  update dfc_private.tournament_hand_fees set settled_at=clock_timestamp(),
    winner_id=case when new.winner_user_id=any(players) then new.winner_user_id end
    where hand_id=new.id and settled_at is null returning * into v_fee;
  if not found then return new; end if;

  if v_fee.winner_id is null then
    update public.dfc_z37_tournament_players set diamonds_remaining=diamonds_remaining+v_fee.amount
      where tournament_id=v_fee.tournament_id and user_id=any(v_fee.players);
  else
    update public.dfc_z37_tournament_players set diamonds_remaining=diamonds_remaining+v_fee.amount*cardinality(v_fee.players)
      where tournament_id=v_fee.tournament_id and user_id=v_fee.winner_id;
    if not found then raise exception 'No se encontró al ganador de la cuota'; end if;
  end if;
  return new;
end;
$function$;

create trigger dfc_z39_pay_tournament_hand_fee
after update of status on public.rf_domino_hands for each row
when (new.status='settled' and old.status is distinct from new.status)
execute function dfc_private.pay_tournament_hand_fee();

revoke all on function dfc_private.tournament_next_hand_fee(bigint),
  dfc_private.charge_tournament_hand_fee(bigint,bigint),dfc_private.pay_tournament_hand_fee() from public,anon,authenticated;

do $migration$
declare p record; s text;
begin
  for p in select * from (values
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  v_rebuy_pct numeric := (p_input->>'rebuy_prize_pct')::numeric;$$,
      $$  v_rebuy_pct numeric := (p_input->>'rebuy_prize_pct')::numeric;
  v_fee_start bigint := (p_input->>'hand_fee_start')::bigint;
  v_fee_cap bigint := (p_input->>'hand_fee_cap')::bigint;
  v_fee_step bigint := (p_input->>'hand_fee_step')::bigint;
  v_fee_every integer := (p_input->>'hand_fee_every')::integer;$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$      rebuy_prize_pct=coalesce(v_rebuy_pct,t.rebuy_prize_pct),$$,
      $$      rebuy_prize_pct=coalesce(v_rebuy_pct,t.rebuy_prize_pct),
      hand_fee_start=coalesce(v_fee_start,t.hand_fee_start),hand_fee_cap=coalesce(v_fee_cap,t.hand_fee_cap),
      hand_fee_step=coalesce(v_fee_step,t.hand_fee_step),hand_fee_every=coalesce(v_fee_every,t.hand_fee_every),$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$max_negative_diamonds,rebuy_max,rebuy_prize_pct$$,
      $$max_negative_diamonds,rebuy_max,rebuy_prize_pct,hand_fee_start,hand_fee_cap,hand_fee_step,hand_fee_every$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$coalesce(v_rebuy_max,2),coalesce(v_rebuy_pct,50)$$,
      $$coalesce(v_rebuy_max,2),coalesce(v_rebuy_pct,50),coalesce(v_fee_start,0),coalesce(v_fee_cap,0),
      coalesce(v_fee_step,1),coalesce(v_fee_every,5)$$),
    ('dfc_private.start_tournament_hand(bigint)',
      $$  return jsonb_build_object('ok', true, 'started', true, 'status', 'shuffling', 'hand_id', v_hand);$$,
      $$  perform dfc_private.charge_tournament_hand_fee(v_hand,p_table);
  return jsonb_build_object('ok', true, 'started', true, 'status', 'shuffling', 'hand_id', v_hand);$$),
    ('dfc_private.finish_tournament_table_round(bigint)',
      $$  if v_hand is null then return false; end if;$$,
      $$  if v_hand is null and coalesce(dfc_private.tournament_next_hand_fee(p_table),0)=0 then return false; end if;$$),
    ('dfc_private.finish_tournament_table_round(bigint)',
      $$  if v_settled_at is null or v_now < v_settled_at + interval '10 seconds' then return true; end if;$$,
      $$  if v_hand is not null and (v_settled_at is null or v_now < v_settled_at + interval '10 seconds') then return true; end if;$$),
    ('dfc_private.finish_tournament_table_round(bigint)',
      $$    join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id$$,
      $$    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id$$),
    ('dfc_private.finish_tournament_table_round(bigint)',
      $$      and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum)$$,
      $$      and (hp.user_id is not null or s.user_id is not null)
      and ((hp.user_id is not null and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-dfc_private.tournament_next_hand_fee(p_table)< -v_event.max_negative_diamonds))$$),
    ('public.rf_domino_get_state_v160(bigint)',
      $$        'can_rebuy',event.state='running' and event.rebuy_diamonds>0 and$$,
      $$        'current_hand_fee',(select amount from dfc_private.tournament_hand_fees where hand_id=v_hand.id and settled_at is null),
        'previous_hand_fee',(select amount from dfc_private.tournament_hand_fees where hand_id=(v_lastj->>'id')::bigint),
        'next_hand_fee',case when not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id)
          then dfc_private.tournament_next_hand_fee(p_table_id) end,
        'can_rebuy',event.state='running' and event.rebuy_diamonds>0 and$$)
  ) as patches(signature,anchor,replacement)
  loop
    s:=pg_get_functiondef(to_regprocedure(p.signature));
    if s is null or (length(s)-length(replace(s,p.anchor,'')))<>length(p.anchor) then
      raise exception 'Cambió el punto de integración: %',p.signature;
    end if;
    execute replace(s,p.anchor,p.replacement);
  end loop;
end;
$migration$;

commit;
