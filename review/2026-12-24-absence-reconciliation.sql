-- REVIEW ONLY: preserve tournament seats; reconcile ordinary departures after settlement.
BEGIN;
CREATE OR REPLACE FUNCTION public.dfc_z29_finish_departures()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; v_seat uuid; v_done integer:=0; v_wait integer:=0; v_errors jsonb:='[]'::jsonb;
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role'
  AND session_user NOT IN ('postgres','supabase_admin') THEN
  RAISE EXCEPTION 'Solo mantenimiento del servidor';
 END IF;
 FOR r IN SELECT user_id,table_id,pending_hand_id FROM public.dfc_z29_table_presence
  WHERE inside_table=false AND pending_hand_id IS NOT NULL
    AND NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t WHERE t.engine_table_id=dfc_z29_table_presence.table_id)
  ORDER BY table_id,user_id LIMIT 100 LOOP
  BEGIN
   PERFORM pg_advisory_xact_lock(1243000000::bigint+r.table_id);
   IF NOT pg_try_advisory_xact_lock(1241000000::bigint+r.table_id) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t WHERE t.engine_table_id=r.table_id) THEN CONTINUE;END IF;
   IF NOT EXISTS (SELECT 1 FROM public.dfc_z29_table_presence p
     WHERE p.user_id=r.user_id AND p.table_id=r.table_id AND p.pending_hand_id=r.pending_hand_id
       AND NOT p.inside_table) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m
     WHERE m.engine_table_id=r.table_id AND m.state='playing') THEN
     v_wait:=v_wait+1; CONTINUE;
   END IF;
   IF EXISTS (SELECT 1 FROM public.rf_domino_hands h
      WHERE h.id=r.pending_hand_id AND h.table_id=r.table_id
      AND h.status IN ('playing','shuffling')) THEN
    v_wait:=v_wait+1; CONTINUE;
   END IF;
   IF NOT EXISTS (SELECT 1 FROM public.rf_domino_hands h
      WHERE h.id=r.pending_hand_id AND h.table_id=r.table_id AND h.status='settled') THEN
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('user_id',r.user_id,
      'table_id',r.table_id,'reason','mano_sin_liquidacion_confirmada'));
    CONTINUE;
   END IF;
   -- Una partida de puntos que sigue activa requiere su propia liquidación:
   -- no retirar de manera unilateral el dinero reservado en el bote.
   IF EXISTS (SELECT 1 FROM public.rf_domino_012n_matches m
     WHERE m.table_id=r.table_id AND m.status='active') THEN
    v_wait:=v_wait+1; CONTINUE;
   END IF;
   IF EXISTS (SELECT 1 FROM public.rf_domino_hands h
     JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id
     WHERE h.table_id=r.table_id AND hp.user_id=r.user_id
       AND h.status IN ('playing','shuffling')) THEN
    v_wait:=v_wait+1; CONTINUE;
   END IF;
   IF EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=r.table_id AND h.status='settled' AND h.id=(SELECT max(id) FROM public.rf_domino_hands WHERE table_id=r.table_id) AND dfc_private.domino_result_waiting_candidate(h.id,clock_timestamp())) THEN v_wait:=v_wait+1;CONTINUE;END IF;
   SELECT s.id INTO v_seat FROM public.rf_domino_seats s
    WHERE s.user_id=r.user_id AND s.table_id=r.table_id FOR UPDATE;
   IF v_seat IS NOT NULL THEN
    PERFORM public.rf_domino_return_seat_v11(v_seat,'Retirada Z29 tras finalizar mano');
    IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE id=v_seat) THEN v_wait:=v_wait+1;CONTINUE;END IF;
   END IF;
   DELETE FROM public.dfc_z29_table_presence p
    WHERE p.user_id=r.user_id AND p.table_id=r.table_id
     AND p.pending_hand_id=r.pending_hand_id AND p.inside_table=false;
   DELETE FROM public.dfc_z11_seat_control c
    WHERE c.user_id=r.user_id AND c.table_id=r.table_id;
   v_done:=v_done+1;
  EXCEPTION WHEN OTHERS THEN
   v_errors:=v_errors||jsonb_build_array(jsonb_build_object('user_id',r.user_id,
    'table_id',r.table_id,'reason',left(SQLERRM,160)));
  END;
 END LOOP;
 RETURN jsonb_build_object('ok',jsonb_array_length(v_errors)=0,
   'returned_seats',v_done,'waiting',v_wait,'errors',v_errors);
