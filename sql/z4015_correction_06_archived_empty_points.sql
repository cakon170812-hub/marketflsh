-- Corrección 06: cerrar únicamente salas vacías de configuraciones archivadas.
CREATE OR REPLACE FUNCTION dfc_private.z4015_cancel_archived_empty_points(p_config uuid)
RETURNS integer LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE n integer;
BEGIN
 PERFORM pg_catalog.pg_advisory_xact_lock(hashtextextended(p_config::text,37));
 UPDATE public.dfc_z37_points_matches m SET state='cancelled',starts_at=NULL
 WHERE m.config_id=p_config AND m.state='waiting'
 AND EXISTS(SELECT 1 FROM public.dfc_z37_points_configs c WHERE c.id=m.config_id AND c.archived_at IS NOT NULL AND NOT c.enabled)
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_participants p WHERE p.match_id=m.id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=m.engine_table_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=m.engine_table_id AND h.status IN ('shuffling','playing'))
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_fc_reserves r WHERE r.match_id=m.id AND r.status='reserved')
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_diamond_reserves r WHERE r.match_id=m.id AND r.state='reserved');
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n;
END $$;
REVOKE ALL ON FUNCTION dfc_private.z4015_cancel_archived_empty_points(uuid) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.dfc_z37_admin_archive_points(p_config uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Acceso no autorizado'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(hashtextextended(p_config::text,37));
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.config_id=p_config
 AND (m.state='playing' OR (m.state='waiting' AND
 (EXISTS(SELECT 1 FROM public.dfc_z37_points_participants p WHERE p.match_id=m.id)
 OR EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=m.engine_table_id)
 OR EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=m.engine_table_id AND h.status IN ('shuffling','playing'))
 OR EXISTS(SELECT 1 FROM public.dfc_z37_points_fc_reserves r WHERE r.match_id=m.id AND r.status='reserved')
 OR EXISTS(SELECT 1 FROM public.dfc_z37_points_diamond_reserves r WHERE r.match_id=m.id AND r.state='reserved')))))
 THEN RAISE EXCEPTION 'Hay partidas, jugadores o reservas. Espera a que se desocupe la mesa'; END IF;
 UPDATE public.dfc_z37_points_configs SET enabled=false,archived_at=coalesce(archived_at,now()),updated_at=now() WHERE id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mesa por puntos no encontrada'; END IF;
 PERFORM dfc_private.z4015_cancel_archived_empty_points(p_config);
END $$;
DO $$ DECLARE c record; BEGIN
 FOR c IN SELECT id FROM public.dfc_z37_points_configs WHERE archived_at IS NOT NULL AND NOT enabled ORDER BY id
 LOOP PERFORM dfc_private.z4015_cancel_archived_empty_points(c.id); END LOOP;
END $$;
NOTIFY pgrst,'reload schema';
