-- Z40.22: five tournament entry modes, separate receipts and pools.
ALTER TABLE public.dfc_z37_tournaments ADD COLUMN signup_mode text;
UPDATE public.dfc_z37_tournaments SET signup_mode=CASE WHEN entry_fc>0 THEN 'fc' WHEN entry_diamonds>0 THEN 'diamonds' ELSE 'free' END;
ALTER TABLE public.dfc_z37_tournaments ALTER COLUMN signup_mode SET DEFAULT 'free', ALTER COLUMN signup_mode SET NOT NULL;
ALTER TABLE public.dfc_z37_tournaments DROP CONSTRAINT dfc_z39_one_tournament_entry_currency,
 ADD CONSTRAINT dfc_z40_tournament_entry_mode CHECK (entry_diamonds BETWEEN 0 AND 1000000 AND
 ((signup_mode='free' AND entry_fc=0 AND entry_diamonds=0) OR (signup_mode='fc' AND entry_fc>0 AND entry_diamonds=0) OR
 (signup_mode='diamonds' AND entry_fc=0 AND entry_diamonds>0) OR (signup_mode IN ('both','either') AND entry_fc>0 AND entry_diamonds>0)));
ALTER TABLE public.dfc_z37_tournament_players ADD COLUMN signup_both_diamonds numeric(18,3) NOT NULL DEFAULT 0;
ALTER TABLE public.dfc_z37_tournament_players DROP CONSTRAINT dfc_z39_signup_receipt_valid,
 ADD CONSTRAINT dfc_z40_signup_receipt_valid CHECK (
 (signup_currency IS NULL AND signup_amount IS NULL AND signup_both_diamonds=0) OR
 (signup_currency IS NOT NULL AND signup_amount IS NOT NULL AND
 ((signup_currency='free' AND signup_amount=0 AND signup_both_diamonds=0) OR
 (signup_currency IN ('fc','diamonds') AND signup_amount>0 AND signup_both_diamonds=0) OR
 (signup_currency='both' AND signup_amount>0 AND signup_both_diamonds>0))));
ALTER TABLE public.dfc_z37_tournament_prizes ALTER COLUMN diamond_amount TYPE numeric(18,3);
ALTER TABLE public.dfc_z37_tournament_funds ADD COLUMN diamond_admin_share numeric(18,3) NOT NULL DEFAULT 0 CHECK(diamond_admin_share>=0),
 ADD COLUMN diamond_prize_share numeric(18,3) NOT NULL DEFAULT 0 CHECK(diamond_prize_share>=0);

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

CREATE OR REPLACE FUNCTION public.dfc_z39_admin_open_tournament(p_tournament uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode = '42501';
  end if;

  select * into v_t from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;
  if v_t.state='open' then return v_t.id; end if;
  if v_t.state<>'draft' or least(v_t.registration_closes_at,v_t.starts_at)<=clock_timestamp() then
    raise exception 'El torneo debe estar en borrador y con fechas futuras';
  end if;
  if v_t.min_players<v_t.paid_places then
    raise exception 'El mínimo de jugadores debe cubrir todos los puestos premiados';
  end if;
  if v_t.signup_mode='free' and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc or v_t.prize_sponsor_id is null) then
    raise exception 'Reserva el premio de Administración antes de abrir las inscripciones';
  end if;
  if v_t.signup_mode<>'free' and (v_t.funded_fc>0 or v_t.guaranteed_fc>0) then
    raise exception 'Guarda el torneo con el fondo de inscripciones antes de abrirlo';
  end if;
  if not exists(select 1 from public.dfc_z37_tournament_funds where tournament_id=v_t.id) then
    raise exception 'El torneo no tiene fondo configurado';
  end if;
  update public.dfc_z37_tournaments set state='open',visible=true,updated_at=now() where id=v_t.id;
  return v_t.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z405_admin_tournament_visibility(p_tournament uuid, p_visible boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.dfc_z37_tournaments%rowtype;
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 if p_visible is null then raise exception 'Visibilidad inválida';end if;
 select * into t from public.dfc_z37_tournaments where id=p_tournament and archived_at is null for update;
 if not found then raise exception 'Torneo no encontrado';end if;
 if t.state not in ('draft','open') or exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id) then
   raise exception 'Hay inscritos o el torneo ya está en curso. Usa el procedimiento de torneo, que conserva los fondos.';
 end if;
 if p_visible and (least(t.registration_closes_at,t.starts_at)<=clock_timestamp() or (t.signup_mode='free' and (t.guaranteed_fc<=0 or t.funded_fc<t.guaranteed_fc))) then
   raise exception 'Comprueba las fechas, la inscripción y la reserva del premio antes de habilitar.';
 end if;
 update public.dfc_z37_tournaments set visible=p_visible,state=case when not p_visible and t.state='open' then 'draft' else t.state end,updated_at=now() where id=t.id;
 return true;