END $function$;
CREATE OR REPLACE FUNCTION dfc_private.domino_auto_play_takeover()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_table bigint; v_pending bigint;
BEGIN
  SELECT table_id INTO v_table FROM public.rf_domino_hands WHERE id=NEW.hand_id AND status='playing';
  IF v_table IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=v_table AND s.user_id=NEW.user_id AND s.state='active'
  ) OR EXISTS (
    SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.table_id=v_table AND b.user_id=NEW.user_id
  ) THEN RETURN NEW; END IF;
  v_pending:=CASE WHEN EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t WHERE t.engine_table_id=v_table) THEN NULL ELSE NEW.hand_id END;
  IF EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=NEW.user_id) THEN RETURN NEW;END IF;
  INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  VALUES(NEW.user_id,v_table,false,v_pending,clock_timestamp(),clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE
  SET inside_table=false,pending_hand_id=excluded.pending_hand_id,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at
  WHERE dfc_z29_table_presence.table_id = excluded.table_id
    AND (dfc_z29_table_presence.pending_hand_id IS DISTINCT FROM excluded.pending_hand_id
         OR dfc_z29_table_presence.inside_table);
  INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
  VALUES(NEW.user_id,v_table,true,clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,auto_mode=true,updated_at=excluded.updated_at
  WHERE NOT dfc_z11_seat_control.auto_mode OR dfc_z11_seat_control.table_id IS DISTINCT FROM excluded.table_id;
  RETURN NEW;
END;
$function$;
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
  -- A disconnected player may never have received an automatic turn before the hand closed.
  INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  SELECT s.user_id,NEW.table_id,false,NEW.id,clock_timestamp(),clock_timestamp()
  FROM public.rf_domino_seats s JOIN public.rf_domino_hand_players hp ON hp.user_id=s.user_id AND hp.hand_id=NEW.id
  WHERE s.table_id=NEW.table_id AND s.state='active' AND coalesce(s.last_seen_at,s.joined_at)<clock_timestamp()-interval '30 seconds'
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=s.user_id)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=s.user_id)
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,inside_table=false,pending_hand_id=excluded.pending_hand_id,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at;
  UPDATE public.rf_domino_seats s
  SET state='leave_after_hand',is_ready=false
  FROM public.dfc_z29_table_presence p
  WHERE p.user_id=s.user_id AND p.table_id=NEW.table_id
    AND p.pending_hand_id=NEW.id AND p.inside_table=false
    AND s.table_id=NEW.table_id AND s.state='active';
 END IF;
 RETURN NEW;
END $function$;
CREATE OR REPLACE FUNCTION dfc_private.points_mark_auto_departures()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  SELECT s.user_id,s.table_id,false,h.id,clock_timestamp(),clock_timestamp()
  FROM dfc_private.points_final_players f JOIN public.rf_domino_seats s ON s.user_id=f.user_id AND s.table_id=NEW.engine_table_id
  CROSS JOIN LATERAL(SELECT hd.id FROM public.rf_domino_hands hd JOIN public.rf_domino_hand_players hp ON hp.hand_id=hd.id AND hp.user_id=s.user_id WHERE hd.table_id=s.table_id ORDER BY hd.id DESC LIMIT 1) h
  WHERE f.match_id=NEW.id AND s.state='active'
   AND (f.auto_mode OR coalesce(s.last_seen_at,s.joined_at)<clock_timestamp()-interval '30 seconds')
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=s.user_id)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=s.user_id)
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,inside_table=false,pending_hand_id=excluded.pending_hand_id,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at;
  UPDATE public.rf_domino_seats s SET state='leave_after_hand',is_ready=false
  FROM dfc_private.points_final_players f
  WHERE f.match_id=NEW.id AND f.user_id=s.user_id AND (f.auto_mode OR coalesce(s.last_seen_at,s.joined_at)<clock_timestamp()-interval '30 seconds')
    AND s.table_id=NEW.engine_table_id AND s.state='active';
  RETURN NEW;
