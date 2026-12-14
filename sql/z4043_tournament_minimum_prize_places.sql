-- Z40.43: a tournament must have enough paid participants to fill every prize position.
CREATE OR REPLACE FUNCTION public.dfc_z37_admin_save_tournament(p_input jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_mode text := p_input->>'signup_mode';
  v_visible boolean := (p_input->>'visible')::boolean;
  v_id uuid := (p_input->>'id')::uuid;
  v_draft_id uuid := (p_input->>'draft_id')::uuid;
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
  v_negative_limit bigint := (p_input->>'max_negative_diamonds')::bigint;
  v_rebuy_max smallint := (p_input->>'rebuy_max')::smallint;
  v_rebuy_pct numeric := (p_input->>'rebuy_prize_pct')::numeric;
  v_fee_start bigint := (p_input->>'hand_fee_start')::bigint;
  v_fee_cap bigint := (p_input->>'hand_fee_cap')::bigint;
  v_fee_step bigint := (p_input->>'hand_fee_step')::bigint;
  v_fee_every integer := (p_input->>'hand_fee_every')::integer;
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

  if v_id is null and v_draft_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('dfc-tournament-draft:'||v_draft_id,0));
    select id into v_id from public.dfc_z37_tournaments where id=v_draft_id;
  end if;
  if v_id is not null then
    select t.funded_fc,t.prize_sponsor_id,coalesce(v_diamonds,t.entry_diamonds),coalesce(v_visible,t.visible)
      into v_held,v_sponsor,v_diamonds,v_visible from public.dfc_z37_tournaments t
      where t.id=v_id and t.state='draft' for update;
    if not found then raise exception 'Torneo cerrado para edición'; end if;
  end if;
  v_diamonds := coalesce(v_diamonds, 0);
  if v_rebuy_pct is not null and (v_rebuy_pct not between 0 and 100 or trunc(v_rebuy_pct,2)<>v_rebuy_pct) then
    raise exception 'Indica un porcentaje de recompra entre 0 y 100, con hasta dos decimales';
  end if;
  v_mode := coalesce(v_mode,case when v_entry>0 and v_diamonds=0 then 'fc' when v_entry=0 and v_diamonds>0 then 'diamonds' when v_entry=0 and v_diamonds=0 then 'free' end);
  if v_mode is null or not ((v_mode='free' and v_entry=0 and v_diamonds=0) or (v_mode='fc' and v_entry>0 and v_diamonds=0) or (v_mode='diamonds' and v_entry=0 and v_diamonds>0) or (v_mode in ('both','either') and v_entry>0 and v_diamonds>0)) then raise exception 'Modo de inscripción e importes incompatibles'; end if;
  if (v_entry>0 or v_diamonds>0) and v_guarantee>0 then
    raise exception 'En un torneo de pago el fondo sale de las inscripciones';
  end if;
  if v_name is null or length(v_name) not between 1 and 160
     or v_entry is null or v_entry not between 0 and 1000000 or trunc(v_entry,2) <> v_entry
     or v_diamonds not between 0 and 1000000 or trunc(v_diamonds,3) <> v_diamonds
     or v_guarantee is null or v_guarantee not between 0 and 1000000 or trunc(v_guarantee,2) <> v_guarantee
     or v_admin is null or v_admin not between 0 and 100
     or v_places is null or v_places not between 1 and 10
     or jsonb_typeof(v_prizes) is distinct from 'array'
     or v_start is null or v_closes is null or v_closes > v_start or v_start <= now()
     or coalesce(v_entry_minutes,3) < 1
     or v_negative_limit < 0
     or v_rebuy_max not between 0 and 2
     or coalesce((p_input->>'min_players')::int, 0) < 2 then
    raise exception 'Parámetros de torneo inválidos';
  end if;
  if (p_input->>'min_players')::int < v_places then
    raise exception 'El mínimo de participantes debe ser igual o mayor que los puestos premiados';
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
  if coalesce(v_visible,false) and v_mode='free' and v_target_hold<v_guarantee then
    raise exception 'Usa Reservar premio para activar la inscripción gratis';
  end if;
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

  if v_id is not null AND EXISTS(SELECT 1 FROM dfc_private.tournament_payout_rules_z40 r CROSS JOIN LATERAL jsonb_array_elements(r.tiers) tier WHERE r.tournament_id=v_id AND (jsonb_array_length(tier->'prize_pct')<>v_places OR (v_mode='free' AND (tier->>'admin_pct')::numeric<>0))) THEN RAISE EXCEPTION 'Ajusta los escalones de reparto antes de cambiar los puestos o pasar a gratis'; END IF;
  if v_id is not null then
    update public.dfc_z37_tournaments t set
      name=v_name, description=coalesce(p_input->>'description',''),
      artwork_key=p_input->>'artwork_key', starts_at=v_start, registration_closes_at=v_closes,
      min_players=(p_input->>'min_players')::int, entry_fc=v_entry, entry_diamonds=v_diamonds, signup_mode=v_mode,
      guaranteed_fc=v_guarantee, diamond_initial=(p_input->>'diamond_initial')::bigint,
      diamond_pass_cost=(p_input->>'diamond_pass_cost')::bigint,
      diamond_minimum=(p_input->>'diamond_minimum')::bigint,
      rebuy_fc=(p_input->>'rebuy_fc')::numeric, rebuy_diamonds=(p_input->>'rebuy_diamonds')::bigint,
      paid_places=v_places, signup_admin_pct=v_admin, prize_pct=v_prizes,
      card_expiry_days=(p_input->>'card_expiry_days')::int,
      entry_minutes=coalesce(v_entry_minutes,t.entry_minutes),
      max_negative_diamonds=coalesce(v_negative_limit,t.max_negative_diamonds),
      rebuy_max=coalesce(v_rebuy_max,t.rebuy_max),
      rebuy_prize_pct=coalesce(v_rebuy_pct,t.rebuy_prize_pct),
      hand_fee_start=coalesce(v_fee_start,t.hand_fee_start),hand_fee_cap=coalesce(v_fee_cap,t.hand_fee_cap),
      hand_fee_step=coalesce(v_fee_step,t.hand_fee_step),hand_fee_every=coalesce(v_fee_every,t.hand_fee_every),
      visible=coalesce(v_visible,t.visible), updated_at=now()
    where t.id=v_id and t.state='draft'
      and not exists (select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id);
    if not found then raise exception 'Torneo cerrado para edición'; end if;
  else
    insert into public.dfc_z37_tournaments (
      id,name,description,artwork_key,starts_at,registration_closes_at,min_players,
      entry_fc,entry_diamonds,signup_mode,guaranteed_fc,diamond_initial,diamond_pass_cost,diamond_minimum,
      rebuy_fc,rebuy_diamonds,paid_places,signup_admin_pct,prize_pct,card_expiry_days,visible,entry_minutes,max_negative_diamonds,rebuy_max,rebuy_prize_pct,hand_fee_start,hand_fee_cap,hand_fee_step,hand_fee_every
    ) values (
      coalesce(v_draft_id,gen_random_uuid()),v_name,coalesce(p_input->>'description',''),p_input->>'artwork_key',v_start,v_closes,
      (p_input->>'min_players')::int,v_entry,v_diamonds,v_mode,v_guarantee,(p_input->>'diamond_initial')::bigint,
      (p_input->>'diamond_pass_cost')::bigint,(p_input->>'diamond_minimum')::bigint,
      (p_input->>'rebuy_fc')::numeric,(p_input->>'rebuy_diamonds')::bigint,v_places,v_admin,v_prizes,
      (p_input->>'card_expiry_days')::int,coalesce(v_visible,false),coalesce(v_entry_minutes,3),coalesce(v_negative_limit,0),coalesce(v_rebuy_max,2),coalesce(v_rebuy_pct,50),coalesce(v_fee_start,0),coalesce(v_fee_cap,0),
      coalesce(v_fee_step,1),coalesce(v_fee_every,5)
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

CREATE OR REPLACE FUNCTION dfc_private.close_tournament_registration(p_tournament uuid, p_cancel boolean)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
  if not found then return 'unchanged'; end if;
  if p_cancel then
    if v_t.state not in ('draft','open','locked') then return 'unchanged'; end if;
  elsif v_t.state <> 'open' and (v_t.state <> 'locked' or v_t.entry_closed_at is null) then
    return 'unchanged';
  end if;
  if not p_cancel and clock_timestamp() < least(v_t.registration_closes_at, v_t.starts_at) then
    return 'not_due';
  end if;

  select count(*), count(*) filter (where signup_currency is null),
         coalesce(sum(signup_amount) filter (where signup_currency IN ('fc','both')), 0),
         coalesce(sum(case when signup_currency='diamonds' then signup_amount when signup_currency='both' then signup_both_diamonds else 0 end),0)
    into v_count, v_unknown, v_fc, v_diamonds
    from public.dfc_z37_tournament_players
   where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null;

  if not p_cancel and v_count >= greatest(v_t.min_players,v_t.paid_places) and v_t.state = 'locked' then return 'locked'; end if;
  if not p_cancel and v_count >= greatest(v_t.min_players,v_t.paid_places) then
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
           and p.signup_currency IN ('fc','both') and p.user_id = w.id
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

CREATE OR REPLACE FUNCTION dfc_private.activate_tournament_engine(p_tournament uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_count integer;
  v_inserted integer;
  v_engine bigint;
  v_next_table integer;
  v_table record;
begin
  select * into v_event
  from public.dfc_z37_tournaments
  where id = p_tournament and state = 'locked' and entry_closed_at is not null
  for update skip locked;
  if not found then return 'unchanged'; end if;

  -- Repeat the attendance reconciliation in case a seat was taken concurrently after closing.
  perform dfc_private.refund_tournament_absent_entries(p_tournament);
  select count(*) into v_count
  from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and entry_confirmed_at is not null
    and signup_cancelled_at is null and status = 'registered';
  if v_count < greatest(v_event.min_players,v_event.paid_places) then
    return dfc_private.close_tournament_registration(p_tournament);
  end if;

  perform dfc_private.assign_tournament_tables(p_tournament);
  if not pg_try_advisory_xact_lock(1242990000::bigint + 30000) then return 'busy'; end if;

  select coalesce(max(table_no), 0) into v_next_table from public.rf_domino_tables where config_id = 30000;
  for v_table in
    select t.id, t.engine_table_id
    from public.dfc_z39_tournament_tables t
    where t.tournament_id = p_tournament and exists (
      select 1 from public.dfc_z37_tournament_players p where p.tournament_id = t.tournament_id
        and p.seat_table_id = t.id and p.entry_confirmed_at is not null
        and p.signup_cancelled_at is null and p.status = 'registered'
    )
    order by t.table_no
  loop
    if v_table.engine_table_id is null then
      v_next_table := v_next_table + 1;
      insert into public.rf_domino_tables(config_id, table_no) values (30000, v_next_table) returning id into v_engine;
      insert into public.rf_domino_012o_table_modes(table_id, game_mode, is_visible)
      values (v_engine, 'normal', false);
      update public.dfc_z39_tournament_tables set engine_table_id = v_engine where id = v_table.id;
    end if;
  end loop;

  update public.dfc_z37_tournaments set state='running',updated_at=now() where id=p_tournament;
  perform dfc_private.admit_waiting_tournament_players(p_tournament);
  return 'running';
exception when lock_not_available then
  return 'busy';
end;
$function$;
