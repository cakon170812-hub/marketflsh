-- REVIEW ONLY: narrow first version of admin revision stage/finalize for the
-- existing name/description, dates and entry costs. Arbitrary fee/prize/VIP/bot
-- edits need the full validator and reserve reconciliation before acceptance.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_terms_candidate(p_event uuid)
 RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE t public.dfc_z37_tournaments%rowtype;r dfc_private.tournament_terms_revision_candidate%rowtype;u uuid;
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
 UPDATE dfc_private.tournament_terms_revision_candidate SET state='applied' WHERE id=r.id;
 RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_web_stage_tournament_terms_candidate(
 p_event uuid,p_name text,p_description text,p_starts timestamptz,p_closes timestamptz,
 p_fc numeric,p_diamonds numeric,p_confirm_until timestamptz
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE t public.dfc_z37_tournaments%rowtype;rev uuid;v integer;old jsonb;new jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF t.state<>'open' OR clock_timestamp()>=least(t.registration_closes_at,t.starts_at)
 THEN RAISE EXCEPTION 'Solo se modifican condiciones antes del cierre'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event AND state='pending')
 THEN RAISE EXCEPTION 'Resuelve la revisión anterior antes de publicar otra'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=p_event AND i.withdrawn_at IS NULL)
 THEN RAISE EXCEPTION 'La revisión requiere aprobación administrativa de los bots inscritos'; END IF;
 IF p_name IS NULL OR length(btrim(p_name)) NOT BETWEEN 1 AND 160 OR p_starts IS NULL OR p_closes IS NULL OR p_confirm_until IS NULL
 OR p_starts<=clock_timestamp() OR p_closes<=clock_timestamp() OR p_closes>p_starts
 OR p_confirm_until<=clock_timestamp() OR p_confirm_until>least(t.registration_closes_at,t.starts_at,p_closes,p_starts)
 OR p_fc IS NULL OR p_diamonds IS NULL OR p_fc NOT BETWEEN 0 AND 1000000 OR p_diamonds NOT BETWEEN 0 AND 1000000
 OR trunc(p_fc,2)<>p_fc OR trunc(p_diamonds,3)<>p_diamonds
 OR NOT ((t.signup_mode='free' AND p_fc=0 AND p_diamonds=0) OR (t.signup_mode='fc' AND p_fc>0 AND p_diamonds=0)
 OR (t.signup_mode='diamonds' AND p_fc=0 AND p_diamonds>0) OR (t.signup_mode IN ('both','either') AND p_fc>0 AND p_diamonds>0))
 THEN RAISE EXCEPTION 'Revisa fechas, plazo e importes'; END IF;
 old:=jsonb_build_object('name',t.name,'description',t.description,'starts_at',t.starts_at,'registration_closes_at',t.registration_closes_at,
  'entry_fc',t.entry_fc,'entry_diamonds',t.entry_diamonds,'signup_mode',t.signup_mode);
 new:=jsonb_build_object('name',btrim(p_name),'description',coalesce(p_description,''),'starts_at',p_starts,'registration_closes_at',p_closes,
  'entry_fc',p_fc,'entry_diamonds',p_diamonds,'signup_mode',t.signup_mode);
 IF old=new THEN RAISE EXCEPTION 'No hay cambios de condiciones'; END IF;
 SELECT coalesce(max(version),0)+1 INTO v FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event;
 INSERT INTO dfc_private.tournament_terms_revision_candidate(tournament_id,version,previous_terms,proposed_terms,confirm_until,created_by)
 VALUES(p_event,v,old,new,p_confirm_until,auth.uid()) RETURNING id INTO rev;
 INSERT INTO dfc_private.tournament_terms_consent_candidate(revision_id,tournament_id,user_id,old_fc,old_diamonds)
 SELECT rev,p_event,p.user_id,CASE WHEN p.signup_currency IN ('fc','both') THEN p.signup_amount ELSE 0 END,
  CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END
 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=p_event AND p.signup_cancelled_at IS NULL;
 PERFORM dfc_private.advance_tournament_terms_candidate(p_event);
 RETURN rev;
END;
$function$;
-- Pause fresh registrations while a proposed revision is being confirmed. The
-- existing registration RPC already locks the tournament and any charge rolls
-- back if this guard raises. When the revision is applied, registration resumes.
CREATE OR REPLACE FUNCTION dfc_private.guard_pending_terms_signup_candidate()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 PERFORM 1 FROM public.dfc_z37_tournaments WHERE id=NEW.tournament_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=NEW.tournament_id AND state='pending')
 THEN RAISE EXCEPTION 'Inscripciones en pausa mientras se confirman nuevas condiciones'; END IF;
 RETURN NEW;
END;
$function$;
CREATE TRIGGER dfc_pending_terms_signup_candidate BEFORE INSERT ON public.dfc_z37_tournament_players
 FOR EACH ROW EXECUTE FUNCTION dfc_private.guard_pending_terms_signup_candidate();
-- Own pending terms for the notification panel; no other participant information.
CREATE OR REPLACE FUNCTION public.dfc_web_pending_tournament_terms_candidate()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $function$
 SELECT coalesce(jsonb_agg(jsonb_build_object('revision_id',r.id,'tournament_id',r.tournament_id,'version',r.version,
 'previous_terms',r.previous_terms,'proposed_terms',r.proposed_terms,'confirm_until',r.confirm_until,'old_fc',c.old_fc::text,'old_diamonds',c.old_diamonds::text)
 ORDER BY r.confirm_until,r.id),'[]'::jsonb)
 FROM dfc_private.tournament_terms_revision_candidate r JOIN dfc_private.tournament_terms_consent_candidate c ON c.revision_id=r.id
 WHERE r.state='pending' AND c.decision='pending' AND c.user_id=auth.uid() AND r.confirm_until>statement_timestamp();
$function$;
REVOKE ALL ON FUNCTION dfc_private.advance_tournament_terms_candidate(uuid),dfc_private.guard_pending_terms_signup_candidate() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_web_stage_tournament_terms_candidate(uuid,text,text,timestamptz,timestamptz,numeric,numeric,timestamptz),public.dfc_web_pending_tournament_terms_candidate() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_stage_tournament_terms_candidate(uuid,text,text,timestamptz,timestamptz,numeric,numeric,timestamptz),public.dfc_web_pending_tournament_terms_candidate() TO authenticated;
COMMIT;
