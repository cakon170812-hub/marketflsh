alter table public.dfc_z37_tournaments
  add column entry_minutes integer not null default 3 check (entry_minutes > 0),
  add column entry_closed_at timestamptz;

alter table public.dfc_z37_tournament_players
  add column entry_confirmed_at timestamptz;

create function dfc_private.refund_tournament_signup(
  p_tournament uuid, p_user uuid, p_currency text, p_amount numeric
) returns void
language plpgsql set search_path = ''
as $function$
declare
  v_balance numeric;
  v_reference text := 'DFC_TOURNAMENT_SIGNUP:' || p_tournament || ':' || p_user || ':refund';
begin
  if p_currency = 'fc' then
    update public.rf_profiles set balance = balance + p_amount, updated_at = now()
     where id = p_user returning balance into v_balance;
    if not found then raise exception 'No se encontró la cartera de la inscripción %', v_reference; end if;
    insert into public.rf_wallet_ledger(user_id, delta, balance_after, movement_type, reference)
    values(p_user, p_amount, v_balance, 'TORNEO_INSCRIPCION_DEVUELTA', v_reference);
  elsif p_currency = 'diamonds' then
    if not public.dfc_z9_diamond_transfer(null, p_user, p_amount, v_reference,
        'TORNEO_INSCRIPCION_DEVUELTA', false, jsonb_build_object('tournament_id', p_tournament)) then
      raise exception 'Ya existe un movimiento para la devolución %', v_reference;
    end if;
  elsif p_currency is distinct from 'free' or p_amount is distinct from 0::numeric then
    raise exception 'Falta un recibo válido para la inscripción %', v_reference;
  end if;
end
$function$;

