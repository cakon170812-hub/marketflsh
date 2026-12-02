begin;

-- Inactive in the regular lobby. Tournament entry allocates boards and seats.
insert into public.rf_domino_configs (
  id, name, mode, active, min_entry, hand_stake, commission_pct,
  pass_fee, min_continue_balance, turn_seconds, shuffle_seconds
)
values (30039, 'Torneo Z39', 'normal', false, 0.001, 0, 0, 0, 0, 15, 14);

alter table dfc_private.tournament_tables
  add column engine_table_id bigint unique references public.rf_domino_tables(id),
  add column engine_hand_id bigint unique references public.rf_domino_hands(id);

create function dfc_private.tournament_guard_legacy_funding()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  balance numeric;
begin
  if tg_table_name = 'rf_domino_seats' then
    balance := new.table_balance;
  else
    balance := new.balance;
  end if;
  if balance <> 0 and exists (
    select 1 from dfc_private.tournament_tables t where t.engine_table_id = new.table_id
  ) then
    raise exception 'La mesa de torneo administra su propio saldo';
  end if;
  return new;
end;
$$;

create trigger dfc_z39_tournament_guard_fc
before insert or update of table_id, table_balance on public.rf_domino_seats
for each row execute function dfc_private.tournament_guard_legacy_funding();

create trigger dfc_z39_tournament_guard_diamonds
before insert or update of table_id, balance on public.dfc_z16_table_diamond_wallet
for each row execute function dfc_private.tournament_guard_legacy_funding();

create function dfc_private.tournament_engine_hand_finished()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  update dfc_private.tournament_tables set hand_active = false
  where engine_table_id = new.table_id and engine_hand_id = new.id and hand_active;
  return null;
end;
$$;

create trigger dfc_z39_tournament_engine_hand_finished
after update of status on public.rf_domino_hands
for each row when (new.status = 'settled' and old.status is distinct from new.status)
execute function dfc_private.tournament_engine_hand_finished();