end $function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_public_tournament_signups()
 RETURNS TABLE(id uuid, name text, description text, artwork_key text, starts_at timestamp with time zone, registration_closes_at timestamp with time zone, entry_fc numeric, entry_diamonds numeric, guaranteed_fc numeric, prize_funded boolean, diamond_initial bigint, diamond_pass_cost bigint, diamond_minimum bigint, rebuy_fc numeric, rebuy_diamonds bigint, paid_places smallint, state text, registered_count bigint, my_registered boolean, can_register boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select t.id,t.name,t.description,t.artwork_key,t.starts_at,t.registration_closes_at,
    t.entry_fc,t.entry_diamonds,t.guaranteed_fc,
    (t.guaranteed_fc > 0 and t.funded_fc >= t.guaranteed_fc),
    t.diamond_initial,t.diamond_pass_cost,t.diamond_minimum,t.rebuy_fc,t.rebuy_diamonds,t.paid_places,
    case when t.state='draft' then 'scheduled' else t.state end,
    (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.signup_cancelled_at is null),
    exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.user_id=auth.uid()),
    (t.visible and t.state='open' and now()<t.registration_closes_at and now()<t.starts_at
     and (t.signup_mode<>'free' or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))
  from public.dfc_z37_tournaments t
  where (t.archived_at is null or exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.user_id=auth.uid()
    )) and ((t.state='draft' and t.visible and t.starts_at>now())
     or t.state in ('open','locked','running','settlement_pending','settled')
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     )))
  order by t.starts_at,t.name
  limit 100
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z40_register_tournament_multi(p_tournament uuid, p_currency text, p_fc numeric, p_diamonds numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_t public.dfc_z37_tournaments%rowtype;
  v_signup public.dfc_z37_tournament_players%rowtype;
  v_currency text;
  v_amount numeric;
  v_fc numeric;
  v_diamonds numeric;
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
    return jsonb_build_object('status','already_registered','currency',v_signup.signup_currency,'amount',v_signup.signup_amount,'signup_both_diamonds',v_signup.signup_both_diamonds);
  end if;
  if not v_t.visible or v_t.state <> 'open'
     or clock_timestamp() >= least(v_t.registration_closes_at,v_t.starts_at) then
    raise exception 'La inscripción está cerrada';
  end if;

  v_currency := p_currency;
  if p_currency IS NULL OR NOT (p_currency=v_t.signup_mode OR (v_t.signup_mode='either' AND p_currency IN ('fc','diamonds'))) OR p_currency='either' THEN raise exception 'Elige una modalidad de inscripción autorizada'; END IF;
  v_fc:=case when v_currency in ('fc','both') then v_t.entry_fc else 0 end;
  v_diamonds:=case when v_currency in ('diamonds','both') then v_t.entry_diamonds else 0 end;
  if p_fc is distinct from v_fc or p_diamonds is distinct from v_diamonds then raise exception 'Cambió el importe. Vuelve a abrir Torneos'; end if;
  v_amount:=case when v_currency='diamonds' then v_diamonds else v_fc end;
  if v_currency='free' and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc) then
    raise exception 'El premio de Administración aún no está reservado';
  end if;

  v_ref := 'DFC_TOURNAMENT_SIGNUP:'||p_tournament::text||':'||v_user::text;
  if v_fc>0 then
    update public.rf_profiles set balance=balance-v_fc,updated_at=now()
      where id=v_user and balance>=v_fc returning balance into v_balance;
    if not found then raise exception 'Saldo Flash Coin insuficiente'; end if;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
      values(v_user,-v_fc,v_balance,'TORNEO_INSCRIPCION',v_ref);
  end if;
  if v_diamonds>0 then
    if not public.dfc_z9_diamond_transfer(v_user,null,v_diamonds,v_ref,'TORNEO_INSCRIPCION',true,
      jsonb_build_object('tournament_id',p_tournament)) then
      raise exception 'No se pudo confirmar el cargo de diamantes';
    end if;
  end if;

  insert into public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds)
    values(p_tournament,v_user,v_currency,v_amount,case when v_currency='both' then v_diamonds else 0 end);
  update public.dfc_z37_tournament_funds set
    fc_signup_gross=fc_signup_gross+v_fc,
    diamond_signup_gross=diamond_signup_gross+v_diamonds,
    updated_at=now()
    where tournament_id=p_tournament;
  if not found then raise exception 'Los fondos del torneo aún no están configurados'; end if;
  return jsonb_build_object('status','registered','currency',v_currency,'amount',v_amount,'signup_both_diamonds',case when v_currency='both' then v_diamonds else 0 end);
