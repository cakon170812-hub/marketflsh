-- Z39: preserve internal game mode; present paid-pass category and activate the parent only on explicit publish.
CREATE OR REPLACE FUNCTION public.dfc_z20_admin_table_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.rf_profiles p WHERE p.id=auth.uid() AND p.role='leader'
 ) THEN RAISE EXCEPTION 'Solo administrador líder'; END IF;
 RETURN jsonb_build_object('ok',true,'tables',coalesce((
   SELECT jsonb_agg(jsonb_build_object(
     'id',t.id,'table_no',t.table_no,'config_id',t.config_id,
     'category',c.name,'game_mode',CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END,'config_active',c.active,
     'is_visible',coalesce(m.is_visible,true),'entry_stake',m.entry_stake,
     'commission_pct',m.commission_pct,'points_target',coalesce(m.points_target,100),
     'capicua_bonus',coalesce(m.capicua_bonus,30),
     'pass_round_bonus',coalesce(m.pass_round_bonus,20),
     'points_seats_target',coalesce(m.points_seats_target,4),
     'occupied',(SELECT count(*) FROM public.rf_domino_seats s WHERE s.table_id=t.id),
     'playing',EXISTS(SELECT 1 FROM public.rf_domino_hands h
        WHERE h.table_id=t.id AND h.status IN ('playing','shuffling')),
     'min_entry',c.min_entry,'hand_stake',c.hand_stake
   ) ORDER BY t.config_id,t.table_no)
   FROM public.rf_domino_tables t
   JOIN public.rf_domino_configs c ON c.id=t.config_id
   LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 ),'[]'::jsonb));
END $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z20_admin_table_visibility(p_table_id bigint, p_visible boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE cfg smallint;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(
  SELECT 1 FROM public.rf_profiles WHERE id=auth.uid() AND role='leader') THEN
  RAISE EXCEPTION 'Solo administrador líder';END IF;
 IF p_table_id IS NULL OR p_visible IS NULL THEN
  RAISE EXCEPTION 'Mesa o visibilidad inválida';END IF;
 SELECT config_id INTO cfg FROM public.rf_domino_tables WHERE id=p_table_id;
 IF cfg IS NULL THEN RAISE EXCEPTION 'Mesa no encontrada';END IF;
 PERFORM pg_advisory_xact_lock(1242990000::bigint+cfg::bigint);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 UPDATE public.rf_domino_012o_table_modes SET is_visible=p_visible,updated_at=now()
 WHERE table_id=p_table_id;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'Falta la configuración física de la mesa; operación cancelada';END IF;
 IF p_visible THEN
  UPDATE public.rf_domino_configs SET active=true,updated_at=now() WHERE id=cfg AND mode='paid_pass' AND active=false;
 END IF;
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'is_visible',p_visible,
  'active_hand_preserved',EXISTS(SELECT 1 FROM public.rf_domino_hands
   WHERE table_id=p_table_id AND status IN('playing','shuffling')));
END $function$
;
