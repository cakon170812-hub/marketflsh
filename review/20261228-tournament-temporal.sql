-- Candidate, review in isolated DB before production. No balance or award adjustments.
begin;
create table if not exists dfc_private.tournament_round_visual_transition (
 table_id bigint not null,
 hand_id bigint not null,
 visible_until timestamptz not null,
 primary key(table_id,hand_id)
);
alter table dfc_private.tournament_round_visual_transition enable row level security;
revoke all on dfc_private.tournament_round_visual_transition from public,anon,authenticated;
-- Supports the new hand-scoped event lookup as history grows.
create index if not exists dfc_tournament_elimination_hand_r28 on public.dfc_z37_financial_events(tournament_id,(metadata->>'hand_id')) where event_type='diamond_elimination';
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
    -- The last seated survivor need not afford another hand.
    IF v_player.has_active_seat AND v_player.status='playing' AND v_player.diamonds_remaining>0
      AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=v_event.id
        AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL AND p.user_id<>v_player.user_id
        AND p.status IN ('playing','rebuy_window','registered'))
    THEN CONTINUE; END IF;
    select exists(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=v_event.id and i.user_id=v_player.user_id),
      exists(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=v_event.id and i.user_id=v_player.user_id and i.withdrawn_at is null and i.rebuy_enabled and v_player.rebuys_used<least(i.rebuy_limit,v_event.rebuy_max))
    into v_bot,v_bot_allowed;
    if v_bot and v_bot_allowed and v_player.has_active_seat and v_event.rebuy_diamonds>0 then
      if v_player.status='playing' then
        update public.dfc_z37_tournament_players set status='rebuy_window',rebuy_deadline=v_now+interval '30 seconds' where tournament_id=v_event.id and user_id=v_player.user_id;
      end if;
      if v_player.status='playing' or coalesce(v_player.rebuy_deadline,'-infinity'::timestamptz)>v_now then
        IF dfc_private.tournament_bot_rebuy_candidate(v_event.id,v_player.user_id,p_table) THEN
          IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=v_event.id AND p.user_id=v_player.user_id AND p.status='rebuy_window') THEN v_waiting:=true; END IF;
          CONTINUE;
        END IF;
        -- A bot has no human confirmation to wait for. If it cannot fund the
        -- configured rebuy, fall through to the existing elimination flow.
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
  if not v_waiting and v_hand is not null and exists(
    select 1 from public.dfc_z37_financial_events e
    where e.tournament_id=v_event.id and e.event_type='diamond_elimination'
      and e.metadata->>'hand_id'=v_hand::text
  ) and not exists(
    select 1 from public.dfc_z37_tournament_players p
    where p.tournament_id=v_event.id and p.seat_table_id=v_table.id and p.status='rebuy_window'
      and p.rebuy_deadline>clock_timestamp()
  ) then
    insert into dfc_private.tournament_round_visual_transition(table_id,hand_id,visible_until)
      values(p_table,v_hand,clock_timestamp()+interval '4 seconds') on conflict do nothing;
    if found then insert into public.rf_domino_events(table_id) values(p_table); end if;
    if exists(select 1 from dfc_private.tournament_round_visual_transition r
      where r.table_id=p_table and r.hand_id=v_hand and r.visible_until>clock_timestamp()) then return true; end if;
  end if;
  return v_waiting or dfc_private.tournament_merge_pending(p_table) or
    (select count(*) from public.dfc_z37_tournament_players where tournament_id=v_event.id
      and status in ('playing','rebuy_window','registered') and entry_confirmed_at is not null and signup_cancelled_at is null)<=1;
