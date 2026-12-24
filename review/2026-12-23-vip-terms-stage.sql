-- REVIEW ONLY: an open tournament may adopt VIP terms only after those terms are accepted.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_terms_candidate(p_event uuid)
 RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE t public.dfc_z37_tournaments%rowtype;r dfc_private.tournament_terms_revision_candidate%rowtype;u uuid; cv bigint;
BEGIN
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 SELECT * INTO r FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event AND state='pending' FOR UPDATE;
 IF NOT FOUND THEN RETURN true; END IF;
 IF t.state<>'open' THEN RAISE EXCEPTION 'No se puede aplicar una revisión después del cierre'; END IF;
 IF clock_timestamp()>=r.confirm_until THEN
  FOR u IN SELECT user_id FROM dfc_private.tournament_terms_consent_candidate WHERE revision_id=r.id AND decision='pending' ORDER BY user_id
  LOOP
   PERFORM dfc_private.cancel_human_tournament_signup_candidate(p_event,u,'expired');
  END LOOP;
 END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_terms_consent_candidate WHERE revision_id=r.id AND decision='pending') THEN RETURN false; END IF;
 -- Same payment mode; no change to reserved prizes in this limited revision.
 UPDATE public.dfc_z37_tournaments SET name=r.proposed_terms->>'name',description=r.proposed_terms->>'description',
 starts_at=(r.proposed_terms->>'starts_at')::timestamptz,registration_closes_at=(r.proposed_terms->>'registration_closes_at')::timestamptz,
 entry_fc=(r.proposed_terms->>'entry_fc')::numeric,entry_diamonds=(r.proposed_terms->>'entry_diamonds')::numeric,updated_at=clock_timestamp()
 WHERE id=p_event;
 IF r.proposed_terms ? 'vip_levels' THEN
  INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by)
  VALUES(p_event,(r.proposed_terms->>'vip_pass')::bigint,jsonb_array_length(r.proposed_terms->'vip_levels'),r.created_by) RETURNING id INTO cv;
  INSERT INTO dfc_private.copa_vip_level_candidate(config_id,vip_level,target_points,reward_amount,reward_currency)
  SELECT cv,x.n::int,(item->>'target_points')::bigint,(item->>'reward_amount')::numeric,item->>'reward_currency' FROM jsonb_array_elements(r.proposed_terms->'vip_levels') WITH ORDINALITY x(item,n);
  IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=p_event) THEN
   INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(p_event);
  END IF;
 END IF;
 UPDATE dfc_private.tournament_terms_revision_candidate SET state='applied' WHERE id=r.id;
 RETURN true;
END;
$function$;


CREATE FUNCTION public.dfc_web_stage_tournament_vip_candidate(p_event uuid,p_pass bigint,p_levels jsonb,p_confirm_until timestamptz)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t public.dfc_z37_tournaments%rowtype; rev uuid; v int; old jsonb; new jsonb; existing bigint;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF t.state<>'open' OR clock_timestamp()>=least(t.registration_closes_at,t.starts_at) OR p_confirm_until IS NULL OR p_confirm_until<=clock_timestamp() OR p_confirm_until>least(t.registration_closes_at,t.starts_at) THEN RAISE EXCEPTION 'Revisa el plazo de confirmación';END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables x JOIN public.rf_domino_hands h ON h.table_id=x.engine_table_id WHERE x.tournament_id=p_event) OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=p_event AND entry_confirmed_at IS NOT NULL AND signup_cancelled_at IS NULL) THEN RAISE EXCEPTION 'No se cambian reglas con jugadores activos o manos previas';END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event AND state='pending') THEN RAISE EXCEPTION 'Resuelve la revisión anterior';END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_event AND withdrawn_at IS NULL) THEN RAISE EXCEPTION 'Primero resuelve la autorización de los bots inscritos';END IF;
 IF p_pass IS NULL OR p_pass<0 OR jsonb_typeof(p_levels) IS DISTINCT FROM 'array' OR jsonb_array_length(p_levels)=0 THEN RAISE EXCEPTION 'Configuración VIP incompleta';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_levels) item WHERE jsonb_typeof(item) IS DISTINCT FROM 'object' OR NOT coalesce((item->>'target_points')~'^[1-9][0-9]{0,17}$',false) OR NOT coalesce((item->>'reward_amount')~'^[0-9]{1,15}([.][0-9]{1,3})?$',false) OR coalesce(item->>'reward_currency','') NOT IN('none','fc','diamonds') OR (item->>'reward_currency'='none' AND (item->>'reward_amount')::numeric<>0)) THEN RAISE EXCEPTION 'Revisa metas y recompensas VIP';END IF;
 old:=jsonb_build_object('name',t.name,'description',t.description,'starts_at',t.starts_at,'registration_closes_at',t.registration_closes_at,'entry_fc',t.entry_fc,'entry_diamonds',t.entry_diamonds,'signup_mode',t.signup_mode);
 SELECT id INTO existing FROM dfc_private.copa_vip_config_candidate WHERE tournament_id=p_event ORDER BY id DESC LIMIT 1;
 IF existing IS NOT NULL THEN old:=old||jsonb_build_object('vip_pass',(SELECT points_per_pass FROM dfc_private.copa_vip_config_candidate WHERE id=existing),'vip_levels',(SELECT jsonb_agg(jsonb_build_object('target_points',target_points::text,'reward_amount',reward_amount::text,'reward_currency',reward_currency) ORDER BY vip_level) FROM dfc_private.copa_vip_level_candidate WHERE config_id=existing));END IF;
 new:=old||jsonb_build_object('vip_pass',p_pass,'vip_levels',p_levels);
 IF old=new THEN RAISE EXCEPTION 'No hay cambios de condiciones';END IF;
 SELECT coalesce(max(version),0)+1 INTO v FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event;
 INSERT INTO dfc_private.tournament_terms_revision_candidate(tournament_id,version,previous_terms,proposed_terms,confirm_until,created_by) VALUES(p_event,v,old,new,p_confirm_until,auth.uid()) RETURNING id INTO rev;
 INSERT INTO dfc_private.tournament_terms_consent_candidate(revision_id,tournament_id,user_id,old_fc,old_diamonds)
 SELECT rev,p_event,p.user_id,CASE WHEN p.signup_currency IN('fc','both') THEN p.signup_amount ELSE 0 END,CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=p_event AND p.signup_cancelled_at IS NULL;
 PERFORM dfc_private.advance_tournament_terms_candidate(p_event);
 RETURN rev;
END $$;
CREATE FUNCTION dfc_private.activate_draft_vip_tournament_candidate() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE cv bigint;
BEGIN
 IF NEW.state='open' AND OLD.state IS DISTINCT FROM NEW.state THEN
  SELECT id INTO cv FROM dfc_private.copa_vip_config_candidate WHERE tournament_id=NEW.id ORDER BY id DESC LIMIT 1;
  IF dfc_private.copa_config_complete_candidate(cv) AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=NEW.id) THEN
   INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(NEW.id);
  END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER zzz_dfc_activate_draft_vip_candidate AFTER UPDATE OF state ON public.dfc_z37_tournaments FOR EACH ROW EXECUTE FUNCTION dfc_private.activate_draft_vip_tournament_candidate();
REVOKE ALL ON FUNCTION dfc_private.activate_draft_vip_tournament_candidate() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_web_stage_tournament_vip_candidate(uuid,bigint,jsonb,timestamptz) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_stage_tournament_vip_candidate(uuid,bigint,jsonb,timestamptz) TO authenticated;
COMMIT;
