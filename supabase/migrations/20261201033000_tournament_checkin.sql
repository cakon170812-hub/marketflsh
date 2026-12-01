begin;

alter table public.dfc_z37_tournaments
  add column entry_diamonds bigint not null default 0 check (entry_diamonds between 0 and 1000000),
  add column checkin_minutes integer not null default 3 check (checkin_minutes > 0),
  add column checkin_closed_at timestamptz,
  add constraint dfc_tournament_one_entry_currency check (entry_fc = 0 or entry_diamonds = 0);

alter table public.dfc_z37_tournament_players
  add column paid_fc numeric(20,2) check (paid_fc >= 0),
  add column paid_diamonds bigint check (paid_diamonds >= 0),
  add column checked_in_at timestamptz,
  add column refunded_at timestamptz;

create function public.dfc_z39_admin_save_tournament(p_input jsonb)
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
      checkin_minutes = minutes_to_enter
  where id = tournament_id;
  return tournament_id;
end;
$$;

create function public.dfc_z39_admin_open_tournament(p_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado';
  end if;
  update public.dfc_z37_tournaments
  set state = 'open', visible = true, frozen_at = clock_timestamp()
  where id = p_id and state = 'draft' and registration_closes_at > clock_timestamp();
  if not found then raise exception 'El torneo ya no puede abrir inscripciones'; end if;
end;
$$;

create function dfc_private.tournament_entry_movement(
  p_tournament uuid, p_player uuid, p_fc numeric, p_diamonds bigint, p_refund boolean
) returns void language plpgsql set search_path = ''
as $$
declare
  event_ref text := 'torneo:' || p_tournament || ':' || p_player ||
    case when p_refund then ':refund' else ':entry' end;
  movement text := case when p_refund then 'TORNEO_DEVOLUCION' else 'TORNEO_INSCRIPCION' end;
  amount numeric := case when p_refund then p_fc else -p_fc end;
begin
  if p_fc > 0 then
    update public.rf_profiles set balance = balance + amount
    where id = p_player and (p_refund or balance >= p_fc);
    if not found then raise exception 'No se pudo mover el saldo FlashCoin'; end if;
    perform public.rf_add_ledger(p_player, amount, movement, event_ref, p_player);
  end if;
  if p_diamonds > 0 then
    if not public.dfc_z9_diamond_transfer(
      case when not p_refund then p_player end,
      case when p_refund then p_player end,
      p_diamonds, event_ref, movement, not p_refund,
      jsonb_build_object('tournament_id', p_tournament)
    ) then raise exception 'Movimiento del torneo duplicado'; end if;
  end if;
end;
$$;

-- The caller holds the tournament row lock throughout the transition and refunds.
create function dfc_private.tournament_advance(p_id uuid)
returns void language plpgsql set search_path = ''
as $$
declare
  t public.dfc_z37_tournaments%rowtype;
  member public.dfc_z37_tournament_players%rowtype;
  observed_at timestamptz;
  total integer;
  present integer;
  cancel_tournament boolean;
begin
  select * into strict t from public.dfc_z37_tournaments where id = p_id for update;
  observed_at := clock_timestamp();
  if t.state not in ('open', 'locked') or t.checkin_closed_at is not null
      or observed_at < t.registration_closes_at then
    return;
  end if;

  select count(*)::integer, count(checked_in_at)::integer into total, present
  from public.dfc_z37_tournament_players
  where tournament_id = t.id and refunded_at is null
    and paid_fc is not null and paid_diamonds is not null;

  cancel_tournament := total < t.min_players;
  if not cancel_tournament and observed_at < t.starts_at then
    update public.dfc_z37_tournaments set state = 'locked' where id = t.id and state = 'open';
    return;
  end if;
  if not cancel_tournament and present < total
      and observed_at < t.starts_at + make_interval(mins => t.checkin_minutes) then
    update public.dfc_z37_tournaments set state = 'locked' where id = t.id and state = 'open';
    return;
  end if;
  cancel_tournament := cancel_tournament or present < t.min_players;

  for member in
    update public.dfc_z37_tournament_players set refunded_at = observed_at
    where tournament_id = t.id and refunded_at is null
      and paid_fc is not null and paid_diamonds is not null
      and (cancel_tournament or checked_in_at is null)
    returning *
  loop
    perform dfc_private.tournament_entry_movement(
      t.id, member.user_id, member.paid_fc, member.paid_diamonds, true
    );
  end loop;

  update public.dfc_z37_tournament_funds
  set fc_signup_gross = coalesce((
    select sum(paid_fc) from public.dfc_z37_tournament_players
    where tournament_id = t.id and refunded_at is null
  ), 0), updated_at = observed_at
  where tournament_id = t.id;

  -- Successful check-in stays locked until the game engine assigns the first table.
  update public.dfc_z37_tournaments
  set state = case when cancel_tournament then 'cancelled' else 'locked' end,
      checkin_closed_at = observed_at, updated_at = observed_at
  where id = t.id;
end;
$$;

create function public.dfc_z39_tournament_register(p_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
  t public.dfc_z37_tournaments%rowtype;
begin
  if player is null then raise exception 'Inicia sesión para registrarte'; end if;
  select * into t from public.dfc_z37_tournaments where id = p_id and visible for update;
  if not found then raise exception 'Torneo no disponible'; end if;
  if exists (
    select 1 from public.dfc_z37_tournament_players
    where tournament_id = t.id and user_id = player and refunded_at is null
      and paid_fc is not null and paid_diamonds is not null
  ) then return; end if;
  if t.state <> 'open' or clock_timestamp() >= t.registration_closes_at then
    raise exception 'Las inscripciones están cerradas';
  end if;
  insert into public.dfc_z37_tournament_players (
    tournament_id, user_id, status, diamonds_remaining, paid_fc, paid_diamonds
  ) values (t.id, player, 'registered', t.diamond_initial, t.entry_fc, t.entry_diamonds);

  perform dfc_private.tournament_entry_movement(t.id, player, t.entry_fc, t.entry_diamonds, false);
  update public.dfc_z37_tournament_funds
  set fc_signup_gross = fc_signup_gross + t.entry_fc, updated_at = clock_timestamp()
  where tournament_id = t.id;
end;
$$;

create function public.dfc_z39_tournament_checkin(p_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
  t public.dfc_z37_tournaments%rowtype;
  observed_at timestamptz;
begin
  if player is null then raise exception 'Inicia sesión para entrar'; end if;
  select * into t from public.dfc_z37_tournaments where id = p_id and visible for update;
  if not found then raise exception 'Torneo no disponible'; end if;
  observed_at := clock_timestamp();
  if exists (
    select 1 from public.dfc_z37_tournament_players
    where tournament_id = t.id and user_id = player
      and checked_in_at is not null and refunded_at is null
  ) then return; end if;
  if t.state not in ('open', 'locked') or t.checkin_closed_at is not null
      or observed_at < t.starts_at
      or observed_at >= t.starts_at + make_interval(mins => t.checkin_minutes) then
    raise exception 'El período de entrada está cerrado';
  end if;
  update public.dfc_z37_tournament_players set checked_in_at = observed_at
  where tournament_id = t.id and user_id = player and refunded_at is null
    and paid_fc is not null and paid_diamonds is not null;
  if not found then raise exception 'No tienes inscripción para este torneo'; end if;
  perform dfc_private.tournament_advance(t.id);
end;
$$;

create function public.dfc_z39_tournament_catalog()
returns setof jsonb language sql stable security definer set search_path = ''
as $$
  select to_jsonb(c) || jsonb_build_object(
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
    'refunded', p.refunded_at is not null,
    'paid_fc', p.paid_fc,
    'paid_diamonds', p.paid_diamonds,
    'server_now', statement_timestamp()
  )
  from public.dfc_z37_tournaments t
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z37_public_tournaments() c on c.id = t.id
  where t.visible and c.id is not null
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

create function dfc_private.tournament_tick()
returns void language plpgsql set search_path = ''
as $$
declare
  due_id uuid;
begin
  for due_id in
    select id from public.dfc_z37_tournaments
    where (state = 'open' and registration_closes_at <= now())
       or (state = 'locked' and checkin_closed_at is null
           and starts_at + make_interval(mins => checkin_minutes) <= now())
    order by id
    for update skip locked
  loop
    begin
      perform dfc_private.tournament_advance(due_id);
    exception when others then
      raise warning 'Torneo %: %', due_id, sqlerrm;
    end;
  end loop;
end;
$$;

revoke all on function dfc_private.tournament_entry_movement(uuid, uuid, numeric, bigint, boolean),
  dfc_private.tournament_advance(uuid), dfc_private.tournament_tick()
from public, anon, authenticated;
revoke all on function public.dfc_z39_admin_save_tournament(jsonb),
  public.dfc_z39_admin_open_tournament(uuid), public.dfc_z39_tournament_register(uuid),
  public.dfc_z39_tournament_checkin(uuid), public.dfc_z39_tournament_catalog()
from public, anon, authenticated;
grant execute on function public.dfc_z39_admin_save_tournament(jsonb),
  public.dfc_z39_admin_open_tournament(uuid), public.dfc_z39_tournament_register(uuid),
  public.dfc_z39_tournament_checkin(uuid)
to authenticated;
grant execute on function public.dfc_z39_tournament_catalog() to anon, authenticated;

select cron.schedule('dfc-z39-tournament-checkin', '10 seconds', 'select dfc_private.tournament_tick()');

commit;