exception when lock_not_available then
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_domino_styled_state(p_table_id bigint, p_spectator boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  snapshot jsonb; ev uuid; seat_table bigint; visual jsonb;
begin
  if (select auth.uid()) is null then
    raise exception 'Debes iniciar sesión' using errcode = '42501';
  end if;

  if p_spectator then
    snapshot := public.rf_domino_012z8_spectate_state(p_table_id);
  else
    snapshot := public.rf_domino_get_state_v160(p_table_id);
  end if;


  -- Only after the existing state functions have authorized the table.
  select t.tournament_id,t.id into ev,seat_table
    from public.dfc_z39_tournament_tables t where t.engine_table_id=p_table_id;
  if ev is not null and snapshot ? 'seats' and not (snapshot ? 'tournament_result') and not (snapshot ? 'tournament_eliminated') then
    select jsonb_build_object('id',ev,'result_timing_v2',true,'prize_pool',(select jsonb_build_object('total_fc',b.base_fc+b.bonus_fc,'total_diamonds',f.diamond_signup_gross-round(f.diamond_signup_gross*(dfc_private.tournament_payout_effective_z40(ev,'diamonds')->>'admin_pct')::numeric/100,3)) from public.dfc_z37_tournament_funds f cross join lateral dfc_private.tournament_prize_budget(ev) b where f.tournament_id=ev),
      'rebuy_wait',(select jsonb_build_object('count',count(*),'deadline',max(p.rebuy_deadline))
        from public.dfc_z37_tournament_players p where p.tournament_id=ev and p.seat_table_id=seat_table
        and p.status='rebuy_window' and p.rebuy_deadline>clock_timestamp()),
      'round_transition',(select jsonb_build_object('hand_id',r.hand_id,'until',r.visible_until,
        'eliminated',(select coalesce(jsonb_agg(jsonb_build_object('name',coalesce(nullif(trim(concat_ws(' ',pr.first_name,pr.last_name)),''),'Jugador'),'level',e.metadata->'level') order by e.created_at,e.id),'[]'::jsonb)
          from public.dfc_z37_financial_events e left join public.rf_profiles pr on pr.id=e.user_id
          where e.tournament_id=ev and e.event_type='diamond_elimination' and e.metadata->>'hand_id'=r.hand_id::text))
        from dfc_private.tournament_round_visual_transition r
        where r.table_id=p_table_id and r.hand_id=(snapshot #>> '{last_result,id}')::bigint
          and r.visible_until>clock_timestamp()),
      'confirmed_hand_pot',(select jsonb_build_object('hand_id',f.hand_id,'fee',f.amount,'charged_count',cardinality(f.players),
         'amount',f.amount*cardinality(f.players),'charged_players',to_jsonb(f.players),'viewer_charged',auth.uid()=any(f.players),
         'hands_per_level',e.hand_fee_every,'settled_hands_before',(select count(*) from public.rf_domino_hands h where h.table_id=p_table_id and h.id<f.hand_id and h.status='settled'))
        from dfc_private.tournament_hand_fees f join public.dfc_z37_tournaments e on e.id=f.tournament_id
        join public.rf_domino_hands h on h.id=f.hand_id and h.table_id=p_table_id
        where f.tournament_id=ev and f.hand_id=(snapshot #>> '{hand,id}')::bigint and f.settled_at is null
        and h.status in ('playing','shuffling') and cardinality(f.players) between 2 and 4))
      into visual;
    if p_spectator then snapshot:=jsonb_set(snapshot,'{tournament_visual}',visual,true);
    else snapshot:=jsonb_set(snapshot,'{tournament}',coalesce(nullif(snapshot->'tournament','null'::jsonb),'{}'::jsonb)||visual,true); end if;
  end if;
  return snapshot || jsonb_build_object(
    'seat_cups',dfc_private.ordinary_seat_cups_candidate(p_table_id,snapshot),
    'diamond_pass_enabled',dfc_private.diamond_pass_enabled_for_hand_candidate(coalesce((snapshot #>> '{hand,id}')::bigint,(snapshot #>> '{last_result,id}')::bigint)),
    'diamond_imports',dfc_private.diamond_hand_imports_candidate(coalesce((snapshot #>> '{hand,id}')::bigint,(snapshot #>> '{last_result,id}')::bigint)),
    'table_style', dfc_table_style.resolve(
    p_table_id, (snapshot #>> '{hand,id}')::bigint, (snapshot #>> '{last_result,id}')::bigint
  ));
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.domino_result_waiting_candidate(h bigint, at_time timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE hand public.rf_domino_hands%rowtype; deadline interval; total int; pending int; tournament boolean;
BEGIN
 SELECT * INTO hand FROM public.rf_domino_hands WHERE id=h;
 IF NOT FOUND OR hand.status<>'settled' THEN RETURN false; END IF;
 IF hand.settled_at IS NULL OR at_time IS NULL THEN RETURN true;END IF;
 tournament:=EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=hand.table_id);
 deadline:=CASE WHEN tournament THEN interval '20 seconds' WHEN coalesce(hand.winner_reason,'') ILIKE '%TRANQUE%' THEN interval '30 seconds' ELSE interval '25 seconds' END;
 IF at_time>=hand.settled_at+deadline THEN RETURN false;END IF;
 -- Minimum presentation window, even if a modified client sends an early acknowledgement.
 IF NOT tournament AND at_time<hand.settled_at+interval '8 seconds' THEN RETURN true;END IF;
 SELECT count(*),count(*) FILTER(WHERE a.user_id IS NULL) INTO total,pending
 FROM dfc_private.domino_result_viewers_candidate(h,at_time) v
 LEFT JOIN dfc_private.domino_result_ack_candidate a ON a.hand_id=h AND a.user_id=v.user_id;
 IF tournament THEN
   IF total=0 THEN RETURN at_time<hand.settled_at+interval '2 seconds'; END IF;
   IF at_time<hand.settled_at+interval '3 seconds' THEN RETURN true; END IF;
 ELSE
   IF total=0 THEN RETURN at_time<hand.settled_at+interval '18 seconds';END IF;
 END IF;
 RETURN pending>0;
END $function$;

CREATE OR REPLACE FUNCTION public.dfc_acknowledge_domino_result(p_table_id bigint, p_hand_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE uid uuid:=auth.uid(); cfg smallint; hand public.rf_domino_hands%rowtype; ev uuid;
BEGIN
 IF uid IS NULL OR p_table_id IS NULL OR p_hand_id IS NULL THEN RETURN false;END IF;
 SELECT config_id INTO cfg FROM public.rf_domino_tables WHERE id=p_table_id;
 IF NOT FOUND THEN RETURN false;END IF;
 IF NOT pg_try_advisory_xact_lock(1242990000::bigint+cfg) OR NOT pg_try_advisory_xact_lock(1242900000::bigint+p_table_id) THEN RETURN false;END IF;
 SELECT * INTO hand FROM public.rf_domino_hands WHERE id=p_hand_id AND table_id=p_table_id AND status='settled';
 IF NOT FOUND OR hand.settled_at IS NULL OR clock_timestamp()<hand.settled_at+(case when exists(select 1 from public.dfc_z39_tournament_tables where engine_table_id=p_table_id) then interval '3 seconds' else interval '8 seconds' end)
 OR p_hand_id IS DISTINCT FROM (SELECT max(id) FROM public.rf_domino_hands WHERE table_id=p_table_id)
 OR NOT EXISTS(SELECT 1 FROM dfc_private.domino_result_viewers_candidate(p_hand_id,clock_timestamp()) v WHERE v.user_id=uid)
 THEN RETURN false;END IF;
 INSERT INTO dfc_private.domino_result_ack_candidate(hand_id,user_id) VALUES(p_hand_id,uid) ON CONFLICT DO NOTHING;
 IF NOT dfc_private.domino_result_waiting_candidate(p_hand_id,clock_timestamp()) THEN
  BEGIN
   SELECT t.tournament_id INTO ev FROM public.dfc_z39_tournament_tables t JOIN dfc_private.tournament_finals f ON f.tournament_id=t.tournament_id
   WHERE t.engine_table_id=p_table_id AND f.hand_id=p_hand_id;
   IF FOUND THEN PERFORM dfc_private.advance_tournament_final(ev);
   ELSE PERFORM public.rf_domino_try_start_v189(p_table_id);END IF;
  EXCEPTION WHEN others THEN RAISE WARNING 'Reintento de barajeo tras importe % [%]',p_table_id,SQLSTATE;
  END;
 END IF;
 RETURN true;
END $function$;


-- Realtime invalidation for rebuy entry/confirmation; no per-client poll storm.
create or replace function dfc_private.tournament_visual_notify_r28()
returns trigger language plpgsql set search_path to '' as $fn$
declare tb bigint;
begin
 if (new.status is distinct from old.status and (new.status in ('rebuy_window','eliminated') or old.status='rebuy_window'))
    or new.rebuys_used is distinct from old.rebuys_used then
  select engine_table_id into tb from public.dfc_z39_tournament_tables where id=new.seat_table_id and tournament_id=new.tournament_id;
  if tb is not null then insert into public.rf_domino_events(table_id) values(tb); end if;
 end if;
 return new;
end $fn$;
revoke all on function dfc_private.tournament_visual_notify_r28() from public,anon,authenticated;
drop trigger if exists dfc_tournament_visual_notify_r28 on public.dfc_z37_tournament_players;
create trigger dfc_tournament_visual_notify_r28 after update of status,rebuys_used on public.dfc_z37_tournament_players
 for each row execute function dfc_private.tournament_visual_notify_r28();

commit;
