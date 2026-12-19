BEGIN;
SET LOCAL lock_timeout='3s';

CREATE TABLE IF NOT EXISTS dfc_private.cup_display_config (
 id integer PRIMARY KEY CHECK (id=1),
 home_fill_target bigint NOT NULL DEFAULT 10000 CHECK (home_fill_target BETWEEN 1 AND 1000000000),
 table_default_fill_target bigint NOT NULL DEFAULT 10000 CHECK (table_default_fill_target BETWEEN 1 AND 1000000000),
 defer_room_points boolean NOT NULL DEFAULT false
);
INSERT INTO dfc_private.cup_display_config(id) VALUES(1) ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS dfc_private.cup_table_fill_target (
 table_id bigint PRIMARY KEY REFERENCES public.rf_domino_tables(id) ON DELETE CASCADE,
 fill_target bigint NOT NULL CHECK (fill_target BETWEEN 1 AND 1000000000)
);
CREATE TABLE IF NOT EXISTS dfc_private.cup_room_pending (
 user_id uuid NOT NULL, source_kind text NOT NULL, source_id text NOT NULL,
 seat_id uuid NOT NULL, table_id bigint NOT NULL, points integer NOT NULL CHECK (points>0),
 PRIMARY KEY(user_id,source_kind,source_id),
 FOREIGN KEY(user_id,source_kind,source_id) REFERENCES dfc_private.cup_score_events(user_id,source_kind,source_id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS cup_room_pending_seat_idx ON dfc_private.cup_room_pending(user_id,seat_id,table_id);
ALTER TABLE dfc_private.cup_display_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.cup_table_fill_target ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.cup_room_pending ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.cup_display_config,dfc_private.cup_table_fill_target,dfc_private.cup_room_pending FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.cup_room_release(p_user uuid,p_seat uuid,p_table bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_points bigint;
BEGIN
 IF p_user IS NULL OR p_seat IS NULL OR p_table IS NULL THEN RETURN; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dfc_cup_room:'||p_user::text,0));
 WITH released AS (
  DELETE FROM dfc_private.cup_room_pending
  WHERE user_id=p_user AND seat_id=p_seat AND table_id=p_table
  RETURNING points
 )
 SELECT coalesce(sum(points),0) INTO v_points FROM released;
 IF v_points>0 AND EXISTS(SELECT 1 FROM public.rf_profiles WHERE id=p_user) THEN
   INSERT INTO dfc_private.cup_score_totals AS totals(user_id,total_points)
   VALUES(p_user,v_points)
   ON CONFLICT(user_id) DO UPDATE SET total_points=totals.total_points+EXCLUDED.total_points,updated_at=clock_timestamp();
 END IF;
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_room_release(uuid,uuid,bigint) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.cup_room_seat_departed()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_OP='DELETE' THEN
   IF EXISTS(SELECT 1 FROM dfc_private.cup_display_config WHERE id=1 AND defer_room_points)
     OR EXISTS(SELECT 1 FROM dfc_private.cup_room_pending p WHERE p.user_id=OLD.user_id AND p.seat_id=OLD.id AND p.table_id=OLD.table_id) THEN
     PERFORM dfc_private.cup_room_release(OLD.user_id,OLD.id,OLD.table_id);
   END IF;
   RETURN OLD;
 END IF;
 IF (OLD.id,OLD.user_id,OLD.table_id) IS DISTINCT FROM (NEW.id,NEW.user_id,NEW.table_id)
   AND (EXISTS(SELECT 1 FROM dfc_private.cup_display_config WHERE id=1 AND defer_room_points)
     OR EXISTS(SELECT 1 FROM dfc_private.cup_room_pending p WHERE p.user_id=OLD.user_id AND p.seat_id=OLD.id AND p.table_id=OLD.table_id)) THEN
   PERFORM dfc_private.cup_room_release(OLD.user_id,OLD.id,OLD.table_id);
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_room_seat_departed() FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.cup_credit_score(p_user uuid,p_kind text,p_source text,p_mode text,p_points integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_table bigint; v_seat uuid; v_defer boolean;
BEGIN
 IF p_points IS NULL OR p_points<=0 OR p_user IS NULL
   OR EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p_user) THEN RETURN; END IF;
 SELECT defer_room_points INTO v_defer FROM dfc_private.cup_display_config WHERE id=1;
 IF v_defer THEN
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dfc_cup_room:'||p_user::text,0));
   IF p_kind='hand' AND p_source ~ '^[0-9]{1,18}$' THEN
     SELECT table_id INTO v_table FROM public.rf_domino_hands WHERE id=p_source::bigint;
   ELSIF p_kind='match' AND p_source ~ '^[0-9a-fA-F-]{36}$' THEN
     SELECT engine_table_id INTO v_table FROM public.dfc_z37_points_matches WHERE id=p_source::uuid;
   END IF;
   IF v_table IS NOT NULL THEN
     SELECT id INTO v_seat FROM public.rf_domino_seats WHERE table_id=v_table AND user_id=p_user;
   END IF;
 END IF;
 INSERT INTO dfc_private.cup_score_events(user_id,source_kind,source_id,game_mode,points)
 VALUES(p_user,p_kind,p_source,p_mode,p_points) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN; END IF;
 IF v_seat IS NOT NULL THEN
   INSERT INTO dfc_private.cup_room_pending(user_id,source_kind,source_id,seat_id,table_id,points)
   VALUES(p_user,p_kind,p_source,v_seat,v_table,p_points);
 ELSE
   INSERT INTO dfc_private.cup_score_totals AS totals(user_id,total_points) VALUES(p_user,p_points)
   ON CONFLICT(user_id) DO UPDATE SET total_points=totals.total_points+EXCLUDED.total_points,updated_at=clock_timestamp();
 END IF;
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_credit_score(uuid,text,text,text,integer) FROM PUBLIC,anon,authenticated;

DROP TRIGGER IF EXISTS zzz_cup_room_seat_departed ON public.rf_domino_seats;
CREATE TRIGGER zzz_cup_room_seat_departed AFTER DELETE OR UPDATE OF id,user_id,table_id ON public.rf_domino_seats
FOR EACH ROW EXECUTE FUNCTION dfc_private.cup_room_seat_departed();

CREATE OR REPLACE FUNCTION public.dfc_cup_display_state()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_display_config%ROWTYPE; v_table bigint; v_seat uuid; v_room bigint; v_goal bigint;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_display_config WHERE id=1;
 SELECT id,table_id INTO v_seat,v_table FROM public.rf_domino_seats WHERE user_id=uid;
 SELECT fill_target INTO v_goal FROM dfc_private.cup_table_fill_target WHERE table_id=v_table;
 IF v_seat IS NOT NULL THEN
   SELECT coalesce(sum(points),0) INTO v_room FROM dfc_private.cup_room_pending
   WHERE user_id=uid AND seat_id=v_seat AND table_id=v_table;
 END IF;
 RETURN jsonb_build_object('table_id',v_table::text,'table_points',coalesce(v_room,0)::text,
 'table_fill_target',coalesce(v_goal,cfg.table_default_fill_target)::text,'home_fill_target',cfg.home_fill_target::text,
 'room_tracking_enabled',cfg.defer_room_points);
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_display_state() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_cup_display_state() TO authenticated;

CREATE OR REPLACE FUNCTION public.dfc_cup_display_admin(p_home bigint DEFAULT NULL,p_table bigint DEFAULT NULL,p_target bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); cfg dfc_private.cup_display_config%ROWTYPE; v_goal bigint;
BEGIN
 IF uid IS NULL OR NOT public.rf_is_leader(uid) THEN RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE='42501'; END IF;
 IF p_home IS NOT NULL AND p_home NOT BETWEEN 1 AND 1000000000 THEN RAISE EXCEPTION 'Meta de Inicio inválida' USING ERRCODE='22023'; END IF;
 IF p_target IS NOT NULL AND (p_table IS NULL OR p_target NOT BETWEEN 1 AND 1000000000) THEN RAISE EXCEPTION 'Meta o mesa inválida' USING ERRCODE='22023'; END IF;
 IF p_table IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.rf_domino_tables WHERE id=p_table) THEN RAISE EXCEPTION 'No se encontró esa mesa' USING ERRCODE='22023'; END IF;
 IF p_home IS NOT NULL THEN UPDATE dfc_private.cup_display_config SET home_fill_target=p_home WHERE id=1; END IF;
 IF p_target IS NOT NULL THEN
   INSERT INTO dfc_private.cup_table_fill_target(table_id,fill_target) VALUES(p_table,p_target)
   ON CONFLICT(table_id) DO UPDATE SET fill_target=EXCLUDED.fill_target;
 END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_display_config WHERE id=1;
 SELECT fill_target INTO v_goal FROM dfc_private.cup_table_fill_target WHERE table_id=p_table;
 RETURN jsonb_build_object('home_fill_target',cfg.home_fill_target::text,'table_id',p_table::text,
 'table_fill_target',coalesce(v_goal,cfg.table_default_fill_target)::text,'table_override',v_goal IS NOT NULL);
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_display_admin(bigint,bigint,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_cup_display_admin(bigint,bigint,bigint) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
