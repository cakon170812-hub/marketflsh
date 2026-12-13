-- Draft for feature/copa-flash-coin-vip. Do not deploy before tournament scope
-- and prize/claim integration are confirmed. No historical backfill.
CREATE TABLE dfc_private.cup_score_events (
 user_id uuid NOT NULL REFERENCES public.rf_profiles(id) ON DELETE CASCADE,
 source_kind text NOT NULL CHECK (source_kind IN ('hand','match')),
 source_id text NOT NULL,
 game_mode text NOT NULL CHECK (game_mode IN ('normal','paid_pass','points')),
 points integer NOT NULL CHECK (points > 0),
 earned_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(user_id,source_kind,source_id)
);
CREATE TABLE dfc_private.cup_score_totals (
 user_id uuid PRIMARY KEY REFERENCES public.rf_profiles(id) ON DELETE CASCADE,
 total_points bigint NOT NULL DEFAULT 0 CHECK(total_points>=0),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE dfc_private.cup_score_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.cup_score_totals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.cup_score_events,dfc_private.cup_score_totals FROM PUBLIC,anon,authenticated;

CREATE FUNCTION dfc_private.cup_credit_score(p_user uuid,p_kind text,p_source text,p_mode text,p_points integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF p_points IS NULL OR p_points<=0 OR p_user IS NULL
   OR EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p_user)
 THEN RETURN; END IF;
 INSERT INTO dfc_private.cup_score_events(user_id,source_kind,source_id,game_mode,points)
 VALUES(p_user,p_kind,p_source,p_mode,p_points) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN; END IF;
 INSERT INTO dfc_private.cup_score_totals(user_id,total_points) VALUES(p_user,p_points)
 ON CONFLICT(user_id) DO UPDATE SET total_points=dfc_private.cup_score_totals.total_points+EXCLUDED.total_points,
 updated_at=clock_timestamp();
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_credit_score(uuid,text,text,text,integer) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION dfc_private.cup_credit_standard_hand()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_mode text; v_count integer; v_seat integer; v_points integer; v_user uuid;
BEGIN
 IF NEW.status<>'settled' OR OLD.status IS NOT DISTINCT FROM NEW.status
  OR NEW.winner_user_id IS NULL OR coalesce(NEW.winner_reason,'') NOT IN
    ('ULTIMA_FICHA','CAPICUA','TRANQUE_MENOS_PUNTOS') THEN RETURN NEW; END IF;
 -- Tournament scope is intentionally not enabled in this draft.
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=NEW.table_id)
 OR EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=NEW.table_id AND state IN ('playing','settled'))
 OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches WHERE table_id=NEW.table_id AND status='active')
 THEN RETURN NEW; END IF;
 SELECT coalesce(m.game_mode,c.mode) INTO v_mode
 FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.id=NEW.table_id;
 IF v_mode IS NULL OR v_mode NOT IN ('normal','paid_pass') THEN RETURN NEW; END IF;
 SELECT count(*),max(seat_no) FILTER(WHERE user_id=NEW.winner_user_id),
 coalesce(sum(public.rf_domino_tiles_pips_v11(tiles)),0)
 INTO v_count,v_seat,v_points FROM public.rf_domino_hand_players WHERE hand_id=NEW.id;
 IF v_count NOT BETWEEN 2 AND 4 OR v_seat IS NULL OR v_points<=0 THEN RETURN NEW; END IF;
 -- Four-player winners are opposite seats (1/3 or 2/4). Both receive full points.
 FOR v_user IN SELECT user_id FROM public.rf_domino_hand_players
 WHERE hand_id=NEW.id AND (user_id=NEW.winner_user_id OR
 (v_count=4 AND seat_no=CASE v_seat WHEN 1 THEN 3 WHEN 3 THEN 1 WHEN 2 THEN 4 WHEN 4 THEN 2 END))
 ORDER BY user_id
 LOOP PERFORM dfc_private.cup_credit_score(v_user,'hand',NEW.id::text,v_mode,v_points); END LOOP;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_credit_standard_hand() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION dfc_private.cup_credit_points_match()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE p record; v_points integer;
BEGIN
 IF NEW.state<>'settled' OR OLD.state IS NOT DISTINCT FROM NEW.state OR NEW.winner_team IS NULL THEN RETURN NEW; END IF;
 FOR p IN SELECT user_id,points_individual FROM public.dfc_z37_points_participants
 WHERE match_id=NEW.id AND charged AND team=NEW.winner_team ORDER BY user_id
 LOOP
   v_points:=CASE WHEN NEW.players=4 THEN CASE NEW.winner_team WHEN 1 THEN NEW.team_a_points ELSE NEW.team_b_points END ELSE p.points_individual END;
   IF v_points>=NEW.target_points THEN
     PERFORM dfc_private.cup_credit_score(p.user_id,'match',NEW.id::text,'points',v_points);
   END IF;
 END LOOP;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION dfc_private.cup_credit_points_match() FROM PUBLIC,anon,authenticated;

-- Trigger names ensure hand credit evaluation occurs before the points scoring
-- trigger may close the entire points match. The points trigger only credits the final match.
CREATE TRIGGER aaa_dfc_cup_standard_hand AFTER UPDATE OF status ON public.rf_domino_hands
FOR EACH ROW WHEN (NEW.status='settled' AND OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION dfc_private.cup_credit_standard_hand();
CREATE TRIGGER zzzz_dfc_cup_points_match AFTER UPDATE OF state ON public.dfc_z37_points_matches
FOR EACH ROW WHEN (NEW.state='settled' AND OLD.state IS DISTINCT FROM NEW.state)
EXECUTE FUNCTION dfc_private.cup_credit_points_match();

CREATE FUNCTION public.dfc_cup_score_status()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_user uuid:=auth.uid(); v_points bigint;
BEGIN
 IF v_user IS NULL THEN RAISE EXCEPTION 'Inicia sesión' USING ERRCODE='42501'; END IF;
 SELECT total_points INTO v_points FROM dfc_private.cup_score_totals WHERE user_id=v_user;
 v_points:=coalesce(v_points,0);
 RETURN jsonb_build_object('total_points',v_points,'progress',v_points%10000,
 'completed_cups',v_points/10000,'vip',least(10,v_points/10000),'target',10000);
END $$;
REVOKE ALL ON FUNCTION public.dfc_cup_score_status() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_cup_score_status() TO authenticated;