create function public.dfc_z39_confirm_tournament_entry(p_tournament uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_user uuid := auth.uid();
  v_t public.dfc_z37_tournaments%rowtype;
  v_player public.dfc_z37_tournament_players%rowtype;
  v_now timestamptz;
begin
  if v_user is null then
    raise exception 'Inicia sesión para entrar al torneo' using errcode = '42501';
  end if;
  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;

  select * into v_player from public.dfc_z37_tournament_players
   where tournament_id = p_tournament and user_id = v_user;
  if not found then raise exception 'Debes estar inscrito para entrar al torneo'; end if;
  if v_t.state = 'cancelled' or v_player.signup_cancelled_at is not null then
    return jsonb_build_object('status', 'cancelled');
  end if;
  if v_player.entry_confirmed_at is not null then
    return jsonb_build_object('status', 'confirmed', 'confirmed_at', v_player.entry_confirmed_at);
  end if;

  v_now := clock_timestamp();
  if v_now < v_t.starts_at then
    raise exception 'La entrada se habilita a la hora de inicio';
  end if;
  if v_t.entry_closed_at is not null or v_now >= v_t.starts_at + make_interval(mins => v_t.entry_minutes) then
    raise exception 'Se agotó el tiempo para entrar';
  end if;
  if v_t.state = 'open' then
    -- When registration closes at the start time, do not make players wait for cron.
    v_t.state := dfc_private.close_tournament_registration(p_tournament);
    if v_t.state = 'cancelled' then return jsonb_build_object('status', 'cancelled'); end if;
  end if;
  if v_t.state <> 'locked' or v_player.status <> 'registered' then
    raise exception 'La entrada no está habilitada';
  end if;

  update public.dfc_z37_tournament_players set entry_confirmed_at = v_now
   where tournament_id = p_tournament and user_id = v_user;
  return jsonb_build_object('status', 'confirmed', 'confirmed_at', v_now);
end
$function$;

create function dfc_private.close_tournament_entry(p_tournament uuid)
returns text
language plpgsql set search_path = ''
as $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
  v_player record;
  v_fc numeric := 0;
  v_diamonds numeric := 0;
begin
  -- The player confirmation RPC locks this same tournament before writing attendance.
  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found or v_t.state <> 'locked' or v_t.entry_closed_at is not null then return 'unchanged'; end if;
  if clock_timestamp() < v_t.starts_at + make_interval(mins => v_t.entry_minutes) then return 'not_due'; end if;

  for v_player in
    select user_id, signup_currency, signup_amount from public.dfc_z37_tournament_players
     where tournament_id = p_tournament and status = 'registered'
       and entry_confirmed_at is null and signup_cancelled_at is null
     order by user_id
  loop
    perform dfc_private.refund_tournament_signup(p_tournament, v_player.user_id, v_player.signup_currency, v_player.signup_amount);
    v_fc := v_fc + case when v_player.signup_currency = 'fc' then v_player.signup_amount else 0 end;
    v_diamonds := v_diamonds + case when v_player.signup_currency = 'diamonds' then v_player.signup_amount else 0 end;
  end loop;

  update public.dfc_z37_tournament_players set signup_cancelled_at = now()
   where tournament_id = p_tournament and status = 'registered'
     and entry_confirmed_at is null and signup_cancelled_at is null;

  update public.dfc_z37_tournament_funds set fc_signup_gross = fc_signup_gross - v_fc,
      diamond_signup_gross = diamond_signup_gross - v_diamonds, updated_at = now()
   where tournament_id = p_tournament
     and fc_signup_gross >= v_fc and diamond_signup_gross >= v_diamonds;
  if not found then raise exception 'Los fondos no concuerdan con las inscripciones ausentes del torneo %', p_tournament; end if;

  update public.dfc_z37_tournaments set entry_closed_at = now(), updated_at = now() where id = p_tournament;
  return 'closed';
end
$function$;

create function dfc_private.close_due_tournament_entries()
returns jsonb
language plpgsql set search_path = ''
as $function$
declare
  v_id uuid;
  v_errors integer := 0;
begin
  for v_id in
    select id from public.dfc_z37_tournaments where state = 'locked' and entry_closed_at is null
      and starts_at + make_interval(mins => entry_minutes) <= now()
     order by starts_at, id for update skip locked
  loop
    begin
      perform dfc_private.close_tournament_entry(v_id);
    exception when others then
      raise warning 'Cierre de entrada del torneo % falló [%]: %', v_id, sqlstate, sqlerrm;
      v_errors := v_errors + 1;
    end;
  end loop;
  return jsonb_build_object('errors', v_errors);
end
$function$;

revoke all on function dfc_private.refund_tournament_signup(uuid, uuid, text, numeric) from public, anon, authenticated;
revoke all on function dfc_private.close_tournament_entry(uuid) from public, anon, authenticated;
revoke all on function dfc_private.close_due_tournament_entries() from public, anon, authenticated;
revoke all on function public.dfc_z39_confirm_tournament_entry(uuid) from public, anon, authenticated;
grant execute on function public.dfc_z39_confirm_tournament_entry(uuid) to authenticated;

create function public.dfc_z39_tournament_entry_catalog()
returns setof jsonb
language sql stable security definer set search_path = ''
as $function$
  select to_jsonb(s) || jsonb_build_object(
    'entry_minutes', t.entry_minutes,
    'entry_deadline', t.starts_at + make_interval(mins => t.entry_minutes),
    'entry_closed_at', t.entry_closed_at,
    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_missed', p.signup_cancelled_at is not null and t.state <> 'cancelled',
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  order by s.starts_at, s.name
$function$;

revoke all on function public.dfc_z39_tournament_entry_catalog() from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_entry_catalog() to anon, authenticated;

select cron.schedule('dfc-z39-tournament-entry-close', '* * * * *',
  'select dfc_private.close_due_tournament_entries()');

create or replace function dfc_private.close_tournament_registration(p_tournament uuid)
returns text
language plpgsql set search_path = ''
as $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
  v_funds public.dfc_z37_tournament_funds%rowtype;
  v_player record;
  v_count bigint;
  v_unknown bigint;
  v_fc numeric;
  v_diamonds numeric;
  v_balance numeric;
begin
  -- The registration RPC locks the same row before charging an entry.
  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found or v_t.state <> 'open' then return 'unchanged'; end if;
  if clock_timestamp() < least(v_t.registration_closes_at, v_t.starts_at) then
    return 'not_due';
  end if;

  select count(*), count(*) filter (where signup_currency is null),
         coalesce(sum(signup_amount) filter (where signup_currency = 'fc'), 0),
         coalesce(sum(signup_amount) filter (where signup_currency = 'diamonds'), 0)
    into v_count, v_unknown, v_fc, v_diamonds
    from public.dfc_z37_tournament_players
   where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null;

  if v_count >= v_t.min_players then
    update public.dfc_z37_tournaments set state = 'locked', frozen_at = now(), updated_at = now()
     where id = p_tournament;
    return 'locked';
  end if;

  select * into v_funds from public.dfc_z37_tournament_funds
   where tournament_id = p_tournament for update;
  if not found or v_unknown > 0 or v_funds.fc_signup_gross <> v_fc
      or v_funds.diamond_signup_gross <> v_diamonds then
    raise exception 'Los recibos de inscripción no concuerdan con los fondos del torneo %', p_tournament;
  end if;

  -- Pre-lock the FC wallets, including the sponsor, in the same order used by reservation.
  perform 1 from public.rf_profiles w
   where (v_t.funded_fc > 0 and w.id = v_t.prize_sponsor_id)
      or exists (
        select 1 from public.dfc_z37_tournament_players p
         where p.tournament_id = p_tournament and p.status = 'registered' and p.signup_cancelled_at is null
           and p.signup_currency = 'fc' and p.user_id = w.id
      )
   order by w.id for update;

  for v_player in
    select user_id, signup_currency, signup_amount
      from public.dfc_z37_tournament_players
     where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null
     order by user_id
  loop
    perform dfc_private.refund_tournament_signup(p_tournament, v_player.user_id, v_player.signup_currency, v_player.signup_amount);
  end loop;

  if v_t.funded_fc > 0 then
    update public.rf_profiles set balance = balance + v_t.funded_fc, updated_at = now()
     where id = v_t.prize_sponsor_id returning balance into v_balance;
    if not found then raise exception 'No se encontró la cartera que reservó el premio del torneo %', p_tournament; end if;
    insert into public.rf_wallet_ledger(user_id, delta, balance_after, movement_type, reference)
    values(v_t.prize_sponsor_id, v_t.funded_fc, v_balance, 'TORNEO_PREMIO_LIBERADO',
      'DFC_TOURNAMENT_GUARANTEE:' || p_tournament || ':cancellation');
  end if;

  update public.dfc_z37_tournament_players set signup_cancelled_at = now()
   where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null;
  update public.dfc_z37_tournament_funds set fc_signup_gross = 0, diamond_signup_gross = 0, updated_at = now()
   where tournament_id = p_tournament;
  update public.dfc_z37_tournaments set state = 'cancelled', funded_fc = 0, prize_sponsor_id = null,
    frozen_at = now(), updated_at = now() where id = p_tournament;
  return 'cancelled';
end
$function$;

create or replace function public.dfc_z37_admin_save_tournament(p_input jsonb)
returns uuid
language plpgsql security definer set search_path = ''
as $function$
declare
  v_visible boolean := (p_input->>'visible')::boolean;
  v_id uuid := (p_input->>'id')::uuid;
  v_name text := trim(p_input->>'name');
  v_entry numeric := (p_input->>'entry_fc')::numeric;
  v_diamonds numeric := (p_input->>'entry_diamonds')::numeric;
  v_guarantee numeric := (p_input->>'guaranteed_fc')::numeric;
  v_admin numeric := (p_input->>'signup_admin_pct')::numeric;
  v_places int := (p_input->>'paid_places')::int;
  v_prizes jsonb := p_input->'prize_pct';
  v_total numeric := 0;
  v_pct numeric;
  v_start timestamptz := (p_input->>'starts_at')::timestamptz;
  v_closes timestamptz := (p_input->>'registration_closes_at')::timestamptz;
  v_entry_minutes int := (p_input->>'entry_minutes')::int;
  v_i int;
  v_payer uuid := auth.uid();
  v_held numeric := 0;
  v_sponsor uuid;
  v_reserve boolean := (p_input->>'reserve_prize')::boolean;
  v_target_hold numeric;
  v_balance numeric;
  v_ref text;
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode = '42501';
  end if;

  if v_id is not null then
    select t.funded_fc,t.prize_sponsor_id,coalesce(v_diamonds,t.entry_diamonds)
      into v_held,v_sponsor,v_diamonds from public.dfc_z37_tournaments t
      where t.id=v_id and t.state='draft' for update;
    if not found then raise exception 'Torneo cerrado para edición'; end if;
  end if;
  v_diamonds := coalesce(v_diamonds, 0);
  if v_name is null or length(v_name) not between 1 and 160
     or v_entry is null or v_entry not between 0 and 1000000 or trunc(v_entry,3) <> v_entry
     or v_diamonds not between 0 and 1000000 or trunc(v_diamonds,3) <> v_diamonds
     or (v_entry > 0 and v_diamonds > 0)
     or v_guarantee is null or v_guarantee not between 0 and 1000000 or trunc(v_guarantee,3) <> v_guarantee
     or v_admin is null or v_admin not between 0 and 100
     or v_places is null or v_places not between 1 and 10
     or jsonb_typeof(v_prizes) is distinct from 'array'
     or v_start is null or v_closes is null or v_closes > v_start or v_start <= now()
     or coalesce(v_entry_minutes,3) < 1
     or coalesce((p_input->>'min_players')::int, 0) < 2 then
    raise exception 'Parámetros de torneo inválidos';
  end if;
  if jsonb_array_length(v_prizes) <> v_places then
    raise exception 'Indica un porcentaje por puesto premiado';
  end if;
  if coalesce(v_visible, false) and v_entry = 0 and v_diamonds = 0 and v_guarantee = 0 then
    raise exception 'Indica el premio que aportará Administración antes de mostrar un torneo gratis';
  end if;
  if v_reserve is true and (v_entry>0 or v_diamonds>0 or v_guarantee<=0) then
    raise exception 'Para reservar un premio, elige inscripción gratis e indica un importe en FC';
  end if;
  v_target_hold := case when v_reserve is true then v_guarantee when v_reserve is false then 0 else v_held end;
  if v_reserve is null and v_held>0 and v_guarantee<>v_held then
    raise exception 'Usa el formulario actualizado para cambiar la reserva del premio';
  end if;
  for v_i in 0..v_places-1 loop
    v_pct := (v_prizes->>v_i)::numeric;
    if v_pct is null or v_pct not between 0.001 and 100 then
      raise exception 'Porcentajes inválidos';
    end if;
    v_total := v_total + v_pct;
  end loop;
  if abs(v_total + v_admin - 100) > 0.001 or
     (v_entry = 0 and v_diamonds = 0 and v_admin <> 0) then
    raise exception 'Los porcentajes deben sumar 100. La inscripción gratis no tiene comisión';
  end if;

  if v_id is not null then
    update public.dfc_z37_tournaments t set
      name=v_name, description=coalesce(p_input->>'description',''),
      artwork_key=p_input->>'artwork_key', starts_at=v_start, registration_closes_at=v_closes,
      min_players=(p_input->>'min_players')::int, entry_fc=v_entry, entry_diamonds=v_diamonds,
      guaranteed_fc=v_guarantee, diamond_initial=(p_input->>'diamond_initial')::bigint,
      diamond_pass_cost=(p_input->>'diamond_pass_cost')::bigint,
      diamond_minimum=(p_input->>'diamond_minimum')::bigint,
      rebuy_fc=(p_input->>'rebuy_fc')::numeric, rebuy_diamonds=(p_input->>'rebuy_diamonds')::bigint,
      paid_places=v_places, signup_admin_pct=v_admin, prize_pct=v_prizes,
      card_expiry_days=(p_input->>'card_expiry_days')::int,
      entry_minutes=coalesce(v_entry_minutes,t.entry_minutes),
      visible=coalesce(v_visible,t.visible), updated_at=now()
    where t.id=v_id and t.state='draft'
      and not exists (select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id);
    if not found then raise exception 'Torneo cerrado para edición'; end if;
  else
    insert into public.dfc_z37_tournaments (
      name,description,artwork_key,starts_at,registration_closes_at,min_players,
      entry_fc,entry_diamonds,guaranteed_fc,diamond_initial,diamond_pass_cost,diamond_minimum,
      rebuy_fc,rebuy_diamonds,paid_places,signup_admin_pct,prize_pct,card_expiry_days,visible,entry_minutes
    ) values (
      v_name,coalesce(p_input->>'description',''),p_input->>'artwork_key',v_start,v_closes,
      (p_input->>'min_players')::int,v_entry,v_diamonds,v_guarantee,(p_input->>'diamond_initial')::bigint,
      (p_input->>'diamond_pass_cost')::bigint,(p_input->>'diamond_minimum')::bigint,
      (p_input->>'rebuy_fc')::numeric,(p_input->>'rebuy_diamonds')::bigint,v_places,v_admin,v_prizes,
      (p_input->>'card_expiry_days')::int,coalesce(v_visible,false),coalesce(v_entry_minutes,3)
    ) returning id into v_id;
    insert into public.dfc_z37_tournament_funds(tournament_id) values(v_id);
  end if;
  if v_target_hold <> v_held then
    if v_held>0 and v_sponsor is null then raise exception 'No se puede cambiar una reserva sin patrocinador registrado'; end if;
    -- Lock both wallets in a stable order before replacing an existing sponsor's reserve.
    perform 1 from public.rf_profiles where id in (v_payer,v_sponsor) order by id for update;
    v_ref := 'DFC_TOURNAMENT_GUARANTEE:'||v_id::text||':'||gen_random_uuid()::text;
    if v_held>0 then
      update public.rf_profiles set balance=balance+v_held,updated_at=now()
        where id=v_sponsor returning balance into v_balance;
      if not found then raise exception 'No se encontró la cartera de Administración que aportó el premio'; end if;
      insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
        values(v_sponsor,v_held,v_balance,'TORNEO_PREMIO_LIBERADO',v_ref||':release');
    end if;
    if v_target_hold>0 then
      update public.rf_profiles set balance=balance-v_target_hold,updated_at=now()
        where id=v_payer and balance>=v_target_hold returning balance into v_balance;
      if not found then raise exception 'Saldo Flash Coin insuficiente para reservar el premio'; end if;
      insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
        values(v_payer,-v_target_hold,v_balance,'TORNEO_PREMIO_RESERVADO',v_ref||':hold');
    end if;
    update public.dfc_z37_tournaments set funded_fc=v_target_hold,
      prize_sponsor_id=case when v_target_hold>0 then v_payer end where id=v_id;
  end if;
  return v_id;
end
$function$;

