CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_terms_candidate(p_event uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
 IF r.proposed_terms ? 'bot_limits' THEN
  INSERT INTO public.dfc_bot_plan(tournament_id,max_bots,general,currency)
  VALUES(p_event,(r.proposed_terms->'bot_limits'->>'max_bots')::integer,0,r.proposed_terms->'bot_limits'->>'currency')
  ON CONFLICT(tournament_id) DO UPDATE SET max_bots=excluded.max_bots,currency=excluded.currency;
 END IF;
 UPDATE dfc_private.tournament_terms_revision_candidate SET state='applied' WHERE id=r.id;
 RETURN true;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_web_confirm_tournament_terms_candidate(p_revision uuid, p_currency text, p_expected_fc numeric, p_expected_diamonds numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 IF (r.proposed_terms ? 'vip_levels' OR r.proposed_terms ? 'bot_limits') AND p_currency IS DISTINCT FROM p.signup_currency THEN RAISE EXCEPTION 'Mantén la moneda de inscripción original';END IF;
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
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_web_admin_tournament_limits_candidate(p_event uuid,p_capacity integer,p_max integer,p_currency text,p_confirm_until timestamptz DEFAULT NULL,p_pass bigint DEFAULT NULL,p_levels jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $fn$
DECLARE t public.dfc_z37_tournaments%rowtype; used integer; occupied integer; rev uuid; v integer; old_terms jsonb; next_terms jsonb; plan jsonb; old_plan jsonb; re_state text;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF t.state NOT IN ('draft','open') OR clock_timestamp()>=least(t.registration_closes_at,t.starts_at) OR EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event AND state='pending') THEN RAISE EXCEPTION 'Configuración cerrada o revisión pendiente'; END IF;
 SELECT count(*) INTO occupied FROM public.dfc_z37_tournament_players WHERE tournament_id=p_event AND signup_cancelled_at IS NULL;
 SELECT count(*) INTO used FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_event AND withdrawn_at IS NULL;
 IF p_capacity IS NULL OR p_capacity<greatest(t.min_players,t.paid_places,occupied) OR p_capacity>1000000 OR p_max IS NULL OR p_max<used OR p_max>p_capacity OR p_currency IS NULL OR p_currency='either' OR NOT(p_currency=t.signup_mode OR (t.signup_mode='either' AND p_currency IN ('fc','diamonds'))) THEN RAISE EXCEPTION 'Revisa cupo total, inscritos, máximo de bots y moneda'; END IF;
 IF (p_levels IS NULL) IS DISTINCT FROM (p_pass IS NULL) THEN RAISE EXCEPTION 'Completa las metas VIP y puntos por pase'; END IF;
 IF t.state='draft' THEN
  UPDATE public.dfc_z37_tournaments SET max_players=p_capacity,updated_at=clock_timestamp() WHERE id=p_event;
  IF p_levels IS NOT NULL THEN PERFORM public.dfc_web_admin_vip_save_candidate('tournament',p_event::text,p_pass,p_levels); END IF;
  PERFORM public.dfc_web_admin_tournament_bot_plan_candidate(p_event,p_max,p_currency);
  RETURN jsonb_build_object('status','saved');
 END IF;
 IF t.max_players IS NOT DISTINCT FROM p_capacity AND p_levels IS NULL THEN
  PERFORM public.dfc_web_admin_tournament_bot_plan_candidate(p_event,p_max,p_currency);
  RETURN jsonb_build_object('status','saved');
 END IF;
 IF used>0 OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=p_event AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL) OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables x JOIN public.rf_domino_hands h ON h.table_id=x.engine_table_id WHERE x.tournament_id=p_event) THEN RAISE EXCEPTION 'No se cambia el cupo con bots inscritos, jugadores activos o manos previas'; END IF;
 IF p_confirm_until IS NULL OR p_confirm_until<=clock_timestamp() OR p_confirm_until>least(t.registration_closes_at,t.starts_at) THEN RAISE EXCEPTION 'Indica un plazo futuro de confirmación anterior al cierre'; END IF;
 plan:=jsonb_build_object('max_bots',p_max,'currency',p_currency);
 SELECT jsonb_build_object('max_bots',x.max_bots,'currency',x.currency) INTO old_plan FROM public.dfc_bot_plan x WHERE x.tournament_id=p_event;
 IF p_levels IS NOT NULL THEN
  rev:=public.dfc_web_stage_tournament_vip_candidate(p_event,p_pass,p_levels,p_confirm_until,p_capacity);
  SELECT state INTO re_state FROM dfc_private.tournament_terms_revision_candidate WHERE id=rev;
  IF re_state='applied' THEN
   PERFORM public.dfc_web_admin_tournament_bot_plan_candidate(p_event,p_max,p_currency);
   UPDATE dfc_private.tournament_terms_revision_candidate SET previous_terms=previous_terms||jsonb_build_object('bot_limits',old_plan),proposed_terms=proposed_terms||jsonb_build_object('bot_limits',plan) WHERE id=rev;
  ELSIF re_state='pending' THEN
   UPDATE dfc_private.tournament_terms_revision_candidate SET previous_terms=previous_terms||jsonb_build_object('bot_limits',old_plan),proposed_terms=proposed_terms||jsonb_build_object('bot_limits',plan) WHERE id=rev;
  ELSE RAISE EXCEPTION 'Revisión en estado inesperado'; END IF;
 ELSE
  old_terms:=jsonb_build_object('name',t.name,'description',t.description,'starts_at',t.starts_at,'registration_closes_at',t.registration_closes_at,'entry_fc',t.entry_fc,'entry_diamonds',t.entry_diamonds,'signup_mode',t.signup_mode,'max_players',t.max_players,'bot_limits',old_plan);
  next_terms:=old_terms||jsonb_build_object('max_players',p_capacity,'bot_limits',plan);
  SELECT coalesce(max(version),0)+1 INTO v FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event;
  INSERT INTO dfc_private.tournament_terms_revision_candidate(tournament_id,version,previous_terms,proposed_terms,confirm_until,created_by) VALUES(p_event,v,old_terms,next_terms,p_confirm_until,auth.uid()) RETURNING id INTO rev;
  INSERT INTO dfc_private.tournament_terms_consent_candidate(revision_id,tournament_id,user_id,old_fc,old_diamonds)
  SELECT rev,p_event,p.user_id,CASE WHEN p.signup_currency IN('fc','both') THEN p.signup_amount ELSE 0 END,CASE WHEN p.signup_currency='diamonds' THEN p.signup_amount WHEN p.signup_currency='both' THEN p.signup_both_diamonds ELSE 0 END FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=p_event AND p.signup_cancelled_at IS NULL;
  PERFORM dfc_private.advance_tournament_terms_candidate(p_event);
  SELECT state INTO re_state FROM dfc_private.tournament_terms_revision_candidate WHERE id=rev;
 END IF;
 RETURN jsonb_build_object('status',CASE WHEN re_state='pending' THEN 'pending' ELSE 'saved' END,'revision_id',rev);
