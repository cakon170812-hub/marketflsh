-- REVIEW ONLY: private versioned consent protocol and non-expiring refund receipts.
-- The tournament stays on its last valid terms until the revision is finalized.
-- Do not deploy or call from the live engine until the full validator, finalizer,
-- notification UI, bot refunds and registration-close worker are connected.
BEGIN;
CREATE TABLE dfc_private.tournament_terms_revision_candidate (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 version integer NOT NULL CHECK(version>0),
 previous_terms jsonb NOT NULL CHECK(jsonb_typeof(previous_terms)='object'),
 proposed_terms jsonb NOT NULL CHECK(jsonb_typeof(proposed_terms)='object'),
 confirm_until timestamptz NOT NULL,
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','applied','withdrawn')),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 created_by uuid NOT NULL REFERENCES auth.users(id),
 UNIQUE(tournament_id,version),
 UNIQUE(id,tournament_id)
);
CREATE UNIQUE INDEX tournament_terms_pending_candidate ON dfc_private.tournament_terms_revision_candidate(tournament_id) WHERE state='pending';
CREATE TABLE dfc_private.tournament_terms_consent_candidate (
 revision_id uuid NOT NULL,
 tournament_id uuid NOT NULL,
 user_id uuid NOT NULL,
 decision text NOT NULL DEFAULT 'pending' CHECK(decision IN ('pending','accepted','cancelled','expired')),
 old_fc numeric(18,3) NOT NULL CHECK(old_fc>=0),
 old_diamonds numeric(18,3) NOT NULL CHECK(old_diamonds>=0),
 new_fc numeric(18,3) CHECK(new_fc>=0),
 new_diamonds numeric(18,3) CHECK(new_diamonds>=0),
 decided_at timestamptz,
 PRIMARY KEY(revision_id,user_id),
 FOREIGN KEY(revision_id,tournament_id) REFERENCES dfc_private.tournament_terms_revision_candidate(id,tournament_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id),
 CHECK((decision='pending')=(decided_at IS NULL)),
 CHECK(decision<>'accepted' OR (new_fc IS NOT NULL AND new_diamonds IS NOT NULL))
);
CREATE TABLE dfc_private.tournament_refund_receipt_candidate (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tournament_id uuid NOT NULL REFERENCES public.dfc_z37_tournaments(id),
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id),
 reference text NOT NULL UNIQUE,
 currency text NOT NULL CHECK(currency IN ('fc','diamonds')),
 amount numeric(18,3) NOT NULL CHECK(amount>0 AND amount<=1000000),
 reason text NOT NULL CHECK(reason IN ('cancelled','terms_difference','expired','tournament_cancelled')),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 claimed_at timestamptz,
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id)
);
CREATE INDEX tournament_refund_receipt_user_candidate ON dfc_private.tournament_refund_receipt_candidate(user_id,created_at) WHERE claimed_at IS NULL;
ALTER TABLE dfc_private.tournament_terms_revision_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_terms_consent_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_refund_receipt_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE dfc_private.tournament_terms_revision_candidate,dfc_private.tournament_terms_consent_candidate,
 dfc_private.tournament_refund_receipt_candidate FROM PUBLIC,anon,authenticated;

-- Only a trusted caller may use this helper in the same transaction that
-- reduces the tournament fund. No wallet credit until the user claims.
CREATE OR REPLACE FUNCTION dfc_private.issue_tournament_refund_candidate(
 p_tournament uuid,p_user uuid,p_reference text,p_currency text,p_amount numeric,p_reason text
) RETURNS uuid LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE r dfc_private.tournament_refund_receipt_candidate%rowtype;
BEGIN
 IF p_amount=0 THEN RETURN NULL; END IF;
 IF p_amount IS NULL OR p_amount<0 OR p_amount>1000000 OR trunc(p_amount,3)<>p_amount
 OR nullif(btrim(p_reference),'') IS NULL THEN RAISE EXCEPTION 'Importe de devolución inválido'; END IF;
 INSERT INTO dfc_private.tournament_refund_receipt_candidate(tournament_id,user_id,reference,currency,amount,reason)
 VALUES(p_tournament,p_user,p_reference,p_currency,p_amount,p_reason)
 ON CONFLICT(reference) DO NOTHING RETURNING * INTO r;
 IF NOT FOUND THEN
  SELECT * INTO STRICT r FROM dfc_private.tournament_refund_receipt_candidate WHERE reference=p_reference;
  IF r.tournament_id<>p_tournament OR r.user_id<>p_user OR r.currency<>p_currency OR r.amount<>p_amount OR r.reason<>p_reason
  THEN RAISE EXCEPTION 'Referencia de devolución reutilizada'; END IF;
 END IF;
 RETURN r.id;
END;
$function$;

-- The authenticated user can claim their own receipt; locking the row prevents
-- two sessions from crediting it twice. No expiry column is used.
CREATE OR REPLACE FUNCTION public.dfc_web_claim_tournament_refund_candidate(p_receipt uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid(); r dfc_private.tournament_refund_receipt_candidate%rowtype; bal numeric; ref text;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT r FROM dfc_private.tournament_refund_receipt_candidate WHERE id=p_receipt AND user_id=uid FOR UPDATE;
 IF r.claimed_at IS NULL THEN
  ref:='DFC-TORNEO-DEVOLUCION:'||r.id;
  IF r.currency='fc' THEN
   UPDATE public.rf_profiles SET balance=balance+r.amount,updated_at=clock_timestamp() WHERE id=uid RETURNING balance INTO bal;
   IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró la cartera'; END IF;
   INSERT INTO public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
   VALUES(uid,r.amount,bal,'TORNEO_INSCRIPCION_DEVUELTA',ref);
  ELSE
   IF NOT public.dfc_z9_diamond_transfer(NULL,uid,r.amount,ref,'TORNEO_INSCRIPCION_DEVUELTA',false,jsonb_build_object('tournament_id',r.tournament_id))
   THEN RAISE EXCEPTION 'Devolución pendiente de conciliación'; END IF;
  END IF;
  UPDATE dfc_private.tournament_refund_receipt_candidate SET claimed_at=clock_timestamp() WHERE id=r.id RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('id',r.id,'currency',r.currency,'amount',r.amount::text,'claimed_at',r.claimed_at);
END;
$function$;
CREATE OR REPLACE FUNCTION public.dfc_web_tournament_refunds_candidate()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $function$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id,'tournament_id',r.tournament_id,'tournament_name',t.name,'currency',r.currency,
  'amount',r.amount::text,'reason',r.reason,'created_at',r.created_at) ORDER BY r.created_at,r.id),'[]'::jsonb)
 FROM dfc_private.tournament_refund_receipt_candidate r JOIN public.dfc_z37_tournaments t ON t.id=r.tournament_id
 WHERE r.user_id=auth.uid() AND r.claimed_at IS NULL;
$function$;
REVOKE ALL ON FUNCTION dfc_private.issue_tournament_refund_candidate(uuid,uuid,text,text,numeric,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_web_claim_tournament_refund_candidate(uuid),public.dfc_web_tournament_refunds_candidate() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_claim_tournament_refund_candidate(uuid),public.dfc_web_tournament_refunds_candidate() TO authenticated;
COMMIT;
