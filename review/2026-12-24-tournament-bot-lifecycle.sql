-- REVIEW ONLY: isolated bot refunds, automatic confirmation and bounded rebuy.
BEGIN;
ALTER FUNCTION dfc_private.refund_tournament_signup(uuid,uuid,text,numeric) RENAME TO refund_tournament_signup_pre_bot_candidate;
CREATE FUNCTION dfc_private.refund_tournament_signup(p_tournament uuid,p_user uuid,p_currency text,p_amount numeric) RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE p public.dfc_z37_tournament_players%rowtype; signup record; f numeric; d numeric; bal numeric; ref uuid;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=p_tournament AND i.user_id=p_user) THEN
  PERFORM dfc_private.refund_tournament_signup_pre_bot_candidate(p_tournament,p_user,p_currency,p_amount);RETURN;
 END IF;
 PERFORM 1 FROM public.dfc_z37_tournaments WHERE id=p_tournament FOR UPDATE;
 SELECT * INTO STRICT p FROM public.dfc_z37_tournament_players WHERE tournament_id=p_tournament AND user_id=p_user FOR UPDATE;
 IF p.signup_currency IS DISTINCT FROM p_currency OR p.signup_amount IS DISTINCT FROM p_amount THEN RAISE EXCEPTION 'Recibo de bot no coincide';END IF;
 f:=CASE WHEN p_currency IN('fc','both') THEN p_amount ELSE 0 END;
 d:=CASE WHEN p_currency='diamonds' THEN p_amount WHEN p_currency='both' THEN p.signup_both_diamonds ELSE 0 END;
 SELECT r.fc_amount,r.diamond_amount INTO STRICT signup FROM dfc_private.tournament_bot_funds_candidate r WHERE r.tournament_id=p_tournament AND r.user_id=p_user AND r.operation='signup';
 IF signup.fc_amount IS DISTINCT FROM f OR signup.diamond_amount IS DISTINCT FROM d THEN RAISE EXCEPTION 'Fondos de bot no conciliados';END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_funds_candidate WHERE tournament_id=p_tournament AND user_id=p_user AND operation='refund') THEN RETURN;END IF;
 ref:=md5('DFC-BOT-REFUND:'||p_tournament||':'||p_user)::uuid;
 IF f>0 THEN
  UPDATE public.rf_domino_bot_fund_v17 SET balance=balance+f,updated_at=clock_timestamp() WHERE id=1 RETURNING balance INTO bal;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta cartera Flash Coin de bots';END IF;
  INSERT INTO public.rf_domino_bot_fund_moves_v17(delta,balance_after,movement_type,user_id) VALUES(f,bal,'TORNEO_BOT_DEVOLUCION',p_user);
 END IF;
 IF d>0 THEN
  UPDATE public.dfc_bot_diamond_vault_z9 SET balance=balance+d,updated_at=clock_timestamp() WHERE id=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta cartera de diamantes de bots';END IF;
 END IF;
 INSERT INTO dfc_private.tournament_bot_funds_candidate(id,tournament_id,user_id,operation,fc_amount,diamond_amount) VALUES(ref,p_tournament,p_user,'refund',f,d);
 UPDATE dfc_private.tournament_bot_instances_candidate SET withdrawn_at=coalesce(withdrawn_at,clock_timestamp()) WHERE tournament_id=p_tournament AND user_id=p_user;
 -- Caller updates participant status and tournament gross in the same transaction.
END $$;
CREATE FUNCTION dfc_private.tournament_bot_rebuy_candidate(ev uuid,uid uuid,tb bigint) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE t public.dfc_z37_tournaments%rowtype;p public.dfc_z37_tournament_players%rowtype;i dfc_private.tournament_bot_instances_candidate%rowtype;
 fee bigint; f numeric; d bigint; bal numeric; ref uuid; previous_used int; receipt jsonb;