END $fn$;
REVOKE ALL ON FUNCTION public.dfc_web_admin_tournament_limits_candidate(uuid,integer,integer,text,timestamptz,bigint,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_admin_tournament_limits_candidate(uuid,integer,integer,text,timestamptz,bigint,jsonb) TO authenticated;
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
 SELECT jsonb_set(payload,'{tournaments}',coalesce(jsonb_agg(item||jsonb_build_object(
 'minimum_capacity',greatest(t.min_players,t.paid_places,(item->>'registered')::int),
 'close_at',least(t.registration_closes_at,t.starts_at),
 'capacity_editable',t.state='draft' OR (t.state='open' AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=t.id AND i.withdrawn_at IS NULL) AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=t.id AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL) AND NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables a JOIN public.rf_domino_hands h ON h.table_id=a.engine_table_id WHERE a.tournament_id=t.id)),
 'pending_capacity',r.proposed_terms->'max_players','pending_bot_limits',r.proposed_terms->'bot_limits','pending_confirm_until',r.confirm_until
 ) ORDER BY ord),'[]'::jsonb)) INTO payload
 FROM jsonb_array_elements(payload->'tournaments') WITH ORDINALITY a(item,ord)
 JOIN public.dfc_z37_tournaments t ON t.id=(item->>'id')::uuid
 LEFT JOIN dfc_private.tournament_terms_revision_candidate r ON r.tournament_id=t.id AND r.state='pending';
 RETURN jsonb_set(payload,'{profiles}',visible_profiles)||jsonb_build_object('bot_funds',jsonb_build_object('fc',(SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1),'diamonds',(SELECT balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1),'points_diamonds_shared',true));
END $function$
;