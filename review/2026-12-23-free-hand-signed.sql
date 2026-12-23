-- CANDIDATE ONLY. Depends on 2026-12-23-copa-net-ledger.sql.
-- Free-hand transfers are derived from the real move payer, never from client input.
-- Do not wire into live tie scheduling until the original tie cohort is frozen and
-- the championship tiebreak also registers its hand in the free-hand registry.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.tournament_free_hand_signed_candidate(p_hand bigint)
 RETURNS TABLE(user_id uuid,net_points bigint)
 LANGUAGE sql STABLE SET search_path='' AS $function$
 WITH game AS (
  SELECT f.tournament_id,f.hand_id,f.entrants
  FROM dfc_private.tournament_free_hand_review f
  JOIN public.rf_domino_hands h ON h.id=f.hand_id AND h.status='settled'
  WHERE f.hand_id=p_hand
 ), moves AS (
  SELECT p.recipient,m.user_id AS payer,p.cup::bigint AS points
  FROM game g JOIN dfc_private.tournament_free_pass_review p ON p.hand_id=g.hand_id
  JOIN public.rf_domino_moves m ON m.id=p.move_id AND m.hand_id=g.hand_id
  WHERE m.action IN ('PASS','AUTO_PASS','BOT_PASS') AND m.user_id<>p.recipient
    AND p.recipient=ANY(g.entrants) AND m.user_id=ANY(g.entrants)
 ), movements AS (
  SELECT recipient id,points delta FROM moves UNION ALL SELECT payer,-points FROM moves
  UNION ALL SELECT a.user_id,a.points FROM game g
  JOIN dfc_private.tournament_copa_awards_candidate a ON a.tournament_id=g.tournament_id AND a.hand_id=g.hand_id
  WHERE a.user_id=ANY(g.entrants)
 ), totals AS (SELECT id,sum(delta)::bigint AS net FROM movements GROUP BY id)
 SELECT u.id,coalesce(t.net,0) FROM game g CROSS JOIN LATERAL unnest(g.entrants) u(id)
 LEFT JOIN totals t ON t.id=u.id;
$function$;
REVOKE ALL ON FUNCTION dfc_private.tournament_free_hand_signed_candidate(bigint) FROM PUBLIC,anon,authenticated;
-- Explicit snapshot: keeps the original paid-position cohort stable while points are
-- changing during free hands. No payout or automatic scheduling is installed here.
CREATE TABLE dfc_private.tournament_copa_tie_snapshot_candidate (
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 root_place integer NOT NULL CHECK(root_place BETWEEN 1 AND 10),
 user_id uuid NOT NULL,
 original_points bigint NOT NULL,
 original_diamonds bigint NOT NULL CHECK(original_diamonds>=0),
 PRIMARY KEY(tournament_id,root_place,user_id),
 UNIQUE(tournament_id,user_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id)
);
ALTER TABLE dfc_private.tournament_copa_tie_snapshot_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE dfc_private.tournament_copa_tie_snapshot_candidate FROM PUBLIC,anon,authenticated;
COMMIT;
