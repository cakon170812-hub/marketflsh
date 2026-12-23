-- REVIEW ONLY. Current RPC with additional rebuy eligibility checks; requires engine to open rebuy_window only at the correct boundary, and the separate administrative final-lock warning flow.
BEGIN;
CREATE OR REPLACE FUNCTION public.dfc_z39_buy_tournament_rebuy(p_tournament uuid, p_packs integer, p_request uuid, p_expected_used integer, p_unit_fc numeric, p_unit_diamonds bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_t public.dfc_z37_tournaments%rowtype;
  v_p public.dfc_z37_tournament_players%rowtype;
  v_prior public.dfc_z37_financial_events%rowtype;
  v_total numeric;
  v_diamonds bigint;
  v_wallet_balance numeric;
  v_next_fee bigint;
  v_receipt jsonb;
begin
  if v_user is null then
    raise exception 'Inicia sesión para recomprar' using errcode = '42501';
  end if;
  if p_request is null or p_packs is null or p_packs not between 1 and 2
     or p_expected_used is null or p_expected_used not between 0 and 2 then
    raise exception 'Elige uno o dos paquetes disponibles';
  end if;

  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found then raise exception 'El torneo no está disponible'; end if;
  select * into v_p from public.dfc_z37_tournament_players
  where tournament_id = p_tournament and user_id = v_user for update;
  if not found or v_p.entry_confirmed_at is null or v_p.signup_cancelled_at is not null then
    raise exception 'La recompra está disponible para participantes confirmados' using errcode = '42501';
  end if;

  -- A repeated request returns its receipt even after the tournament closes.
  select * into v_prior from public.dfc_z37_financial_events where external_request_id = p_request;
  if found then
    if v_prior.tournament_id is distinct from p_tournament or v_prior.user_id is distinct from v_user
       or v_prior.event_type <> 'rebuy' or v_prior.metadata->>'packs' is distinct from p_packs::text
       or v_prior.metadata->>'previous_used' is distinct from p_expected_used::text
       or (v_prior.metadata->>'unit_fc')::numeric is distinct from p_unit_fc
       or (v_prior.metadata->>'unit_diamonds')::bigint is distinct from p_unit_diamonds then
      raise exception 'La referencia de recompra ya está en uso';
    end if;
    return v_prior.metadata->'receipt';
  end if;

  if v_t.state <> 'running' or v_p.status <> 'rebuy_window'
     or exists(select 1 from dfc_private.tournament_finals where tournament_id=v_t.id)
     or (v_p.status = 'rebuy_window' and coalesce(v_p.rebuy_deadline, '-infinity'::timestamptz) <= clock_timestamp()) then
    raise exception 'La recompra ya no está disponible' using errcode = 'DF011';
  end if;
  if not exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.rf_domino_seats s on s.table_id = t.engine_table_id and s.user_id = v_user
      and s.state = 'active'
    where t.tournament_id = p_tournament and t.id = v_p.seat_table_id
  ) then raise exception 'Vuelve a tu mesa para recomprar' using errcode = 'DF011'; end if;
  if v_p.rebuys_used <> p_expected_used or v_p.rebuys_used + p_packs > v_t.rebuy_max then
    raise exception 'Cambió tu cupo de recompras. Revisa los paquetes disponibles' using errcode = 'DF011';
  end if;
  if v_t.rebuy_diamonds <= 0 or v_t.rebuy_fc is distinct from p_unit_fc
     or v_t.rebuy_diamonds is distinct from p_unit_diamonds then
    raise exception 'Cambió el precio o el contenido del paquete' using errcode = 'DF011';
  end if;

  select coalesce(dfc_private.tournament_next_hand_fee(t.engine_table_id),0) into v_next_fee from public.dfc_z39_tournament_tables t where t.id=v_p.seat_table_id and t.tournament_id=p_tournament;
  v_next_fee:=coalesce(v_next_fee,0);
  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.rf_domino_hands h on h.table_id=t.engine_table_id
    where t.tournament_id=p_tournament and t.id=v_p.seat_table_id and h.status in ('playing','shuffling')
  ) then raise exception 'Espera a que finalice la mano' using errcode='DF011'; end if;
  if not dfc_private.tournament_balance_too_low(v_p.diamonds_remaining,v_t.diamond_minimum)
     and v_p.diamonds_remaining::numeric-v_next_fee>=0 then
    raise exception 'El saldo actual permite jugar otra mano' using errcode='DF011';
  end if;
  if exists(select 1 from dfc_private.tournament_bot_instances_candidate i
    where i.tournament_id=p_tournament and i.user_id=v_user) then
    raise exception 'Los bots recompran únicamente mediante la cartera autorizada' using errcode='42501';
  end if;
  v_total := v_t.rebuy_fc * p_packs;
  v_diamonds := v_t.rebuy_diamonds * p_packs;
  if v_total > 0 then
    update public.rf_profiles set balance = balance - v_total, updated_at = now()
    where id = v_user and balance >= v_total returning balance into v_wallet_balance;
    if not found then raise exception 'Saldo Flash Coin insuficiente'; end if;

    insert into public.rf_wallet_ledger(user_id, delta, balance_after, movement_type, reference)
    values (v_user, -v_total, v_wallet_balance, 'TORNEO_RECOMPRA',
      'DFC_TOURNAMENT_REBUY:' || p_request);
  end if;

  update public.dfc_z37_tournament_players
     set rebuys_used = rebuys_used + p_packs, diamonds_remaining = diamonds_remaining + v_diamonds,
         status = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           and diamonds_remaining::numeric+v_diamonds-v_next_fee>=0
           then 'playing' else status end,
         rebuy_deadline = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           and diamonds_remaining::numeric+v_diamonds-v_next_fee>=0
           then null else rebuy_deadline end
   where tournament_id = p_tournament and user_id = v_user
   returning * into strict v_p;
  update public.dfc_z37_tournament_funds
     set fc_rebuy_gross = fc_rebuy_gross + v_total, diamond_issued_total = diamond_issued_total + v_diamonds,
         updated_at = now()
   where tournament_id = p_tournament;
  if not found then raise exception 'Faltan los fondos del torneo'; end if;

  v_receipt := jsonb_build_object(
    'packs', p_packs, 'charged_fc', v_total, 'diamonds_added', v_diamonds,
    'diamonds', v_p.diamonds_remaining, 'used', v_p.rebuys_used,
    'left', v_t.rebuy_max - v_p.rebuys_used
  );
  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, fc_delta, diamond_delta, metadata
  ) values (
    p_tournament, v_user, p_request, 'rebuy', -v_total, v_diamonds,
    jsonb_build_object('packs',p_packs,'previous_used',p_expected_used,
      'unit_fc',v_t.rebuy_fc,'unit_diamonds',v_t.rebuy_diamonds,'receipt',v_receipt)
  );
  return v_receipt;
end;
$function$
;
COMMIT;
