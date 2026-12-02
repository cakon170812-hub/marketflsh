begin;

alter table public.dfc_z37_tournaments
  drop constraint dfc_z37_tournaments_rebuy_max_check,
  add column rebuy_min_packets smallint not null default 1,
  add constraint dfc_z39_tournament_packet_limits check (rebuy_min_packets between 1 and rebuy_max);

alter table public.dfc_z37_tournament_players
  drop constraint dfc_z37_tournament_players_rebuys_used_check,
  add constraint dfc_z39_tournament_packets_used check (rebuys_used >= 0);

create table dfc_private.tournament_rebuy_orders (
  request_id uuid primary key,
  tournament_id uuid not null,
  user_id uuid not null,
  hand_id bigint not null references dfc_private.tournament_hand_reviews(hand_id),
  packets smallint not null check (packets > 0),
  packets_used smallint not null check (packets_used >= packets),
  price numeric(20,2) not null check (price >= 0),
  diamonds bigint not null check (diamonds > 0),
  opens_at timestamptz not null,
  credited_at timestamptz,
  foreign key (tournament_id, user_id) references public.dfc_z37_tournament_players(tournament_id, user_id)
);
alter table dfc_private.tournament_rebuy_orders enable row level security;
revoke all on dfc_private.tournament_rebuy_orders from public, anon, authenticated;
create unique index dfc_z39_one_open_rebuy_order
  on dfc_private.tournament_rebuy_orders (tournament_id, user_id) where credited_at is null;
create index dfc_z39_rebuy_orders_due
  on dfc_private.tournament_rebuy_orders (opens_at) where credited_at is null;

-- The caller holds the tournament row lock before moving any balance.
create function dfc_private.tournament_credit_rebuy(p_request uuid)
returns void language plpgsql set search_path = ''
as $$
declare
  purchase dfc_private.tournament_rebuy_orders%rowtype;
  credited timestamptz := clock_timestamp();
begin
  update dfc_private.tournament_rebuy_orders
  set credited_at = credited
  where request_id = p_request and credited_at is null and opens_at <= credited
  returning * into purchase;
  if not found then return; end if;

  update public.dfc_z37_tournament_players
  set diamonds_remaining = diamonds_remaining + purchase.diamonds,
      status = case when status = 'rebuy_window' then 'playing' else status end,
      rebuy_deadline = null, rebuy_reason = null
  where tournament_id = purchase.tournament_id and user_id = purchase.user_id;

  update public.dfc_z37_tournament_funds
  set diamond_issued_total = diamond_issued_total + purchase.diamonds, updated_at = credited
  where tournament_id = purchase.tournament_id;
  if not found then raise exception 'No se pudo registrar la acreditación'; end if;

  insert into public.dfc_z37_financial_events
    (tournament_id, user_id, external_request_id, event_type, fc_delta, diamond_delta, metadata)
  values (purchase.tournament_id, purchase.user_id, purchase.request_id, 'rebuy', -purchase.price,
    purchase.diamonds, jsonb_build_object('hand_id', purchase.hand_id, 'packets', purchase.packets,
      'rebuy_number', purchase.packets_used));
end;
$$;