END
$function$;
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
 IF exists(select 1 from public.dfc_z39_tournament_tables m join public.dfc_z37_tournaments e on e.id=m.tournament_id where m.engine_table_id=p_table_id and e.state in('running','settlement_pending')) THEN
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
  IF v_old.table_id=p_table_id AND v_old.pending_hand_id IS NOT NULL AND
      v_old.pending_hand_id IS DISTINCT FROM v_hand
      AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.engine_table_id=p_table_id AND m.state='playing')
      AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m WHERE m.table_id=p_table_id AND m.status='active') THEN
   RETURN jsonb_build_object('ok',false,'reason','mano_terminada_requiere_nueva_entrada');
  END IF;
  INSERT INTO public.dfc_z29_table_presence
   (user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  VALUES(v_uid,p_table_id,true,NULL,NULL,clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
    inside_table=true,pending_hand_id=NULL,left_screen_at=NULL,updated_at=clock_timestamp();
  -- Este control corresponde a AUSENCIA de pantalla, no al modo auto voluntario.
  IF v_old.table_id=p_table_id AND v_old.pending_hand_id IS NOT NULL THEN
   INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
   VALUES(v_uid,p_table_id,false,clock_timestamp())
   ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
      auto_mode=false,updated_at=clock_timestamp();
  END IF;
  RETURN jsonb_build_object('ok',true,'inside_table',true,'withdrawal_cancelled',v_old.pending_hand_id IS NOT NULL);
 ELSE
  IF v_hand IS NULL THEN
   IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.engine_table_id=p_table_id AND m.state='playing') OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m WHERE m.table_id=p_table_id AND m.status='active') THEN
    SELECT h.id INTO v_hand FROM public.rf_domino_hands h JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id AND hp.user_id=v_uid WHERE h.table_id=p_table_id ORDER BY h.id DESC LIMIT 1;
    IF v_hand IS NULL THEN RETURN jsonb_build_object('ok',false,'reason','points_match_waiting_for_hand');END IF;
   ELSE
   -- No existe mano viva: devolver saldo inmediatamente por la ruta contable existente.
   PERFORM public.rf_domino_return_seat_v11(v_seat,'Salida de pantalla Z29, sin mano activa');
   DELETE FROM public.dfc_z29_table_presence WHERE user_id=v_uid;
   RETURN jsonb_build_object('ok',true,'seat_released',true);
   END IF;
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
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_resume_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  v_live boolean:=false;
begin
  if uid is not null and dfc_private.copa_free_seat_candidate(p_table_id,uid,true) then
    update public.rf_domino_seats set last_seen_at=clock_timestamp(),state='active'
    where table_id=p_table_id and user_id=uid and state in('active','leave_after_hand');
    if found then return; end if;
  end if;
  -- Active tournament seats are assigned by the server before a hand starts.
  if uid is not null then
    update public.rf_domino_seats s set last_seen_at=clock_timestamp()
    from public.dfc_z39_tournament_tables t join public.dfc_z37_tournaments ev on ev.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where s.table_id=p_table_id and s.user_id=uid and s.state='active' and t.engine_table_id=s.table_id
      and ev.state='running' and p.user_id=uid and p.status in ('playing','rebuy_window')
      and p.signup_cancelled_at is null;
    if found then return; end if;
  end if;

 if uid is not null then
  update public.rf_domino_seats s set last_seen_at=clock_timestamp()
  from dfc_private.tournament_free_hand_review fr
  join public.dfc_z37_tournaments ev on ev.id=fr.tournament_id and ev.state='settlement_pending'
  join public.rf_domino_hands h on h.id=fr.hand_id and h.status in ('playing','shuffling')
  join public.rf_domino_hand_players hp on hp.hand_id=h.id and hp.user_id=uid
  where s.table_id=p_table_id and s.user_id=uid and s.state='active'
  and h.table_id=p_table_id and uid=any(fr.entrants);
  if found then return;end if;
 end if;
  IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t WHERE t.engine_table_id=p_table_id) THEN RAISE EXCEPTION 'El asiento de torneo ya no está asignado';END IF;
  select exists(
    select 1
    from public.rf_domino_hands dh
    join public.rf_domino_hand_players hp
      on hp.hand_id=dh.id
     and hp.user_id=uid
    where dh.table_id=p_table_id
      and dh.status in ('shuffling','playing')
  )
  into v_live;

  -- Only a still-active seat is resumable; a closed hand cannot revive a departure.
  if not v_live and not exists(
    select 1 from public.rf_domino_seats s where s.table_id=p_table_id and s.user_id=uid and s.state='active'
    and (exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=s.table_id and m.state='playing')
      or exists(select 1 from public.rf_domino_012n_matches m where m.table_id=s.table_id and m.status='active')
      or not exists(select 1 from public.dfc_z29_table_presence p where p.user_id=uid and p.table_id=s.table_id and not p.inside_table and p.pending_hand_id is not null))
  ) then raise exception 'La mano ya terminó y el asiento fue liberado';end if;

  update public.rf_domino_seats
  set state='active',
      last_seen_at=now()
  where table_id=p_table_id
    and user_id=uid
    and (state='active' OR (state='leave_after_hand' AND v_live));

  if not found then
    raise exception 'Ese asiento ya no está disponible';
  end if;
  UPDATE public.dfc_z29_table_presence SET inside_table=true,pending_hand_id=NULL,left_screen_at=NULL,updated_at=clock_timestamp() WHERE user_id=uid AND table_id=p_table_id AND pending_hand_id IS NOT NULL;
  IF FOUND THEN UPDATE public.dfc_z11_seat_control SET auto_mode=false,updated_at=clock_timestamp() WHERE user_id=uid AND table_id=p_table_id;END IF;
end
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012r_my_seat() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE s record; v_wait_table bigint;
BEGIN
 IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok',false,'table_id',NULL);END IF;
 SELECT table_id INTO v_wait_table FROM public.rf_domino_012r_waitlist WHERE user_id=auth.uid() AND status='waiting' ORDER BY created_at LIMIT 1;
 SELECT table_id,state,seat_no INTO s FROM public.rf_domino_seats WHERE user_id=auth.uid() ORDER BY id DESC LIMIT 1;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok',true,'table_id',NULL,'state','free','waiting_table_id',v_wait_table);END IF;
 RETURN jsonb_build_object('ok',true,'table_id',s.table_id,'waiting_table_id',v_wait_table,'seat_no',s.seat_no,'state',s.state);
END $$;
REVOKE EXECUTE ON FUNCTION public.rf_domino_012r_my_seat(),public.rf_domino_resume_v11(bigint),public.dfc_z29_table_screen(bigint,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.rf_domino_012r_my_seat(),public.rf_domino_resume_v11(bigint),public.dfc_z29_table_screen(bigint,boolean) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.dfc_z29_finish_departures() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_z29_finish_departures() TO service_role;
COMMIT;
