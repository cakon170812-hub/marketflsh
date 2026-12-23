-- REVIEW ONLY: notification and visual state for the signed Copa receipts.
-- Acknowledgement never debits or credits the actual points.
BEGIN;
ALTER TABLE dfc_private.tournament_copa_personal_receipt_candidate ADD COLUMN notice_read_at timestamptz;
CREATE OR REPLACE FUNCTION public.dfc_web_copa_notices_candidate()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $function$
 SELECT coalesce(jsonb_agg(jsonb_build_object('tournament_id',r.tournament_id,'tournament_name',t.name,'net_points',r.net_points::text,
 'created_at',r.created_at,'applied_at',r.applied_at) ORDER BY r.created_at,r.tournament_id),'[]'::jsonb)
 FROM dfc_private.tournament_copa_personal_receipt_candidate r JOIN public.dfc_z37_tournaments t ON t.id=r.tournament_id
 WHERE r.user_id=auth.uid() AND r.net_points<>0 AND r.notice_read_at IS NULL;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_copa_notice_open_candidate(p_event uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid();r dfc_private.tournament_copa_personal_receipt_candidate%rowtype;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT r FROM dfc_private.tournament_copa_personal_receipt_candidate
 WHERE tournament_id=p_event AND user_id=uid FOR UPDATE;
 IF r.net_points>0 AND r.applied_at IS NULL THEN PERFORM dfc_private.claim_tournament_copa_receipt_candidate(p_event); END IF;
 UPDATE dfc_private.tournament_copa_personal_receipt_candidate
 SET notice_read_at=coalesce(notice_read_at,clock_timestamp())
 WHERE tournament_id=p_event AND user_id=uid RETURNING * INTO r;
 RETURN jsonb_build_object('tournament_id',r.tournament_id,'net_points',r.net_points::text,'applied_at',r.applied_at,'notice_read_at',r.notice_read_at);
END;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_copa_visuals_candidate()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $function$
 SELECT coalesce(jsonb_agg(jsonb_build_object('tournament_id',r.tournament_id,'tournament_name',t.name,'net_points',r.net_points::text,
 'applied_at',r.applied_at) ORDER BY r.applied_at,r.tournament_id),'[]'::jsonb)
 FROM dfc_private.tournament_copa_personal_receipt_candidate r JOIN public.dfc_z37_tournaments t ON t.id=r.tournament_id
 WHERE r.user_id=auth.uid() AND r.net_points<>0 AND r.applied_at IS NOT NULL AND r.visual_seen_at IS NULL;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_copa_visual_seen_candidate(p_event uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 UPDATE dfc_private.tournament_copa_personal_receipt_candidate SET visual_seen_at=coalesce(visual_seen_at,clock_timestamp())
 WHERE tournament_id=p_event AND user_id=auth.uid() AND net_points<>0 AND applied_at IS NOT NULL;
 RETURN FOUND;
END;
$function$;
REVOKE ALL ON FUNCTION public.dfc_web_copa_notices_candidate(),public.dfc_web_copa_notice_open_candidate(uuid),
 public.dfc_web_copa_visuals_candidate(),public.dfc_web_copa_visual_seen_candidate(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_copa_notices_candidate(),public.dfc_web_copa_notice_open_candidate(uuid),
 public.dfc_web_copa_visuals_candidate(),public.dfc_web_copa_visual_seen_candidate(uuid) TO authenticated;
COMMIT;
