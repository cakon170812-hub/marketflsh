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
 entry_fc=(r.proposed_terms->>'entry_fc')::numeric,entry_diamonds=(r.proposed_terms->>'entry_diamonds')::numeric,
 max_players=CASE WHEN r.proposed_terms ? 'max_players' THEN (r.proposed_terms->>'max_players')::int ELSE t.max_players END,updated_at=clock_timestamp()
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


-- Published capacity can change only through a fully resolved immutable revision.
CREATE OR REPLACE FUNCTION dfc_private.require_tournament_capacity_review()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE occupied bigint;
BEGIN
 IF OLD.state='draft' AND NEW.state='open' AND NEW.max_players IS NULL THEN
  RAISE EXCEPTION 'Configura la cantidad máxima de participantes antes de abrir inscripciones' USING ERRCODE='23514';
 END IF;
 IF NEW.max_players IS DISTINCT FROM OLD.max_players THEN
  IF OLD.state IS DISTINCT FROM 'draft' AND NOT(OLD.state='open' AND EXISTS(
    SELECT 1 FROM dfc_private.tournament_terms_revision_candidate r
    WHERE r.tournament_id=OLD.id AND r.state='pending' AND r.proposed_terms ? 'max_players'
      AND (r.proposed_terms->>'max_players')::int=NEW.max_players
      AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_terms_consent_candidate c WHERE c.revision_id=r.id AND c.decision='pending')
  )) THEN RAISE EXCEPTION 'Los cupos de un torneo publicado requieren la confirmación de los inscritos' USING ERRCODE='23514';END IF;
  SELECT count(*) INTO occupied FROM public.dfc_z37_tournament_players WHERE tournament_id=NEW.id AND signup_cancelled_at IS NULL;
  IF NEW.max_players IS NULL OR NEW.max_players<greatest(occupied,NEW.min_players,NEW.paid_places) THEN
   RAISE EXCEPTION 'El cupo máximo debe cubrir inscritos, mínimo y plazas premiadas' USING ERRCODE='23514';
  END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE FUNCTION public.dfc_web_stage_tournament_vip_candidate(p_event uuid,p_pass bigint,p_levels jsonb,p_confirm_until timestamptz,p_capacity integer DEFAULT NULL)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t public.dfc_z37_tournaments%rowtype; rev uuid; v int; old jsonb; new jsonb; existing bigint;capacity integer;occupied bigint;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF t.state<>'open' OR clock_timestamp()>=least(t.registration_closes_at,t.starts_at) OR p_confirm_until IS NULL OR p_confirm_until<=clock_timestamp() OR p_confirm_until>least(t.registration_closes_at,t.starts_at) THEN RAISE EXCEPTION 'Revisa el plazo de confirmación';END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables x JOIN public.rf_domino_hands h ON h.table_id=x.engine_table_id WHERE x.tournament_id=p_event) OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=p_event AND entry_confirmed_at IS NOT NULL AND signup_cancelled_at IS NULL) THEN RAISE EXCEPTION 'No se cambian reglas con jugadores activos o manos previas';END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event AND state='pending') THEN RAISE EXCEPTION 'Resuelve la revisión anterior';END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_event AND withdrawn_at IS NULL) THEN RAISE EXCEPTION 'Primero resuelve la autorización de los bots inscritos';END IF;
 SELECT count(*) INTO occupied FROM public.dfc_z37_tournament_players WHERE tournament_id=p_event AND signup_cancelled_at IS NULL;
 capacity:=coalesce(p_capacity,t.max_players);
 IF capacity IS NULL OR capacity<greatest(t.min_players,t.paid_places,occupied) OR capacity>1000000 THEN RAISE EXCEPTION 'Define un cupo máximo que cubra a los inscritos y las plazas premiadas';END IF;
 IF p_pass IS NULL OR p_pass<0 OR jsonb_typeof(p_levels) IS DISTINCT FROM 'array' OR jsonb_array_length(p_levels)=0 THEN RAISE EXCEPTION 'Configuración VIP incompleta';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_levels) item WHERE jsonb_typeof(item) IS DISTINCT FROM 'object' OR NOT coalesce((item->>'target_points')~'^[1-9][0-9]{0,17}$',false) OR NOT coalesce((item->>'reward_amount')~'^[0-9]{1,15}([.][0-9]{1,3})?$',false) OR coalesce(item->>'reward_currency','') NOT IN('none','fc','diamonds') OR (item->>'reward_currency'='none' AND (item->>'reward_amount')::numeric<>0)) THEN RAISE EXCEPTION 'Revisa metas y recompensas VIP';END IF;
 old:=jsonb_build_object('name',t.name,'description',t.description,'starts_at',t.starts_at,'registration_closes_at',t.registration_closes_at,'entry_fc',t.entry_fc,'entry_diamonds',t.entry_diamonds,'signup_mode',t.signup_mode,'max_players',t.max_players);
 SELECT id INTO existing FROM dfc_private.copa_vip_config_candidate WHERE tournament_id=p_event ORDER BY id DESC LIMIT 1;
 IF existing IS NOT NULL THEN old:=old||jsonb_build_object('vip_pass',(SELECT points_per_pass FROM dfc_private.copa_vip_config_candidate WHERE id=existing),'vip_levels',(SELECT jsonb_agg(jsonb_build_object('target_points',target_points::text,'reward_amount',reward_amount::text,'reward_currency',reward_currency) ORDER BY vip_level) FROM dfc_private.copa_vip_level_candidate WHERE config_id=existing));END IF;
 new:=old||jsonb_build_object('vip_pass',p_pass,'vip_levels',p_levels,'max_players',capacity);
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
REVOKE ALL ON FUNCTION public.dfc_web_stage_tournament_vip_candidate(uuid,bigint,jsonb,timestamptz,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_stage_tournament_vip_candidate(uuid,bigint,jsonb,timestamptz,integer) TO authenticated;CREATE OR REPLACE FUNCTION public.dfc_web_admin_vip_catalog_candidate()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
DECLARE result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';
 END IF;
 WITH scopes AS (
  SELECT 'normal'::text AS kind,id::text AS scope_id,name, true AS editable,false AS revision_editable,NULL::timestamptz AS close_at,NULL::int AS max_players,NULL::int AS minimum_capacity FROM public.rf_domino_configs WHERE dfc_private.is_normal_vip_config_candidate(id)
  UNION ALL SELECT 'points',id::text,name,true,false,NULL::timestamptz,NULL::int,NULL::int FROM public.dfc_z37_points_configs WHERE archived_at IS NULL
  UNION ALL SELECT 'tournament',id::text,name,state='draft',state='open' AND clock_timestamp()<least(registration_closes_at,starts_at),least(registration_closes_at,starts_at),max_players,greatest(min_players,paid_places,(SELECT count(*)::int FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=dfc_z37_tournaments.id AND p.signup_cancelled_at IS NULL)) FROM public.dfc_z37_tournaments WHERE archived_at IS NULL AND state IN ('draft','open','running','settlement_pending')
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
  'revision_editable',revision_editable,'close_at',close_at,'max_players',max_players,'minimum_capacity',minimum_capacity,'config_id',config_id,'points_per_pass',points_per_pass::text,'levels',levels) ORDER BY kind,name,scope_id),'[]'::jsonb)
 INTO result FROM data;
 RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_confirm_tournament_terms_candidate(
 p_revision uuid,p_currency text,p_expected_fc numeric,p_expected_diamonds numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid();ev uuid;t public.dfc_z37_tournaments%rowtype;r dfc_private.tournament_terms_revision_candidate%rowtype;
 c dfc_private.tournament_terms_consent_candidate%rowtype;p public.dfc_z37_tournament_players%rowtype;
 m text;f numeric;d numeric;delta_f numeric;delta_d numeric;balance_after numeric;ref text;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT tournament_id INTO STRICT ev FROM dfc_private.tournament_terms_revision_candidate WHERE id=p_revision;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 SELECT * INTO STRICT r FROM dfc_private.tournament_terms_revision_candidate WHERE id=p_revision FOR UPDATE;
 SELECT * INTO STRICT c FROM dfc_private.tournament_terms_consent_candidate WHERE revision_id=p_revision AND user_id=uid FOR UPDATE;
 SELECT * INTO STRICT p FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND user_id=uid FOR UPDATE;
 IF c.decision='accepted' THEN
  IF c.new_fc IS DISTINCT FROM p_expected_fc OR c.new_diamonds IS DISTINCT FROM p_expected_diamonds THEN RAISE EXCEPTION 'La confirmación ya fue registrada con otros importes'; END IF;
  RETURN jsonb_build_object('status','accepted','version',r.version);
 END IF;
 IF c.decision<>'pending' OR r.state<>'pending' OR t.state<>'open' OR clock_timestamp()>=r.confirm_until
  OR p.signup_cancelled_at IS NOT NULL OR p.entry_confirmed_at IS NOT NULL OR p.status<>'registered' THEN RAISE EXCEPTION 'La confirmación ya no está disponible'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=ev AND i.user_id=uid)
 THEN RAISE EXCEPTION 'El bot requiere confirmación administrativa'; END IF;
 IF r.proposed_terms ? 'vip_levels' AND p_currency IS DISTINCT FROM p.signup_currency THEN RAISE EXCEPTION 'Mantén la moneda de inscripción original';END IF;
 m:=r.proposed_terms->>'signup_mode';
 IF p_currency IS NULL OR m IS NULL OR p_currency NOT IN ('free','fc','diamonds','both')
  OR NOT (p_currency=m OR (m='either' AND p_currency IN ('fc','diamonds'))) THEN RAISE EXCEPTION 'Moneda inválida'; END IF;
 f:=CASE WHEN p_currency IN ('fc','both') THEN (r.proposed_terms->>'entry_fc')::numeric ELSE 0 END;
 d:=CASE WHEN p_currency IN ('diamonds','both') THEN (r.proposed_terms->>'entry_diamonds')::numeric ELSE 0 END;
 IF f IS NULL OR d IS NULL OR f<0 OR d<0 OR f>1000000 OR d>1000000 OR trunc(f,2)<>f OR trunc(d,3)<>d
 OR f IS DISTINCT FROM p_expected_fc OR d IS DISTINCT FROM p_expected_diamonds THEN RAISE EXCEPTION 'Cambió el importe'; END IF;
 IF (CASE WHEN p.signup_currency IN ('fc','both') THEN p.signup_amount ELSE 0 END) IS DISTINCT FROM c.old_fc
 OR (CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END) IS DISTINCT FROM c.old_diamonds
 THEN RAISE EXCEPTION 'El recibo anterior no coincide'; END IF;
 delta_f:=f-c.old_fc;delta_d:=d-c.old_diamonds;ref:='DFC:TOURNAMENT:TERMS:'||p_revision||':'||uid;
 IF delta_f>0 THEN
  UPDATE public.rf_profiles SET balance=balance-delta_f,updated_at=clock_timestamp() WHERE id=uid AND balance>=delta_f RETURNING balance INTO balance_after;
  IF NOT FOUND THEN RAISE EXCEPTION 'Flash Coin insuficiente'; END IF;
  INSERT INTO public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference) VALUES(uid,-delta_f,balance_after,'TORNEO_CAMBIO_INSCRIPCION',ref||':fc');
 ELSIF delta_f<0 THEN
  PERFORM dfc_private.issue_tournament_refund_candidate(ev,uid,ref||':fc','fc',-delta_f,'terms_difference');
 END IF;
 IF delta_d>0 THEN
  IF NOT public.dfc_z9_diamond_transfer(uid,NULL,delta_d,ref||':diamonds','TORNEO_CAMBIO_INSCRIPCION',true,jsonb_build_object('tournament_id',ev))
  THEN RAISE EXCEPTION 'Cargo de diamantes no confirmado'; END IF;
 ELSIF delta_d<0 THEN
  PERFORM dfc_private.issue_tournament_refund_candidate(ev,uid,ref||':diamonds','diamonds',-delta_d,'terms_difference');
 END IF;
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=fc_signup_gross+delta_f,diamond_signup_gross=diamond_signup_gross+delta_d,updated_at=clock_timestamp()
 WHERE tournament_id=ev AND fc_signup_gross+delta_f>=0 AND diamond_signup_gross+delta_d>=0;
 IF NOT FOUND THEN RAISE EXCEPTION 'Fondos del torneo no conciliados'; END IF;
 UPDATE public.dfc_z37_tournament_players SET signup_currency=p_currency,
  signup_amount=CASE WHEN p_currency='diamonds' THEN d ELSE f END,signup_both_diamonds=CASE WHEN p_currency='both' THEN d ELSE 0 END
 WHERE tournament_id=ev AND user_id=uid;
 UPDATE dfc_private.tournament_terms_consent_candidate SET decision='accepted',new_fc=f,new_diamonds=d,decided_at=clock_timestamp()
 WHERE revision_id=p_revision AND user_id=uid;
 RETURN jsonb_build_object('status','accepted','version',r.version,'delta_fc',delta_f,'delta_diamonds',delta_d);
END;
$function$;

COMMIT;
