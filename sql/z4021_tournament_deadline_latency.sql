-- Z40.21: reduce tournament registration and entry transition latency.
-- Keep the existing job IDs and commands. Deadlines themselves are unchanged.
DO $$
DECLARE j record;
BEGIN
  IF (SELECT count(*) FROM cron.job WHERE jobname IN ('dfc-z39-tournament-registration-close','dfc-z39-tournament-entry-close') AND active) <> 2 THEN
    RAISE EXCEPTION 'Expected two active tournament deadline jobs';
  END IF;
  FOR j IN SELECT jobid FROM cron.job WHERE jobname IN ('dfc-z39-tournament-registration-close','dfc-z39-tournament-entry-close') AND active LOOP
    PERFORM cron.alter_job(j.jobid, schedule := '5 seconds');
  END LOOP;
END
$$;
