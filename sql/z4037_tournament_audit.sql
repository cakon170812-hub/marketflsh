-- Z40.37: tournament administration, rankings, entry status, rebuy and lightweight invitations.
CREATE OR REPLACE FUNCTION public.dfc_z39_admin_remove_tournament(p_tournament uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  tournament public.dfc_z37_tournaments%rowtype;
  removal text := 'archived';
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode='42501';
  end if;

  select * into tournament from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then return 'archived'; end if;
  if tournament.archived_at is not null then return 'archived'; end if;
  if tournament.state in ('running','settlement_pending') then
    raise exception 'El torneo está en curso o liquidación. Espera a que termine para archivarlo.';
  end if;

  if tournament.state='draft' and tournament.funded_fc=0
    and not exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_tournament)
    and not exists(select 1 from public.dfc_z37_tournament_funds where tournament_id=p_tournament
      and (fc_signup_gross<>0 or diamond_signup_gross<>0 or fc_rebuy_gross<>0 or diamond_issued_total<>0
        or fc_prize_share<>0 or fc_admin_share<>0)) then
    update public.dfc_z37_tournaments set state='cancelled',frozen_at=now() where id=p_tournament;
  elsif tournament.state in ('draft','open','locked') then
    if dfc_private.close_tournament_registration(p_tournament,true) is distinct from 'cancelled' then
      raise exception 'No se pudo cancelar el torneo ni confirmar las devoluciones';
    end if;
    removal:='cancelled';
  end if;

  update public.dfc_z37_tournaments
    set archived_at=now(),visible=false,updated_at=now()
    where id=p_tournament;
  return removal;
