-- BORRADOR DE REVISIÓN. NO EJECUTAR EN PRODUCCIÓN.
-- Base: z40_tournament_elimination_level.sql y z40_tournament_engine_continuity.sql.
-- Comparar pg_get_functiondef, privilegios, dependencias, límites y bloqueo antes de migrar.
-- Conservar reglas y recibos actuales; no modifica precios, premios ni versión.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.finish_tournament_table_round(p_table bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_table public.dfc_z39_tournament_tables%rowtype;
  v_event public.dfc_z37_tournaments%rowtype;
  v_hand bigint;
  v_settled_at timestamptz;
  v_now timestamptz;
  v_player record;
  v_next_order bigint;
  v_reason text;
  v_waiting boolean := false;
  v_next_fee numeric;
begin
  select * into v_table from public.dfc_z39_tournament_tables where engine_table_id = p_table;
  if not found then return false; end if;
  if exists(select 1 from dfc_private.tournament_finals where tournament_id=v_table.tournament_id) then return true; end if;

  if not pg_try_advisory_xact_lock(1241000000::bigint + p_table)
     or not pg_try_advisory_xact_lock(1242900000::bigint + p_table) then
    raise lock_not_available;
  end if;
  if exists (select 1 from public.rf_domino_hands where table_id = p_table and status in ('shuffling', 'playing')) then
    return false;
  end if;

  select id, settled_at into v_hand, v_settled_at from public.rf_domino_hands
   where table_id = p_table and status = 'settled' order by id desc limit 1;


  select * into v_event from public.dfc_z37_tournaments
   where id = v_table.tournament_id and state = 'running' for update skip locked;
  if not found then
    raise lock_not_available;
  end if;
  v_now := clock_timestamp();
  if v_hand is not null and (v_settled_at is null or v_now < v_settled_at + interval '10 seconds') then return true; end if;

  v_next_fee := dfc_private.tournament_next_hand_fee(p_table);
  if v_next_fee is null then raise exception 'No se pudo determinar la próxima cuota'; end if;

  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and (p.status='rebuy_window' or not coalesce(s.state='active',false)
        or (hp.user_id is not null and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-v_next_fee < -v_event.max_negative_diamonds))
    order by p.diamonds_remaining,hp.seat_no
    for update of p
  loop
    -- Reevaluate both conditions, even if the participant was not in the last hand.
    if v_player.status='rebuy_window' and v_player.has_active_seat
       and not dfc_private.tournament_balance_too_low(v_player.diamonds_remaining,v_event.diamond_minimum)
       and v_player.diamonds_remaining::numeric-v_next_fee >= -v_event.max_negative_diamonds then
      update public.dfc_z37_tournament_players set status='playing',rebuy_deadline=null
       where tournament_id=v_event.id and user_id=v_player.user_id;
      continue;
    end if;
    if v_player.has_active_seat and v_player.rebuys_used < v_event.rebuy_max and v_event.rebuy_diamonds > 0 then
      if v_player.status = 'playing' then
        update public.dfc_z37_tournament_players set status='rebuy_window',rebuy_deadline=v_now + interval '30 seconds'
         where tournament_id=v_event.id and user_id=v_player.user_id;
        v_waiting := true;
        continue;
      elsif v_player.rebuy_deadline > v_now then
        v_waiting := true;
        continue;
      end if;
    end if;

    v_reason := case
      when not v_player.has_active_seat then 'seat_released'
      when v_player.rebuys_used >= v_event.rebuy_max or v_event.rebuy_diamonds <= 0 then 'rebuy_unavailable'
      else 'rebuy_expired' end;
    select coalesce(max(elimination_order),0)+1 into v_next_order
    from public.dfc_z37_tournament_players where tournament_id=v_event.id;
    update public.dfc_z37_tournament_players set status='eliminated', eliminated_at=v_now,
      elimination_order=v_next_order,rebuy_deadline=null
     where tournament_id=v_event.id and user_id=v_player.user_id;
    insert into public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,metadata)
    values(v_event.id,v_player.user_id,md5('DFC-Z39-ELIMINATION:'||v_event.id||':'||v_player.user_id)::uuid,
      'diamond_elimination',jsonb_build_object('hand_id',v_hand,'balance',v_player.diamonds_remaining,
        'order',v_next_order,'level',case when v_event.hand_fee_start=0 then 1 else
          1+least(greatest(0,(v_event.hand_fee_cap-v_event.hand_fee_start+v_event.hand_fee_step-1)/v_event.hand_fee_step),
          greatest(0, ((select count(*) from public.rf_domino_hands h where h.table_id=p_table and h.status='settled')-
          case when v_player.seat_no is not null and v_hand is not null then 1 else 0 end))/v_event.hand_fee_every) end,'reason',v_reason));

    if v_player.seat_id is not null then
      perform public.rf_domino_return_seat_v11(v_player.seat_id,'Eliminación del torneo por saldo');
      if exists(select 1 from public.rf_domino_seats where id=v_player.seat_id) then
        raise exception 'No se pudo liberar el asiento del jugador eliminado';
      end if;
    end if;
  end loop;

  update public.dfc_z39_tournament_tables set last_balance_hand_id=v_hand
   where id=v_table.id and last_balance_hand_id is distinct from v_hand;
  return v_waiting or dfc_private.tournament_merge_pending(p_table) or
    (select count(*) from public.dfc_z37_tournament_players where tournament_id=v_event.id
      and status in ('playing','rebuy_window'))<=v_event.paid_places;
