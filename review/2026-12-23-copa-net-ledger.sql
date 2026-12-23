-- CANDIDATE: compatible signatures with deployed ranking functions; DO NOT deploy separately.
-- Does not modify past personal Copa credit. Requires completion of tournament hand/bonus
-- ledger, signed final settlement, original tie cohort snapshot and free-hand scorer.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.rank_tournament_runner_ups_review(
 p_champion uuid,p_players jsonb,p_cup_goal bigint,p_diamond_goal bigint
) RETURNS TABLE(user_id uuid,provisional_place bigint,needs_free_hand boolean)
 LANGUAGE plpgsql IMMUTABLE SET search_path='' AS $function$
DECLARE n bigint; unique_players bigint; invalid bigint; champion_count bigint;
BEGIN
 IF p_champion IS NULL OR jsonb_typeof(p_players) IS DISTINCT FROM 'array' THEN
  RAISE EXCEPTION 'Faltan resultados confirmados';
 END IF;
 -- Legacy goal arguments retained only for API compatibility. They do not weight ranking.
 SELECT count(*),count(DISTINCT p.id),
  count(*) FILTER(WHERE p.id IS NULL OR p.cup IS NULL OR p.diamonds IS NULL OR p.diamonds<0),
  count(*) FILTER(WHERE p.id=p_champion)
 INTO n,unique_players,invalid,champion_count
 FROM jsonb_to_recordset(p_players) AS p(id uuid,cup bigint,diamonds bigint);
 IF invalid<>0 OR n<>unique_players OR champion_count<>1 THEN
  RAISE EXCEPTION 'Clasificación incompleta: faltan datos confirmados';
 END IF;
 RETURN QUERY WITH ranked AS (
  SELECT p.id,1+rank() OVER (ORDER BY p.cup DESC,p.diamonds DESC) AS place,
   count(*) OVER(PARTITION BY p.cup,p.diamonds)>1 AS tied
  FROM jsonb_to_recordset(p_players) AS p(id uuid,cup bigint,diamonds bigint)
  WHERE p.id<>p_champion
 )
 SELECT r.id,r.place,r.tied FROM ranked r WHERE r.place<=10 ORDER BY r.place,r.id;
END;
$function$;
-- Separate immutable append-only hand/bonus awards; one award per stable source/kind/player.
-- No initial points are recorded; signed pass transfers come from the existing move ledger.
CREATE TABLE dfc_private.tournament_copa_awards_candidate (
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 hand_id bigint NOT NULL REFERENCES public.rf_domino_hands(id),
 user_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('hand','capicua','opening_pass','round_pass')),
 source_id bigint NOT NULL,
 points bigint NOT NULL CHECK(points>0),
 PRIMARY KEY(tournament_id,hand_id,user_id,kind,source_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id)
);
ALTER TABLE dfc_private.tournament_copa_awards_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE dfc_private.tournament_copa_awards_candidate FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.tournament_copa_net_candidate(p_event uuid)
 RETURNS TABLE(user_id uuid,net_points bigint)
 LANGUAGE sql STABLE SET search_path='' AS $function$
 WITH movements AS (
  SELECT recipient AS id,points::bigint AS delta FROM dfc_private.tournament_copa_pass_review WHERE tournament_id=p_event
  UNION ALL SELECT payer,-points::bigint FROM dfc_private.tournament_copa_pass_review WHERE tournament_id=p_event
  UNION ALL SELECT a.user_id,a.points FROM dfc_private.tournament_copa_awards_candidate a WHERE a.tournament_id=p_event
 ), score AS (SELECT id,sum(delta)::bigint AS net FROM movements GROUP BY id)
 SELECT p.user_id,coalesce(s.net,0) FROM public.dfc_z37_tournament_players p
 LEFT JOIN score s ON s.id=p.user_id
 WHERE p.tournament_id=p_event AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL;
$function$;
REVOKE ALL ON FUNCTION dfc_private.tournament_copa_net_candidate(uuid) FROM PUBLIC,anon,authenticated;
-- Input intentionally retains signed net values. No zeros substituted for unknown diamonds.
CREATE OR REPLACE FUNCTION dfc_private.tournament_copa_rank_input_review(p_event uuid)
 RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $function$
 SELECT jsonb_agg(jsonb_build_object('id',p.user_id,'cup',s.net_points,'diamonds',p.diamonds_remaining) ORDER BY p.user_id)
 FROM public.dfc_z37_tournament_players p JOIN dfc_private.tournament_copa_net_candidate(p_event) s ON s.user_id=p.user_id
 WHERE p.tournament_id=p_event AND p.final_position IS NOT NULL;
$function$;
COMMIT;
