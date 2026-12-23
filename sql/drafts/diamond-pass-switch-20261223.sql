-- CANDIDATO: interruptor de diamantes, sin cambiar las tarifas FC ni el bono de última ficha.
-- El valor histórico es true; no se cambia ninguna mesa automáticamente.
begin;
create table if not exists dfc_private.diamond_pass_rules (
  kind text not null check (kind in ('regular','points','tournament')),
  config_key text not null,
  enabled boolean not null default true,
  primary key(kind,config_key)
);
alter table dfc_private.diamond_pass_rules enable row level security;
revoke all on dfc_private.diamond_pass_rules from public, anon, authenticated;
create table if not exists dfc_private.diamond_pass_hand_rules (
  hand_id bigint primary key references public.rf_domino_hands(id) on delete cascade,
  enabled boolean not null
);
alter table dfc_private.diamond_pass_hand_rules enable row level security;
revoke all on dfc_private.diamond_pass_hand_rules from public, anon, authenticated;

create or replace function dfc_private.diamond_pass_for_hand(p_hand bigint)
returns boolean language sql stable security definer set search_path=''
as $$
  select coalesce((select enabled from dfc_private.diamond_pass_hand_rules where hand_id=p_hand),true)
$$;
revoke all on function dfc_private.diamond_pass_for_hand(bigint) from public, anon, authenticated;

create or replace function dfc_private.freeze_diamond_pass_hand_rule()
returns trigger language plpgsql security definer set search_path=''
as $$
declare rule_kind text; rule_key text; enabled_now boolean;
begin
  select 'tournament',tournament_id::text into rule_kind,rule_key
  from public.dfc_z39_tournament_tables where engine_table_id=new.table_id;
  if not found then
    select 'points',config_id::text into rule_kind,rule_key
    from public.dfc_z37_points_matches where engine_table_id=new.table_id
      and state in ('playing','waiting') order by created_at desc,id desc limit 1;
  end if;
  if not found then
    select 'regular',config_id::text into rule_kind,rule_key
    from public.rf_domino_tables where id=new.table_id;
  end if;
  select enabled into enabled_now from dfc_private.diamond_pass_rules
    where kind=rule_kind and config_key=rule_key;
  insert into dfc_private.diamond_pass_hand_rules(hand_id,enabled)
    values(new.id,coalesce(enabled_now,true)) on conflict(hand_id) do nothing;
  return new;
end
$$;
revoke all on function dfc_private.freeze_diamond_pass_hand_rule() from public, anon, authenticated;
drop trigger if exists dfc_freeze_diamond_pass_hand_rule on public.rf_domino_hands;
create trigger dfc_freeze_diamond_pass_hand_rule after insert on public.rf_domino_hands
for each row execute function dfc_private.freeze_diamond_pass_hand_rule();

create or replace function public.dfc_admin_diamond_pass_rules()
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare answer jsonb;
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then raise exception 'Acceso no autorizado'; end if;
  select coalesce(jsonb_agg(to_jsonb(x)||jsonb_build_object('enabled',coalesce(r.enabled,true)) order by x.kind,x.name),'[]'::jsonb)
  into answer from (
    select 'regular'::text kind,id::text config_key,name,case when mode='paid_pass' then 'Pintintín' else 'Por gane' end modality, true editable
    from public.rf_domino_configs c where dfc_private.z405_regular_config(c.id)
      and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id)
    union all
    select 'points',id::text,name,case when scoring_mode='individual' then 'Por puntos individual' else 'Por puntos unidos' end,true
    from public.dfc_z37_points_configs where archived_at is null
    union all
    select 'tournament',id::text,name,'Torneo',state in ('draft','open')
    from public.dfc_z37_tournaments where archived_at is null and state in ('draft','open','locked','running')
  ) x left join dfc_private.diamond_pass_rules r using(kind,config_key);
  return answer;