create function public.dfc_z39_tournament_enter_table(p_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
  board dfc_private.tournament_tables%rowtype;
  player_diamonds bigint;
  assigned integer;
  ready integer;
  seat_number smallint;
  actual_hand bigint;
  engine_table bigint;
begin
  if player is null then raise exception 'Inicia sesión para entrar'; end if;

  perform 1 from public.dfc_z37_tournaments t
  where t.id = p_id and t.state = 'running' for update;
  if not found then raise exception 'El torneo todavía no está en juego'; end if;

  select b.* into board
  from public.dfc_z37_tournament_players p
  join dfc_private.tournament_tables b on b.id = p.seat_table_id and b.tournament_id = p.tournament_id
  where p.tournament_id = p_id and p.user_id = player and p.status = 'playing'
    and p.checked_in_at is not null and p.refunded_at is null and b.active;
  if not found then raise exception 'No tienes una mesa asignada en este torneo' using errcode = '42501'; end if;

  select p.diamonds_remaining into strict player_diamonds
  from public.dfc_z37_tournament_players p where p.tournament_id = p_id and p.user_id = player;

  if board.engine_table_id is null then
    -- The number is internal to this config. The visible table number belongs to the tournament.
    perform pg_advisory_xact_lock(1242990000::bigint + 30039);
    insert into public.rf_domino_tables (config_id, table_no)
    values (30039, (select coalesce(max(table_no), 0) + 1 from public.rf_domino_tables where config_id = 30039))
    returning id into engine_table;
    insert into public.rf_domino_012o_table_modes (table_id, game_mode, is_visible)
    values (engine_table, 'normal', false);
    update dfc_private.tournament_tables set engine_table_id = engine_table where id = board.id;
    board.engine_table_id := engine_table;
  end if;

  perform pg_advisory_xact_lock(1242900000::bigint + board.engine_table_id);

  if exists (select 1 from public.rf_domino_seats s
             where s.user_id = player and s.table_id <> board.engine_table_id) then
    raise exception 'Cierra tu otra mesa de dominó antes de entrar al torneo';
  end if;

  select pos into seat_number
  from (
    select p.user_id, row_number() over (order by p.registered_at, p.user_id) as pos
    from public.dfc_z37_tournament_players p
    where p.tournament_id = p_id and p.seat_table_id = board.id and p.status = 'playing'
  ) roster where roster.user_id = player;

  -- Resume keeps the original seat and does not create a second entry.
  insert into public.rf_domino_seats as current_seat
    (table_id, user_id, seat_no, table_balance, state, is_ready, last_seen_at)
  values (board.engine_table_id, player, seat_number, 0, 'active', true, clock_timestamp())
  on conflict (user_id) do update set state = 'active', is_ready = true, last_seen_at = excluded.last_seen_at
  where current_seat.table_id = excluded.table_id;
  if not found then raise exception 'Cierra tu otra mesa de dominó antes de entrar al torneo'; end if;

  select count(*)::integer, count(s.user_id)::integer into assigned, ready
  from public.dfc_z37_tournament_players p
  left join public.rf_domino_seats s on s.table_id = board.engine_table_id
    and s.user_id = p.user_id and s.state = 'active' and s.is_ready
  where p.tournament_id = p_id and p.seat_table_id = board.id and p.status = 'playing';

  -- Use the normal engine hand and roster. Its server scheduler completes the shuffle and deals.
  -- Subsequent hands will be started by the tournament rules after checking the hand result.
  if board.hand_no = 0 and ready = assigned and assigned between 2 and 4 then
    if dfc_private.tournament_begin_hand(board.id) is null then
      raise exception 'La mesa todavía no puede repartir';
    end if;
    insert into public.rf_domino_hands (table_id, status, pot, commission, play_starts_at)
    values (board.engine_table_id, 'shuffling', 0, 0, clock_timestamp() + interval '14 seconds')
    returning id into actual_hand;

    insert into public.rf_domino_hand_players (hand_id, user_id, seat_no, tiles)
    select actual_hand, s.user_id, s.seat_no, '[]'::jsonb
    from public.rf_domino_seats s
    join public.dfc_z37_tournament_players p on p.user_id = s.user_id
      and p.tournament_id = p_id and p.seat_table_id = board.id and p.status = 'playing'
    where s.table_id = board.engine_table_id and s.state = 'active' and s.is_ready
    order by s.seat_no;

    update dfc_private.tournament_tables set engine_hand_id = actual_hand where id = board.id;
  end if;

  return jsonb_build_object('table_id', board.engine_table_id, 'table_no', board.table_no,
    'assigned_players', assigned, 'ready_players', ready, 'diamonds', player_diamonds);
end;
$$;

revoke all on function dfc_private.tournament_guard_legacy_funding(),
  dfc_private.tournament_engine_hand_finished() from public, anon, authenticated;
revoke all on function public.dfc_z39_tournament_enter_table(uuid) from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_enter_table(uuid) to authenticated;

-- Keep normal seating and rewards unchanged for other engine tables.
CREATE OR REPLACE FUNCTION public.rf_domino_012p_guard_new_seat()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 PERFORM pg_advisory_xact_lock(1242900000::bigint+NEW.table_id);
 IF EXISTS (SELECT 1 FROM dfc_private.tournament_tables t WHERE t.engine_table_id=NEW.table_id) THEN
   IF NOT EXISTS (
     SELECT 1 FROM dfc_private.tournament_tables t
     JOIN public.dfc_z37_tournament_players p ON p.tournament_id=t.tournament_id AND p.seat_table_id=t.id
     JOIN public.dfc_z37_tournaments e ON e.id=t.tournament_id
     WHERE t.engine_table_id=NEW.table_id AND t.active AND e.state='running'
       AND p.user_id=NEW.user_id AND p.status='playing' AND p.refunded_at IS NULL
       AND p.checked_in_at IS NOT NULL
   ) THEN RAISE EXCEPTION 'El jugador no tiene asignación para esta mesa'; END IF;
   RETURN NEW;
 END IF;
 IF TG_OP='INSERT' THEN
   IF EXISTS(SELECT 1 FROM public.rf_domino_012o_table_modes m
             WHERE m.table_id=NEW.table_id AND m.is_visible=false)
   THEN RAISE EXCEPTION 'Esta mesa está desactivada por administración'; END IF;
 ELSIF OLD.table_id IS DISTINCT FROM NEW.table_id
      OR OLD.user_id IS DISTINCT FROM NEW.user_id
      OR (OLD.state IS DISTINCT FROM 'active' AND NEW.state='active') THEN
   IF EXISTS(SELECT 1 FROM public.rf_domino_012o_table_modes m
              WHERE m.table_id=NEW.table_id AND m.is_visible=false)
   THEN RAISE EXCEPTION 'Esta mesa está desactivada por administración'; END IF;
 END IF;
 RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.rf_domino_012x_vip_moves()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_receiver uuid;v_table bigint;v_sender_seat uuid;v_receiver_seat uuid;
 v_event text;v_credit boolean;v_admin boolean;v_after numeric(18,3);
 v_earned boolean;v_locked int;v_row record;
BEGIN
 IF NEW.user_id IS NULL OR NEW.hand_id IS NULL THEN RETURN NEW;END IF;
 SELECT h.table_id INTO v_table FROM public.rf_domino_hands h WHERE h.id=NEW.hand_id;
 IF EXISTS (SELECT 1 FROM dfc_private.tournament_tables t WHERE t.engine_table_id=v_table)
 THEN RETURN NEW; END IF;
 IF upper(trim(NEW.action::text)) IN('PASS','AUTO_PASS','BOT_PASS') THEN
  SELECT m.user_id INTO v_receiver FROM public.rf_domino_moves m
   WHERE m.hand_id=NEW.hand_id AND m.id<NEW.id
     AND upper(trim(m.action::text)) IN ('PLAY','AUTO_PLAY','BOT_PLAY')
     AND m.user_id<>NEW.user_id ORDER BY m.id DESC LIMIT 1;
  IF v_receiver IS NULL THEN RETURN NEW; END IF;
  v_event:='z15-pass:'||NEW.id::text;
  SELECT s.id INTO v_sender_seat FROM public.rf_domino_seats s
   JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
   WHERE s.user_id=NEW.user_id AND s.table_id=v_table
     AND s.state IN ('active','leave_after_hand');
  SELECT s.id INTO v_receiver_seat FROM public.rf_domino_seats s
   JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
   WHERE s.user_id=v_receiver AND s.table_id=v_table
     AND s.state IN ('active','leave_after_hand');
  IF v_sender_seat IS NOT NULL AND v_receiver_seat IS NOT NULL THEN
   -- Bloquear primero ambos asientos, siempre en orden estable; una salida
   -- concurrente esperará a que termine la jugada y no quitará su cartera.
   v_locked:=0;
   FOR v_row IN SELECT s.id FROM public.rf_domino_seats s
      JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
      WHERE s.id IN(v_sender_seat,v_receiver_seat) AND s.table_id=v_table
      ORDER BY s.id FOR UPDATE OF s LOOP
     v_locked:=v_locked+1;
   END LOOP;
   IF v_locked<>2 THEN v_sender_seat:=NULL;END IF;
  END IF;
  IF v_sender_seat IS NOT NULL AND v_receiver_seat IS NOT NULL THEN
   -- El sender y recipient comparten la misma mesa; la función toma los
   -- bloqueos en orden estable y el registro de la jugada impide duplicados.
   PERFORM 1 FROM public.dfc_z16_table_diamond_wallet w
     WHERE w.seat_id IN(v_sender_seat,v_receiver_seat)
     ORDER BY w.seat_id FOR UPDATE;
   INSERT INTO public.dfc_diamond_moves_z9
    (event_key,sender,recipient,amount,category,details)
   VALUES(v_event||':player',NEW.user_id,v_receiver,0.990,'PASS_TRANSFER',
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id,'wallet','table'))
   ON CONFLICT(event_key) DO NOTHING;
   v_credit:=FOUND;
   IF v_credit THEN
    PERFORM public.dfc_z16_table_delta(v_sender_seat,-0.990,
     v_event||':table:sender','PASS_TRANSFER');
    PERFORM public.dfc_z16_table_delta(v_receiver_seat,0.990,
     v_event||':table:recipient','PASS_TRANSFER');
   END IF;
   INSERT INTO public.dfc_diamond_moves_z9
    (event_key,sender,recipient,amount,category,details)
   VALUES(v_event||':admin',NEW.user_id,NULL,0.010,'PASS_ADMIN_FEE',
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id,'wallet','table'))
   ON CONFLICT(event_key) DO NOTHING;
   v_admin:=FOUND;
   IF v_admin THEN
    PERFORM public.dfc_z16_table_delta(v_sender_seat,-0.010,
     v_event||':table:admin','PASS_ADMIN_FEE');
   END IF;
  ELSE
   -- Fallback para manos con salidas a mitad de jugada y jugadores sin asiento.
   v_credit:=public.dfc_z9_diamond_transfer(NEW.user_id,v_receiver,0.990,
     v_event||':player','PASS_TRANSFER',false,
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id));
   v_admin:=public.dfc_z9_diamond_transfer(NEW.user_id,NULL,0.010,
     v_event||':admin','PASS_ADMIN_FEE',false,
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id));
  END IF;
  IF v_credit IS DISTINCT FROM v_admin THEN
   RAISE EXCEPTION 'La comisión de pase y el premio no coinciden; reversión total';END IF;
  IF v_admin THEN
   UPDATE public.dfc_z15_admin_diamond_vault
    SET balance=balance+0.010,updated_at=clock_timestamp()
    WHERE id=1 RETURNING balance INTO v_after;
   IF v_after IS NULL THEN RAISE EXCEPTION 'La cartera del Líder no está disponible';END IF;
   INSERT INTO public.dfc_z15_admin_diamond_ledger
    (event_key,delta,balance_after,movement_type,actor_id,target_id)
   VALUES(v_event||':admin',0.010,v_after,'COMISION_PASE',NEW.user_id,v_receiver);
  END IF;
 ELSIF upper(trim(NEW.action::text)) IN('PLAY','AUTO_PLAY','BOT_PLAY') THEN
  IF EXISTS(SELECT 1 FROM public.rf_domino_hand_players hp
    WHERE hp.hand_id=NEW.hand_id AND hp.user_id=NEW.user_id
     AND jsonb_typeof(hp.tiles)='array' AND jsonb_array_length(hp.tiles)=0) THEN
   SELECT s.id INTO v_sender_seat FROM public.rf_domino_seats s
    JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
    WHERE s.user_id=NEW.user_id AND s.table_id=v_table
      AND s.state IN ('active','leave_after_hand');
   IF v_sender_seat IS NOT NULL THEN
    INSERT INTO public.dfc_diamond_moves_z9
     (event_key,sender,recipient,amount,category,details)
    VALUES('last-tile:'||NEW.id::text,NULL,NEW.user_id,0.020,
      'ULTIMA_FICHA',jsonb_build_object('hand_id',NEW.hand_id,'wallet','table'))
    ON CONFLICT(event_key) DO NOTHING;
    v_earned:=FOUND;
    IF v_earned THEN
     PERFORM public.dfc_z16_table_delta(v_sender_seat,0.020,
        'last-tile:'||NEW.id::text||':table','ULTIMA_FICHA');
    END IF;
   ELSE
    PERFORM public.dfc_z9_diamond_transfer(NULL,NEW.user_id,0.020,
      'last-tile:'||NEW.id::text,'ULTIMA_FICHA',false,
      jsonb_build_object('hand_id',NEW.hand_id));
   END IF;
  END IF;
 END IF;
 RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.z32_domino_card_on_settle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s dfc_private.z32_domino_card_tariff%rowtype; v_amount numeric(18,3); v_kind text;
 v_request uuid; v_campaign uuid;
