-- Corrección 04: impedir reactivación de motor histórico por puntos desde panel antiguo.
CREATE OR REPLACE FUNCTION public.rf_domino_012n_set_mode(p_config_id smallint, p_mode text, p_target integer DEFAULT 100, p_capicua integer DEFAULT 30, p_round integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.rf_profiles WHERE id=auth.uid() AND role='leader') THEN
  RAISE EXCEPTION 'Acceso exclusivo del líder';
 END IF;
 IF p_mode='points' THEN RAISE EXCEPTION 'Usa la administración Por puntos actual para crear o habilitar mesas'; END IF;
 IF p_mode NOT IN ('normal','points') OR p_target NOT BETWEEN 10 AND 50000 OR
    p_capicua NOT BETWEEN 0 AND 10000 OR p_round NOT BETWEEN 0 AND 10000 THEN
  RAISE EXCEPTION 'Configuración de puntos inválida'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_configs WHERE id=p_config_id) THEN
  RAISE EXCEPTION 'Mesa no existe'; END IF;
 IF p_mode='points' AND EXISTS (SELECT 1 FROM public.rf_domino_configs WHERE id=p_config_id AND mode='paid_pass') THEN
  RAISE EXCEPTION 'Pintintines conserva su modalidad de pase paga';
 END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
   JOIN public.rf_domino_tables t ON t.id=h.table_id
   WHERE t.config_id=p_config_id AND h.status IN ('shuffling','playing')) THEN
  RAISE EXCEPTION 'Espera a que terminen las manos activas';
 END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m
   WHERE m.config_id=p_config_id AND m.status='active') THEN
  RAISE EXCEPTION 'No puedes cambiar esta modalidad con partidas por puntos abiertas';
 END IF;
 INSERT INTO public.rf_domino_012n_modes(config_id,game_mode,points_target,capicua_bonus,pass_round_bonus)
 VALUES(p_config_id,p_mode,p_target,p_capicua,p_round)
 ON CONFLICT(config_id) DO UPDATE SET game_mode=EXCLUDED.game_mode,
 points_target=EXCLUDED.points_target,capicua_bonus=EXCLUDED.capicua_bonus,
 pass_round_bonus=EXCLUDED.pass_round_bonus,updated_at=now();
 RETURN jsonb_build_object('ok',true);
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012o_set_table_mode(p_table_id bigint, p_mode text, p_target integer DEFAULT 100, p_capicua integer DEFAULT 30, p_round integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_config public.rf_domino_configs%rowtype;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS
   (SELECT 1 FROM public.rf_profiles WHERE id=auth.uid() AND role='leader')
 THEN RAISE EXCEPTION 'Solo el administrador líder puede configurar mesas'; END IF;
 IF p_mode='points' THEN RAISE EXCEPTION 'Usa la administración Por puntos actual para crear o habilitar mesas'; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_012o_table_modes m WHERE m.table_id=p_table_id AND m.game_mode='points') THEN RAISE EXCEPTION 'Mesa histórica de puntos: conserva su historial y crea una mesa nueva'; END IF;
 IF p_mode NOT IN ('normal','points') OR p_target NOT BETWEEN 10 AND 50000
   OR p_capicua NOT BETWEEN 0 AND 10000 OR p_round NOT BETWEEN 0 AND 10000
 THEN RAISE EXCEPTION 'Valores de modalidad fuera del intervalo permitido'; END IF;
 -- Bloqueo con la misma llave de try_start: evita cambios simultáneos al inicio de mano.
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 SELECT c.* INTO v_config FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=p_table_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'No existe la mesa seleccionada'; END IF;
 IF v_config.mode='paid_pass' THEN
  RAISE EXCEPTION 'Pintintines mantiene pase paga; cambia la categoría desde su configuración original';
 END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
  WHERE h.table_id=p_table_id AND h.status IN ('shuffling','playing'))
  OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m
    WHERE m.table_id=p_table_id AND m.status='active')
 THEN RAISE EXCEPTION 'La mesa tiene una partida activa; espera a que finalice'; END IF;
 INSERT INTO public.rf_domino_012o_table_modes(
  table_id,game_mode,points_target,capicua_bonus,pass_round_bonus,theme,updated_at)
 VALUES (p_table_id,p_mode,p_target,p_capicua,p_round,
  CASE WHEN p_mode='points' THEN 'diamond' ELSE 'classic' END,now())
 ON CONFLICT(table_id) DO UPDATE SET game_mode=excluded.game_mode,
  points_target=excluded.points_target,capicua_bonus=excluded.capicua_bonus,
  pass_round_bonus=excluded.pass_round_bonus,theme=excluded.theme,updated_at=now();
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'mode',p_mode);
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012p_configure_table(p_table_id bigint, p_mode text, p_target integer, p_capicua integer, p_round integer, p_entry numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_cfg public.rf_domino_configs%rowtype;v_entry numeric(18,3);
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS
  (SELECT 1 FROM public.rf_profiles p WHERE p.id=auth.uid() AND p.role='leader')
 THEN RAISE EXCEPTION 'Solo el líder puede editar mesas'; END IF;
 IF p_mode='points' THEN RAISE EXCEPTION 'Usa la administración Por puntos actual para crear o habilitar mesas'; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_012o_table_modes m WHERE m.table_id=p_table_id AND m.game_mode='points') THEN RAISE EXCEPTION 'Mesa histórica de puntos: conserva su historial y crea una mesa nueva'; END IF;
 IF p_table_id IS NULL OR p_mode NOT IN ('normal','points')
    OR p_target NOT BETWEEN 10 AND 50000 OR p_capicua NOT BETWEEN 0 AND 10000
    OR p_round NOT BETWEEN 0 AND 10000 OR p_entry IS NULL
    OR p_entry<0.001 OR p_entry>5000 OR p_entry<>round(p_entry,3)
 THEN RAISE EXCEPTION 'Valor inválido en la configuración de la mesa'; END IF;
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 SELECT c.* INTO v_cfg FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=p_table_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mesa inexistente'; END IF;
 IF v_cfg.mode='paid_pass' THEN RAISE EXCEPTION 'Pintintines conserva su modo especial'; END IF;
 IF p_entry < v_cfg.min_entry THEN RAISE EXCEPTION 'El aporte no puede ser menor que la entrada mínima actual de esta categoría: % FC',v_cfg.min_entry; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
   WHERE h.table_id=p_table_id AND h.status IN ('shuffling','playing')) OR
   EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m
   WHERE m.table_id=p_table_id AND m.status='active')
 THEN RAISE EXCEPTION 'La mesa está jugando. Edita al terminar la partida'; END IF;
 v_entry:=round(p_entry,3);
 INSERT INTO public.rf_domino_012o_table_modes
   (table_id,game_mode,points_target,capicua_bonus,pass_round_bonus,theme,entry_stake,updated_at)
 VALUES(p_table_id,p_mode,p_target,p_capicua,p_round,
   CASE WHEN p_mode='points' THEN 'diamond' ELSE 'classic' END,v_entry,now())
 ON CONFLICT(table_id) DO UPDATE SET game_mode=excluded.game_mode,
   points_target=excluded.points_target,capicua_bonus=excluded.capicua_bonus,
   pass_round_bonus=excluded.pass_round_bonus,theme=excluded.theme,
   entry_stake=excluded.entry_stake,updated_at=now();
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'entry_stake',v_entry);
END $function$
;
NOTIFY pgrst,'reload schema';