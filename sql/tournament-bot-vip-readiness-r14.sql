CREATE OR REPLACE FUNCTION public.dfc_web_admin_open_tournament_copa(p_tournament uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_state text; v_config bigint;
begin
 if auth.uid() is null or not coalesce(public.dfc_z37_is_admin(),false) then
  raise exception 'Solo Administración' using errcode='42501';
 end if;
 select state into v_state from public.dfc_z37_tournaments where id=p_tournament for update;
 if not found or not exists(select 1 from dfc_private.tournament_copa_rule_review where tournament_id=p_tournament) then
  raise exception 'Configura la Copa antes de abrir las inscripciones' using errcode='22023';
 end if;
 select id into v_config from dfc_private.copa_vip_config_candidate where tournament_id=p_tournament order by id desc limit 1;
 if not dfc_private.copa_config_complete_candidate(v_config) then
  raise exception 'Guarda las metas VIP completas antes de abrir el torneo; si está abierto, usa la revisión de condiciones.' using errcode='22023';
 end if;
 if v_state='open' and not exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_tournament) then
  raise exception 'Activa la configuración VIP mediante la revisión de condiciones.' using errcode='22023';
 end if;
 return public.dfc_z39_admin_open_tournament(p_tournament);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_web_admin_tournament_bot_catalog_gallery()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE payload jsonb; visible_profiles jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 payload:=public.dfc_web_admin_tournament_bot_catalog_candidate();
 SELECT coalesce(jsonb_agg(item ORDER BY ord),'[]'::jsonb) INTO visible_profiles
 FROM jsonb_array_elements(payload->'profiles') WITH ORDINALITY as a(item,ord)
 WHERE EXISTS(SELECT 1 FROM dfc_private.tournament_bot_profiles_candidate p WHERE p.id=(item->>'id')::uuid AND p.archived_at IS NULL);
 RETURN jsonb_set(payload,'{profiles}',visible_profiles)||jsonb_build_object('bot_funds',jsonb_build_object('fc',(SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1),'diamonds',(SELECT balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1)));
END $function$
;