begin
 if new.status<>'settled' or old.status is not distinct from new.status or new.winner_user_id is null then return new; end if;
 if exists (select 1 from dfc_private.tournament_tables t where t.engine_table_id=new.table_id)
 then return new; end if;
 select * into s from dfc_private.z32_domino_card_tariff where id=1;
 if not found then return new; end if;
 case new.winner_reason
 when 'ULTIMA_FICHA' then
  if not s.domino_enabled then return new;end if;
  v_kind:='DOMINO';v_amount:=s.domino_fc;
 when 'TRANQUE_MENOS_PUNTOS' then
  if not s.tranque_enabled then return new;end if;
  v_kind:='TRANQUE';v_amount:=s.tranque_fc;
 when 'CAPICUA' then
  if not s.capicua_enabled then return new;end if;
  v_kind:='CAPICUA';v_amount:=round(greatest(coalesce(new.pot,0),0)*0.10,3);
 else return new;
 end case;
 if coalesce(v_amount,0)<=0 then return new;end if;
 if not exists(select 1 from public.rf_domino_hand_players where hand_id=new.id and user_id=new.winner_user_id and not exit_forfeit_prize) then
  raise exception 'Ganador no elegible de mano %',new.id;
 end if;
 v_request:=md5('Z32-'||v_kind||'-CARD-HAND:'||new.id::text)::uuid;
 -- Preservar identificador histórico de Dominó para no duplicar
 if v_kind='DOMINO' then v_request:=md5('Z32-DOMINO-CARD-HAND:'||new.id::text)::uuid;end if;
 insert into public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
 values(v_request,null,v_amount,false,ARRAY[]::text[],1)
 on conflict(request_id) do nothing returning id into v_campaign;
 if v_campaign is null then return new;end if;
 insert into public.dfc_z31_gift_cards(campaign_id,recipient_id,amount,origin_name,origin_detail)
 values(v_campaign,new.winner_user_id,v_amount,
    case v_kind when 'CAPICUA' then 'Tarjeta Capicúa' when 'TRANQUE' then 'Tarjeta Tranque' else 'Tarjeta Dominó' end,
    'Mano '||new.id);
 return new;
end $function$;

commit;
