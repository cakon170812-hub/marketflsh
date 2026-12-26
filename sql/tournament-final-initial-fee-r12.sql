-- Final: si la cuota progresiva no se puede cubrir, se usa únicamente la cuota inicial configurada.
CREATE OR REPLACE FUNCTION dfc_private.tournament_final_base_fee_candidate(p_table bigint)
RETURNS bigint LANGUAGE sql STABLE SET search_path TO '' AS $$
 SELECT e.hand_fee_start
 FROM public.dfc_z39_tournament_tables t
 JOIN public.dfc_z37_tournaments e ON e.id=t.tournament_id
 JOIN dfc_private.tournament_copa_cutover_candidate c ON c.tournament_id=e.id
 WHERE t.engine_table_id=p_table AND e.state='running' AND e.hand_fee_start>0
 AND (SELECT count(*) FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=e.id AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL AND p.status IN ('playing','rebuy_window','registered')) BETWEEN 1 AND 2
 AND NOT EXISTS (SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=e.id AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL AND p.status IN ('playing','rebuy_window','registered') AND p.seat_table_id IS DISTINCT FROM t.id)
$$;
REVOKE ALL ON FUNCTION dfc_private.tournament_final_base_fee_candidate(bigint) FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION dfc_private.tournament_effective_minimum_candidate(p_table bigint,p_minimum bigint)
RETURNS bigint LANGUAGE sql STABLE SET search_path TO '' AS $$
SELECT least(p_minimum,dfc_private.tournament_final_base_fee_candidate(p_table))
$$;
REVOKE ALL ON FUNCTION dfc_private.tournament_effective_minimum_candidate(bigint,bigint) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION dfc_private.tournament_next_hand_fee(p_table bigint)
RETURNS bigint LANGUAGE sql STABLE SET search_path TO '' AS $$
 WITH fees AS (
 SELECT t.id, event.id AS event_id, dfc_private.tournament_final_base_fee_candidate(p_table) AS base,
 CASE WHEN event.hand_fee_start=0 THEN 0 ELSE least(event.hand_fee_cap,event.hand_fee_start+(SELECT count(*) FROM public.rf_domino_hands h WHERE h.table_id=p_table AND h.status='settled')/event.hand_fee_every*event.hand_fee_step) END AS scheduled
 FROM public.dfc_z39_tournament_tables t JOIN public.dfc_z37_tournaments event ON event.id=t.tournament_id WHERE t.engine_table_id=p_table
 )
 SELECT CASE WHEN base IS NOT NULL AND EXISTS (SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=fees.event_id AND p.seat_table_id=fees.id AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL AND p.status IN ('playing','rebuy_window') AND p.diamonds_remaining<fees.scheduled) THEN base ELSE scheduled END FROM fees