exception when lock_not_available then
  return true;
end;
$function$;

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
  v_receipt jsonb;
  v_engine_table bigint;
  v_next_fee numeric;
  v_can_resume boolean := false;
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

  if v_t.state <> 'running' or v_p.status not in ('playing', 'rebuy_window')
     or exists(select 1 from dfc_private.tournament_finals where tournament_id=v_t.id)
     or (v_p.status = 'rebuy_window' and coalesce(v_p.rebuy_deadline, '-infinity'::timestamptz) <= clock_timestamp()) then
    raise exception 'La recompra ya no está disponible' using errcode = 'DF011';
  end if;
  select t.engine_table_id into v_engine_table
    from public.dfc_z39_tournament_tables t
    join public.rf_domino_seats s on s.table_id = t.engine_table_id and s.user_id = v_user
      and s.state = 'active'
    where t.tournament_id = p_tournament and t.id = v_p.seat_table_id;
  if not found then raise exception 'Vuelve a tu mesa para recomprar' using errcode = 'DF011'; end if;
  if v_p.rebuys_used <> p_expected_used or v_p.rebuys_used + p_packs > v_t.rebuy_max then
    raise exception 'Cambió tu cupo de recompras. Revisa los paquetes disponibles' using errcode = 'DF011';
  end if;
  if v_t.rebuy_diamonds <= 0 or v_t.rebuy_fc is distinct from p_unit_fc
     or v_t.rebuy_diamonds is distinct from p_unit_diamonds then
    raise exception 'Cambió el precio o el contenido del paquete' using errcode = 'DF011';
  end if;

  v_total := v_t.rebuy_fc * p_packs;
  v_diamonds := v_t.rebuy_diamonds * p_packs;
  if v_p.status='rebuy_window' then
    v_next_fee := dfc_private.tournament_next_hand_fee(v_engine_table);
    if v_next_fee is null then raise exception 'No se pudo determinar la próxima cuota'; end if;
    v_can_resume := not dfc_private.tournament_balance_too_low(v_p.diamonds_remaining + v_diamonds,v_t.diamond_minimum)
      and v_p.diamonds_remaining::numeric + v_diamonds - v_next_fee >= -v_t.max_negative_diamonds;
  end if;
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
         status = case when status='rebuy_window' and v_can_resume
           then 'playing' else status end,
         rebuy_deadline = case when status='rebuy_window' and v_can_resume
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
$function$;
-- Barrera de seguridad: no persistir cambios al ejecutar el borrador completo.
ROLLBACK;
