-- Candidate only, deliberately not called by the existing settlement engine.
-- Caller must lock the tournament, derive trusted participant snapshots and resolve all rebuy timers.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.tournament_final_ranking_review(
 p_players jsonb, p_hand_open boolean, p_pending_rebuy boolean
) RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path='' AS $function$
DECLARE n bigint; unique_n bigint; invalid_n bigint; active_n bigint;
 best_points bigint; best_diamonds bigint; candidates jsonb; champion uuid; positions jsonb; tie_pending boolean;
BEGIN
 IF jsonb_typeof(p_players) IS DISTINCT FROM 'array' OR p_hand_open IS NULL OR p_pending_rebuy IS NULL THEN
  RAISE EXCEPTION 'Estado incompleto del torneo';
 END IF;
 SELECT count(*),count(DISTINCT p.id),
  count(*) FILTER (WHERE p.id IS NULL OR p.points IS NULL OR p.diamonds IS NULL
   OR p.diamonds<0 OR p.active IS NULL OR p.last_group IS NULL OR (p.active AND p.diamonds=0)),
  count(*) FILTER (WHERE p.active)
 INTO n,unique_n,invalid_n,active_n
 FROM jsonb_to_recordset(p_players) p(id uuid,points bigint,diamonds bigint,active boolean,last_group boolean);
 IF n=0 OR n<>unique_n OR invalid_n<>0 THEN RAISE EXCEPTION 'Participantes incompletos o duplicados'; END IF;
 IF p_hand_open OR p_pending_rebuy OR active_n>1 THEN RETURN jsonb_build_object('state','continue'); END IF;
 SELECT p.points,p.diamonds INTO best_points,best_diamonds
 FROM jsonb_to_recordset(p_players) p(id uuid,points bigint,diamonds bigint,active boolean,last_group boolean)
 WHERE (active_n=1 AND p.active) OR (active_n=0 AND p.last_group)
 ORDER BY p.points DESC,p.diamonds DESC LIMIT 1;
 IF NOT FOUND THEN RAISE EXCEPTION 'Falta el último grupo eliminado'; END IF;
 SELECT jsonb_agg(p.id ORDER BY p.id) INTO candidates
 FROM jsonb_to_recordset(p_players) p(id uuid,points bigint,diamonds bigint,active boolean,last_group boolean)
 WHERE ((active_n=1 AND p.active) OR (active_n=0 AND p.last_group))
 AND p.points=best_points AND p.diamonds=best_diamonds;
 IF jsonb_array_length(candidates)>1 THEN
  RETURN jsonb_build_object('state','champion-tiebreak','ids',candidates);
 END IF;
 champion:=(candidates->>0)::uuid;
 WITH ranked AS (
  SELECT p.id,1+rank() OVER (ORDER BY p.points DESC,p.diamonds DESC) AS place,
   count(*) OVER (PARTITION BY p.points,p.diamonds)>1 AS tie
  FROM jsonb_to_recordset(p_players) p(id uuid,points bigint,diamonds bigint,active boolean,last_group boolean)
  WHERE p.id<>champion
 ), all_places AS (
  SELECT champion AS id,1::bigint AS place,false AS tie
  UNION ALL SELECT id,place,tie FROM ranked
 )
 SELECT jsonb_agg(jsonb_build_object('id',id,'place',place,'tie',tie) ORDER BY place,id),
  coalesce(bool_or(tie AND place<=10),false)
 INTO positions,tie_pending FROM all_places;
 RETURN jsonb_build_object('state',CASE WHEN tie_pending THEN 'placement-tiebreak' ELSE 'ready' END,'places',positions);
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.tournament_final_ranking_review(jsonb,boolean,boolean) FROM PUBLIC,anon,authenticated;
COMMIT;
