alter table public.dfc_z37_tournament_players
  add column signup_cancelled_at timestamptz;

create index dfc_z39_tournament_registration_due_idx
  on public.dfc_z37_tournaments ((least(registration_closes_at, starts_at)), id)
  where state = 'open';

create function dfc_private.close_tournament_registration(p_tournament uuid)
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
  v_ref text;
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
    v_ref := 'DFC_TOURNAMENT_SIGNUP:' || p_tournament || ':' || v_player.user_id || ':refund';
    if v_player.signup_currency = 'fc' then
      update public.rf_profiles set balance = balance + v_player.signup_amount, updated_at = now()
       where id = v_player.user_id returning balance into v_balance;
      if not found then raise exception 'No se encontró la cartera de la inscripción %', v_ref; end if;
      insert into public.rf_wallet_ledger(user_id, delta, balance_after, movement_type, reference)
      values(v_player.user_id, v_player.signup_amount, v_balance, 'TORNEO_INSCRIPCION_DEVUELTA', v_ref);
    elsif v_player.signup_currency = 'diamonds' then
      if not public.dfc_z9_diamond_transfer(null, v_player.user_id, v_player.signup_amount, v_ref,
          'TORNEO_INSCRIPCION_DEVUELTA', false, jsonb_build_object('tournament_id', p_tournament)) then
        raise exception 'Ya existe un movimiento para la devolución %', v_ref;
      end if;
    end if;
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

create function dfc_private.close_due_tournament_registrations()
returns jsonb
language plpgsql set search_path = ''
as $function$
declare
  v_id uuid;
  v_errors integer := 0;
begin
  for v_id in
    select id from public.dfc_z37_tournaments
     where state = 'open' and least(registration_closes_at, starts_at) <= now()
     order by least(registration_closes_at, starts_at), id
     for update skip locked
  loop
    begin
      perform dfc_private.close_tournament_registration(v_id);
    exception when others then
      -- Roll back that tournament so the next scheduled run can safely retry.
      raise warning 'Cierre de torneo % falló [%]: %', v_id, sqlstate, sqlerrm;
      v_errors := v_errors + 1;
    end;
  end loop;
  return jsonb_build_object('errors', v_errors);
end
$function$;

revoke all on function dfc_private.close_tournament_registration(uuid) from public, anon, authenticated;
revoke all on function dfc_private.close_due_tournament_registrations() from public, anon, authenticated;

create or replace function public.dfc_z39_public_tournament_signups()
returns table (id uuid, name text, description text, artwork_key text, starts_at timestamptz,
  registration_closes_at timestamptz, entry_fc numeric, entry_diamonds numeric, guaranteed_fc numeric,
  prize_funded boolean, diamond_initial bigint, diamond_pass_cost bigint, diamond_minimum bigint,
  rebuy_fc numeric, rebuy_diamonds bigint, paid_places smallint, state text, registered_count bigint,
  my_registered boolean, can_register boolean)
language sql stable security definer set search_path = ''
as $function$
  select t.id,t.name,t.description,t.artwork_key,t.starts_at,t.registration_closes_at,
    t.entry_fc,t.entry_diamonds,t.guaranteed_fc,
    (t.guaranteed_fc > 0 and t.funded_fc >= t.guaranteed_fc),
    t.diamond_initial,t.diamond_pass_cost,t.diamond_minimum,t.rebuy_fc,t.rebuy_diamonds,t.paid_places,
    case when t.state='draft' then 'scheduled' else t.state end,
    (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.signup_cancelled_at is null),
    exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.user_id=auth.uid()),
    (t.visible and t.state='open' and now()<t.registration_closes_at and now()<t.starts_at
     and (t.entry_fc>0 or t.entry_diamonds>0 or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))
  from public.dfc_z37_tournaments t
  where (t.state='draft' and t.visible)
     or t.state in ('open','locked','running','settlement_pending','settled')
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     ))
  order by t.starts_at,t.name
  limit 100
$function$;

create or replace function public.dfc_z39_register_tournament(
  p_tournament uuid, p_currency text, p_amount numeric
) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_user uuid := auth.uid();
  v_t public.dfc_z37_tournaments%rowtype;
  v_signup public.dfc_z37_tournament_players%rowtype;
  v_currency text;
  v_amount numeric;
  v_balance numeric;
  v_ref text;
begin
  if v_user is null or not exists(select 1 from public.rf_profiles where id=v_user) then
    raise exception 'Inicia sesión para inscribirte' using errcode = '42501';
  end if;
  select * into v_t from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;

  select * into v_signup from public.dfc_z37_tournament_players
    where tournament_id=p_tournament and user_id=v_user;
  if found then
    if v_signup.signup_cancelled_at is not null then
      raise exception 'El torneo se canceló por falta de jugadores';
    end if;
    return jsonb_build_object('status','already_registered','currency',v_signup.signup_currency,'amount',v_signup.signup_amount);
  end if;
  if not v_t.visible or v_t.state <> 'open'
     or clock_timestamp() >= least(v_t.registration_closes_at,v_t.starts_at) then
    raise exception 'La inscripción está cerrada';
  end if;

  v_currency := case when v_t.entry_fc>0 then 'fc' when v_t.entry_diamonds>0 then 'diamonds' else 'free' end;
  v_amount := greatest(v_t.entry_fc,v_t.entry_diamonds);
  if p_currency is distinct from v_currency or p_amount is distinct from v_amount then
    raise exception 'Cambió el importe. Vuelve a abrir Torneos y revisa la inscripción';
  end if;
  if v_currency='free' and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc) then
    raise exception 'El premio de Administración aún no está reservado';
  end if;

  v_ref := 'DFC_TOURNAMENT_SIGNUP:'||p_tournament::text||':'||v_user::text;
  if v_currency='fc' then
    update public.rf_profiles set balance=balance-v_amount,updated_at=now()
      where id=v_user and balance>=v_amount returning balance into v_balance;
    if not found then raise exception 'Saldo Flash Coin insuficiente'; end if;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
      values(v_user,-v_amount,v_balance,'TORNEO_INSCRIPCION',v_ref);
  elsif v_currency='diamonds' then
    if not public.dfc_z9_diamond_transfer(v_user,null,v_amount,v_ref,'TORNEO_INSCRIPCION',true,
      jsonb_build_object('tournament_id',p_tournament)) then
      raise exception 'No se pudo confirmar el cargo de diamantes';
    end if;
  end if;

  insert into public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount)
    values(p_tournament,v_user,v_currency,v_amount);
  update public.dfc_z37_tournament_funds set
    fc_signup_gross=fc_signup_gross+case when v_currency='fc' then v_amount else 0 end,
    diamond_signup_gross=diamond_signup_gross+case when v_currency='diamonds' then v_amount else 0 end,
    updated_at=now()
    where tournament_id=p_tournament;
  if not found then raise exception 'Los fondos del torneo aún no están configurados'; end if;
  return jsonb_build_object('status','registered','currency',v_currency,'amount',v_amount);
end
$function$;

select cron.schedule('dfc-z39-tournament-registration-close', '* * * * *',
  'select dfc_private.close_due_tournament_registrations()');
