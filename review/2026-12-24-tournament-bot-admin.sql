-- REVIEW ONLY: administrator controls for dedicated tournament bot profiles and assignments.
BEGIN;
CREATE FUNCTION public.dfc_web_admin_tournament_bot_catalog_candidate() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE payload jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 SELECT jsonb_build_object(
 'profiles',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'name',display_name,'avatar',avatar_url,'difficulty',difficulty,'enabled',enabled) ORDER BY display_name,id) FROM dfc_private.tournament_bot_profiles_candidate),'[]'::jsonb),
 'tournaments',coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'name',t.name,'state',t.state,'max_players',t.max_players,'entry_mode',t.signup_mode,'entry_fc',t.entry_fc,'entry_diamonds',t.entry_diamonds,'rebuy_max',t.rebuy_max,
 'editable',t.state IN('draft','open') AND clock_timestamp()<least(t.registration_closes_at,t.starts_at) AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate r WHERE r.tournament_id=t.id AND r.state='pending'),
 'ready',EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate c WHERE c.tournament_id=t.id),'max_bots',p.max_bots,'currency',p.currency,
 'registered',(SELECT count(*) FROM public.dfc_z37_tournament_players u WHERE u.tournament_id=t.id AND u.signup_cancelled_at IS NULL),
 'bots',coalesce((SELECT jsonb_agg(jsonb_build_object('profile',i.bot_profile_id,'name',i.display_name,'avatar',i.avatar_url,'rebuy_enabled',i.rebuy_enabled,'rebuy_limit',i.rebuy_limit,'status',u.status,'rebuys_used',u.rebuys_used) ORDER BY i.display_name,i.id) FROM dfc_private.tournament_bot_instances_candidate i JOIN public.dfc_z37_tournament_players u ON u.tournament_id=i.tournament_id AND u.user_id=i.user_id WHERE i.tournament_id=t.id AND i.withdrawn_at IS NULL AND u.signup_cancelled_at IS NULL),'[]'::jsonb)) ORDER BY t.starts_at,t.id)
 FROM public.dfc_z37_tournaments t LEFT JOIN public.dfc_bot_plan p ON p.tournament_id=t.id WHERE t.state IN('draft','open','locked','running')),'[]'::jsonb),
 'available_identities',(SELECT count(*) FROM dfc_private.tournament_bot_account_pool_candidate p JOIN public.rf_profiles f ON f.id=p.user_id AND f.role='user'
 WHERE NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players i WHERE i.user_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_fund_v17 i WHERE i.receiver_user_id=p.user_id))
 ) INTO payload;RETURN payload;
END $$;
CREATE FUNCTION public.dfc_web_admin_tournament_bot_profile_candidate(p_id uuid,p_name text,p_avatar text,p_difficulty integer,p_enabled boolean) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid();out_id uuid;
BEGIN
 IF uid IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 IF length(btrim(coalesce(p_name,''))) NOT BETWEEN 1 AND 100 OR p_difficulty IS NULL OR p_difficulty NOT BETWEEN 0 AND 100 OR p_enabled IS NULL OR (nullif(btrim(p_avatar),'') IS NOT NULL AND p_avatar !~* '^https://') THEN RAISE EXCEPTION 'Nombre, foto HTTPS o dificultad inválidos';END IF;
 IF p_id IS NULL THEN
  INSERT INTO dfc_private.tournament_bot_profiles_candidate(display_name,avatar_url,difficulty,enabled,created_by) VALUES(btrim(p_name),nullif(btrim(p_avatar),''),p_difficulty,p_enabled,uid) RETURNING id INTO out_id;
 ELSE
  UPDATE dfc_private.tournament_bot_profiles_candidate SET display_name=btrim(p_name),avatar_url=nullif(btrim(p_avatar),''),difficulty=p_difficulty,enabled=p_enabled WHERE id=p_id RETURNING id INTO STRICT out_id;
 END IF;RETURN out_id;
END $$;
CREATE FUNCTION public.dfc_web_admin_tournament_bot_plan_candidate(p_event uuid,p_max integer,p_currency text) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t public.dfc_z37_tournaments%rowtype;used int;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT t FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF t.state NOT IN('draft','open') OR clock_timestamp()>=least(t.registration_closes_at,t.starts_at) OR EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate r WHERE r.tournament_id=p_event AND r.state='pending') THEN RAISE EXCEPTION 'Configuración cerrada';END IF;
 SELECT count(*) INTO used FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=p_event AND withdrawn_at IS NULL;
 IF t.max_players IS NULL OR p_max IS NULL OR p_max<used OR p_max>t.max_players OR p_currency IS NULL OR NOT(p_currency=t.signup_mode OR (t.signup_mode='either' AND p_currency IN('fc','diamonds'))) OR p_currency='either' THEN RAISE EXCEPTION 'Cupo o moneda inválidos';END IF;
 INSERT INTO public.dfc_bot_plan(tournament_id,max_bots,general,currency) VALUES(p_event,p_max,0,p_currency)
 ON CONFLICT(tournament_id) DO UPDATE SET max_bots=excluded.max_bots,currency=excluded.currency;RETURN true;
END $$;
CREATE FUNCTION public.dfc_web_admin_tournament_bot_enroll_candidate(p_event uuid,p_profile uuid,p_rebuy boolean,p_limit integer,p_currency text,p_fc numeric,p_diamonds numeric,p_request uuid) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=p_event) OR EXISTS(SELECT 1 FROM dfc_private.tournament_terms_revision_candidate WHERE tournament_id=p_event AND state='pending') THEN RAISE EXCEPTION 'Activa primero la nueva configuración de torneo';END IF;
 RETURN dfc_private.enroll_tournament_bot_candidate(p_event,p_profile,p_rebuy,p_limit,p_currency,p_fc,p_diamonds,p_request);
END $$;
CREATE FUNCTION public.dfc_web_admin_tournament_bot_withdraw_candidate(p_event uuid,p_profile uuid,p_request uuid) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';END IF;
 RETURN dfc_private.withdraw_tournament_bot_candidate(p_event,p_profile,p_request);
END $$;
REVOKE ALL ON FUNCTION public.dfc_web_admin_tournament_bot_catalog_candidate(),public.dfc_web_admin_tournament_bot_profile_candidate(uuid,text,text,integer,boolean),public.dfc_web_admin_tournament_bot_plan_candidate(uuid,integer,text),public.dfc_web_admin_tournament_bot_enroll_candidate(uuid,uuid,boolean,integer,text,numeric,numeric,uuid),public.dfc_web_admin_tournament_bot_withdraw_candidate(uuid,uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_admin_tournament_bot_catalog_candidate(),public.dfc_web_admin_tournament_bot_profile_candidate(uuid,text,text,integer,boolean),public.dfc_web_admin_tournament_bot_plan_candidate(uuid,integer,text),public.dfc_web_admin_tournament_bot_enroll_candidate(uuid,uuid,boolean,integer,text,numeric,numeric,uuid),public.dfc_web_admin_tournament_bot_withdraw_candidate(uuid,uuid,uuid) TO authenticated;
COMMIT;
