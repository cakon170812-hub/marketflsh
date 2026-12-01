-- Z39 · Torneo · 01 Inscripción
begin;

create schema if not exists dfc_tournament_private;
revoke all on schema dfc_tournament_private from public, anon;

create or replace function dfc_tournament_private.tournament_registration_quote(p_tournament uuid)
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'registration_status', case when t.state = 'cancelled' and player.user_id is not null
      then 'cancelled' else player.status end,
    'refunded_fc', coalesce((
      select sum(l.delta)
      from public.rf_wallet_ledger l
      where t.state = 'cancelled' and l.user_id = profile.id
        and l.movement_type = 'DOMINO_TORNEO_DEVOLUCION'
        and l.reference = 'TORNEO:' || t.id::text
    ), 0),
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
    return jsonb_build_object('registration_status',
      case when tournament.state = 'cancelled' then 'cancelled' else registered_status end);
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

CREATE OR REPLACE FUNCTION public.dfc_z37_public_tournaments()
 RETURNS TABLE(id uuid, name text, description text, artwork_key text, starts_at timestamp with time zone, entry_fc numeric, diamond_initial bigint, diamond_pass_cost bigint, diamond_minimum bigint, rebuy_fc numeric, rebuy_diamonds bigint, paid_places smallint, state text, registered_count bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select t.id,t.name,t.description,t.artwork_key,t.starts_at,t.entry_fc,
        t.diamond_initial,t.diamond_pass_cost,t.diamond_minimum,
        t.rebuy_fc,t.rebuy_diamonds,t.paid_places,case when t.state='draft' then 'scheduled' else t.state end,
        (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id)
 from public.dfc_z37_tournaments t
 where (t.state='draft' and t.visible) or t.state in ('open','locked','running','settled')
    or (t.state='cancelled' and exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.user_id=(select auth.uid())
    ))
 order by (t.state='cancelled'),
          case when t.state<>'cancelled' then t.starts_at end,
          case when t.state='cancelled' then t.starts_at end desc,
          t.name
 limit 100
$function$;

-- The same row lock serializes registration and cancellation.
create or replace function dfc_tournament_private.cancel_underfilled_tournaments()
returns void
language plpgsql security invoker set search_path = ''
as $$
declare
  tournament public.dfc_z37_tournaments%rowtype;
  payment record;
  new_balance numeric;
  refunded_total numeric;
begin
  for tournament in
    select t.*
    from public.dfc_z37_tournaments t
    where t.starts_at <= statement_timestamp()
      and (t.state in ('open', 'locked') or (t.state = 'draft' and t.visible))
      and (select count(*) from public.dfc_z37_tournament_players p
        where p.tournament_id = t.id and p.status = 'registered') < t.min_players
    order by t.starts_at, t.id
    for update of t skip locked
  loop
    begin
      -- Recount under lock in case a final registration just committed.
      if exists (select 1 from public.dfc_z37_tournament_players p
          where p.tournament_id = tournament.id and p.status <> 'registered')
        or (select count(*) from public.dfc_z37_tournament_players p
          where p.tournament_id = tournament.id) >= tournament.min_players then
        continue;
      end if;

      refunded_total := 0;
      for payment in
        select l.user_id, sum(-l.delta) as amount
        from public.rf_wallet_ledger l
        join public.dfc_z37_tournament_players p
          on p.tournament_id = tournament.id and p.user_id = l.user_id
        where l.movement_type = 'DOMINO_TORNEO_INSCRIPCION'
          and l.reference = 'TORNEO:' || tournament.id::text and l.delta < 0
        group by l.user_id
        order by l.user_id
      loop
        update public.rf_profiles
        set balance = balance + payment.amount, updated_at = now()
        where id = payment.user_id
        returning balance into strict new_balance;

        insert into public.rf_wallet_ledger
          (user_id, delta, balance_after, movement_type, reference)
        values
          (payment.user_id, payment.amount, new_balance,
           'DOMINO_TORNEO_DEVOLUCION', 'TORNEO:' || tournament.id::text);
        refunded_total := refunded_total + payment.amount;
      end loop;

      update public.dfc_z37_tournament_funds
      set fc_signup_gross = 0, diamond_issued_total = 0, updated_at = now()
      where tournament_id = tournament.id and fc_signup_gross = refunded_total;
      if not found then
        raise exception 'El fondo del torneo no coincide con las inscripciones';
      end if;

      update public.dfc_z37_tournament_players
      set diamonds_remaining = 0
      where tournament_id = tournament.id and status = 'registered';

      update public.dfc_z37_tournaments
      set state = 'cancelled', updated_at = now()
      where id = tournament.id;
    exception when others then
      raise warning 'No se pudo cancelar el torneo %: %', tournament.id, sqlerrm;
    end;
  end loop;
end;
$$;

revoke all on function dfc_tournament_private.cancel_underfilled_tournaments()
from public, anon, authenticated;

select cron.schedule(
  'dfc-tournament-refund-underfilled',
  '* * * * *',
  $job$select dfc_tournament_private.cancel_underfilled_tournaments()$job$
);

commit;