BEGIN
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 SELECT * INTO i FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=ev AND user_id=uid AND withdrawn_at IS NULL;
 IF NOT FOUND OR NOT i.rebuy_enabled OR t.state<>'running' OR t.rebuy_diamonds<=0 OR EXISTS(SELECT 1 FROM dfc_private.tournament_finals WHERE tournament_id=ev) THEN RETURN false;END IF;
 SELECT * INTO p FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND user_id=uid FOR UPDATE;
 IF NOT FOUND OR p.entry_confirmed_at IS NULL OR p.signup_cancelled_at IS NOT NULL OR p.status<>'rebuy_window' OR coalesce(p.rebuy_deadline,'-infinity'::timestamptz)<=clock_timestamp() OR p.rebuys_used>=least(t.rebuy_max,i.rebuy_limit) THEN RETURN false;END IF;
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables x JOIN public.rf_domino_seats s ON s.table_id=x.engine_table_id AND s.user_id=uid AND s.state='active' WHERE x.id=p.seat_table_id AND x.tournament_id=ev AND x.engine_table_id=tb)
 OR EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=tb AND h.status IN('shuffling','playing')) THEN RETURN false;END IF;
 fee:=coalesce(dfc_private.tournament_next_hand_fee(tb),0);
 IF NOT dfc_private.tournament_balance_too_low(p.diamonds_remaining,t.diamond_minimum) AND p.diamonds_remaining::numeric-fee>=0 THEN RETURN false;END IF;
 f:=t.rebuy_fc;d:=t.rebuy_diamonds;previous_used:=p.rebuys_used;ref:=md5('DFC-BOT-REBUY:'||ev||':'||uid||':'||previous_used)::uuid;
 IF f>0 THEN
  UPDATE public.rf_domino_bot_fund_v17 SET balance=balance-f,updated_at=clock_timestamp() WHERE id=1 AND balance>=f RETURNING balance INTO bal;
  IF NOT FOUND THEN RETURN false;END IF;
  INSERT INTO public.rf_domino_bot_fund_moves_v17(delta,balance_after,movement_type,user_id) VALUES(-f,bal,'TORNEO_BOT_RECOMPRA',uid);
 END IF;
 UPDATE public.dfc_z37_tournament_players SET rebuys_used=rebuys_used+1,diamonds_remaining=diamonds_remaining+d,
  status=CASE WHEN NOT dfc_private.tournament_balance_too_low(diamonds_remaining+d,t.diamond_minimum) AND diamonds_remaining::numeric+d-fee>=0 THEN 'playing' ELSE status END,
  rebuy_deadline=CASE WHEN NOT dfc_private.tournament_balance_too_low(diamonds_remaining+d,t.diamond_minimum) AND diamonds_remaining::numeric+d-fee>=0 THEN NULL ELSE rebuy_deadline END
 WHERE tournament_id=ev AND user_id=uid RETURNING * INTO STRICT p;
 UPDATE public.dfc_z37_tournament_funds SET fc_rebuy_gross=fc_rebuy_gross+f,diamond_issued_total=diamond_issued_total+d,updated_at=clock_timestamp() WHERE tournament_id=ev;
 IF NOT FOUND THEN RAISE EXCEPTION 'Faltan fondos del torneo';END IF;
 receipt:=jsonb_build_object('packs',1,'charged_fc',f,'diamonds_added',d,'diamonds',p.diamonds_remaining,'used',p.rebuys_used,'left',least(t.rebuy_max,i.rebuy_limit)-p.rebuys_used);
 INSERT INTO dfc_private.tournament_bot_funds_candidate(id,tournament_id,user_id,operation,fc_amount,diamond_amount) VALUES(ref,ev,uid,'rebuy',f,0);
 INSERT INTO public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,fc_delta,diamond_delta,metadata)
 VALUES(ev,uid,ref,'rebuy',-f,d,jsonb_build_object('packs',1,'previous_used',previous_used,'unit_fc',f,'unit_diamonds',d,'receipt',receipt,'bot',true));
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION dfc_private.refund_tournament_signup(uuid,uuid,text,numeric),dfc_private.refund_tournament_signup_pre_bot_candidate(uuid,uuid,text,numeric),dfc_private.tournament_bot_rebuy_candidate(uuid,uuid,bigint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.close_tournament_entry(p_tournament uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_t public.dfc_z37_tournaments%rowtype;
begin
 select * into v_t from public.dfc_z37_tournaments where id=p_tournament for update;
 if not found or v_t.state<>'locked' or v_t.entry_closed_at is not null then return 'unchanged'; end if;
 if clock_timestamp()<v_t.starts_at+make_interval(mins=>v_t.entry_minutes) then return 'not_due'; end if;
 update public.dfc_z37_tournament_players p set entry_confirmed_at=clock_timestamp()
 from dfc_private.tournament_bot_instances_candidate i
 where p.tournament_id=p_tournament and i.tournament_id=p.tournament_id and i.user_id=p.user_id and i.withdrawn_at is null and p.status='registered' and p.signup_cancelled_at is null and p.entry_confirmed_at is null;
 perform dfc_private.refund_tournament_absent_entries(p_tournament);
 update public.dfc_z37_tournaments set entry_closed_at=now(),updated_at=now() where id=p_tournament;
 return 'closed';
end
$function$;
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

  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and (not coalesce(s.state='active',false) or (s.state='active' and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-dfc_private.tournament_next_hand_fee(p_table)< 0))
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
          greatest(v_event.diamond_minimum,dfc_private.tournament_next_hand_fee(p_table)) end,
        'next_hand_fee',case when v_player.has_active_seat then dfc_private.tournament_next_hand_fee(p_table) end,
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
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.reserve_tournament_bot_identity_candidate(
 p_tournament uuid,p_bot uuid,p_rebuy_enabled boolean,p_rebuy_limit integer
) RETURNS uuid LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE ev public.dfc_z37_tournaments%rowtype; cfg dfc_private.tournament_bot_profiles_candidate%rowtype;
 prior dfc_private.tournament_bot_instances_candidate%rowtype; uid uuid; bot_max integer; occupied bigint;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';
 END IF;
 SELECT * INTO STRICT ev FROM public.dfc_z37_tournaments WHERE id=p_tournament FOR UPDATE;
 IF ev.state<>'open' OR clock_timestamp()>=least(ev.registration_closes_at,ev.starts_at)
 THEN RAISE EXCEPTION 'Inscripción cerrada'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.tournament_bot_profiles_candidate WHERE id=p_bot AND enabled;
 IF p_rebuy_enabled IS NULL OR p_rebuy_limit IS NULL OR p_rebuy_limit<0
 OR p_rebuy_limit>ev.rebuy_max OR (NOT p_rebuy_enabled AND p_rebuy_limit<>0)
 THEN RAISE EXCEPTION 'Límite de recompra del bot inválido'; END IF;
 SELECT * INTO prior FROM dfc_private.tournament_bot_instances_candidate
 WHERE tournament_id=p_tournament AND bot_profile_id=p_bot AND withdrawn_at IS NULL;
 IF FOUND THEN
  IF prior.rebuy_enabled<>p_rebuy_enabled OR prior.rebuy_limit<>p_rebuy_limit THEN
   RAISE EXCEPTION 'Ya existe la instancia; cambia permisos con el flujo administrativo';
  END IF;
  RETURN prior.user_id;
 END IF;
 SELECT max_bots INTO bot_max FROM public.dfc_bot_plan WHERE tournament_id=p_tournament;
 IF bot_max IS NULL THEN RAISE EXCEPTION 'Configura el máximo de bots del torneo'; END IF;
 SELECT count(*) INTO occupied FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_tournament AND withdrawn_at IS NULL;
 IF occupied>=bot_max THEN RAISE EXCEPTION 'Máximo de bots alcanzado'; END IF;
 -- A dedicated account must have been provisioned securely by the trusted
 -- service. Never borrow an existing table bot or a human account.
 SELECT p.user_id INTO uid FROM dfc_private.tournament_bot_account_pool_candidate p
 JOIN public.rf_profiles f ON f.id=p.user_id AND f.role='user'
 WHERE NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 a WHERE a.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players t WHERE t.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_fund_v17 w WHERE w.receiver_user_id=p.user_id)
 ORDER BY p.provisioned_at,p.user_id LIMIT 1 FOR UPDATE OF p SKIP LOCKED;
 IF uid IS NULL THEN RAISE EXCEPTION 'No quedan identidades de bot de torneo aprovisionadas'; END IF;
 INSERT INTO dfc_private.tournament_bot_instances_candidate(tournament_id,bot_profile_id,user_id,display_name,avatar_url,difficulty,rebuy_enabled,rebuy_limit)
 VALUES(p_tournament,p_bot,uid,cfg.display_name,cfg.avatar_url,cfg.difficulty,p_rebuy_enabled,p_rebuy_limit);
 -- Dedicated account is never shared with another event or an ordinary bot.
 UPDATE public.rf_profiles SET first_name=cfg.display_name||' (Bot)',last_name='',avatar_url=cfg.avatar_url,updated_at=clock_timestamp() WHERE id=uid AND role='user';
 IF NOT FOUND THEN RAISE EXCEPTION 'Falta el perfil de la identidad dedicada';END IF;
 RETURN uid;
END;
$function$;

COMMIT;
