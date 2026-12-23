-- REVIEW CANDIDATE ONLY. No production deployment.
-- Additive ledger leaves historical personal point records and rewards untouched.
-- Requires trusted final-score writer, opt-in activation before the first hand,
-- suppression of old personal tournament credit, and routing ALL Copa readers
-- (VIP, shop, claim and notifications) to the effective signed total.
BEGIN;
CREATE TABLE dfc_private.tournament_copa_cutover_candidate (
 tournament_id uuid PRIMARY KEY REFERENCES public.dfc_z37_tournaments(id),
 enabled_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE dfc_private.tournament_copa_final_snapshot_candidate (
 tournament_id uuid NOT NULL REFERENCES dfc_private.tournament_copa_cutover_candidate(tournament_id),
 user_id uuid NOT NULL,
 net_points bigint NOT NULL,
 is_bot boolean NOT NULL,
 finalized_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(tournament_id,user_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id)
);
CREATE TABLE dfc_private.tournament_copa_personal_receipt_candidate (
 tournament_id uuid NOT NULL,
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id),
 net_points bigint NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 applied_at timestamptz,
 visual_seen_at timestamptz,
 PRIMARY KEY(tournament_id,user_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES dfc_private.tournament_copa_final_snapshot_candidate(tournament_id,user_id),
 CHECK(net_points>0 OR applied_at IS NOT NULL)
);
CREATE INDEX tournament_copa_personal_receipt_user_candidate ON
 dfc_private.tournament_copa_personal_receipt_candidate(user_id,applied_at);
ALTER TABLE dfc_private.tournament_copa_cutover_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_copa_final_snapshot_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_copa_personal_receipt_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE dfc_private.tournament_copa_cutover_candidate,
 dfc_private.tournament_copa_final_snapshot_candidate,
 dfc_private.tournament_copa_personal_receipt_candidate FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.prepare_tournament_copa_receipts_candidate(p_event uuid)
 RETURNS void LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE ev_state text;
BEGIN
 SELECT state INTO STRICT ev_state FROM public.dfc_z37_tournaments WHERE id=p_event FOR UPDATE;
 IF ev_state NOT IN ('settlement_pending','settled') THEN RAISE EXCEPTION 'Torneo no liquidado'; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=p_event)
 THEN RAISE EXCEPTION 'Torneo no migrado al sistema de Copa'; END IF;
 IF EXISTS(
  SELECT 1 FROM public.dfc_z39_tournament_tables t
  JOIN public.rf_domino_hands h ON h.table_id=t.engine_table_id
  JOIN dfc_private.cup_score_events e ON e.source_kind='hand' AND e.source_id=h.id::text AND e.game_mode='tournament'
  WHERE t.tournament_id=p_event
 ) THEN RAISE EXCEPTION 'Hay puntos personales anteriores: conciliar antes de liquidar'; END IF;
 IF EXISTS(
  SELECT 1 FROM public.dfc_z37_tournament_players p
  LEFT JOIN dfc_private.tournament_copa_final_snapshot_candidate s ON s.tournament_id=p.tournament_id AND s.user_id=p.user_id
  WHERE p.tournament_id=p_event AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL
  AND (p.final_position IS NULL OR s.user_id IS NULL)
 ) OR EXISTS(
  SELECT 1 FROM dfc_private.tournament_copa_final_snapshot_candidate s
  JOIN public.dfc_z37_tournament_players p ON p.tournament_id=s.tournament_id AND p.user_id=s.user_id
  WHERE s.tournament_id=p_event AND (p.signup_cancelled_at IS NOT NULL OR p.entry_confirmed_at IS NULL OR p.final_position IS NULL)
 ) THEN RAISE EXCEPTION 'Faltan resultados definitivos o existen participantes inválidos'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_personal_receipt_candidate r
  JOIN dfc_private.tournament_copa_final_snapshot_candidate s USING(tournament_id,user_id)
  WHERE r.tournament_id=p_event AND (r.net_points<>s.net_points OR s.is_bot))
 THEN RAISE EXCEPTION 'La liquidación no coincide con el recibo anterior'; END IF;
 INSERT INTO dfc_private.tournament_copa_personal_receipt_candidate(tournament_id,user_id,net_points,applied_at,visual_seen_at)
 SELECT s.tournament_id,s.user_id,s.net_points,
  CASE WHEN s.net_points<=0 THEN clock_timestamp() END,
  CASE WHEN s.net_points=0 THEN clock_timestamp() END
 FROM dfc_private.tournament_copa_final_snapshot_candidate s
 WHERE s.tournament_id=p_event AND NOT s.is_bot
 ON CONFLICT(tournament_id,user_id) DO NOTHING;
END;
$function$;

-- Negative receipts enter the signed balance immediately; positive receipts enter on claim.
-- No animation is allowed to change the amount or make a second economic movement.
CREATE OR REPLACE FUNCTION dfc_private.cup_effective_points_candidate(p_user uuid)
 RETURNS bigint LANGUAGE sql STABLE SET search_path='' AS $function$
 SELECT coalesce((SELECT total_points FROM dfc_private.cup_score_totals WHERE user_id=p_user),0)
  +coalesce((SELECT sum(net_points)::bigint FROM dfc_private.tournament_copa_personal_receipt_candidate
    WHERE user_id=p_user AND applied_at IS NOT NULL),0);
$function$;
CREATE OR REPLACE FUNCTION dfc_private.claim_tournament_copa_receipt_candidate(p_event uuid)
 RETURNS jsonb LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid(); r dfc_private.tournament_copa_personal_receipt_candidate%rowtype;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT r FROM dfc_private.tournament_copa_personal_receipt_candidate
 WHERE tournament_id=p_event AND user_id=uid FOR UPDATE;
 IF r.net_points>0 AND r.applied_at IS NULL THEN
  UPDATE dfc_private.tournament_copa_personal_receipt_candidate SET applied_at=clock_timestamp()
  WHERE tournament_id=p_event AND user_id=uid RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('tournament_id',p_event,'net_points',r.net_points,'applied_at',r.applied_at);
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.prepare_tournament_copa_receipts_candidate(uuid),
 dfc_private.cup_effective_points_candidate(uuid),
 dfc_private.claim_tournament_copa_receipt_candidate(uuid) FROM PUBLIC,anon,authenticated;
COMMIT;
