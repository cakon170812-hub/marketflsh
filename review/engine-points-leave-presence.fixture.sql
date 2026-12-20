-- Actual Points departure parity. No alternate cancellation mode/UI.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE public.dfc_z29_table_presence(
 "user_id" uuid NOT NULL,
 "table_id" bigint NOT NULL,
 "inside_table" boolean DEFAULT true NOT NULL,
 "pending_hand_id" bigint,
 "left_screen_at" timestamp with time zone,
 "updated_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);
ALTER TABLE public.dfc_z29_table_presence ADD CONSTRAINT "dfc_z29_presence_pending_check" CHECK (pending_hand_id IS NULL OR NOT inside_table);
ALTER TABLE public.dfc_z29_table_presence ADD CONSTRAINT "dfc_z29_table_presence_pkey" PRIMARY KEY (user_id);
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
CREATE OR REPLACE FUNCTION public.dfc_z37_trial_keep_seat()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare waiting_match uuid;
begin
 if tg_op='UPDATE' and new.state='active' then return new; end if;
 select m.id into waiting_match from public.dfc_z37_points_matches m
 where m.engine_table_id=old.table_id and m.state='waiting' for update;
 if found then
   delete from public.dfc_z37_points_participants where match_id=waiting_match and user_id=old.user_id;
 end if;
 if not exists (
  select 1 from public.dfc_z37_points_matches m join public.dfc_z37_points_participants p on p.match_id=m.id
  where m.engine_table_id=old.table_id and m.state='playing'
    and p.user_id=old.user_id
 ) then
   if tg_op='DELETE' then return old; end if;
   return new;
 end if;
 update public.dfc_z37_points_participants p set absent_at=coalesce(p.absent_at,clock_timestamp())
 from public.dfc_z37_points_matches m
 where m.id=p.match_id and m.engine_table_id=old.table_id and p.user_id=old.user_id;
 if tg_op='DELETE' then return null; end if;
 new.state:='active';
 new.is_ready:=true;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_mark_auto_departures()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  UPDATE public.rf_domino_seats s SET state='leave_after_hand',is_ready=false
  FROM dfc_private.points_final_players f
  WHERE f.match_id=NEW.id AND f.user_id=s.user_id AND f.auto_mode
    AND s.table_id=NEW.engine_table_id AND s.state='active';
  RETURN NEW;
END
$function$
;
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
CREATE OR REPLACE FUNCTION public.rf_domino_auto_action_v11(p_hand_id bigint, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hand public.rf_domino_hands;
  v_player public.rf_domino_hand_players;
  v_i integer;
  v_tile jsonb;
  v_a integer;
  v_b integer;
  v_best integer:=-1;
  v_best_score integer:=-1;
  v_best_side text:='right';
begin
  select dh.* into v_hand
  from public.rf_domino_hands dh
  where dh.id=p_hand_id and dh.status='playing';
  if not found or v_hand.turn_user_id<>p_user then return; end if;

  select hp.* into v_player
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id and hp.user_id=p_user;
  if not found then return; end if;

  if not public.rf_domino_has_legal_v11(v_player.tiles,v_hand.open_left,v_hand.open_right,jsonb_array_length(v_hand.board)=0) then
    perform public.rf_domino_pass_internal_v11(v_hand.id,p_user,true);return;
  end if;

  for v_i in 0..jsonb_array_length(v_player.tiles)-1 loop
    v_tile:=v_player.tiles->v_i;v_a:=(v_tile->>0)::integer;v_b:=(v_tile->>1)::integer;
    if jsonb_array_length(v_hand.board)=0 then
      if v_a+v_b>v_best_score then v_best:=v_i;v_best_score:=v_a+v_b;v_best_side:='right';end if;
    elsif v_a=v_hand.open_right or v_b=v_hand.open_right then
      if v_a+v_b>v_best_score then v_best:=v_i;v_best_score:=v_a+v_b;v_best_side:='right';end if;
    elsif v_a=v_hand.open_left or v_b=v_hand.open_left then
      if v_a+v_b>v_best_score then v_best:=v_i;v_best_score:=v_a+v_b;v_best_side:='left';end if;
    end if;
  end loop;

  if v_best<0 then perform public.rf_domino_pass_internal_v11(v_hand.id,p_user,true);return;end if;
  perform public.rf_domino_play_internal_v11(v_hand.id,p_user,v_best,v_best_side,true);
end $function$
;
CREATE TRIGGER dfc_z29_mark_exit_after_hand_trg AFTER UPDATE OF status ON public.rf_domino_hands
FOR EACH ROW EXECUTE FUNCTION public.dfc_z29_mark_exit_after_hand();
CREATE TRIGGER rf_domino_012p_autostand_hand_trg AFTER UPDATE OF status ON public.rf_domino_hands
FOR EACH ROW WHEN (new.status='settled'::text AND old.status IS DISTINCT FROM new.status) EXECUTE FUNCTION public.rf_domino_012p_autostand_hand();
CREATE TRIGGER zz_dfc_z37_points_mark_auto_departures AFTER UPDATE OF state ON public.dfc_z37_points_matches
FOR EACH ROW WHEN (old.state='playing'::text AND new.state='settled'::text) EXECUTE FUNCTION dfc_private.points_mark_auto_departures();
REVOKE ALL ON public.dfc_z29_table_presence FROM PUBLIC;
REVOKE ALL ON FUNCTION public.dfc_z29_request_leave(bigint),public.dfc_z29_table_screen(bigint,boolean),public.rf_domino_auto_action_v11(bigint,uuid) FROM PUBLIC;

CREATE FUNCTION dfc_private.fixture_assert_points_presence(p_table bigint,p_hand bigint,p_a uuid,p_b uuid)
RETURNS void LANGUAGE plpgsql SET search_path='' AS $test$
DECLARE g uuid; r jsonb; i int; remaining numeric;
BEGIN
 SELECT id INTO STRICT g FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table AND state='playing';
 -- A single explicit departure leaves the seat and match intact, and can be
 -- undone on the very same still-live hand without moving either currency.
 BEGIN
   PERFORM set_config('fixture.synthetic_actor',p_b::text,true);
   r:=public.dfc_z29_request_leave(p_table);
   IF r->>'status'<>'automatic_until_hand_ends' OR (r->>'pending_hand_id')::bigint<>p_hand OR
      NOT EXISTS(SELECT FROM public.dfc_z11_seat_control WHERE table_id=p_table AND user_id=p_b AND auto_mode) OR
      NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table AND user_id=p_b AND state='active' AND table_balance=1) OR
      NOT EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p_table AND user_id=p_b AND balance=4) OR
      (SELECT sum(amount) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=g AND state='reserved')<>10 OR
      (SELECT sum(amount) FROM public.dfc_z37_points_fc_reserves WHERE match_id=g AND status='reserved')<>1
   THEN RAISE EXCEPTION 'leave did not retain owner, match and both wallets: %',r;END IF;
   r:=public.dfc_z29_table_screen(p_table,true);
   IF (r->>'withdrawal_cancelled')::boolean IS DISTINCT FROM true OR
      EXISTS(SELECT FROM public.dfc_z11_seat_control WHERE table_id=p_table AND user_id=p_b AND auto_mode) THEN
      RAISE EXCEPTION 'same hand screen resume did not restore manual control';END IF;
   r:=public.dfc_z29_request_leave(p_table);
   PERFORM set_config('fixture.synthetic_actor',p_a::text,true);
   PERFORM public.rf_domino_play_internal_v11(p_hand,p_a,0,'right',false);
   PERFORM public.rf_domino_tick_v11(p_table);
   UPDATE public.rf_domino_hands SET auto_pass_started_at=clock_timestamp()-interval '3 seconds'
     WHERE id=p_hand AND auto_pass_started_at IS NOT NULL;
   PERFORM public.rf_domino_tick_v11(p_table);
   IF (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=p_hand AND action='AUTO_PASS' AND user_id=p_b AND amount=0.325)<>1
   THEN RAISE EXCEPTION 'deferred absence did not actually take legal automatic pass'; END IF;
   PERFORM public.rf_domino_play_internal_v11(p_hand,p_a,0,'right',false);
   IF (SELECT state FROM public.dfc_z37_points_matches WHERE id=g)<>'settled' OR
      EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table AND user_id=p_b) OR
      EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p_table AND user_id=p_b) OR
      NOT EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table AND user_id=p_a AND state='active') OR
      (SELECT balance FROM public.rf_profiles WHERE id=p_b)<>19.175 OR
      (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_b)<>12.5
   THEN RAISE EXCEPTION 'automatic departure settlement failed exact float return';END IF;
   PERFORM set_config('fixture.synthetic_actor',p_b::text,true);
   r:=public.dfc_z29_request_leave(p_table);
   IF r->>'status'<>'already_out' OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_b)<>12.5 THEN RAISE EXCEPTION 'exit replay paid twice';END IF;
   RAISE SQLSTATE 'P6201';
 EXCEPTION WHEN SQLSTATE 'P6201' THEN NULL;END;

 -- No screen participants surviving is not a cancellation. Existing genuine
 -- autoplay finishes the hand; exact awarded/return routines clean both seats.
 BEGIN
   PERFORM set_config('fixture.synthetic_actor',p_a::text,true);
   r:=public.dfc_z29_request_leave(p_table);
   IF r->>'status'<>'automatic_until_hand_ends' THEN RAISE EXCEPTION 'first actor departure was not automatic';END IF;
   PERFORM set_config('fixture.synthetic_actor',p_b::text,true);
   r:=public.dfc_z29_request_leave(p_table);
   IF r->>'status'<>'automatic_until_hand_ends' OR (SELECT state FROM public.dfc_z37_points_matches WHERE id=g)<>'playing' OR
      (SELECT count(*) FROM public.rf_domino_seats WHERE table_id=p_table AND state='active')<>2
   THEN RAISE EXCEPTION 'absence of both should not cancel match or release early';END IF;
   FOR i IN 1..3 LOOP
     PERFORM public.rf_domino_tick_v11(p_table);
     UPDATE public.rf_domino_hands SET auto_pass_started_at=clock_timestamp()-interval '3 seconds'
       WHERE id=p_hand AND auto_pass_started_at IS NOT NULL;
     PERFORM public.rf_domino_tick_v11(p_table);
   END LOOP;
   IF (SELECT state FROM public.dfc_z37_points_matches WHERE id=g)<>'settled' OR
      EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=p_table) OR
      EXISTS(SELECT FROM public.dfc_z16_table_diamond_wallet WHERE table_id=p_table) OR
      (SELECT count(*) FROM public.rf_domino_moves WHERE hand_id=p_hand AND action IN ('AUTO_PASS','AUTO_PLAY'))<>3 OR
      (SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=g AND paid_at IS NOT NULL)<>1 OR
      (SELECT balance FROM public.rf_profiles WHERE id=p_a)<>20.825 OR
      (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_a)<>26.520 OR
      (SELECT balance FROM public.rf_profiles WHERE id=p_b)<>19.175 OR
      (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_b)<>12.5
   THEN RAISE EXCEPTION 'natural zero-screen-presence final failed or paid twice';END IF;
   RAISE SQLSTATE 'P6202';
 EXCEPTION WHEN SQLSTATE 'P6202' THEN NULL; END;
END $test$;
REVOKE ALL ON FUNCTION dfc_private.fixture_assert_points_presence(bigint,bigint,uuid,uuid) FROM PUBLIC;
SELECT set_config('fixture.verify_points_presence','on',true);