end
$$;
revoke all on function public.dfc_admin_diamond_pass_rules() from public, anon;
grant execute on function public.dfc_admin_diamond_pass_rules() to authenticated;
create or replace function public.dfc_admin_set_diamond_pass_rule(p_kind text,p_key text,p_enabled boolean)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then raise exception 'Acceso no autorizado'; end if;
  if p_enabled is null or p_key is null then raise exception 'Configuración inválida'; end if;
  if p_kind='regular' then
    perform 1 from public.rf_domino_configs c where c.id::text=p_key and dfc_private.z405_regular_config(c.id)
      and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id) for update;
  elsif p_kind='points' then
    perform 1 from public.dfc_z37_points_configs where id::text=p_key and archived_at is null for update;
  elsif p_kind='tournament' then
    perform 1 from public.dfc_z37_tournaments where id::text=p_key and archived_at is null and state in ('draft','open') for update;
  else raise exception 'Modalidad no válida';
  end if;
  if not found then raise exception 'Mesa no disponible; los torneos iniciados no cambian sus reglas'; end if;
  insert into dfc_private.diamond_pass_rules(kind,config_key,enabled) values(p_kind,p_key,p_enabled)
    on conflict(kind,config_key) do update set enabled=excluded.enabled;
  return p_enabled;
end
$$;
revoke all on function public.dfc_admin_set_diamond_pass_rule(text,text,boolean) from public, anon;
grant execute on function public.dfc_admin_set_diamond_pass_rule(text,text,boolean) to authenticated;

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
 IF EXISTS (
   SELECT 1 FROM public.rf_domino_hands h JOIN public.dfc_z39_tournament_tables t ON t.engine_table_id=h.table_id
   WHERE h.id=NEW.hand_id
 ) THEN RETURN NEW; END IF;
 SELECT h.table_id INTO v_table FROM public.rf_domino_hands h WHERE h.id=NEW.hand_id;
 IF upper(trim(NEW.action::text)) IN('PASS','AUTO_PASS','BOT_PASS') THEN
  IF NOT dfc_private.diamond_pass_for_hand(NEW.hand_id) THEN RETURN NEW; END IF;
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
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.charge_tournament_diamond_pass()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_event record;
  v_sender_balance bigint;
  v_paid bigint;
  v_payer_key uuid := md5('DFC-Z39-TOURNAMENT-PASS:' || new.id || ':payer')::uuid;
  v_receiver_key uuid := md5('DFC-Z39-TOURNAMENT-PASS:' || new.id || ':receiver')::uuid;
begin
  if exists(select 1 from dfc_private.tournament_finals where hand_id=new.hand_id) then return new; end if;
  if not dfc_private.diamond_pass_for_hand(new.hand_id) then return new; end if;
  -- The dealer has already verified it was a legal pass and locked the hand.
  select event.id, event.diamond_pass_cost, event.max_negative_diamonds, h.last_play_user_id as receiver
    into v_event
  from public.rf_domino_hands h
  join public.dfc_z39_tournament_tables t on t.engine_table_id = h.table_id
  join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
  join public.rf_domino_hand_players hp on hp.hand_id = h.id and hp.user_id = h.last_play_user_id
  where h.id = new.hand_id and h.status = 'playing' and h.last_play_user_id <> new.user_id;
  if not found then return new; end if;

  -- Lock the two participants consistently, including an auto-passing player
  -- who has left their seat but is still part of this hand.
  perform 1 from public.dfc_z37_tournament_players
   where tournament_id = v_event.id and user_id in (new.user_id, v_event.receiver)
   order by user_id for update;
  select diamonds_remaining into strict v_sender_balance
  from public.dfc_z37_tournament_players
  where tournament_id = v_event.id and user_id = new.user_id;

  v_paid := greatest(0, least(v_event.diamond_pass_cost::numeric,
    v_sender_balance::numeric + v_event.max_negative_diamonds))::bigint;

  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata
  ) values (
    v_event.id, new.user_id, v_payer_key, 'diamond_pass', -v_paid,
    jsonb_build_object('hand_id',new.hand_id,'move_id',new.id,'recipient',v_event.receiver,
      'cost',v_event.diamond_pass_cost,'paid',v_paid)
  ) on conflict (external_request_id) do nothing;
  if not found or v_paid = 0 then return new; end if;

  update public.dfc_z37_tournament_players set diamonds_remaining = diamonds_remaining - v_paid
   where tournament_id = v_event.id and user_id = new.user_id;
  update public.dfc_z37_tournament_players set diamonds_remaining = diamonds_remaining + v_paid
   where tournament_id = v_event.id and user_id = v_event.receiver;
  if not found then raise exception 'Falta el destinatario del pase del torneo'; end if;

  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata
  ) values (
    v_event.id, v_event.receiver, v_receiver_key, 'diamond_pass', v_paid,
    jsonb_build_object('hand_id',new.hand_id,'move_id',new.id,'sender',new.user_id)
  );
  return new;
end;
$function$
;
commit;