$$;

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
  v_bot boolean;
  v_bot_allowed boolean;
  v_minimum bigint;
  v_effective_fee bigint;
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
  if v_hand is not null and (dfc_private.domino_result_waiting_candidate(v_hand,v_now)) then return true; end if;

  v_minimum := dfc_private.tournament_effective_minimum_candidate(p_table,v_event.diamond_minimum);
  v_effective_fee := dfc_private.tournament_next_hand_fee(p_table);
  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and (not coalesce(s.state='active',false) or (s.state='active' and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-v_effective_fee< 0))
    order by p.diamonds_remaining,hp.seat_no,p.registered_at,p.user_id
    for update of p
  loop
    select exists(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=v_event.id and i.user_id=v_player.user_id),
      exists(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=v_event.id and i.user_id=v_player.user_id and i.withdrawn_at is null and i.rebuy_enabled and v_player.rebuys_used<least(i.rebuy_limit,v_event.rebuy_max))
    into v_bot,v_bot_allowed;
    if v_bot and v_bot_allowed and v_player.has_active_seat and v_event.rebuy_diamonds>0 then
      if v_player.status='playing' then
        update public.dfc_z37_tournament_players set status='rebuy_window',rebuy_deadline=v_now+interval '30 seconds' where tournament_id=v_event.id and user_id=v_player.user_id;
      end if;
      if v_player.status='playing' or coalesce(v_player.rebuy_deadline,'-infinity'::timestamptz)>v_now then
        perform dfc_private.tournament_bot_rebuy_candidate(v_event.id,v_player.user_id,p_table);
        if exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=v_event.id and p.user_id=v_player.user_id and p.status='rebuy_window') then v_waiting:=true;end if;
        continue;
      end if;
    end if;
    if not v_bot and v_player.has_active_seat and v_player.rebuys_used < v_event.rebuy_max and v_event.rebuy_diamonds > 0 then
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
      when (v_bot and not v_bot_allowed) or v_player.rebuys_used >= v_event.rebuy_max or v_event.rebuy_diamonds <= 0 then 'rebuy_unavailable'
      else 'rebuy_expired' end;
    select coalesce(max(elimination_order),0)+1 into v_next_order
    from public.dfc_z37_tournament_players where tournament_id=v_event.id;
    update public.dfc_z37_tournament_players set status='eliminated', eliminated_at=v_now,
      elimination_order=v_next_order,rebuy_deadline=null
     where tournament_id=v_event.id and user_id=v_player.user_id;
    insert into public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,metadata)
    values(v_event.id,v_player.user_id,md5('DFC-Z39-ELIMINATION:'||v_event.id||':'||v_player.user_id)::uuid,
      'diamond_elimination',jsonb_build_object('hand_id',v_hand,'balance',v_player.diamonds_remaining,
        'order',v_next_order,
        'required_diamonds',case when v_reason in ('rebuy_expired','rebuy_unavailable') then
          greatest(v_minimum,v_effective_fee) end,
        'next_hand_fee',case when v_player.has_active_seat then v_effective_fee end,
        'level',case when v_event.hand_fee_start=0 then 1 else
          1+least(greatest(0,(v_event.hand_fee_cap-v_event.hand_fee_start+v_event.hand_fee_step-1)/v_event.hand_fee_step),
          greatest(0, ((select count(*) from public.rf_domino_hands h where h.table_id=p_table and h.status='settled')-
          case when v_player.seat_no is not null and v_hand is not null then 1 else 0 end))/v_event.hand_fee_every) end,'reason',v_reason));

    update public.dfc_z37_tournament_funds set diamond_elimination_reserve=diamond_elimination_reserve+v_player.diamonds_remaining,updated_at=now() where tournament_id=v_event.id;
    if not found then raise exception 'Faltan fondos del torneo'; end if;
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
      and status in ('playing','rebuy_window','registered') and entry_confirmed_at is not null and signup_cancelled_at is null)<=1;