create function public.dfc_z39_tournament_buy_packets(
  p_id uuid, p_hand_id bigint, p_packets integer, p_request uuid
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
  tournament public.dfc_z37_tournaments%rowtype;
  member public.dfc_z37_tournament_players%rowtype;
  purchase dfc_private.tournament_rebuy_orders%rowtype;
  wallet_balance numeric;
  total_price numeric(20,2);
  total_diamonds bigint;
  timed_offer boolean;
begin
  if player is null or p_request is null or p_hand_id is null or p_packets is null then
    raise exception 'No hay una compra disponible' using errcode = '42501';
  end if;
  select * into strict tournament from public.dfc_z37_tournaments where id = p_id for update;
  select * into member from public.dfc_z37_tournament_players
  where tournament_id = p_id and user_id = player and checked_in_at is not null and refunded_at is null for update;
  if not found then raise exception 'No tienes una inscripción activa' using errcode = '42501'; end if;

  select * into purchase from dfc_private.tournament_rebuy_orders where request_id = p_request;
  if found then
    if (purchase.tournament_id, purchase.user_id, purchase.hand_id, purchase.packets)
      is distinct from (p_id, player, p_hand_id, p_packets) then
      raise exception 'La referencia pertenece a otra compra';
    end if;
  else
    if tournament.state <> 'running' or tournament.rebuy_diamonds <= 0
        or p_packets < tournament.rebuy_min_packets
        or p_packets > tournament.rebuy_max - member.rebuys_used then
      raise exception 'La cantidad de carteritas no está disponible';
    end if;
    if exists (select 1 from dfc_private.tournament_rebuy_orders
      where tournament_id = p_id and user_id = player and credited_at is null) then
      raise exception 'Ya tienes una compra en proceso';
    end if;

    timed_offer := member.status = 'rebuy_window';
    if timed_offer then
      if member.rebuy_hand_id is distinct from p_hand_id or member.rebuy_deadline is null
          or member.rebuy_deadline <= clock_timestamp() or member.rebuy_reason is not null then
        raise exception 'La recompra ya no está disponible';
      end if;
    elsif member.status <> 'playing' or not exists (
      select 1 from dfc_private.tournament_tables b
      join dfc_private.tournament_hand_reviews r on r.hand_id = b.engine_hand_id
      where b.id = member.seat_table_id and b.tournament_id = p_id and b.active and not b.hand_active
        and r.hand_id = p_hand_id and r.offered_at is not null
    ) then raise exception 'Puedes comprar carteritas entre manos'; end if;

    total_price := tournament.rebuy_fc * p_packets;
    total_diamonds := tournament.rebuy_diamonds * p_packets;
    if member.diamonds_remaining::numeric + total_diamonds < tournament.diamond_minimum then
      raise exception 'Elige suficientes carteritas para alcanzar el mínimo de diamantes';
    end if;
    if member.diamonds_remaining::numeric + total_diamonds > 9223372036854775807::numeric then
      raise exception 'El saldo superaría el máximo admitido';
    end if;

    if total_price > 0 then
      select balance into wallet_balance from public.rf_profiles where id = player for update;
      if not found or wallet_balance is null or wallet_balance < total_price then
        raise exception 'FlashCoin insuficiente';
      end if;
      if timed_offer and member.rebuy_deadline <= clock_timestamp() then
        raise exception 'El plazo de recompra venció';
      end if;
      update public.rf_profiles set balance = balance - total_price where id = player;
      perform public.rf_add_ledger(player, -total_price, 'TORNEO_RECOMPRA', 'Recompra ' || p_request, player);
    end if;

    update public.dfc_z37_tournament_funds
    set fc_rebuy_gross = fc_rebuy_gross + total_price, updated_at = clock_timestamp()
    where tournament_id = p_id;
    if not found then raise exception 'No se pudo registrar la compra'; end if;

    update public.dfc_z37_tournament_players
    set rebuys_used = rebuys_used + p_packets where tournament_id = p_id and user_id = player;

    -- Two seconds to show the packets followed by the flight to the balance.
    insert into dfc_private.tournament_rebuy_orders
      (request_id, tournament_id, user_id, hand_id, packets, packets_used, price, diamonds, opens_at)
    values (p_request, p_id, player, p_hand_id, p_packets, member.rebuys_used + p_packets,
      total_price, total_diamonds, clock_timestamp() + interval '2.65 seconds')
    returning * into purchase;
  end if;

  return jsonb_build_object('id', purchase.request_id, 'packets', purchase.packets,
    'diamonds', purchase.diamonds, 'opens_at', purchase.opens_at, 'credited_at', purchase.credited_at,
    'rebuys_left', tournament.rebuy_max - greatest(member.rebuys_used, purchase.packets_used));
end;
$$;

create function public.dfc_z39_tournament_claim_packets(p_id uuid, p_request uuid)
returns bigint language plpgsql security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
  balance bigint;
begin
  perform 1 from public.dfc_z37_tournaments where id = p_id for update;
  if player is null or not exists (select 1 from dfc_private.tournament_rebuy_orders
    where request_id = p_request and tournament_id = p_id and user_id = player) then
    raise exception 'No tienes esta compra registrada' using errcode = '42501';
  end if;
  perform dfc_private.tournament_credit_rebuy(p_request);
  select p.diamonds_remaining into balance
  from public.dfc_z37_tournament_players p
  join dfc_private.tournament_rebuy_orders o on o.tournament_id = p.tournament_id and o.user_id = p.user_id
  where o.request_id = p_request and o.credited_at is not null;
  return balance;
end;
$$;

create or replace function public.dfc_z39_tournament_rebuy(p_id uuid, p_hand_id bigint)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  request_id uuid := md5('z39-recompra:' || p_id || ':' || p_hand_id || ':' || auth.uid())::uuid;
begin
  if exists (select 1 from public.dfc_z37_financial_events where external_request_id = request_id) then return; end if;
  perform public.dfc_z39_tournament_buy_packets(p_id, p_hand_id, 1, request_id);
end;
$$;

revoke all on function dfc_private.tournament_credit_rebuy(uuid),
  public.dfc_z39_tournament_buy_packets(uuid, bigint, integer, uuid),
  public.dfc_z39_tournament_claim_packets(uuid, uuid) from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_buy_packets(uuid, bigint, integer, uuid),
  public.dfc_z39_tournament_claim_packets(uuid, uuid) to authenticated;

create or replace function public.dfc_z39_admin_save_tournament(p_input jsonb)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  tournament_id uuid;
  fee numeric := (p_input->>'entry_fc')::numeric;
  fee_diamonds bigint := coalesce((p_input->>'entry_diamonds')::bigint, 0);
  minutes_to_enter integer := coalesce((p_input->>'checkin_minutes')::integer, 3);
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado';
  end if;
  if fee is null or fee <> round(fee, 2) then
    raise exception 'Importe FlashCoin inválido';
  end if;
  if fee_diamonds not between 0 and 1000000 or (fee > 0 and fee_diamonds > 0) then
    raise exception 'Importe de inscripción en diamantes inválido';
  end if;
  if minutes_to_enter < 1 then
    raise exception 'El plazo de entrada debe ser de al menos un minuto';
  end if;
  -- Clear the previous diamond fee before the existing save routine sets a FlashCoin fee.
  if fee > 0 and nullif(p_input->>'id', '') is not null then
    update public.dfc_z37_tournaments set entry_diamonds = 0
    where id = (p_input->>'id')::uuid and state = 'draft' and entry_diamonds > 0;
  end if;
  tournament_id := public.dfc_z37_admin_save_tournament(p_input);
  update public.dfc_z37_tournaments
  set entry_diamonds = fee_diamonds,
      checkin_minutes = minutes_to_enter,
      rebuy_max = coalesce((p_input->>'rebuy_max')::smallint, rebuy_max),
      rebuy_min_packets = coalesce((p_input->>'rebuy_min_packets')::smallint, rebuy_min_packets)
  where id = tournament_id;
  return tournament_id;
end;
$$;

create or replace function dfc_private.tournament_review_hands(p_id uuid)
returns void language plpgsql set search_path = ''
as $$
declare
  tournament public.dfc_z37_tournaments%rowtype;
  review dfc_private.tournament_hand_reviews%rowtype;
  deadline_start timestamptz;
  remaining integer;
  pending integer;
  best uuid[];
begin
  select * into tournament from public.dfc_z37_tournaments
  where id = p_id and state = 'running' for update;
  if not found then return; end if;

  for review in
    select r.* from dfc_private.tournament_hand_reviews r
    join public.rf_domino_hands h on h.id = r.hand_id
    where r.tournament_id = p_id and r.resolved_at is null
    order by h.settled_at, r.hand_id
  loop
    if review.offered_at is null then
      deadline_start := clock_timestamp();
      update public.dfc_z37_tournament_players p
      set status = 'rebuy_window', rebuy_hand_id = review.hand_id,
          rebuy_deadline = case
            when p.rebuys_used >= tournament.rebuy_max
              or tournament.rebuy_max - p.rebuys_used < tournament.rebuy_min_packets
              or p.diamonds_remaining::numeric + tournament.rebuy_diamonds::numeric *
                (tournament.rebuy_max - p.rebuys_used) < tournament.diamond_minimum
            then deadline_start else deadline_start + interval '10 seconds' end,
          rebuy_reason = case
            when p.rebuys_used >= tournament.rebuy_max then 'limit'
            when tournament.rebuy_max - p.rebuys_used < tournament.rebuy_min_packets
              or p.diamonds_remaining::numeric + tournament.rebuy_diamonds::numeric *
                (tournament.rebuy_max - p.rebuys_used) < tournament.diamond_minimum then 'minimum'
            else null end
      from public.rf_domino_hand_players hp
      where hp.hand_id = review.hand_id and hp.user_id = p.user_id
        and p.tournament_id = p_id and p.status = 'playing' and p.refunded_at is null
        and p.diamonds_remaining < tournament.diamond_minimum;
      update dfc_private.tournament_hand_reviews set offered_at = deadline_start where hand_id = review.hand_id;
    end if;

    if exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id = p_id and p.rebuy_hand_id = review.hand_id and p.status = 'rebuy_window'
        and (p.rebuy_deadline > clock_timestamp() or exists (
          select 1 from dfc_private.tournament_rebuy_orders o
          where o.tournament_id = p_id and o.user_id = p.user_id and o.credited_at is null
        ))
    ) then
      continue;
    end if;

    select count(*)::integer,
           count(*) filter (where p.status = 'rebuy_window' and p.rebuy_hand_id = review.hand_id)::integer
    into remaining, pending
    from public.dfc_z37_tournament_players p
    where p.tournament_id = p_id and p.refunded_at is null
      and p.status in ('playing', 'rebuy_window');

    if pending > 0 and remaining = pending then
      -- Apply the first two approved tiebreak criteria. An exact tie needs a separate hand.
      select array_agg(user_id order by user_id) into best
      from (
        select p.user_id, rank() over (order by p.diamonds_remaining desc,
          public.rf_domino_tiles_pips_v11(hp.tiles)) as preference
        from public.dfc_z37_tournament_players p
        join public.rf_domino_hand_players hp on hp.user_id = p.user_id and hp.hand_id = review.hand_id
        where p.tournament_id = p_id and p.rebuy_hand_id = review.hand_id and p.status = 'rebuy_window'
      ) scored where preference = 1;
      if cardinality(best) > 1 then
        update public.dfc_z37_tournament_players set rebuy_reason = 'tiebreak'
        where tournament_id = p_id and rebuy_hand_id = review.hand_id and user_id = any(best);
      else
        update public.dfc_z37_tournament_players set status = 'playing', rebuy_deadline = null, rebuy_reason = null
        where tournament_id = p_id and user_id = best[1];
      end if;
    end if;

    update public.dfc_z37_tournament_players p
    set status = 'eliminated', seat_table_id = null, eliminated_at = clock_timestamp(),
        rebuy_reason = coalesce(p.rebuy_reason, 'expired'), rebuy_deadline = null
    where p.tournament_id = p_id and p.rebuy_hand_id = review.hand_id and p.status = 'rebuy_window'
      and p.rebuy_reason is distinct from 'tiebreak';

    update dfc_private.tournament_hand_reviews set resolved_at = clock_timestamp() where hand_id = review.hand_id;
  end loop;

  if not exists (
    select 1 from public.dfc_z37_tournament_players
    where tournament_id = p_id and status = 'rebuy_window'
  ) then
    perform dfc_private.tournament_reseat(p_id);
  end if;

  delete from public.rf_domino_seats s
  using dfc_private.tournament_tables b, public.dfc_z37_tournament_players p
  where b.tournament_id = p_id and s.table_id = b.engine_table_id
    and p.tournament_id = p_id and p.user_id = s.user_id and not b.hand_active
    and (p.status in ('eliminated', 'champion') or p.seat_table_id is distinct from b.id);
