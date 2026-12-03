alter table public.dfc_z37_tournaments
  add column entry_diamonds numeric(18,3) not null default 0,
  add column prize_sponsor_id uuid,
  add constraint dfc_z39_one_tournament_entry_currency
    check (entry_diamonds between 0 and 1000000 and (entry_diamonds = 0 or entry_fc = 0));

alter table public.dfc_z37_tournament_players
  add column signup_currency text,
  add column signup_amount numeric(18,3),
  add constraint dfc_z39_signup_receipt_valid check (
    (signup_currency is null and signup_amount is null) or
    (signup_currency is not null and signup_amount is not null and
      ((signup_currency = 'free' and signup_amount = 0) or
       (signup_currency in ('fc','diamonds') and signup_amount > 0)))
  );

alter table public.dfc_z37_tournament_funds
  add column diamond_signup_gross numeric(18,3) not null default 0
    check (diamond_signup_gross >= 0);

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
      visible=coalesce(v_visible,t.visible), updated_at=now()
    where t.id=v_id and t.state='draft'
      and not exists (select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id);
    if not found then raise exception 'Torneo cerrado para edición'; end if;
  else
    insert into public.dfc_z37_tournaments (
      name,description,artwork_key,starts_at,registration_closes_at,min_players,
      entry_fc,entry_diamonds,guaranteed_fc,diamond_initial,diamond_pass_cost,diamond_minimum,
      rebuy_fc,rebuy_diamonds,paid_places,signup_admin_pct,prize_pct,card_expiry_days,visible
    ) values (
      v_name,coalesce(p_input->>'description',''),p_input->>'artwork_key',v_start,v_closes,
      (p_input->>'min_players')::int,v_entry,v_diamonds,v_guarantee,(p_input->>'diamond_initial')::bigint,
      (p_input->>'diamond_pass_cost')::bigint,(p_input->>'diamond_minimum')::bigint,
      (p_input->>'rebuy_fc')::numeric,(p_input->>'rebuy_diamonds')::bigint,v_places,v_admin,v_prizes,
      (p_input->>'card_expiry_days')::int,coalesce(v_visible,false)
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

create function public.dfc_z39_public_tournament_signups()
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
    (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id),
    exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.user_id=auth.uid()),
    (t.visible and t.state='open' and now()<t.registration_closes_at and now()<t.starts_at
     and (t.entry_fc>0 or t.entry_diamonds>0 or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))
  from public.dfc_z37_tournaments t
  where (t.state='draft' and t.visible)
     or t.state in ('open','locked','running','settlement_pending','settled')
  order by t.starts_at,t.name
  limit 100
$function$;

create function public.dfc_z39_register_tournament(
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

revoke all on function public.dfc_z39_public_tournament_signups() from public, anon, authenticated;
grant execute on function public.dfc_z39_public_tournament_signups() to anon,authenticated;
revoke all on function public.dfc_z39_register_tournament(uuid,text,numeric) from public, anon, authenticated;
grant execute on function public.dfc_z39_register_tournament(uuid,text,numeric) to authenticated;

-- Los clientes antiguos solo conocen FC y no deben mostrar una inscripción en diamantes como gratis.
create or replace function public.dfc_z37_public_tournaments()
returns table (id uuid, name text, description text, artwork_key text, starts_at timestamptz,
  entry_fc numeric, diamond_initial bigint, diamond_pass_cost bigint, diamond_minimum bigint,
  rebuy_fc numeric, rebuy_diamonds bigint, paid_places smallint, state text, registered_count bigint)
language sql stable security definer set search_path = ''
as $function$
  select t.id,t.name,t.description,t.artwork_key,t.starts_at,t.entry_fc,
    t.diamond_initial,t.diamond_pass_cost,t.diamond_minimum,t.rebuy_fc,t.rebuy_diamonds,t.paid_places,t.state,t.registered_count
  from public.dfc_z39_public_tournament_signups() t
  where t.entry_diamonds=0
  order by t.starts_at,t.name
$function$;