end;
$function$;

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
     or (t.state in ('open','locked','running','settlement_pending','settled') and (t.visible or exists(select 1 from public.dfc_z37_tournament_players member where member.tournament_id=t.id and member.user_id=auth.uid())))
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     )))
  order by case when t.state in ('open','locked','running','settlement_pending') then 0 when t.state='draft' then 1 else 2 end,
    case when t.state in ('open','locked','running','settlement_pending','draft') then t.starts_at end,
    case when t.state in ('settled','cancelled') then t.starts_at end desc,t.id
  limit 100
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
    'entry_other_table', t.state in ('open','locked') and t.entry_closed_at is null
      and now()>=t.starts_at and now()<t.starts_at+make_interval(mins=>t.entry_minutes)
      and p.status='registered' and p.signup_cancelled_at is null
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
  order by case when t.state in ('open','locked','running','settlement_pending') then 0 when t.state='draft' then 1 else 2 end,
    case when t.state in ('open','locked','running','settlement_pending','draft') then t.starts_at end,
    case when t.state in ('settled','cancelled') then t.starts_at end desc,t.id
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_leaderboard(p_id uuid)
 RETURNS TABLE("position" bigint, player_name text, avatar_url text, diamonds bigint, is_me boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_state text;
begin
 select t.state into v_state from public.dfc_z37_tournaments t
 join public.dfc_z37_tournament_players p on p.tournament_id=t.id and p.user_id=v_user
 where t.id=p_id and t.state in ('running','settlement_pending','settled')
 and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
 and p.status in ('playing','rebuy_window','eliminated','champion');
 if not found or v_user is null then raise exception 'La clasificación está disponible para participantes confirmados' using errcode='42501'; end if;
 return query
 select case when v_state in ('settlement_pending','settled') then p.final_position::bigint
             else row_number() over(order by f.final_position nulls last,coalesce(f.diamonds,p.diamonds_remaining) desc,p.registered_at,p.user_id) end,
    coalesce(nullif(trim(concat_ws(' ',profile.first_name,profile.last_name)),''),'Jugador'),
    profile.avatar_url::text,coalesce(f.diamonds,p.diamonds_remaining)::bigint,p.user_id=v_user
 from public.dfc_z37_tournament_players p
 left join public.rf_profiles profile on profile.id=p.user_id
 left join dfc_private.tournament_finalists f on f.tournament_id=p.tournament_id and f.user_id=p.user_id
 where p.tournament_id=p_id and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
 and ((v_state='running' and p.status in ('playing','rebuy_window')) or (v_state in ('settlement_pending','settled') and p.final_position is not null))
 order by 1;
end
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_ranking_panel(p_id uuid, p_history boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ranking jsonb;
  v_eliminated bigint;
  v_participants bigint;
  v_history jsonb;
begin
  -- The existing leaderboard checks that the caller is still in this tournament.
  select coalesce(jsonb_agg(to_jsonb(r) - 'ordinality' order by r.ordinality), '[]'::jsonb)
    into v_ranking
  from public.dfc_z39_tournament_leaderboard(p_id) with ordinality r;

  select count(*) filter (where status = 'eliminated'), count(*)
    into v_eliminated, v_participants
  from public.dfc_z37_tournament_players
  where tournament_id = p_id and entry_confirmed_at is not null and signup_cancelled_at is null
    and status in ('playing','rebuy_window','eliminated','champion');

  if p_history then
    select coalesce(jsonb_agg(jsonb_build_object(
      'position', coalesce(p.final_position::bigint, case when p.elimination_order between 1 and v_participants
        then v_participants - p.elimination_order + 1 end),
      'player_name', coalesce(nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''), 'Jugador'),
      'public_id', profile.public_id::text,
      'level', (select e.metadata->'level' from public.dfc_z37_financial_events e where e.tournament_id=p_id and e.user_id=p.user_id and e.event_type='diamond_elimination' limit 1),
      'avatar_url', profile.avatar_url
    ) order by p.elimination_order nulls last, p.eliminated_at, p.user_id), '[]'::jsonb)
      into v_history
    from public.dfc_z37_tournament_players p
    left join public.rf_profiles profile on profile.id = p.user_id
    where p.tournament_id = p_id and p.status = 'eliminated'
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null;
  end if;

  return jsonb_build_object('ranking', v_ranking, 'eliminated', v_eliminated, 'history', v_history,
    'prize_pool', dfc_private.tournament_prize_snapshot(p_id),
    'state',(select t.state from public.dfc_z37_tournaments t where t.id=p_id),
    'my_final_position',(select p.final_position from public.dfc_z37_tournament_players p where p.tournament_id=p_id and p.user_id=auth.uid()));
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

  if v_t.state <> 'running' or v_p.status not in ('playing', 'rebuy_window')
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
           and diamonds_remaining::numeric+v_diamonds-v_next_fee>=-v_t.max_negative_diamonds
           then 'playing' else status end,
         rebuy_deadline = case when status='rebuy_window' and
           not dfc_private.tournament_balance_too_low(diamonds_remaining + v_diamonds,v_t.diamond_minimum)
           and diamonds_remaining::numeric+v_diamonds-v_next_fee>=-v_t.max_negative_diamonds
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

  for v_player in
    select p.user_id,p.diamonds_remaining,p.status,p.rebuys_used,p.rebuy_deadline,
      hp.seat_no,s.id as seat_id,coalesce(s.state='active',false) as has_active_seat
    from public.dfc_z37_tournament_players p
    left join public.rf_domino_hand_players hp on hp.hand_id = v_hand and hp.user_id = p.user_id
    left join public.rf_domino_seats s on s.table_id = p_table and s.user_id = p.user_id
    where p.tournament_id = v_event.id and p.seat_table_id = v_table.id
      and p.signup_cancelled_at is null and p.status in ('playing','rebuy_window')
      and (not coalesce(s.state='active',false) or (hp.user_id is not null and dfc_private.tournament_balance_too_low(p.diamonds_remaining,v_event.diamond_minimum))
        or (s.state='active' and p.diamonds_remaining::numeric-dfc_private.tournament_next_hand_fee(p_table)< -v_event.max_negative_diamonds))
    order by p.diamonds_remaining,hp.seat_no,p.registered_at,p.user_id
    for update of p
  loop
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

CREATE FUNCTION public.dfc_z40_tournament_invitation_status()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
 SELECT jsonb_build_object(
   'invitation',(select jsonb_build_object('id',t.id,'name',t.name)
     from public.dfc_z37_tournament_players p join public.dfc_z37_tournaments t on t.id=p.tournament_id
     where p.user_id=auth.uid() and p.status='registered' and p.signup_cancelled_at is null
       and t.state in ('open','locked') and t.entry_closed_at is null and now()>=t.starts_at
       and now()<t.starts_at+make_interval(mins=>t.entry_minutes)
     order by t.starts_at,t.id limit 1),
   'active',(select jsonb_build_object('id',t.id,'prize_pool',dfc_private.tournament_prize_snapshot(t.id))
     from public.rf_domino_seats s join public.dfc_z39_tournament_tables tt on tt.engine_table_id=s.table_id
     join public.dfc_z37_tournaments t on t.id=tt.tournament_id and t.state='running'
     join public.dfc_z37_tournament_players p on p.tournament_id=t.id and p.user_id=s.user_id
     where s.user_id=auth.uid() and s.state='active' and p.status in ('playing','rebuy_window')
       and p.entry_confirmed_at is not null and p.signup_cancelled_at is null limit 1)
 ) WHERE auth.uid() IS NOT NULL
$function$;
REVOKE ALL ON FUNCTION public.dfc_z40_tournament_invitation_status() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z40_tournament_invitation_status() TO authenticated;
