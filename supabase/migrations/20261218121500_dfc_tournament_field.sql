CREATE OR REPLACE FUNCTION public.rf_domino_012p_autostand_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_needed numeric(18,3);v_points boolean;v_cfg public.rf_domino_configs%rowtype;
BEGIN
 IF EXISTS (SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=NEW.table_id) THEN RETURN NEW; END IF;
 IF NEW.status<>'settled' OR OLD.status='settled' THEN RETURN NEW; END IF;
 -- Z37 points boards need not have a legacy table-mode row; end-of-match
 -- decisions and funding belong to the points replay flow, not classic autostand.
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m
           WHERE m.engine_table_id=NEW.table_id AND m.state IN ('playing','settled')) THEN RETURN NEW; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m
           WHERE m.table_id=NEW.table_id AND m.status='active') THEN RETURN NEW; END IF;
 SELECT c.* INTO v_cfg FROM public.rf_domino_tables t JOIN public.rf_domino_configs c
 ON c.id=t.config_id WHERE t.id=NEW.table_id;
 SELECT coalesce(m.game_mode='points',false),greatest(v_cfg.min_entry,coalesce(m.entry_stake,v_cfg.hand_stake))
 INTO v_points,v_needed FROM public.rf_domino_012o_table_modes m WHERE m.table_id=NEW.table_id;
 IF coalesce(v_points,false) THEN
   -- Final de una partida por puntos: lo maneja el trigger sobre matches.
   RETURN NEW;
 END IF;
 v_needed:=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake);
 UPDATE public.rf_domino_seats s SET state='leave_after_hand',is_ready=false
 WHERE s.table_id=NEW.table_id AND s.state='active' AND s.table_balance<v_needed;
 RETURN NEW;
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z29_mark_exit_after_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF EXISTS (SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=NEW.table_id) THEN RETURN NEW; END IF;
 IF NEW.status='settled' AND OLD.status IN ('playing','shuffling') AND NOT exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=NEW.table_id and m.state='playing')
    AND NOT exists(select 1 from public.rf_domino_012n_matches m where m.table_id=NEW.table_id and m.status='active') THEN
  UPDATE public.rf_domino_seats s
  SET state='leave_after_hand',is_ready=false
  FROM public.dfc_z29_table_presence p
  WHERE p.user_id=s.user_id AND p.table_id=NEW.table_id
    AND p.pending_hand_id=NEW.id AND p.inside_table=false
    AND s.table_id=NEW.table_id AND s.state='active';
 END IF;
 RETURN NEW;
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_cleanup_stale_v184(p_stale_seconds integer DEFAULT 8)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  r record;
  v_live boolean;
  v_cleaned integer:=0;
  v_limit interval:=make_interval(secs=>greatest(coalesce(p_stale_seconds,8),900));
begin
  for r in
    select ds.*
    from public.rf_domino_seats ds
    where ds.state='active' and not exists (select 1 from public.dfc_z39_tournament_tables where engine_table_id=ds.table_id)
      -- Los bots no usan navegador; su presencia la controla el worker.
      and not exists (select 1 from public.rf_domino_bot_instances_v18 bi
                      where bi.user_id=ds.user_id)
      and coalesce(ds.last_seen_at,ds.joined_at,now()-interval '1 hour')
          < now()-v_limit
    for update skip locked
  loop
    select exists(
      select 1
      from public.rf_domino_hands dh
      join public.rf_domino_hand_players hp
        on hp.hand_id=dh.id
       and hp.user_id=r.user_id
      where dh.table_id=r.table_id
        and dh.status in ('shuffling','playing')
    )
    into v_live;

    if not v_live then
      -- Después de 15 minutos sin partida activa, liberar mediante motor oficial.
      perform public.rf_domino_return_seat_v11(r.id,'Asiento liberado por ausencia prolongada');
      v_cleaned:=v_cleaned+1;
    end if;
    -- En una partida en curso, conservar el asiento real y dejar que
    -- rf_domino_tick_v11 haga la jugada automática al vencer el turno.
  end loop;

  return v_cleaned;
