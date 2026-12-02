begin;

create table dfc_private.tournament_hand_reviews (
  hand_id bigint primary key references public.rf_domino_hands(id),
  tournament_id uuid not null references public.dfc_z37_tournaments(id),
  offered_at timestamptz,
  resolved_at timestamptz
);
alter table dfc_private.tournament_hand_reviews enable row level security;
revoke all on dfc_private.tournament_hand_reviews from public, anon, authenticated;
create index dfc_z39_tournament_open_reviews on dfc_private.tournament_hand_reviews (tournament_id, hand_id)
  where resolved_at is null;

alter table public.dfc_z37_tournament_players
  add column rebuy_hand_id bigint references dfc_private.tournament_hand_reviews(hand_id),
  add column rebuy_reason text check (rebuy_reason in ('limit', 'minimum', 'expired', 'tiebreak'));

create or replace function dfc_private.tournament_engine_hand_finished()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  event_id uuid;
begin
  update dfc_private.tournament_tables set hand_active = false
  where engine_table_id = new.table_id and engine_hand_id = new.id and hand_active
  returning tournament_id into event_id;
  if found then
    insert into dfc_private.tournament_hand_reviews (hand_id, tournament_id)
    values (new.id, event_id) on conflict (hand_id) do nothing;
  end if;
  return null;
end;
$$;

insert into dfc_private.tournament_hand_reviews (hand_id, tournament_id)
select b.engine_hand_id, b.tournament_id
from dfc_private.tournament_tables b join public.rf_domino_hands h on h.id = b.engine_hand_id
join public.dfc_z37_tournaments t on t.id = b.tournament_id
where h.status = 'settled' and t.state = 'running';

create function dfc_private.tournament_review_hands(p_id uuid)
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
              or p.diamonds_remaining::numeric + tournament.rebuy_diamonds < tournament.diamond_minimum
            then deadline_start else deadline_start + interval '10 seconds' end,
          rebuy_reason = case
            when p.rebuys_used >= tournament.rebuy_max then 'limit'
            when p.diamonds_remaining::numeric + tournament.rebuy_diamonds < tournament.diamond_minimum then 'minimum'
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
        and p.rebuy_deadline > clock_timestamp()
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

create function dfc_private.tournament_rebuy_tick()
returns void language plpgsql set search_path = ''
as $$
declare
  event_id uuid;
begin
  for event_id in
    select t.id from public.dfc_z37_tournaments t
    where t.state = 'running' and exists (
      select 1 from dfc_private.tournament_hand_reviews r
      where r.tournament_id = t.id and r.resolved_at is null and (
        r.offered_at is null or not exists (
          select 1 from public.dfc_z37_tournament_players p
          where p.tournament_id = t.id and p.rebuy_hand_id = r.hand_id and p.status = 'rebuy_window'
            and p.rebuy_deadline > clock_timestamp()
        )
      )
    )
    order by t.id for update skip locked
  loop
    begin
      perform dfc_private.tournament_review_hands(event_id);
    exception when others then
      raise warning 'Cierre de mano del torneo %: %', event_id, sqlerrm;
    end;
  end loop;
end;
$$;

create function public.dfc_z39_tournament_rebuy(p_id uuid, p_hand_id bigint)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
  tournament public.dfc_z37_tournaments%rowtype;
  member public.dfc_z37_tournament_players%rowtype;
  request_id uuid;
  wallet_balance numeric;
begin
  if player is null or p_hand_id is null then
    raise exception 'No hay una recompra disponible' using errcode = '42501';
  end if;
  select * into strict tournament from public.dfc_z37_tournaments where id = p_id for update;
  select * into member from public.dfc_z37_tournament_players
  where tournament_id = p_id and user_id = player and checked_in_at is not null and refunded_at is null for update;
  if not found then raise exception 'No tienes una inscripción activa' using errcode = '42501'; end if;

  request_id := md5('z39-recompra:' || p_id || ':' || p_hand_id || ':' || player)::uuid;
  if exists (select 1 from public.dfc_z37_financial_events where external_request_id = request_id) then return; end if;
  if tournament.state <> 'running' or member.status <> 'rebuy_window'
      or member.rebuy_hand_id is distinct from p_hand_id or member.rebuy_deadline is null
      or member.rebuy_deadline <= clock_timestamp()
      or member.rebuys_used >= tournament.rebuy_max
      or member.diamonds_remaining::numeric + tournament.rebuy_diamonds < tournament.diamond_minimum
  then raise exception 'La recompra ya no está disponible'; end if;

  if tournament.rebuy_fc > 0 then
    select balance into wallet_balance from public.rf_profiles where id = player for update;
    if not found or wallet_balance < tournament.rebuy_fc then raise exception 'FlashCoin insuficiente'; end if;
    if member.rebuy_deadline <= clock_timestamp() then raise exception 'El plazo de recompra venció'; end if;
    update public.rf_profiles set balance = balance - tournament.rebuy_fc where id = player;
    perform public.rf_add_ledger(player, -tournament.rebuy_fc, 'TORNEO_RECOMPRA', 'Recompra ' || request_id, player);
  end if;

  update public.dfc_z37_tournament_players
  set diamonds_remaining = diamonds_remaining + tournament.rebuy_diamonds,
      rebuys_used = rebuys_used + 1, status = 'playing', rebuy_deadline = null, rebuy_reason = null
  where tournament_id = p_id and user_id = player;

  update public.dfc_z37_tournament_funds
  set fc_rebuy_gross = fc_rebuy_gross + tournament.rebuy_fc,
      diamond_issued_total = diamond_issued_total + tournament.rebuy_diamonds, updated_at = clock_timestamp()
  where tournament_id = p_id;
  if not found then raise exception 'No se pudo registrar la recompra'; end if;

  insert into public.dfc_z37_financial_events
    (tournament_id, user_id, external_request_id, event_type, fc_delta, diamond_delta, metadata)
  values (p_id, player, request_id, 'rebuy', -tournament.rebuy_fc, tournament.rebuy_diamonds,
    jsonb_build_object('hand_id', p_hand_id, 'rebuy_number', member.rebuys_used + 1));
end;
$$;

create function public.dfc_z39_tournament_player_status(p_id uuid)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'status', p.status, 'hand_id', p.rebuy_hand_id, 'deadline', p.rebuy_deadline,
    'reason', p.rebuy_reason, 'diamonds', p.diamonds_remaining, 'minimum', t.diamond_minimum,
    'rebuy_price', t.rebuy_fc, 'rebuy_diamonds', t.rebuy_diamonds,
    'rebuys_left', t.rebuy_max - p.rebuys_used, 'server_now', statement_timestamp(),
    'player_name', nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''),
    'avatar_url', profile.avatar_url
  )
  from public.dfc_z37_tournament_players p
  join public.dfc_z37_tournaments t on t.id = p.tournament_id
  left join public.rf_profiles profile on profile.id = p.user_id
  where p.tournament_id = p_id and p.user_id = auth.uid()
    and p.checked_in_at is not null and p.refunded_at is null;
$$;

revoke all on function dfc_private.tournament_review_hands(uuid), dfc_private.tournament_rebuy_tick(),
  public.dfc_z39_tournament_rebuy(uuid, bigint), public.dfc_z39_tournament_player_status(uuid)
from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_rebuy(uuid, bigint),
  public.dfc_z39_tournament_player_status(uuid) to authenticated;

select cron.schedule('dfc-z39-tournament-rebuy', '1 second', 'select dfc_private.tournament_rebuy_tick()');

commit;
