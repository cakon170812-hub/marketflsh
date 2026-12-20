-- Installer supplement for isolated fixtures, not a production migration.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE FUNCTION public.fixture_points_leave_status_v1(p_request uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE a uuid:=auth.uid(); i dfc_private.fixture_points_leave_intent; settled boolean;
BEGIN
 IF a IS NULL OR p_request IS NULL THEN RAISE EXCEPTION 'POINTS_LEAVE_INPUT'; END IF;
 SELECT * INTO i FROM dfc_private.fixture_points_leave_intent WHERE actor=a AND request_id=p_request;
 IF NOT FOUND THEN RAISE EXCEPTION 'POINTS_LEAVE_ADMISSION_NOT_OWNED'; END IF;
 SELECT EXISTS(SELECT FROM public.dfc_z37_points_matches m JOIN public.rf_domino_hands h ON h.table_id=m.engine_table_id
    WHERE m.id=i.match_id AND m.config_id=i.config_id AND m.engine_table_id=i.table_id
      AND m.state='settled' AND h.id=i.hand_id AND h.status='settled') INTO settled;
 RETURN pg_catalog.jsonb_build_object('state',i.state,'request',i.request_id,'hand_id',i.hand_id,'settled',settled);
END $f$;
REVOKE ALL ON FUNCTION public.fixture_points_leave_status_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_points_leave_status_v1(uuid) TO dfc_fixture_points_client;
