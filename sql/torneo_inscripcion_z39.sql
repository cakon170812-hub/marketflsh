-- Z39 · Torneo · 01 Inscripción
begin;

create schema if not exists dfc_tournament_private;
revoke all on schema dfc_tournament_private from public, anon;

create or replace function dfc_tournament_private.tournament_registration_quote(p_tournament uuid)
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'registration_status', player.status,
    'registration_open', t.visible and t.state in ('draft', 'open')
      and statement_timestamp() < t.registration_closes_at,
    'entry_fc', t.entry_fc,
    'diamond_initial', t.diamond_initial,
    'wallet_fc', profile.balance,
    'terms_updated_at', t.updated_at,
    'registration_closes_at', t.registration_closes_at,
    'starts_at', t.starts_at
  )
  from public.dfc_z37_tournaments t
  join public.rf_profiles profile on profile.id = (select auth.uid())
  left join public.dfc_z37_tournament_players player
    on player.tournament_id = t.id and player.user_id = profile.id
  where t.id = p_tournament
    and (t.visible or player.user_id is not null);
$$;

create or replace function dfc_tournament_private.register_for_tournament(
  p_tournament uuid, p_terms_updated_at timestamptz
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  player_id uuid := (select auth.uid());
  tournament public.dfc_z37_tournaments%rowtype;
  remaining_balance numeric;
  registered_status text;
begin
  if player_id is null then
    raise exception 'Inicia sesión para inscribirte' using errcode = '42501';
  end if;

  select * into tournament
  from public.dfc_z37_tournaments t
  where t.id = p_tournament
  for update;

  select p.status into registered_status
  from public.dfc_z37_tournament_players p
  where p.tournament_id = p_tournament and p.user_id = player_id;
  if found then
    return jsonb_build_object('registration_status', registered_status);
  end if;

  if tournament.id is null or not tournament.visible
    or tournament.state not in ('draft', 'open')
    or clock_timestamp() >= tournament.registration_closes_at then
    raise exception 'Las inscripciones de este torneo están cerradas';
  end if;
  if tournament.updated_at is distinct from p_terms_updated_at then
    raise exception 'La configuración cambió. Revisa los datos y confirma de nuevo';
  end if;

  if tournament.entry_fc > 0 then
    update public.rf_profiles
    set balance = balance - tournament.entry_fc, updated_at = now()
    where id = player_id and balance >= tournament.entry_fc
    returning balance into remaining_balance;
    if not found then
      raise exception 'FlashCoin insuficiente para inscribirte';
    end if;
    insert into public.rf_wallet_ledger
      (user_id, delta, balance_after, movement_type, reference)
    values
      (player_id, -tournament.entry_fc, remaining_balance,
       'DOMINO_TORNEO_INSCRIPCION', 'TORNEO:' || p_tournament::text);
  elsif not exists (select 1 from public.rf_profiles where id = player_id) then
    raise exception 'El perfil del jugador no está disponible';
  end if;

  insert into public.dfc_z37_tournament_players
    (tournament_id, user_id, diamonds_remaining)
  values
    (p_tournament, player_id, tournament.diamond_initial);

  insert into public.dfc_z37_tournament_funds as funds
    (tournament_id, fc_signup_gross, diamond_issued_total)
  values
    (p_tournament, tournament.entry_fc, tournament.diamond_initial)
  on conflict (tournament_id) do update
  set fc_signup_gross = funds.fc_signup_gross + excluded.fc_signup_gross,
      diamond_issued_total = funds.diamond_issued_total + excluded.diamond_issued_total,
      updated_at = now();

  -- Freeze the confirmed terms before a later administrator edit can take effect.
  if tournament.state = 'draft' then
    update public.dfc_z37_tournaments
    set state = 'open', frozen_at = now()
    where id = p_tournament;
  end if;

  return jsonb_build_object('registration_status', 'registered');
end;
$$;

create or replace function public.dfc_z39_tournament_registration_quote(p_tournament uuid)
returns jsonb
language sql stable security invoker set search_path = ''
as $$
  select dfc_tournament_private.tournament_registration_quote(p_tournament);
$$;

create or replace function public.dfc_z39_register_for_tournament(
  p_tournament uuid, p_terms_updated_at timestamptz
)
returns jsonb
language sql security invoker set search_path = ''
as $$
  select dfc_tournament_private.register_for_tournament(p_tournament, p_terms_updated_at);
$$;

revoke all on function
  dfc_tournament_private.tournament_registration_quote(uuid),
  dfc_tournament_private.register_for_tournament(uuid, timestamptz),
  public.dfc_z39_tournament_registration_quote(uuid),
  public.dfc_z39_register_for_tournament(uuid, timestamptz)
from public, anon, authenticated;

grant usage on schema dfc_tournament_private to authenticated;
grant execute on function
  dfc_tournament_private.tournament_registration_quote(uuid),
  dfc_tournament_private.register_for_tournament(uuid, timestamptz),
  public.dfc_z39_tournament_registration_quote(uuid),
  public.dfc_z39_register_for_tournament(uuid, timestamptz)
to authenticated;

commit;