end;
$$;

create or replace function dfc_private.tournament_rebuy_tick()
returns void language plpgsql set search_path = ''
as $$
declare
  event_id uuid;
  due_order uuid;
begin
  for event_id in
    select t.id from public.dfc_z37_tournaments t
    where exists (
      select 1 from dfc_private.tournament_rebuy_orders o
      where o.tournament_id = t.id and o.credited_at is null and o.opens_at <= clock_timestamp()
    ) or (t.state = 'running' and exists (
      select 1 from dfc_private.tournament_hand_reviews r
      where r.tournament_id = t.id and r.resolved_at is null and (
        r.offered_at is null or not exists (
          select 1 from public.dfc_z37_tournament_players p
          where p.tournament_id = t.id and p.rebuy_hand_id = r.hand_id and p.status = 'rebuy_window'
            and p.rebuy_deadline > clock_timestamp()
        )
      )
    )
    )
    order by t.id for update skip locked
  loop
    begin
      for due_order in
        select o.request_id from dfc_private.tournament_rebuy_orders o
        where o.tournament_id = event_id and o.credited_at is null and o.opens_at <= clock_timestamp()
        order by o.opens_at, o.request_id
      loop
        perform dfc_private.tournament_credit_rebuy(due_order);
      end loop;
      perform dfc_private.tournament_review_hands(event_id);
    exception when others then
      raise warning 'Cierre de mano del torneo %: %', event_id, sqlerrm;
    end;
  end loop;
