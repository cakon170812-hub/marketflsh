-- Admin-only outstanding personal balances, claimable rewards and regular-table custody.
-- Not a historical issuance or value across currencies; excludes reserves, pots, detached custody,
-- tournament-only diamonds and institutional vaults. December 2026.
BEGIN;
CREATE OR REPLACE FUNCTION public.dfc_admin_distributed_totals()
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_as_of timestamptz := statement_timestamp();
  v_today date := (v_as_of AT TIME ZONE 'America/Santo_Domingo')::date;
  v_cutoff date;
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.rf_is_leader(auth.uid()) IS NOT TRUE THEN
    RAISE EXCEPTION 'Solo Administrador Líder' USING ERRCODE = '42501';
  END IF;
  SELECT cutoff INTO v_cutoff FROM dfc_private.z40_wallet_config WHERE id = 1;
  WITH people AS MATERIALIZED (
    SELECT p.id, p.balance AS fc,
           greatest((p.created_at AT TIME ZONE 'America/Santo_Domingo')::date, date '2026-10-20') AS first_day
    FROM public.rf_profiles p
    WHERE NOT EXISTS (SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id = p.id)
      AND NOT EXISTS (SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id = p.id)
  ), fc_wallet AS (
    SELECT count(*) AS people_count, coalesce(sum(fc),0) AS amount FROM people
  ), diamond_wallet AS (
    SELECT coalesce(sum(w.balance),0) AS amount FROM people p
    JOIN public.dfc_diamond_wallet_z9 w ON w.user_id = p.id
  ), fc_pending AS (
    SELECT coalesce(sum(c.amount),0) AS amount FROM people p
    JOIN public.dfc_z31_gift_cards c ON c.recipient_id = p.id
    WHERE c.redeemed_at IS NULL AND c.refund_at IS NULL
      AND (c.expires_at IS NULL OR c.expires_at > v_as_of)
      AND c.expired_at IS NULL AND c.expired_acknowledged_at IS NULL
  ), diamond_prize AS (
    SELECT coalesce(sum(c.amount),0) AS amount FROM people p
    JOIN public.dfc_z37_points_diamond_cards c ON c.user_id = p.id
    WHERE c.claimed_at IS NULL
  ), diamond_cup AS (
    SELECT coalesce(sum(x.diamonds),0) AS amount FROM people p
    JOIN dfc_private.cup_exchanges x ON x.user_id = p.id
    WHERE x.claimed_at IS NULL
  ), legacy_day_count AS (
    SELECT CASE WHEN v_cutoff IS NULL THEN 0 ELSE
      coalesce(sum(greatest(least(v_today,v_cutoff-1)-p.first_day+1,0)),0)
      - (SELECT count(*) FROM people p2 JOIN public.dfc_diamond_cards_z9 c ON c.user_id=p2.id
         WHERE c.claim_day >= p2.first_day AND c.claim_day <= v_today AND c.claim_day < v_cutoff)
      END AS count FROM people p
  ), funded_day_count AS (
    SELECT count(*) AS count FROM people p
    JOIN dfc_private.z40_daily_diamond d ON d.user_id=p.id
    WHERE d.day BETWEEN p.first_day AND v_today AND (v_cutoff IS NULL OR d.day>=v_cutoff)
    AND NOT EXISTS(SELECT 1 FROM public.dfc_diamond_cards_z9 c WHERE c.user_id=d.user_id AND c.claim_day=d.day)
  ), seats AS MATERIALIZED (
    SELECT s.id,s.user_id,s.table_id,s.table_balance
    FROM people p JOIN public.rf_domino_seats s ON s.user_id=p.id
    WHERE NOT EXISTS (SELECT 1 FROM public.dfc_z39_tournament_tables t WHERE t.engine_table_id=s.table_id)
  ), fc_seats AS (
    SELECT coalesce(sum(s.table_balance),0) AS amount FROM seats s
  ), diamond_seats AS (
    SELECT coalesce(sum(w.balance),0) AS amount FROM seats s JOIN public.dfc_z16_table_diamond_wallet w
      ON w.seat_id=s.id AND w.user_id=s.user_id AND w.table_id=s.table_id
  ), totals AS (
    SELECT f.people_count,
      f.amount AS fw,fp.amount AS fp,fs.amount AS fs,
      d.amount AS dw,dpr.amount AS dpr,dc.amount AS dc,ds.amount AS ds,
      days.count*10.000 AS d_daily,ld.count*10.000 AS d_legacy,
      dpr.amount+dc.amount+(days.count+ld.count)*10.000 AS dp
    FROM fc_wallet f CROSS JOIN fc_pending fp CROSS JOIN fc_seats fs
    CROSS JOIN diamond_wallet d CROSS JOIN diamond_prize dpr CROSS JOIN diamond_cup dc
    CROSS JOIN diamond_seats ds CROSS JOIN funded_day_count days CROSS JOIN legacy_day_count ld
  )
  SELECT jsonb_build_object(
    'as_of',v_as_of,'profile_count',people_count,
    'flashcoin',jsonb_build_object('wallet',fw::text,'claimable',fp::text,'in_tables',fs::text,
      'total',(fw+fp)::text,'total_with_tables',(fw+fp+fs)::text),
    'diamonds',jsonb_build_object('wallet',dw::text,'claimable',dp::text,'in_tables',ds::text,
      'total',(dw+dp)::text,'total_with_tables',(dw+dp+ds)::text,
      'daily_claimable',(d_daily+d_legacy)::text,'daily_legacy_claimable',d_legacy::text,
      'prize_claimable',dpr::text,'cup_claimable',dc::text)
  ) INTO v_result FROM totals;
  RETURN v_result;
END
$function$;
REVOKE ALL ON FUNCTION public.dfc_admin_distributed_totals() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.dfc_admin_distributed_totals() TO authenticated;
COMMIT;
