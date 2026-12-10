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
    select p.user_id, p.signup_currency, p.signup_amount from public.dfc_z37_tournament_players p
     where p.tournament_id = p_tournament and p.status = 'registered'
       and p.signup_cancelled_at is null
       and (p.entry_confirmed_at is null or exists(select 1 from public.rf_domino_seats s where s.user_id=p.user_id))
     order by p.user_id
  loop
    perform dfc_private.refund_tournament_signup(p_tournament, v_player.user_id, v_player.signup_currency, v_player.signup_amount);
    v_fc := v_fc + case when v_player.signup_currency = 'fc' then v_player.signup_amount else 0 end;
    v_diamonds := v_diamonds + case when v_player.signup_currency = 'diamonds' then v_player.signup_amount else 0 end;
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
$function$
;

revoke all on function dfc_private.refund_tournament_absent_entries(uuid) from public,anon,authenticated;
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
 perform dfc_private.refund_tournament_absent_entries(p_tournament);
 update public.dfc_z37_tournaments set entry_closed_at=now(),updated_at=now() where id=p_tournament;
 return 'closed';
end
$function$;
-- Explicit player decline before the entry period closes; existing refund and locks.
create or replace function public.dfc_z40_decline_tournament_entry(p_tournament uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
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
   fc_signup_gross=fc_signup_gross-case when p.signup_currency='fc' then p.signup_amount else 0 end,
   diamond_signup_gross=diamond_signup_gross-case when p.signup_currency='diamonds' then p.signup_amount else 0 end,
   updated_at=now()
 where tournament_id=t.id and fc_signup_gross>=case when p.signup_currency='fc' then p.signup_amount else 0 end
 and diamond_signup_gross>=case when p.signup_currency='diamonds' then p.signup_amount else 0 end;
 if not found then raise exception 'No se pudo conciliar el fondo de inscripción'; end if;
 update public.dfc_z37_tournament_players set signup_cancelled_at=clock_timestamp()
 where tournament_id=t.id and user_id=uid;
 return jsonb_build_object('status','cancelled');
end $$;
revoke all on function public.dfc_z40_decline_tournament_entry(uuid) from public,anon;
grant execute on function public.dfc_z40_decline_tournament_entry(uuid) to authenticated;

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
  if v_count < v_event.min_players then
    return dfc_private.close_tournament_registration(p_tournament);
  end if;

  -- A concurrent seat acquisition may race the check; the next tick reconciles it.
  if exists (
    select 1 from public.dfc_z37_tournament_players p
    join public.rf_domino_seats s on s.user_id = p.user_id
    where p.tournament_id = p_tournament and p.entry_confirmed_at is not null
      and p.signup_cancelled_at is null and p.status = 'registered'
  ) then return 'waiting_for_seats'; end if;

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

  insert into public.rf_domino_seats(table_id, user_id, seat_no, table_balance, is_ready, last_seen_at)
  select t.engine_table_id, p.user_id,
    row_number() over (partition by t.id order by p.entry_confirmed_at, p.registered_at, p.user_id),
    0, true, clock_timestamp()
  from public.dfc_z37_tournament_players p
  join public.dfc_z39_tournament_tables t on t.tournament_id = p.tournament_id and t.id = p.seat_table_id
  where p.tournament_id = p_tournament and p.entry_confirmed_at is not null
    and p.signup_cancelled_at is null and p.status = 'registered'
  order by t.table_no, p.entry_confirmed_at, p.registered_at, p.user_id
  on conflict (user_id) do nothing;
  get diagnostics v_inserted = row_count;
  if v_inserted <> v_count then raise lock_not_available; end if;

  update public.dfc_z37_tournament_players set status = 'playing', diamonds_remaining = v_event.diamond_initial
   where tournament_id = p_tournament and entry_confirmed_at is not null
     and signup_cancelled_at is null and status = 'registered';
  update public.dfc_z37_tournament_funds
     set diamond_issued_total = diamond_issued_total + v_event.diamond_initial * v_count, updated_at = now()
   where tournament_id = p_tournament;
  if not found then raise exception 'Faltan los fondos del torneo %', p_tournament; end if;

  update public.dfc_z37_tournaments set state = 'running', updated_at = now() where id = p_tournament;
  return 'running';
exception when lock_not_available then
  return 'busy';
end;
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_entry_catalog()
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select to_jsonb(s) || jsonb_build_object(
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
    'rebuy_prizes', dfc_private.tournament_allocate_prizes(budget.bonus_fc,t.prize_pct),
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
$function$
;
