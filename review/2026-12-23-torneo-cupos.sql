-- DFC review candidate — NOT APPLIED. Test in a clone before deployment.
-- Legacy tournaments retain NULL capacity; a new draft must configure it before opening.
BEGIN;
ALTER TABLE public.dfc_z37_tournaments ADD COLUMN IF NOT EXISTS max_players integer;
ALTER TABLE public.dfc_z37_tournaments ADD CONSTRAINT dfc_review_tournament_capacity
 CHECK (max_players IS NULL OR (max_players >= 2 AND (state = 'draft' OR max_players >= min_players)));

CREATE OR REPLACE FUNCTION public.dfc_web_admin_save_tournament_copa(p_input jsonb)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE event_id uuid; event_state text; stored_minimum integer; a integer; b bigint; c bigint;
 k text; capacity integer; minimum integer;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(p_input) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Configuración inválida'; END IF;
 FOREACH k IN ARRAY ARRAY['copa_points_per_pass','copa_goal_points','copa_goal_diamonds','max_players','min_players'] LOOP
  IF NOT coalesce((p_input->>k) ~ '^[1-9][0-9]{0,8}$',false) THEN
   RAISE EXCEPTION 'Valor entero positivo requerido: %', k USING ERRCODE='22023';
  END IF;
 END LOOP;
 capacity := (p_input->>'max_players')::integer;
 minimum := (p_input->>'min_players')::integer;
 IF minimum < 2 OR capacity < minimum THEN
  RAISE EXCEPTION 'El cupo máximo debe cubrir el mínimo de participantes' USING ERRCODE='22023';
 END IF;
 a := (p_input->>'copa_points_per_pass')::integer;
 b := (p_input->>'copa_goal_points')::bigint;
 c := (p_input->>'copa_goal_diamonds')::bigint;
 event_id := public.dfc_z37_admin_save_tournament(p_input - ARRAY['copa_points_per_pass','copa_goal_points','copa_goal_diamonds','max_players']);
 SELECT state,min_players INTO event_state,stored_minimum FROM public.dfc_z37_tournaments WHERE id=event_id FOR UPDATE;
 IF event_state IS DISTINCT FROM 'draft' OR stored_minimum IS NULL OR capacity<stored_minimum THEN
  RAISE EXCEPTION 'La regla de la Copa solo se guarda en un borrador con cupos válidos' USING ERRCODE='22023';
 END IF;
 UPDATE public.dfc_z37_tournaments SET max_players=capacity WHERE id=event_id;
 INSERT INTO dfc_private.tournament_copa_rule_review(tournament_id,points_per_pass,cup_goal,diamond_goal)
 VALUES(event_id,a,b,c)
 ON CONFLICT(tournament_id) DO UPDATE
 SET points_per_pass=excluded.points_per_pass,cup_goal=excluded.cup_goal,diamond_goal=excluded.diamond_goal;
 RETURN event_id;
END;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.guard_tournament_capacity_review()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE capacity integer; occupied bigint;
BEGIN
 IF NEW.signup_cancelled_at IS NOT NULL THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD.tournament_id=NEW.tournament_id AND OLD.signup_cancelled_at IS NULL THEN RETURN NEW; END IF;
 END IF;
 SELECT max_players INTO capacity FROM public.dfc_z37_tournaments WHERE id=NEW.tournament_id FOR UPDATE;
 IF capacity IS NULL THEN RETURN NEW; END IF;
 SELECT count(*) INTO occupied FROM public.dfc_z37_tournament_players
 WHERE tournament_id=NEW.tournament_id AND signup_cancelled_at IS NULL;
 IF occupied>=capacity THEN RAISE EXCEPTION 'Torneo lleno: no quedan cupos' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.guard_tournament_capacity_review() FROM PUBLIC;
CREATE TRIGGER dfc_review_capacity_before_signup
 BEFORE INSERT OR UPDATE OF tournament_id,signup_cancelled_at ON public.dfc_z37_tournament_players
 FOR EACH ROW EXECUTE FUNCTION dfc_private.guard_tournament_capacity_review();

CREATE OR REPLACE FUNCTION dfc_private.require_tournament_capacity_review()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE occupied bigint;
BEGIN
 IF OLD.state='draft' AND NEW.state='open' AND NEW.max_players IS NULL THEN
  RAISE EXCEPTION 'Configura la cantidad máxima de participantes antes de abrir inscripciones' USING ERRCODE='23514';
 END IF;
 IF NEW.max_players IS DISTINCT FROM OLD.max_players THEN
  IF OLD.state IS DISTINCT FROM 'draft' THEN
   RAISE EXCEPTION 'Los cupos de un torneo publicado requieren el flujo de modificación y confirmación' USING ERRCODE='23514';
  END IF;
  SELECT count(*) INTO occupied FROM public.dfc_z37_tournament_players
  WHERE tournament_id=NEW.id AND signup_cancelled_at IS NULL;
  IF NEW.max_players IS NOT NULL AND NEW.max_players<occupied THEN
   RAISE EXCEPTION 'El cupo máximo no puede ser menor a los inscritos' USING ERRCODE='23514';
  END IF;
 END IF;
 RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.require_tournament_capacity_review() FROM PUBLIC;
CREATE TRIGGER dfc_review_capacity_before_open
 BEFORE UPDATE OF state,max_players,min_players ON public.dfc_z37_tournaments
 FOR EACH ROW EXECUTE FUNCTION dfc_private.require_tournament_capacity_review();
COMMIT;
