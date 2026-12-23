-- REVIEW ONLY. Admin-only API for versioned VIP configuration. Apply only as
-- part of the complete verified package after copa-vip-versions.sql.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.is_normal_vip_config_candidate(p_id smallint)
 RETURNS boolean LANGUAGE sql STABLE SET search_path='' AS $function$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_configs c
  WHERE c.id=p_id AND c.id<>30000 AND c.mode IN ('normal','paid_pass')
  AND NOT EXISTS(SELECT 1 FROM public.rf_domino_tables t JOIN public.dfc_z37_points_matches m ON m.engine_table_id=t.id WHERE t.config_id=c.id)
  AND NOT EXISTS(SELECT 1 FROM public.rf_domino_tables t JOIN public.dfc_z39_tournament_tables m ON m.engine_table_id=t.id WHERE t.config_id=c.id)
  AND NOT EXISTS(SELECT 1 FROM public.rf_domino_tables t JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.config_id=c.id AND m.game_mode='points'));
$function$;
REVOKE ALL ON FUNCTION dfc_private.is_normal_vip_config_candidate(smallint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.dfc_web_admin_vip_catalog_candidate()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
DECLARE result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';
 END IF;
 WITH scopes AS (
  SELECT 'normal'::text AS kind,id::text AS scope_id,name, true AS editable FROM public.rf_domino_configs WHERE dfc_private.is_normal_vip_config_candidate(id)
  UNION ALL SELECT 'points',id::text,name,true FROM public.dfc_z37_points_configs WHERE archived_at IS NULL
  UNION ALL SELECT 'tournament',id::text,name,state='draft' FROM public.dfc_z37_tournaments WHERE archived_at IS NULL AND state IN ('draft','open','running','settlement_pending')
 ), data AS (
  SELECT s.*,c.id AS config_id,c.points_per_pass,
   coalesce((SELECT jsonb_agg(jsonb_build_object('level',l.vip_level,'target_points',l.target_points::text,
      'reward_amount',l.reward_amount::text,'reward_currency',l.reward_currency) ORDER BY l.vip_level)
    FROM dfc_private.copa_vip_level_candidate l WHERE l.config_id=c.id),'[]'::jsonb) AS levels
  FROM scopes s LEFT JOIN LATERAL (
   SELECT v.id,v.points_per_pass FROM dfc_private.copa_vip_config_candidate v
   WHERE (s.kind='normal' AND v.normal_config_id::text=s.scope_id)
      OR (s.kind='points' AND v.points_config_id::text=s.scope_id)
      OR (s.kind='tournament' AND v.tournament_id::text=s.scope_id)
   ORDER BY v.id DESC LIMIT 1
  ) c ON true
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('kind',kind,'id',scope_id,'name',name,'editable',editable,
  'config_id',config_id,'points_per_pass',points_per_pass::text,'levels',levels) ORDER BY kind,name,scope_id),'[]'::jsonb)
 INTO result FROM data;
 RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_admin_vip_save_candidate(p_kind text,p_id text,p_pass bigint,p_levels jsonb)
 RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';
 END IF;
 CASE p_kind
 WHEN 'normal' THEN
  IF NOT dfc_private.is_normal_vip_config_candidate(p_id::smallint)
  THEN RAISE EXCEPTION 'Mesa normal no válida'; END IF;
  RETURN dfc_private.publish_copa_vip_config_candidate(p_id::smallint,NULL,NULL,p_pass,p_levels);
 WHEN 'points' THEN
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_configs WHERE id=p_id::uuid AND archived_at IS NULL)
  THEN RAISE EXCEPTION 'Mesa por puntos no válida'; END IF;
  RETURN dfc_private.publish_copa_vip_config_candidate(NULL,p_id::uuid,NULL,p_pass,p_levels);
 WHEN 'tournament' THEN
  RETURN dfc_private.publish_copa_vip_config_candidate(NULL,NULL,p_id::uuid,p_pass,p_levels);
 ELSE RAISE EXCEPTION 'Modalidad inválida';
 END CASE;
END;
$function$;
REVOKE ALL ON FUNCTION public.dfc_web_admin_vip_catalog_candidate(),public.dfc_web_admin_vip_save_candidate(text,text,bigint,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_admin_vip_catalog_candidate(),public.dfc_web_admin_vip_save_candidate(text,text,bigint,jsonb) TO authenticated;
COMMIT;