end
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_return_seat_v11(p_seat_id uuid, p_reason text DEFAULT 'Salida de mesa'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.rf_domino_seats;
begin
  select * into s from public.rf_domino_seats where id=p_seat_id for update;
  if not found then return; end if;
  if exists(select 1 from public.dfc_z37_points_matches where engine_table_id=s.table_id and state='playing') then
    return;
  end if;
  -- Confirmed entrants keep their seats until the tournament engine changes their status.
  if exists (select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments e on e.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=e.id and p.user_id=s.user_id
    where t.engine_table_id=s.table_id and e.state='running' and p.seat_table_id=t.id
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
      and p.status in ('playing','rebuy_window')) then return; end if;
  if s.table_balance<>0 then
    perform dfc_private.settle_pass_wallet(s.user_id,s.table_balance);
    perform public.rf_add_ledger(s.user_id,s.table_balance,case when s.table_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,p_reason,auth.uid());
  end if;
  delete from public.rf_domino_seats where id=s.id;
end $function$
;
CREATE OR REPLACE FUNCTION dfc_private.table_gems_045(tid bigint, hid bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('id',t.tournament_id,'table',tid,'hand',hid,
 'field',(select jsonb_build_object('total',count(*),'remaining',
   count(*) filter(where p.status in ('registered','playing','rebuy_window','champion')),
   'champion',coalesce(bool_or(p.status='champion'),false))
   from public.dfc_z37_tournament_players p where p.tournament_id=t.tournament_id
   and p.entry_confirmed_at is not null and p.signup_cancelled_at is null),
 'design',coalesce((select design from public.dfc_orbita_config where tournament_id=t.tournament_id),'Órbita'),
 'balances',(select jsonb_object_agg(s.user_id,p.diamonds_remaining)
  from public.rf_domino_seats s join public.dfc_z37_tournament_players p
   on p.tournament_id=t.tournament_id and p.seat_table_id=t.id and p.user_id=s.user_id
  where s.table_id=tid and s.state='active' and p.signup_cancelled_at is null),
 'passes',(select jsonb_agg(jsonb_build_object('key',m.id::text,'from',m.user_id,
  'to',e.metadata->>'recipient','paid',-e.diamond_delta) order by m.id)
  from public.rf_domino_moves m join public.dfc_z37_financial_events e
  on e.external_request_id=md5('DFC-Z39-TOURNAMENT-PASS:'||m.id||':payer')::uuid
  and e.tournament_id=t.tournament_id and e.user_id=m.user_id
  and e.event_type='diamond_pass' and e.diamond_delta<0
  where m.hand_id=hid and m.action in ('PASS','AUTO_PASS')
  and m.created_at>=statement_timestamp()-interval '20 seconds'
  and exists(select 1 from public.rf_domino_hands h where h.id=hid and h.table_id=tid)))
 from public.dfc_z39_tournament_tables t where t.engine_table_id=tid
$function$
;
create or replace function public.dfc_tournament_roster_046(p_event uuid)
returns table(player_name text,confirmed boolean)
language sql stable security definer set search_path='' as $$
 select coalesce(nullif(trim(concat_ws(' ',r.first_name,r.last_name)),''),'Jugador'),p.entry_confirmed_at is not null
 from public.dfc_z37_tournaments e join public.dfc_z37_tournament_players p on p.tournament_id=e.id
 left join public.rf_profiles r on r.id=p.user_id
 where auth.uid() is not null and e.id=p_event and e.visible and e.archived_at is null
 and e.state in ('open','scheduled','locked','running') and p.signup_cancelled_at is null
 order by p.registered_at,p.user_id
$$;
revoke all on function public.dfc_tournament_roster_046(uuid) from public,anon;
grant execute on function public.dfc_tournament_roster_046(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.dfc_z29_table_screen(p_table_id bigint, p_inside boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_hand bigint; v_seat uuid; v_old public.dfc_z29_table_presence%rowtype;
BEGIN
 IF v_uid IS NULL OR p_table_id IS NULL OR p_inside IS NULL THEN
  RAISE EXCEPTION 'Sesión, mesa o presencia inválida';
 END IF;
 PERFORM pg_advisory_xact_lock(1243000000::bigint+p_table_id);
 SELECT s.id INTO v_seat FROM public.rf_domino_seats s
 WHERE s.user_id=v_uid AND s.table_id=p_table_id AND s.state='active' FOR UPDATE;
 IF v_seat IS NULL THEN
  RETURN jsonb_build_object('ok',false,'reason','sin_asiento_activo');
 END IF;
 SELECT h.id INTO v_hand FROM public.rf_domino_hands h
 WHERE h.table_id=p_table_id AND h.status IN ('shuffling','playing')
 AND EXISTS (SELECT 1 FROM public.rf_domino_hand_players hp
             WHERE hp.hand_id=h.id AND hp.user_id=v_uid)
 ORDER BY h.id DESC LIMIT 1;
 SELECT * INTO v_old FROM public.dfc_z29_table_presence WHERE user_id=v_uid FOR UPDATE;
 IF exists(select 1 from public.dfc_z39_tournament_tables m join public.dfc_z37_tournaments e on e.id=m.tournament_id where m.engine_table_id=p_table_id and e.state='running') THEN
  IF NOT p_inside OR v_old.inside_table IS DISTINCT FROM true OR v_old.table_id IS DISTINCT FROM p_table_id THEN
   INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
   VALUES(v_uid,p_table_id,NOT p_inside,clock_timestamp())
   ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,auto_mode=excluded.auto_mode,updated_at=excluded.updated_at;
  END IF;
  INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  VALUES(v_uid,p_table_id,p_inside,NULL,case when not p_inside then clock_timestamp() end,clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,inside_table=excluded.inside_table,
   pending_hand_id=NULL,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at;
  RETURN jsonb_build_object('ok',true,'inside_table',p_inside,'status',case when p_inside then 'playing' else 'tournament_auto' end);
 END IF;
 IF p_inside THEN
  -- Cancelar retirada solo si aún sigue viva la mano que originó la ausencia.
  -- Si ya terminó, NO resucitar el asiento de forma silenciosa.
  IF v_old.pending_hand_id IS NOT NULL AND
      v_old.pending_hand_id IS DISTINCT FROM v_hand THEN
   RETURN jsonb_build_object('ok',false,'reason','mano_terminada_requiere_nueva_entrada');
  END IF;
  INSERT INTO public.dfc_z29_table_presence
   (user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  VALUES(v_uid,p_table_id,true,NULL,NULL,clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
    inside_table=true,pending_hand_id=NULL,left_screen_at=NULL,updated_at=clock_timestamp();
  -- Este control corresponde a AUSENCIA de pantalla, no al modo auto voluntario.
  IF v_old.pending_hand_id IS NOT NULL THEN
   INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
   VALUES(v_uid,p_table_id,false,clock_timestamp())
   ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
      auto_mode=false,updated_at=clock_timestamp();
  END IF;
  RETURN jsonb_build_object('ok',true,'inside_table',true,'withdrawal_cancelled',v_old.pending_hand_id IS NOT NULL);
 ELSE
  IF v_hand IS NULL THEN
   -- No existe mano viva: devolver saldo inmediatamente por la ruta contable existente.
   PERFORM public.rf_domino_return_seat_v11(v_seat,'Salida de pantalla Z29, sin mano activa');
   DELETE FROM public.dfc_z29_table_presence WHERE user_id=v_uid;
   RETURN jsonb_build_object('ok',true,'seat_released',true);
  END IF;
  INSERT INTO public.dfc_z29_table_presence
   (user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  VALUES(v_uid,p_table_id,false,v_hand,clock_timestamp(),clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
    inside_table=false,pending_hand_id=excluded.pending_hand_id,
    left_screen_at=excluded.left_screen_at,updated_at=clock_timestamp();
  INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
  VALUES(v_uid,p_table_id,true,clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
    auto_mode=true,updated_at=clock_timestamp();
  RETURN jsonb_build_object('ok',true,'inside_table',false,'pending_hand_id',v_hand);
 END IF;
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z29_request_leave(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_hand bigint; v_seat uuid; v_state text;
BEGIN
 IF v_uid IS NULL OR p_table_id IS NULL THEN RAISE EXCEPTION 'Sesión o mesa inválida'; END IF;
 PERFORM pg_advisory_xact_lock(1243000000::bigint+p_table_id);
 SELECT id,state INTO v_seat,v_state FROM public.rf_domino_seats
  WHERE user_id=v_uid AND table_id=p_table_id FOR UPDATE;
 IF v_seat IS NULL THEN RETURN jsonb_build_object('ok',true,'status','already_out'); END IF;
 IF v_state<>'active' THEN RETURN jsonb_build_object('ok',false,'status','seat_not_active'); END IF;
 IF exists(select 1 from public.dfc_z39_tournament_tables m join public.dfc_z37_tournaments e on e.id=m.tournament_id where m.engine_table_id=p_table_id and e.state='running') THEN RETURN public.dfc_z29_table_screen(p_table_id,false); END IF;
 SELECT h.id INTO v_hand FROM public.rf_domino_hands h
 WHERE h.table_id=p_table_id AND h.status IN ('shuffling','playing')
 AND EXISTS(SELECT 1 FROM public.rf_domino_hand_players hp
   WHERE hp.hand_id=h.id AND hp.user_id=v_uid)
 ORDER BY h.id DESC LIMIT 1;
 IF v_hand IS NULL THEN
   -- No iniciar una mano simultánea: requiere serialización con el motor de inicio.
   -- Ruta antigua de devolución, solo si NO hay ninguna mano viva de la mesa.
   IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
        WHERE h.table_id=p_table_id AND h.status IN ('shuffling','playing')) THEN
     RETURN jsonb_build_object('ok',false,'status','hand_transition_retry');
   END IF;
   PERFORM public.rf_domino_return_seat_v11(v_seat,'Salida Z29 sin mano activa');
   DELETE FROM public.dfc_z29_table_presence WHERE user_id=v_uid AND table_id=p_table_id;
   DELETE FROM public.dfc_z11_seat_control WHERE user_id=v_uid AND table_id=p_table_id;
   RETURN jsonb_build_object('ok',true,'status','exited');
 END IF;
 INSERT INTO public.dfc_z29_table_presence
 (user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
 VALUES(v_uid,p_table_id,false,v_hand,clock_timestamp(),clock_timestamp())
 ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
 inside_table=false,pending_hand_id=excluded.pending_hand_id,
 left_screen_at=excluded.left_screen_at,updated_at=clock_timestamp();
 INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
 VALUES(v_uid,p_table_id,true,clock_timestamp())
 ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
 auto_mode=true,updated_at=clock_timestamp();
 RETURN jsonb_build_object('ok',true,'status','automatic_until_hand_ends',
  'pending_hand_id',v_hand);
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_back_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  sid uuid;
  live boolean:=false;
begin
  if uid is not null and exists(select 1 from public.dfc_z39_tournament_tables m join public.dfc_z37_tournaments e on e.id=m.tournament_id where m.engine_table_id=p_table_id and e.state='running') then
    perform public.dfc_z29_table_screen(p_table_id,false);
    return;
  end if;
  select ds.id
  into sid
  from public.rf_domino_seats ds
  where ds.table_id=p_table_id
    and ds.user_id=uid
  for update;

  if sid is null then return; end if;

  select exists(
    select 1
    from public.rf_domino_hands dh
    join public.rf_domino_hand_players hp
      on hp.hand_id=dh.id
     and hp.user_id=uid
    where dh.table_id=p_table_id
      and dh.status in ('shuffling','playing')
  )
  into live;

  if live then
    update public.rf_domino_seats
    set state='leave_after_hand',
        last_seen_at=now()
    where id=sid;
  else
    perform public.rf_domino_return_seat_v11(
      sid,
      'Atrás / salida entre manos'
    );
  end if;
end
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_exit_now_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  s public.rf_domino_seats;
  h_id bigint;
begin
  if uid is not null and exists(select 1 from public.dfc_z39_tournament_tables m join public.dfc_z37_tournaments e on e.id=m.tournament_id where m.engine_table_id=p_table_id and e.state='running') then
    perform public.dfc_z29_table_screen(p_table_id,false);
    return;
  end if;
  if uid is null then
    raise exception 'Sesión requerida';
  end if;

  perform pg_advisory_xact_lock(1243000000::bigint+p_table_id);

  select ds.*
  into s
  from public.rf_domino_seats ds
  where ds.table_id=p_table_id
    and ds.user_id=uid
  for update;

  if not found then
    return;
  end if;

  update public.dfc_z37_points_participants p
  set absent_at=coalesce(p.absent_at,clock_timestamp())
  from public.dfc_z37_points_matches m
  where m.id=p.match_id and m.engine_table_id=p_table_id and m.state='playing' and p.user_id=uid;
  if found then return; end if;

  select dh.id
  into h_id
  from public.rf_domino_hands dh
  where dh.table_id=p_table_id
    and dh.status in ('shuffling','playing')
    and exists(
      select 1
      from public.rf_domino_hand_players hp
      where hp.hand_id=dh.id
        and hp.user_id=uid
    )
  order by dh.id desc
  limit 1;

  if h_id is null then
    perform public.rf_domino_return_seat_v11(
      s.id,
      'Salida inmediata de mesa'
    );
    return;
  end if;

  update public.rf_domino_hand_players hp
  set left_table=true,
      exit_forfeit_prize=false,
      detached_balance=round(coalesce(hp.detached_balance,0)+s.table_balance,3)
  where hp.hand_id=h_id
    and hp.user_id=uid;

  -- El asiento queda disponible inmediatamente para otro usuario.
  delete from public.rf_domino_seats
  where id=s.id;
end
$function$
;