end;
$$;

create or replace function public.dfc_z39_tournament_player_status(p_id uuid)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'status', p.status, 'hand_id', case when p.status = 'playing' then r.hand_id else p.rebuy_hand_id end, 'deadline', p.rebuy_deadline,
    'reason', p.rebuy_reason, 'diamonds', p.diamonds_remaining, 'minimum', t.diamond_minimum,
    'rebuy_price', t.rebuy_fc, 'rebuy_diamonds', t.rebuy_diamonds,
    'rebuys_left', t.rebuy_max - p.rebuys_used, 'server_now', statement_timestamp(),
    'rebuy_min_packets', t.rebuy_min_packets,
    'packets_needed', greatest(t.rebuy_min_packets,
      ceil((t.diamond_minimum::numeric - p.diamonds_remaining) / nullif(t.rebuy_diamonds, 0))),
    'purchase_pending', o.request_id is not null,
    'can_rebuy', t.state = 'running' and t.rebuy_diamonds > 0
      and t.rebuy_max - p.rebuys_used >= t.rebuy_min_packets and o.request_id is null and (
        (p.status = 'rebuy_window' and p.rebuy_deadline > statement_timestamp() and p.rebuy_reason is null)
        or (p.status = 'playing' and b.active and not b.hand_active and r.offered_at is not null)
      ),
    'player_name', nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''),
    'avatar_url', profile.avatar_url
  )
  from public.dfc_z37_tournament_players p
  join public.dfc_z37_tournaments t on t.id = p.tournament_id
  left join dfc_private.tournament_tables b on b.id = p.seat_table_id and b.tournament_id = p.tournament_id
  left join dfc_private.tournament_hand_reviews r on r.hand_id = b.engine_hand_id
  left join dfc_private.tournament_rebuy_orders o on o.tournament_id = p.tournament_id and o.user_id = p.user_id and o.credited_at is null
  left join public.rf_profiles profile on profile.id = p.user_id
  where p.tournament_id = p_id and p.user_id = auth.uid()
    and p.checked_in_at is not null and p.refunded_at is null;
$$;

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
    'rebuy_max', t.rebuy_max,
    'rebuy_min_packets', t.rebuy_min_packets,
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
