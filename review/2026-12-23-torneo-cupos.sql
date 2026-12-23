-- DFC review candidate — NOT APPLIED. Test in a clone before deployment.
-- Capacity is nullable for legacy tournaments; required before opening a new draft.
BEGIN;
ALTER TABLE public.dfc_z37_tournaments ADD COLUMN IF NOT EXISTS max_players integer;
ALTER TABLE public.dfc_z37_tournaments ADD CONSTRAINT dfc_review_tournament_capacity
 CHECK (max_players IS NULL OR (max_players >= min_players AND max_players >= 2));
CREATE OR REPLACE FUNCTION public.dfc_web_admin_save_tournament_copa(p_input jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare event_id uuid; event_state text; a integer; b bigint; c bigint; k text; capacity integer; minimum integer;
begin
 if auth.uid() is null or not coalesce(public.dfc_z37_is_admin(),false) then
  raise exception 'Solo Administración' using errcode='42501';
 end if;
 if jsonb_typeof(p_input) is distinct from 'object' then raise exception 'Configuración inválida'; end if;
 foreach k in array array['copa_points_per_pass','copa_goal_points','copa_goal_diamonds'] loop
  if not coalesce((p_input->>k) ~ '^[1-9][0-9]{0,8}$',false) then
   raise exception 'Indica valores enteros positivos para la Copa y la clasificación' using errcode='22023';
  end if;
 end loop;
 if not coalesce((p_input->>'max_players') ~ '^[1-9][0-9]{0,8}
 b:=(p_input->>'copa_goal_points')::bigint;
 c:=(p_input->>'copa_goal_diamonds')::bigint;
 event_id:=public.dfc_z37_admin_save_tournament(p_input-array['copa_points_per_pass','copa_goal_points','copa_goal_diamonds']);
 select state into event_state from public.dfc_z37_tournaments where id=event_id for update;
 if event_state is distinct from 'draft' then
   raise exception 'La regla de la Copa solo se guarda en el borrador' using errcode='22023';
 end if;
 update public.dfc_z37_tournaments set max_players=capacity where id=event_id;
 insert into dfc_private.tournament_copa_rule_review values(event_id,a,b,c)
 on conflict(tournament_id) do update
 set points_per_pass=excluded.points_per_pass,cup_goal=excluded.cup_goal,diamond_goal=excluded.diamond_goal;
 return event_id;
end;
$function$
,false) then
   raise exception 'Indica la cantidad máxima de participantes' using errcode='22023';
 end if;
 capacity:=(p_input->>'max_players')::integer;
 minimum:=(p_input->>'min_players')::integer;
 if minimum is null or minimum<2 or capacity<minimum then
   raise exception 'El cupo máximo debe cubrir el mínimo de participantes' using errcode='22023';
 end if;
 a:=(p_input->>'copa_points_per_pass')::integer;
 b:=(p_input->>'copa_goal_points')::bigint;
 c:=(p_input->>'copa_goal_diamonds')::bigint;
 event_id:=public.dfc_z37_admin_save_tournament(p_input-array['copa_points_per_pass','copa_goal_points','copa_goal_diamonds']);
 select state into event_state from public.dfc_z37_tournaments where id=event_id for update;
 if event_state is distinct from 'draft' then
   raise exception 'La regla de la Copa solo se guarda en el borrador' using errcode='22023';
 end if;
 insert into dfc_private.tournament_copa_rule_review values(event_id,a,b,c)
 on conflict(tournament_id) do update
 set points_per_pass=excluded.points_per_pass,cup_goal=excluded.cup_goal,diamond_goal=excluded.diamond_goal;
 return event_id;
end;
$function$;
CREATE OR REPLACE FUNCTION dfc_private.guard_tournament_capacity_review()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
DECLARE capacity integer; occupied bigint;
BEGIN
 IF NEW.signup_cancelled_at IS NOT NULL THEN RETURN NEW; END IF;
 SELECT max_players INTO capacity FROM public.dfc_z37_tournaments WHERE id=NEW.tournament_id FOR UPDATE;
 IF capacity IS NULL THEN RETURN NEW; END IF;
 SELECT count(*) INTO occupied FROM public.dfc_z37_tournament_players
 WHERE tournament_id=NEW.tournament_id AND signup_cancelled_at IS NULL;
 IF occupied >= capacity THEN RAISE EXCEPTION 'Torneo lleno: no quedan cupos' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION dfc_private.guard_tournament_capacity_review() FROM PUBLIC;
CREATE TRIGGER dfc_review_capacity_before_signup
 BEFORE INSERT ON public.dfc_z37_tournament_players FOR EACH ROW
 EXECUTE FUNCTION dfc_private.guard_tournament_capacity_review();

CREATE OR REPLACE FUNCTION dfc_private.require_tournament_capacity_review()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
BEGIN
 IF OLD.state='draft' AND NEW.state='open' AND NEW.max_players IS NULL THEN
   RAISE EXCEPTION 'Configura la cantidad máxima de participantes antes de abrir inscripciones' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END
$function$;
CREATE TRIGGER dfc_review_capacity_before_open
 BEFORE UPDATE OF state ON public.dfc_z37_tournaments FOR EACH ROW
 EXECUTE FUNCTION dfc_private.require_tournament_capacity_review();
COMMIT;
