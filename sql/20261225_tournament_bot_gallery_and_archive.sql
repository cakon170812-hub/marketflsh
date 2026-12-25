BEGIN;
DO $guard$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id='mf-bot-avatars' AND public AND file_size_limit=5242880 AND 'image/jpeg'=ANY(allowed_mime_types)) THEN RAISE EXCEPTION 'Unexpected bot-avatar bucket configuration'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='storage.objects'::regclass AND relrowsecurity) THEN RAISE EXCEPTION 'Storage RLS must remain enabled'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='mf184_leader_bot_avatars_insert') THEN RAISE EXCEPTION 'Existing normal bot avatar policy must be preserved'; END IF;
 IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='dfc_tournament_bot_avatar_gallery_insert') THEN RAISE EXCEPTION 'Tournament avatar policy already exists; verify before retry'; END IF;
END
$guard$;
CREATE POLICY dfc_tournament_bot_avatar_gallery_insert ON storage.objects FOR INSERT TO authenticated
 WITH CHECK (bucket_id='mf-bot-avatars' AND public.rf_is_leader((SELECT auth.uid())) AND name ~ '^tournament/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]jpg$');

-- Retirar un perfil del catálogo conserva su identidad, instancias y movimientos.
ALTER TABLE dfc_private.tournament_bot_profiles_candidate ADD COLUMN archived_at timestamptz;
ALTER TABLE dfc_private.tournament_bot_profiles_candidate ADD CONSTRAINT dfc_tournament_bot_archived_disabled CHECK(archived_at IS NULL OR NOT enabled);

CREATE FUNCTION dfc_private.guard_tournament_bot_profile_archive() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 -- Serialize with retirement. A stale enrollment request cannot reserve an archived profile.
 PERFORM 1 FROM dfc_private.tournament_bot_profiles_candidate
  WHERE id=NEW.bot_profile_id AND enabled AND archived_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El perfil del bot no está habilitado'; END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION dfc_private.guard_tournament_bot_profile_archive() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER dfc_guard_tournament_bot_profile_archive BEFORE INSERT ON dfc_private.tournament_bot_instances_candidate
FOR EACH ROW EXECUTE FUNCTION dfc_private.guard_tournament_bot_profile_archive();

CREATE FUNCTION public.dfc_web_admin_tournament_bot_archive(p_id uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE archived timestamptz;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.rf_is_leader(auth.uid()),false) THEN RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE='42501'; END IF;
 SELECT archived_at INTO archived FROM dfc_private.tournament_bot_profiles_candidate WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Perfil no existe'; END IF;
 IF archived IS NOT NULL THEN RETURN true; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i
 JOIN public.dfc_z37_tournaments t ON t.id=i.tournament_id
 WHERE i.bot_profile_id=p_id AND i.withdrawn_at IS NULL AND t.state IN ('draft','open','locked','running','settlement_pending')) THEN
  RAISE EXCEPTION 'El bot está asignado a un torneo activo. Retíralo del torneo cuando corresponda antes de eliminar el perfil.';
 END IF;
 UPDATE dfc_private.tournament_bot_profiles_candidate SET enabled=false,archived_at=clock_timestamp() WHERE id=p_id;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION public.dfc_web_admin_tournament_bot_archive(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_admin_tournament_bot_archive(uuid) TO authenticated;

CREATE FUNCTION public.dfc_web_admin_tournament_bot_catalog_gallery() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE payload jsonb; visible_profiles jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 payload:=public.dfc_web_admin_tournament_bot_catalog_candidate();
 SELECT coalesce(jsonb_agg(item ORDER BY ord),'[]'::jsonb) INTO visible_profiles
 FROM jsonb_array_elements(payload->'profiles') WITH ORDINALITY as a(item,ord)
 WHERE EXISTS(SELECT 1 FROM dfc_private.tournament_bot_profiles_candidate p WHERE p.id=(item->>'id')::uuid AND p.archived_at IS NULL);
 RETURN jsonb_set(payload,'{profiles}',visible_profiles);
END $$;
REVOKE ALL ON FUNCTION public.dfc_web_admin_tournament_bot_catalog_gallery() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_admin_tournament_bot_catalog_gallery() TO authenticated;
COMMIT;