end
$function$;
REVOKE ALL ON FUNCTION public.dfc_z40_register_tournament_multi(uuid,text,numeric,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z40_register_tournament_multi(uuid,text,numeric,numeric) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION public.dfc_z39_register_tournament(p_tournament uuid,p_currency text,p_amount numeric) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $f$
SELECT public.dfc_z40_register_tournament_multi(p_tournament,p_currency,case when p_currency='fc' then p_amount else 0 end,case when p_currency='diamonds' then p_amount else 0 end)
$f$;

CREATE OR REPLACE FUNCTION dfc_private.refund_tournament_signup(p_tournament uuid, p_user uuid, p_currency text, p_amount numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_balance numeric;
  v_reference text := 'DFC_TOURNAMENT_SIGNUP:' || p_tournament || ':' || p_user || ':refund';
begin
  if p_currency = 'both' then
    perform dfc_private.refund_tournament_signup(p_tournament,p_user,'fc',p_amount);
    perform dfc_private.refund_tournament_signup(p_tournament,p_user,'diamonds',(select signup_both_diamonds from public.dfc_z37_tournament_players where tournament_id=p_tournament and user_id=p_user));
  elsif p_currency = 'fc' then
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

  if not p_cancel and v_count >= v_t.min_players and v_t.state = 'locked' then return 'locked'; end if;
  if not p_cancel and v_count >= v_t.min_players then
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

CREATE OR REPLACE FUNCTION dfc_private.refund_tournament_absent_entries(p_tournament uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
  v_player record;
  v_fc numeric := 0;
  v_diamonds numeric := 0;
begin
  -- The player confirmation RPC locks this same tournament before writing attendance.
  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found or v_t.state <> 'locked' then return 'unchanged'; end if;
  if clock_timestamp() < v_t.starts_at + make_interval(mins => v_t.entry_minutes) then return 'not_due'; end if;

  for v_player in
    select p.user_id, p.signup_currency, p.signup_amount, p.signup_both_diamonds from public.dfc_z37_tournament_players p
     where p.tournament_id = p_tournament and p.status = 'registered'
       and p.signup_cancelled_at is null
       and (p.entry_confirmed_at is null or exists(select 1 from public.rf_domino_seats s where s.user_id=p.user_id))
     order by p.user_id
  loop
    perform dfc_private.refund_tournament_signup(p_tournament, v_player.user_id, v_player.signup_currency, v_player.signup_amount);
    v_fc := v_fc + case when v_player.signup_currency IN ('fc','both') then v_player.signup_amount else 0 end;
    v_diamonds := v_diamonds + case when v_player.signup_currency = 'diamonds' then v_player.signup_amount when v_player.signup_currency='both' then v_player.signup_both_diamonds else 0 end;
    update public.dfc_z37_tournament_players set signup_cancelled_at=clock_timestamp()
     where tournament_id=p_tournament and user_id=v_player.user_id and signup_cancelled_at is null;
  end loop;

  update public.dfc_z37_tournament_funds set fc_signup_gross = fc_signup_gross - v_fc,
      diamond_signup_gross = diamond_signup_gross - v_diamonds, updated_at = now()
   where tournament_id = p_tournament
     and fc_signup_gross >= v_fc and diamond_signup_gross >= v_diamonds;
  if not found then raise exception 'Los fondos no concuerdan con las inscripciones ausentes del torneo %', p_tournament; end if;

  return 'refunded';
end
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z40_decline_tournament_entry(p_tournament uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); t public.dfc_z37_tournaments%rowtype; p public.dfc_z37_tournament_players%rowtype;
begin
 if uid is null then raise exception 'Inicia sesión' using errcode='42501'; end if;
 select * into t from public.dfc_z37_tournaments where id=p_tournament for update;
 if not found then raise exception 'Torneo no disponible'; end if;
 select * into p from public.dfc_z37_tournament_players where tournament_id=t.id and user_id=uid for update;
 if not found then raise exception 'No estás inscrito'; end if;
 if p.signup_cancelled_at is not null then return jsonb_build_object('status','cancelled'); end if;
 if t.state not in ('open','locked') or t.entry_closed_at is not null or p.status<>'registered'
 or clock_timestamp()<t.starts_at or clock_timestamp()>=t.starts_at+make_interval(mins=>t.entry_minutes) then
   raise exception 'El plazo para cancelar la entrada terminó';
 end if;
 perform dfc_private.refund_tournament_signup(t.id,uid,p.signup_currency,p.signup_amount);
 update public.dfc_z37_tournament_funds set
   fc_signup_gross=fc_signup_gross-case when p.signup_currency IN ('fc','both') then p.signup_amount else 0 end,
   diamond_signup_gross=diamond_signup_gross-case when p.signup_currency='diamonds' then p.signup_amount when p.signup_currency='both' then p.signup_both_diamonds else 0 end,
   updated_at=now()
 where tournament_id=t.id and fc_signup_gross>=case when p.signup_currency IN ('fc','both') then p.signup_amount else 0 end
 and diamond_signup_gross>=case when p.signup_currency='diamonds' then p.signup_amount when p.signup_currency='both' then p.signup_both_diamonds else 0 end;
 if not found then raise exception 'No se pudo conciliar el fondo de inscripción'; end if;
 update public.dfc_z37_tournament_players set signup_cancelled_at=clock_timestamp()
 where tournament_id=t.id and user_id=uid;
 return jsonb_build_object('status','cancelled');
end $function$;

CREATE OR REPLACE FUNCTION dfc_private.tournament_allocate_diamonds(p_total numeric,p_percentages jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $f$
SELECT coalesce(jsonb_agg(jsonb_build_object('position',p.position,'amount_diamonds',p.amount_fc/10) ORDER BY p.position),'[]'::jsonb)
FROM jsonb_to_recordset(dfc_private.tournament_allocate_prizes(p_total*10,p_percentages)) p(position integer,amount_fc numeric)
$f$;
REVOKE ALL ON FUNCTION dfc_private.tournament_allocate_diamonds(numeric,jsonb) FROM PUBLIC,anon,authenticated;

-- Each currency has its own payout schedule. Thresholds are gross distributable pools,
-- before signup commission, with the already-approved FC rebuy contribution.
CREATE TABLE dfc_private.tournament_payout_rules_z40(
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 currency text NOT NULL CHECK(currency IN ('fc','diamonds')),
 mode text NOT NULL CHECK(mode IN ('manual','automatic')),
 tiers jsonb NOT NULL CHECK(jsonb_typeof(tiers)='array'),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(tournament_id,currency)
);
CREATE TABLE dfc_private.tournament_payout_history_z40(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 currency text NOT NULL CHECK(currency IN ('fc','diamonds')),
 source text NOT NULL CHECK(source IN ('settings','effective','settlement')),
 rule jsonb NOT NULL, actor uuid, created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON dfc_private.tournament_payout_rules_z40,dfc_private.tournament_payout_history_z40 FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.tournament_payout_effective_z40(p_id uuid,p_currency text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS $f$
 SELECT jsonb_build_object('mode',coalesce(r.mode,'manual'),'threshold',coalesce((tier.value->>'threshold')::numeric,0),
 'admin_pct',coalesce((tier.value->>'admin_pct')::numeric,t.signup_admin_pct),
 'prize_pct',coalesce(tier.value->'prize_pct',t.prize_pct))
 FROM public.dfc_z37_tournaments t
 JOIN public.dfc_z37_tournament_funds f ON f.tournament_id=t.id
 LEFT JOIN dfc_private.tournament_payout_rules_z40 r ON r.tournament_id=t.id AND r.currency=p_currency
 LEFT JOIN LATERAL (
  SELECT value FROM jsonb_array_elements(r.tiers) value
  WHERE (value->>'threshold')::numeric<=CASE WHEN p_currency='fc' THEN f.fc_signup_gross+t.funded_fc+ceil(f.fc_rebuy_gross*t.rebuy_prize_pct)/100 ELSE f.diamond_signup_gross END
  ORDER BY (value->>'threshold')::numeric DESC LIMIT 1
 ) tier ON true
 WHERE t.id=p_id AND p_currency IN ('fc','diamonds')
$f$;
CREATE OR REPLACE FUNCTION dfc_private.tournament_record_effective_z40(p_id uuid,p_currency text)
RETURNS void LANGUAGE plpgsql SET search_path TO '' AS $f$
DECLARE v_rule jsonb; v_previous jsonb;
BEGIN
 v_rule:=dfc_private.tournament_payout_effective_z40(p_id,p_currency);
 SELECT rule INTO v_previous FROM dfc_private.tournament_payout_history_z40 WHERE tournament_id=p_id AND currency=p_currency AND source='effective' ORDER BY id DESC LIMIT 1;
 IF v_rule IS NOT NULL AND v_rule IS DISTINCT FROM v_previous THEN
   INSERT INTO dfc_private.tournament_payout_history_z40(tournament_id,currency,source,rule) VALUES(p_id,p_currency,'effective',v_rule);
 END IF;
END $f$;
CREATE OR REPLACE FUNCTION dfc_private.tournament_payout_funds_changed_z40()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $f$
BEGIN
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_payout_rules_z40 WHERE tournament_id=NEW.tournament_id) THEN
  PERFORM dfc_private.tournament_record_effective_z40(NEW.tournament_id,'fc');
  PERFORM dfc_private.tournament_record_effective_z40(NEW.tournament_id,'diamonds');
 END IF;
 RETURN NEW;
END $f$;
CREATE TRIGGER dfc_z40_payout_funds_changed AFTER UPDATE OF fc_signup_gross,diamond_signup_gross,fc_rebuy_gross ON public.dfc_z37_tournament_funds FOR EACH ROW EXECUTE FUNCTION dfc_private.tournament_payout_funds_changed_z40();
CREATE OR REPLACE FUNCTION public.dfc_z40_admin_payout_rules(p_tournament uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
BEGIN
 IF auth.uid() IS NULL OR NOT public.dfc_z37_is_admin() THEN RAISE EXCEPTION 'Acceso no autorizado' USING errcode='42501'; END IF;
 RETURN jsonb_build_object('fc',dfc_private.tournament_payout_effective_z40(p_tournament,'fc'),
  'diamonds',dfc_private.tournament_payout_effective_z40(p_tournament,'diamonds'),
  'rules',coalesce((SELECT jsonb_agg(to_jsonb(r)) FROM dfc_private.tournament_payout_rules_z40 r WHERE tournament_id=p_tournament),'[]'::jsonb),
  'history',coalesce((SELECT jsonb_agg(to_jsonb(h) ORDER BY h.id DESC) FROM (SELECT * FROM dfc_private.tournament_payout_history_z40 WHERE tournament_id=p_tournament ORDER BY id DESC LIMIT 30) h),'[]'::jsonb));
END $f$;
CREATE OR REPLACE FUNCTION public.dfc_z40_admin_set_payout_rules(p_tournament uuid,p_currency text,p_mode text,p_tiers jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE t public.dfc_z37_tournaments%rowtype; tier jsonb; v_threshold numeric; v_admin numeric; v_total numeric; v_pct numeric;
BEGIN
 IF auth.uid() IS NULL OR NOT public.dfc_z37_is_admin() THEN RAISE EXCEPTION 'Acceso no autorizado' USING errcode='42501'; END IF;
 SELECT * INTO t FROM public.dfc_z37_tournaments WHERE id=p_tournament AND archived_at IS NULL FOR UPDATE;
 IF NOT FOUND OR t.state NOT IN ('draft','open','locked','running') THEN RAISE EXCEPTION 'El reparto definitivo no se puede modificar'; END IF;
 IF p_currency IS NULL OR p_currency NOT IN ('fc','diamonds') OR p_mode IS NULL OR p_mode NOT IN ('manual','automatic') OR jsonb_typeof(p_tiers) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Regla inválida'; END IF;
 IF jsonb_array_length(p_tiers) NOT BETWEEN 1 AND 20 OR (p_mode='manual' AND jsonb_array_length(p_tiers)<>1) THEN RAISE EXCEPTION 'Indica de uno a veinte escalones'; END IF;
 FOR tier IN SELECT value FROM jsonb_array_elements(p_tiers) LOOP
  v_threshold:=(tier->>'threshold')::numeric; v_admin:=(tier->>'admin_pct')::numeric;
  IF v_threshold IS NULL OR v_threshold NOT BETWEEN 0 AND 1000000000000 OR round(v_threshold,3)<>v_threshold OR v_admin IS NULL OR v_admin NOT BETWEEN 0 AND 100 OR round(v_admin,3)<>v_admin OR (t.signup_mode='free' AND v_admin<>0) OR jsonb_typeof(tier->'prize_pct') IS DISTINCT FROM 'array' OR jsonb_array_length(tier->'prize_pct')<>t.paid_places THEN RAISE EXCEPTION 'Escalón o porcentajes inválidos'; END IF;
  v_total:=v_admin;
  FOR v_pct IN SELECT value::numeric FROM jsonb_array_elements_text(tier->'prize_pct') LOOP
   IF v_pct IS NULL OR v_pct NOT BETWEEN 0.001 AND 100 OR round(v_pct,3)<>v_pct THEN RAISE EXCEPTION 'Porcentaje de puesto inválido'; END IF;
   v_total:=v_total+v_pct;
  END LOOP;
  IF v_total<>100 THEN RAISE EXCEPTION 'Premios y Administración deben sumar exactamente 100%%'; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(p_tiers) v WHERE (v->>'threshold')::numeric=0) OR (SELECT count(DISTINCT (v->>'threshold')::numeric) FROM jsonb_array_elements(p_tiers) v)<>jsonb_array_length(p_tiers) THEN RAISE EXCEPTION 'Incluye un escalón desde cero, sin duplicar montos'; END IF;
 INSERT INTO dfc_private.tournament_payout_rules_z40(tournament_id,currency,mode,tiers) VALUES(p_tournament,p_currency,p_mode,p_tiers)
 ON CONFLICT(tournament_id,currency) DO UPDATE SET mode=excluded.mode,tiers=excluded.tiers,updated_at=clock_timestamp();
 INSERT INTO dfc_private.tournament_payout_history_z40(tournament_id,currency,source,rule,actor) VALUES(p_tournament,p_currency,'settings',jsonb_build_object('mode',p_mode,'tiers',p_tiers),auth.uid());
 PERFORM dfc_private.tournament_record_effective_z40(p_tournament,p_currency);
 RETURN dfc_private.tournament_payout_effective_z40(p_tournament,p_currency);
END $f$;
REVOKE ALL ON FUNCTION dfc_private.tournament_payout_effective_z40(uuid,text),dfc_private.tournament_record_effective_z40(uuid,text),dfc_private.tournament_payout_funds_changed_z40() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_z40_admin_payout_rules(uuid),public.dfc_z40_admin_set_payout_rules(uuid,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z40_admin_payout_rules(uuid),public.dfc_z40_admin_set_payout_rules(uuid,text,text,jsonb) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION dfc_private.tournament_prize_budget(p_id uuid)
 RETURNS TABLE(signup_fc numeric, sponsor_fc numeric, signup_admin_fc numeric, rebuy_fc numeric, rebuy_pct numeric, base_fc numeric, bonus_fc numeric, admin_fc numeric)
 LANGUAGE sql STABLE SET search_path TO '' AS $f$
 SELECT f.fc_signup_gross,t.funded_fc,parts.commission,coalesce(f.fc_rebuy_gross,0),t.rebuy_prize_pct,
  f.fc_signup_gross+t.funded_fc-least(parts.commission,f.fc_signup_gross+t.funded_fc),
  parts.gross_bonus-greatest(parts.commission-f.fc_signup_gross-t.funded_fc,0),
  parts.commission+f.fc_rebuy_gross-parts.gross_bonus
 FROM public.dfc_z37_tournaments t JOIN public.dfc_z37_tournament_funds f ON f.tournament_id=t.id
 CROSS JOIN LATERAL (SELECT ceil(f.fc_rebuy_gross*t.rebuy_prize_pct)/100 AS gross_bonus) b
 CROSS JOIN LATERAL (SELECT b.gross_bonus,
  CASE WHEN EXISTS(SELECT 1 FROM dfc_private.tournament_payout_rules_z40 r WHERE r.tournament_id=t.id AND r.currency='fc')
  THEN round((f.fc_signup_gross+t.funded_fc+b.gross_bonus)*(dfc_private.tournament_payout_effective_z40(t.id,'fc')->>'admin_pct')::numeric/100,2)
  ELSE round(f.fc_signup_gross*t.signup_admin_pct/100,2) END AS commission) parts
 WHERE t.id=p_id
$f$;
CREATE OR REPLACE FUNCTION dfc_private.settle_tournament_prizes(p_tournament uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_funds public.dfc_z37_tournament_funds%rowtype;
  v_base numeric;
  v_bonus numeric;
  v_admin numeric;
  v_prize record;
  v_card uuid;
  v_dadmin numeric;
  v_dbase numeric;
  v_dremaining numeric;
  v_part numeric;
  v_chunk int;
  v_vault numeric;
  v_sum_fc numeric;
  v_sum_d numeric;
begin
  select * into strict v_event from public.dfc_z37_tournaments where id=p_tournament for update;
  if v_event.state='settled' then return; end if;
  if v_event.state<>'settlement_pending' then raise exception 'El torneo todavía no tiene puestos definitivos'; end if;
  select * into strict v_funds from public.dfc_z37_tournament_funds where tournament_id=p_tournament for update;
  select coalesce(sum(case when signup_currency in ('fc','both') then signup_amount else 0 end),0),
    coalesce(sum(case when signup_currency='diamonds' then signup_amount when signup_currency='both' then signup_both_diamonds else 0 end),0)
    into v_sum_fc,v_sum_d from public.dfc_z37_tournament_players
    where tournament_id=p_tournament and signup_cancelled_at is null;
  if v_sum_fc<>v_funds.fc_signup_gross or v_sum_d<>v_funds.diamond_signup_gross then
    raise exception 'Los recibos de inscripción no coinciden con los fondos';
  end if;
  v_dadmin:=round(v_funds.diamond_signup_gross*(dfc_private.tournament_payout_effective_z40(p_tournament,'diamonds')->>'admin_pct')::numeric/100,3);
  v_dbase:=v_funds.diamond_signup_gross-v_dadmin;
  if (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_tournament
    and final_position between 1 and v_event.paid_places)<>v_event.paid_places then
    raise exception 'Faltan puestos premiados por confirmar';
  end if;
  if v_event.signup_mode='free' then
    if v_event.funded_fc<=0 or v_event.funded_fc<>v_event.guaranteed_fc or v_event.prize_sponsor_id is null
      or v_funds.fc_signup_gross<>0 or v_funds.diamond_signup_gross<>0 or v_event.signup_admin_pct<>0 then
      raise exception 'La reserva de Administración no coincide con el premio';
    end if;

  else
    if v_event.funded_fc<>0 or (v_funds.fc_signup_gross<=0 and v_funds.diamond_signup_gross<=0) then
      raise exception 'El fondo de inscripciones está incompleto';
    end if;

  end if;
  select base_fc,bonus_fc,admin_fc into strict v_base,v_bonus,v_admin
    from dfc_private.tournament_prize_budget(p_tournament);

  for v_prize in
    select p.user_id,p.final_position,base.amount_fc+bonus.amount_fc as total, diamond.amount_diamonds
    from public.dfc_z37_tournament_players p
    join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(v_base,dfc_private.tournament_payout_effective_z40(p_tournament,'fc')->'prize_pct'))
      as base(position integer,amount_fc numeric) on base.position=p.final_position
    join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(v_bonus,dfc_private.tournament_payout_effective_z40(p_tournament,'fc')->'prize_pct'))
      as bonus(position integer,amount_fc numeric) on bonus.position=p.final_position
    join jsonb_to_recordset(dfc_private.tournament_allocate_diamonds(v_dbase,dfc_private.tournament_payout_effective_z40(p_tournament,'diamonds')->'prize_pct'))
      as diamond(position integer,amount_diamonds numeric) on diamond.position=p.final_position
    where p.tournament_id=p_tournament and p.final_position between 1 and v_event.paid_places
    order by p.final_position
  loop
    v_card:=null;
    if v_prize.total>0 then
      v_card:=md5('DFC-Z39-TORNEO-PREMIO:'||p_tournament||':'||v_prize.final_position)::uuid;
      insert into public.dfc_z31_gift_cards(id,tournament_id,recipient_id,amount,origin_name,origin_detail,expires_at)
      values(v_card,p_tournament,v_prize.user_id,v_prize.total,v_event.name,
        'Premio de torneo · Puesto '||v_prize.final_position||'.º',now()+make_interval(days=>v_event.card_expiry_days));
      insert into public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,fc_delta,metadata)
      values(p_tournament,v_prize.user_id,v_card,'prize_card',v_prize.total,jsonb_build_object('position',v_prize.final_position));
    end if;
    v_dremaining:=v_prize.amount_diamonds;
    v_chunk:=0;
    while v_dremaining>0 loop
      v_part:=least(v_dremaining,1000000); v_chunk:=v_chunk+1;
      if not public.dfc_z9_diamond_transfer(null,v_prize.user_id,v_part,
        'DFC-TORNEO-DIAMANTES:'||p_tournament||':'||v_prize.final_position||':'||v_chunk,
        'TORNEO_PREMIO_DIAMANTES',false,jsonb_build_object('tournament_id',p_tournament,'position',v_prize.final_position)) then
        raise exception 'Premio de diamantes duplicado';
      end if;
      v_dremaining:=v_dremaining-v_part;
    end loop;
    insert into public.dfc_z37_tournament_prizes(tournament_id,position,user_id,fc_amount,diamond_amount,card_reference,settlement_status,issued_at)
    values(p_tournament,v_prize.final_position,v_prize.user_id,v_prize.total,v_prize.amount_diamonds,v_card::text,'settled',now());
  end loop;

  if (select count(*) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_event.paid_places
     or (select sum(fc_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_base+v_bonus or (select sum(diamond_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_dbase then
    raise exception 'La suma de los cofres no coincide con el fondo del torneo';
  end if;
  if v_admin>0 then
    perform public.rf_domino_credit_admin_v11(v_admin,'TORNEO_COMISION','DFC-Z39-TORNEO:'||p_tournament,null);
    insert into public.dfc_z37_financial_events(tournament_id,external_request_id,event_type,fc_delta,metadata)
    values(p_tournament,md5('DFC-Z39-TORNEO-ADMIN:'||p_tournament)::uuid,'admin_share',v_admin,
      jsonb_build_object('signup_fc',v_funds.fc_signup_gross,'rebuy_fc',v_funds.fc_rebuy_gross));
  end if;
  if v_dadmin>0 then
    update public.dfc_z15_admin_diamond_vault set balance=balance+v_dadmin,updated_at=clock_timestamp() where id=1 returning balance into v_vault;
    if not found then raise exception 'Cartera administrativa de diamantes no disponible'; end if;
    insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type) values('DFC-TORNEO-ADMIN-DIAMANTES:'||p_tournament,v_dadmin,v_vault,'TORNEO_COMISION_DIAMANTES');
  end if;
  update public.dfc_z37_tournament_funds set fc_admin_share=v_admin,fc_prize_share=v_base+v_bonus,diamond_admin_share=v_dadmin,diamond_prize_share=v_dbase,
    updated_at=now() where tournament_id=p_tournament;
  INSERT INTO dfc_private.tournament_payout_history_z40(tournament_id,currency,source,rule) SELECT p_tournament,c,'settlement',dfc_private.tournament_payout_effective_z40(p_tournament,c) FROM (VALUES ('fc'),('diamonds')) x(c);
  update public.dfc_z37_tournaments set state='settled',updated_at=now() where id=p_tournament;
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.tournament_prize_snapshot(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'total_fc',b.base_fc+b.bonus_fc,
    'payout_fc',dfc_private.tournament_payout_effective_z40(t.id,'fc'),
    'payout_diamonds',dfc_private.tournament_payout_effective_z40(t.id,'diamonds'),
    'signup_fc',b.signup_fc,
    'signup_diamonds',f.diamond_signup_gross,
    'signup_admin_diamonds',round(f.diamond_signup_gross*(dfc_private.tournament_payout_effective_z40(t.id,'diamonds')->>'admin_pct')::numeric/100,3),
    'total_diamonds',f.diamond_signup_gross-round(f.diamond_signup_gross*(dfc_private.tournament_payout_effective_z40(t.id,'diamonds')->>'admin_pct')::numeric/100,3),
    'signup_admin_fc',b.signup_admin_fc,
    'sponsor_fc',b.sponsor_fc,
    'rebuy_bonus_fc',b.bonus_fc,
    'rebuy_pct',b.rebuy_pct,
    'registered_count',(select count(*) from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.signup_cancelled_at is null),
    'settled',t.state='settled',
    'positions',coalesce((
      select jsonb_agg(jsonb_build_object('position',x.position,'amount_fc',x.amount_fc,'amount_diamonds',x.amount_diamonds) order by x.position)
      from (
        select p.position,p.fc_amount as amount_fc,p.diamond_amount as amount_diamonds from public.dfc_z37_tournament_prizes p
        where t.state='settled' and p.tournament_id=t.id
        union all
        select base.position,base.amount_fc+bonus.amount_fc,diamond.amount_diamonds
        from jsonb_to_recordset(dfc_private.tournament_allocate_prizes(b.base_fc,dfc_private.tournament_payout_effective_z40(t.id,'fc')->'prize_pct')) as base(position int,amount_fc numeric)
        join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(b.bonus_fc,dfc_private.tournament_payout_effective_z40(t.id,'fc')->'prize_pct')) as bonus(position int,amount_fc numeric)
          using(position)
        join jsonb_to_recordset(dfc_private.tournament_allocate_diamonds(f.diamond_signup_gross-round(f.diamond_signup_gross*(dfc_private.tournament_payout_effective_z40(t.id,'diamonds')->>'admin_pct')::numeric/100,3),dfc_private.tournament_payout_effective_z40(t.id,'diamonds')->'prize_pct')) as diamond(position int,amount_diamonds numeric) using(position)
        where t.state<>'settled'
      ) x),'[]'::jsonb)
  )
  from public.dfc_z37_tournaments t join public.dfc_z37_tournament_funds f on f.tournament_id=t.id cross join lateral dfc_private.tournament_prize_budget(t.id) b
  where t.id=p_id and t.state<>'cancelled'
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_entry_catalog()
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select to_jsonb(s) || jsonb_build_object(
    'signup_mode',t.signup_mode,
    'my_signup_currency',p.signup_currency,
    'my_signup_amount',p.signup_amount,
    'my_signup_both_diamonds',p.signup_both_diamonds,
    'my_prize_diamonds',(select award.diamond_amount from public.dfc_z37_tournament_prizes award where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_minutes', t.entry_minutes,
    'archived_at', t.archived_at,
    'max_negative_diamonds', t.max_negative_diamonds,
    'rebuy_max', t.rebuy_max,
    'entry_deadline', t.starts_at + make_interval(mins => t.entry_minutes),
    'entry_closed_at', t.entry_closed_at,
    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_eliminated_at', p.eliminated_at,
    'final_position', p.final_position,
    'my_prize_fc', (select award.fc_amount from public.dfc_z37_tournament_prizes award
      where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_missed', p.signup_cancelled_at is not null and t.state <> 'cancelled',
    'entry_declined', p.signup_cancelled_at is not null and p.signup_cancelled_at < t.starts_at + make_interval(mins => t.entry_minutes) and t.state <> 'cancelled',
    'entry_table_no', seat.table_no,
    'entry_engine_table_id', live.table_id,
    'entry_other_table', t.state = 'locked' and t.entry_closed_at is not null
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
      and exists (select 1 from public.rf_domino_seats old_seat where old_seat.user_id = p.user_id),
    'prize_pool', dfc_private.tournament_prize_snapshot(t.id),
    'rebuy_prizes', dfc_private.tournament_allocate_prizes(budget.bonus_fc,dfc_private.tournament_payout_effective_z40(t.id,'fc')->'prize_pct'),
    'rebuy_prizes_total_fc', budget.bonus_fc,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join lateral dfc_private.tournament_prize_budget(t.id) budget on true
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z39_tournament_tables seat on seat.tournament_id = p.tournament_id
    and seat.id = p.seat_table_id and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  left join public.rf_domino_seats live on t.state = 'running'
    and live.table_id = seat.engine_table_id and live.user_id = p.user_id and live.state = 'active'
  order by t.starts_at, t.name
$function$;

CREATE OR REPLACE FUNCTION public.rf_domino_get_state_v160(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_hand public.rf_domino_hands;
  v_mytiles jsonb:='[]'::jsonb;
  v_cfg jsonb;
  v_seats jsonb;
  v_handj jsonb;
  v_lastj jsonb;
  v_movej jsonb;
  v_final_result jsonb;
begin
  select jsonb_build_object('state',event.state,'place',p.final_position,'amount_fc',prize.fc_amount,'amount_diamonds',prize.diamond_amount)
    into v_final_result
  from public.dfc_z39_tournament_tables t
  join public.dfc_z37_tournaments event on event.id=t.tournament_id
  join public.dfc_z37_tournament_players p on p.tournament_id=event.id and p.user_id=v_uid
  left join public.dfc_z37_tournament_prizes prize on prize.tournament_id=event.id and prize.user_id=v_uid
  where t.engine_table_id=p_table_id and event.state in ('settlement_pending','settled')
    and p.seat_table_id=t.id and p.final_position is not null and p.status<>'eliminated';
  if v_final_result is not null then
    return jsonb_build_object('me',v_uid,'seats','[]'::jsonb,'tournament_result',v_final_result);
  end if;
  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where t.engine_table_id=p_table_id and p.user_id=v_uid and p.status='eliminated'
  ) then
    return jsonb_build_object('me',v_uid,'seats','[]'::jsonb,'tournament_eliminated',true);
  end if;
  if not exists(
    select 1
    from public.rf_domino_seats ds
    where ds.table_id=p_table_id
      and ds.user_id=v_uid
      and ds.state='active'
  ) and not public.rf_is_leader(v_uid) then
    raise exception 'No perteneces a esta mesa';
  end if;

  select row_to_json(dc)::jsonb
  into v_cfg
  from public.rf_domino_tables dt
  join public.rf_domino_configs dc on dc.id=dt.config_id
  where dt.id=p_table_id;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'user_id',ds.user_id,
        'seat_no',ds.seat_no,
        'table_balance',ds.table_balance,
        'state',ds.state,
        'is_ready',ds.is_ready,
        'auto_mode',case when ds.user_id=v_uid then exists (
          select 1 from public.dfc_z11_seat_control a
          where a.user_id=ds.user_id and a.table_id=ds.table_id and a.auto_mode
        ) end,
        'public_id',rp.public_id,
        'name',trim(rp.first_name||' '||rp.last_name),
        'avatar_url',rp.avatar_url,
        'tile_count',coalesce((
          select jsonb_array_length(dhp.tiles)
          from public.rf_domino_hands dhh
          join public.rf_domino_hand_players dhp
            on dhp.hand_id=dhh.id
          where dhh.table_id=p_table_id
            and dhh.status in ('shuffling','playing')
            and dhp.user_id=ds.user_id
          order by dhh.id desc
          limit 1
        ),0)
      )
      order by ds.seat_no
    ),
    '[]'::jsonb
  )
  into v_seats
  from public.rf_domino_seats ds
  join public.rf_profiles rp on rp.id=ds.user_id
  where ds.table_id=p_table_id
    and ds.state='active';

  select dh.*
  into v_hand
  from public.rf_domino_hands dh
  where dh.table_id=p_table_id
    and dh.status in ('shuffling','playing')
  order by dh.id desc
  limit 1;

  if found then
    select dhp.tiles
    into v_mytiles
    from public.rf_domino_hand_players dhp
    where dhp.hand_id=v_hand.id
      and dhp.user_id=v_uid;

    v_handj:=jsonb_build_object(
      'id',v_hand.id,
      'status',v_hand.status,
      'board',v_hand.board,
      'open_left',v_hand.open_left,
      'open_right',v_hand.open_right,
      'turn_user_id',v_hand.turn_user_id,
      'last_play_user_id',v_hand.last_play_user_id,
      'turn_deadline',v_hand.turn_deadline,
      'play_starts_at',v_hand.play_starts_at,
      'pot',v_hand.pot,
      'commission',v_hand.commission,
      'player_count',(
        select count(*)
        from public.rf_domino_hand_players hp
        where hp.hand_id=v_hand.id
      ),
      'me_in_hand',exists(
        select 1
        from public.rf_domino_hand_players hp
        where hp.hand_id=v_hand.id
          and hp.user_id=v_uid
      ),
      'my_tiles',coalesce(v_mytiles,'[]'::jsonb)
    );

    select jsonb_build_object(
      'id',dm.id,
      'user_id',dm.user_id,
      'action',dm.action,
      'tile',dm.tile,
      'amount',dm.amount,
      'recipient_user_id',case when upper(dm.action) in ('PASS','AUTO_PASS') and coalesce(dm.amount,0)>0 then v_hand.last_play_user_id else null end,
      'side',dm.side,
      'created_at',dm.created_at
    )
    into v_movej
    from public.rf_domino_moves dm
    where dm.hand_id=v_hand.id
    order by dm.id desc
    limit 1;
  else
    v_handj:=null;

    select jsonb_build_object(
      'id',dm.id,
      'user_id',dm.user_id,
      'action',dm.action,
      'tile',dm.tile,
      'amount',dm.amount,
      'recipient_user_id',case when upper(dm.action) in ('PASS','AUTO_PASS') and coalesce(dm.amount,0)>0 then dhm.last_play_user_id else null end,
      'side',dm.side,
      'created_at',dm.created_at
    )
    into v_movej
    from public.rf_domino_moves dm
    join public.rf_domino_hands dhm
      on dhm.id=dm.hand_id
    where dhm.table_id=p_table_id
    order by dm.id desc
    limit 1;
  end if;

  select jsonb_build_object(
    'id',dh.id,
    'winner_user_id',dh.winner_user_id,
    'winner_reason',dh.winner_reason,
    'pot',dh.pot,
    'commission',dh.commission,
    'player_count',(
      select count(*)
      from public.rf_domino_hand_players hp
      where hp.hand_id=dh.id
    ),
    'settled_at',dh.settled_at
  )
  into v_lastj
  from public.rf_domino_hands dh
  where dh.table_id=p_table_id
    and dh.status='settled'
  order by dh.id desc
  limit 1;

  return jsonb_build_object(
    'config',v_cfg,
    'tournament', (
      select jsonb_build_object('id',event.id,'name',event.name,'table_no',t.table_no,
        'diamonds',p.diamonds_remaining,'rebuy_fc',event.rebuy_fc,'rebuy_diamonds',event.rebuy_diamonds,
        'rebuys_used',p.rebuys_used,'rebuys_left',greatest(0,event.rebuy_max-p.rebuys_used),
        'rebuy_deadline',p.rebuy_deadline,'player_status',p.status,
        'is_tiebreak',exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id and f.hand_id=v_hand.id),
        'current_hand_fee',(select amount from dfc_private.tournament_hand_fees where hand_id=v_hand.id and settled_at is null),
        'previous_hand_fee',(select amount from dfc_private.tournament_hand_fees where hand_id=(v_lastj->>'id')::bigint),
        'next_hand_fee',case when not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id)
          then dfc_private.tournament_next_hand_fee(p_table_id) end,
        'can_rebuy',event.state='running' and event.rebuy_diamonds>0 and
          not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id) and
          (p.status='playing' or (p.status='rebuy_window' and p.rebuy_deadline>now())))
      from public.dfc_z39_tournament_tables t
      join public.dfc_z37_tournaments event on event.id = t.tournament_id
      join public.dfc_z37_tournament_players p on p.tournament_id = t.tournament_id
        and p.seat_table_id = t.id and p.user_id = v_uid
      where t.engine_table_id = p_table_id
    ),
    'seats',v_seats,
    'hand',v_handj,
    'last_move',v_movej,
    'last_result',v_lastj,
    'me',v_uid
  );
end
$function$;