exception when lock_not_available then
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.tournament_bot_rebuy_candidate(ev uuid, uid uuid, tb bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE t public.dfc_z37_tournaments%rowtype;p public.dfc_z37_tournament_players%rowtype;i dfc_private.tournament_bot_instances_candidate%rowtype;
 fee bigint; minimum bigint; f numeric; d bigint; bal numeric; ref uuid; previous_used int; receipt jsonb;
BEGIN
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 SELECT * INTO i FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=ev AND user_id=uid AND withdrawn_at IS NULL;
 IF NOT FOUND OR NOT i.rebuy_enabled OR t.state<>'running' OR t.rebuy_diamonds<=0 OR EXISTS(SELECT 1 FROM dfc_private.tournament_finals WHERE tournament_id=ev) THEN RETURN false;END IF;
 SELECT * INTO p FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND user_id=uid FOR UPDATE;
 IF NOT FOUND OR p.entry_confirmed_at IS NULL OR p.signup_cancelled_at IS NOT NULL OR p.status<>'rebuy_window' OR coalesce(p.rebuy_deadline,'-infinity'::timestamptz)<=clock_timestamp() OR p.rebuys_used>=least(t.rebuy_max,i.rebuy_limit) THEN RETURN false;END IF;
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables x JOIN public.rf_domino_seats s ON s.table_id=x.engine_table_id AND s.user_id=uid AND s.state='active' WHERE x.id=p.seat_table_id AND x.tournament_id=ev AND x.engine_table_id=tb)
 OR EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=tb AND h.status IN('shuffling','playing')) THEN RETURN false;END IF;
 fee:=coalesce(dfc_private.tournament_next_hand_fee(tb),0);
 minimum:=dfc_private.tournament_effective_minimum_candidate(tb,t.diamond_minimum);
 IF NOT dfc_private.tournament_balance_too_low(p.diamonds_remaining,minimum) AND p.diamonds_remaining::numeric-fee>=0 THEN RETURN false;END IF;
 f:=t.rebuy_fc;d:=t.rebuy_diamonds;previous_used:=p.rebuys_used;ref:=md5('DFC-BOT-REBUY:'||ev||':'||uid||':'||previous_used)::uuid;
 IF f>0 THEN
  UPDATE public.rf_domino_bot_fund_v17 SET balance=balance-f,updated_at=clock_timestamp() WHERE id=1 AND balance>=f RETURNING balance INTO bal;
  IF NOT FOUND THEN RETURN false;END IF;
  INSERT INTO public.rf_domino_bot_fund_moves_v17(delta,balance_after,movement_type,user_id) VALUES(-f,bal,'TORNEO_BOT_RECOMPRA',uid);
 END IF;
 UPDATE public.dfc_z37_tournament_players SET rebuys_used=rebuys_used+1,diamonds_remaining=diamonds_remaining+d,
  status=CASE WHEN NOT dfc_private.tournament_balance_too_low(diamonds_remaining+d,minimum) AND diamonds_remaining::numeric+d-fee>=0 THEN 'playing' ELSE status END,
  rebuy_deadline=CASE WHEN NOT dfc_private.tournament_balance_too_low(diamonds_remaining+d,minimum) AND diamonds_remaining::numeric+d-fee>=0 THEN NULL ELSE rebuy_deadline END
 WHERE tournament_id=ev AND user_id=uid RETURNING * INTO STRICT p;
 UPDATE public.dfc_z37_tournament_funds SET fc_rebuy_gross=fc_rebuy_gross+f,diamond_issued_total=diamond_issued_total+d,updated_at=clock_timestamp() WHERE tournament_id=ev;
 IF NOT FOUND THEN RAISE EXCEPTION 'Faltan fondos del torneo';END IF;
 receipt:=jsonb_build_object('packs',1,'charged_fc',f,'diamonds_added',d,'diamonds',p.diamonds_remaining,'used',p.rebuys_used,'left',least(t.rebuy_max,i.rebuy_limit)-p.rebuys_used);
 INSERT INTO dfc_private.tournament_bot_funds_candidate(id,tournament_id,user_id,operation,fc_amount,diamond_amount) VALUES(ref,ev,uid,'rebuy',f,0);
 INSERT INTO public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,fc_delta,diamond_delta,metadata)
 VALUES(ev,uid,ref,'rebuy',-f,d,jsonb_build_object('packs',1,'previous_used',previous_used,'unit_fc',f,'unit_diamonds',d,'receipt',receipt,'bot',true));
 RETURN true;
END $function$;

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
  v_minimum bigint;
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

  select coalesce(dfc_private.tournament_next_hand_fee(t.engine_table_id),0),dfc_private.tournament_effective_minimum_candidate(t.engine_table_id,v_t.diamond_minimum) into v_next_fee,v_minimum from public.dfc_z39_tournament_tables t where t.id=v_p.seat_table_id and t.tournament_id=p_tournament;
  v_next_fee:=coalesce(v_next_fee,0);
  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.rf_domino_hands h on h.table_id=t.engine_table_id
    where t.tournament_id=p_tournament and t.id=v_p.seat_table_id and h.status in ('playing','shuffling')
  ) then raise exception 'Espera a que finalice la mano' using errcode='DF011'; end if;
  if not dfc_private.tournament_balance_too_low(v_p.diamonds_remaining,v_minimum)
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
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_minimum)
           and diamonds_remaining::numeric+v_diamonds-v_next_fee>=0
           then 'playing' else status end,
         rebuy_deadline = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_minimum)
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
$function$;
