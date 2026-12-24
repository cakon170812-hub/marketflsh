-- REVIEW ONLY: server-side scoring of actual tournament hands. No auto-cutover.
BEGIN;
ALTER TABLE dfc_private.tournament_copa_cutover_candidate ADD COLUMN team_points boolean NOT NULL DEFAULT true;
ALTER TABLE dfc_private.tournament_copa_pass_review ALTER COLUMN points TYPE bigint;
CREATE TABLE dfc_private.tournament_copa_hand_rule_candidate (
 hand_id bigint PRIMARY KEY REFERENCES public.rf_domino_hands(id),
 tournament_id uuid NOT NULL REFERENCES dfc_private.tournament_copa_cutover_candidate(tournament_id),
 config_id bigint REFERENCES dfc_private.copa_vip_config_candidate(id),
 points_per_pass bigint NOT NULL CHECK(points_per_pass>=0),
 team_points boolean NOT NULL,
 is_free boolean NOT NULL DEFAULT false
);
ALTER TABLE dfc_private.tournament_copa_hand_rule_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.tournament_copa_hand_rule_candidate FROM PUBLIC,anon,authenticated;
CREATE FUNCTION dfc_private.snapshot_tournament_copa_hand_candidate() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r record;
BEGIN
 SELECT t.tournament_id,k.team_points,v.id config_id,coalesce(v.points_per_pass,c.points_per_pass) pass
 INTO r FROM public.dfc_z39_tournament_tables t
 JOIN dfc_private.tournament_copa_cutover_candidate k ON k.tournament_id=t.tournament_id
 LEFT JOIN LATERAL (SELECT id,points_per_pass FROM dfc_private.copa_vip_config_candidate
   WHERE tournament_id=t.tournament_id ORDER BY id DESC LIMIT 1) v ON true
 LEFT JOIN dfc_private.tournament_copa_rule_review c ON c.tournament_id=t.tournament_id
 WHERE t.engine_table_id=NEW.table_id;
 IF NOT FOUND THEN RETURN NEW; END IF;
 IF r.pass IS NULL THEN RAISE EXCEPTION 'Falta importe por pase del torneo'; END IF;
 INSERT INTO dfc_private.tournament_copa_hand_rule_candidate(hand_id,tournament_id,config_id,points_per_pass,team_points) VALUES(NEW.id,r.tournament_id,r.config_id,r.pass,r.team_points);
 RETURN NEW;
END $$;
CREATE TRIGGER aaa_dfc_snapshot_tournament_copa_candidate AFTER INSERT ON public.rf_domino_hands
 FOR EACH ROW EXECUTE FUNCTION dfc_private.snapshot_tournament_copa_hand_candidate();
CREATE FUNCTION dfc_private.is_tournament_free_hand_candidate(p_hand bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=p_hand AND is_free)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_free_hand_review WHERE hand_id=p_hand)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_finals WHERE hand_id=p_hand);
$$;
-- A championship hand is created before finals.hand_id is assigned and the
-- reference is later cleared. Persist its classification at assignment.
CREATE FUNCTION dfc_private.mark_tournament_copa_free_candidate() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NEW.hand_id IS NOT NULL THEN
  UPDATE dfc_private.tournament_copa_hand_rule_candidate SET is_free=true
  WHERE hand_id=NEW.hand_id AND tournament_id=NEW.tournament_id;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER aaa_dfc_copa_free_registry_candidate AFTER INSERT ON dfc_private.tournament_free_hand_review
 FOR EACH ROW EXECUTE FUNCTION dfc_private.mark_tournament_copa_free_candidate();
CREATE TRIGGER aaa_dfc_copa_free_final_candidate AFTER INSERT OR UPDATE OF hand_id ON dfc_private.tournament_finals
 FOR EACH ROW EXECUTE FUNCTION dfc_private.mark_tournament_copa_free_candidate();
REVOKE ALL ON FUNCTION dfc_private.mark_tournament_copa_free_candidate() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.record_tournament_copa_pass_review()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if exists(select 1 from dfc_private.tournament_copa_hand_rule_candidate where hand_id=new.hand_id) then
  insert into dfc_private.tournament_copa_pass_review(move_id,tournament_id,hand_id,payer,recipient,points)
  select new.id,r.tournament_id,h.id,new.user_id,h.last_play_user_id,r.points_per_pass
  from dfc_private.tournament_copa_hand_rule_candidate r
  join public.rf_domino_hands h on h.id=r.hand_id
  join public.dfc_z37_tournaments e on e.id=r.tournament_id
  join public.rf_domino_hand_players payer on payer.hand_id=h.id and payer.user_id=new.user_id
  join public.rf_domino_hand_players receiver on receiver.hand_id=h.id and receiver.user_id=h.last_play_user_id
  where h.id=new.hand_id and h.status='playing' and h.last_play_user_id<>new.user_id
  and new.action in ('PASS','AUTO_PASS','BOT_PASS') and r.points_per_pass>0
  and (e.state='running' or (e.state='settlement_pending' and dfc_private.is_tournament_free_hand_candidate(h.id)))
  on conflict(move_id) do nothing;
  return new;
 end if;
 insert into dfc_private.tournament_copa_pass_review(move_id,tournament_id,hand_id,payer,recipient,points)
 select new.id,t.tournament_id,h.id,new.user_id,h.last_play_user_id,c.points_per_pass
 from public.rf_domino_hands h
 join public.dfc_z39_tournament_tables t on t.engine_table_id=h.table_id
 join public.dfc_z37_tournaments e on e.id=t.tournament_id and e.state='running'
 join dfc_private.tournament_copa_rule_review c on c.tournament_id=e.id
 join public.rf_domino_hand_players payer on payer.hand_id=h.id and payer.user_id=new.user_id
 join public.rf_domino_hand_players receiver on receiver.hand_id=h.id and receiver.user_id=h.last_play_user_id
 where h.id=new.hand_id and h.status='playing' and h.last_play_user_id<>new.user_id
  and not exists(select 1 from dfc_private.tournament_finals f where f.hand_id=h.id)
 on conflict(move_id) do nothing;
 return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.cup_credit_standard_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_mode text; v_count integer; v_seat integer; v_points integer; v_user uuid;
BEGIN
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=NEW.id) THEN RETURN NEW; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_free_hand_review WHERE hand_id=NEW.id) THEN RETURN NEW; END IF; IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RETURN NEW; END IF;
 IF NEW.status<>'settled' OR OLD.status IS NOT DISTINCT FROM NEW.status
  OR NEW.winner_user_id IS NULL OR coalesce(NEW.winner_reason,'') NOT IN
    ('ULTIMA_FICHA','CAPICUA','TRANQUE_MENOS_PUNTOS') THEN RETURN NEW; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=NEW.table_id AND state IN ('playing','settled'))
 OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches WHERE table_id=NEW.table_id AND status='active')
 THEN RETURN NEW; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=NEW.table_id) THEN
   v_mode:='tournament';
 ELSE
 SELECT coalesce(m.game_mode,c.mode) INTO v_mode
 FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.id=NEW.table_id;
 END IF;
 IF v_mode IS NULL OR v_mode NOT IN ('normal','paid_pass','tournament') THEN RETURN NEW; END IF;
 SELECT count(*),max(seat_no) FILTER(WHERE user_id=NEW.winner_user_id),
 coalesce(sum(public.rf_domino_tiles_pips_v11(tiles)),0)
 INTO v_count,v_seat,v_points FROM public.rf_domino_hand_players WHERE hand_id=NEW.id;
 IF v_count NOT BETWEEN 2 AND 4 OR v_seat IS NULL OR v_points<=0 THEN RETURN NEW; END IF;
 -- Four-player winners are opposite seats (1/3 or 2/4). Both receive full points.
 FOR v_user IN SELECT user_id FROM public.rf_domino_hand_players
 WHERE hand_id=NEW.id AND (user_id=NEW.winner_user_id OR
 (v_mode<>'tournament' AND v_count=4 AND seat_no=CASE v_seat WHEN 1 THEN 3 WHEN 3 THEN 1 WHEN 2 THEN 4 WHEN 4 THEN 2 END))
 ORDER BY user_id
 LOOP PERFORM dfc_private.cup_credit_score(v_user,'hand',NEW.id::text,v_mode,v_points); END LOOP;
 RETURN NEW;
END $function$
;

CREATE FUNCTION dfc_private.credit_tournament_copa_hand_candidate() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r dfc_private.tournament_copa_hand_rule_candidate%rowtype; n integer; winner_seat integer; pips bigint; free_game boolean;
BEGIN
 SELECT * INTO r FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=NEW.id;
 IF NOT FOUND OR NEW.status<>'settled' OR OLD.status IS NOT DISTINCT FROM NEW.status
 OR NEW.winner_user_id IS NULL OR coalesce(NEW.winner_reason,'') NOT IN ('ULTIMA_FICHA','CAPICUA','TRANQUE_MENOS_PUNTOS') THEN RETURN NEW; END IF;
 SELECT count(*),max(seat_no) FILTER(WHERE user_id=NEW.winner_user_id),coalesce(sum(public.rf_domino_tiles_pips_v11(tiles)),0)
 INTO n,winner_seat,pips FROM public.rf_domino_hand_players WHERE hand_id=NEW.id;
 IF n NOT BETWEEN 2 AND 4 OR winner_seat IS NULL THEN RAISE EXCEPTION 'Falta el resultado de la mano'; END IF;
 free_game:=dfc_private.is_tournament_free_hand_candidate(NEW.id);
 INSERT INTO dfc_private.tournament_copa_awards_candidate(tournament_id,hand_id,user_id,kind,source_id,points)
 SELECT r.tournament_id,NEW.id,hp.user_id,a.kind,NEW.id,a.points
 FROM public.rf_domino_hand_players hp
 CROSS JOIN LATERAL (VALUES ('hand',pips),('capicua',CASE WHEN NEW.winner_reason='CAPICUA' THEN 30::bigint ELSE 0 END)) a(kind,points)
 WHERE hp.hand_id=NEW.id AND a.points>0 AND (hp.user_id=NEW.winner_user_id OR
 (r.team_points AND NOT free_game AND n=4 AND hp.seat_no=CASE winner_seat WHEN 1 THEN 3 WHEN 3 THEN 1 WHEN 2 THEN 4 WHEN 4 THEN 2 END))
 ON CONFLICT DO NOTHING;
 RETURN NEW;
END $$;
CREATE TRIGGER aaa_dfc_tournament_copa_hand_candidate AFTER UPDATE OF status ON public.rf_domino_hands
 FOR EACH ROW WHEN(NEW.status='settled' AND OLD.status IS DISTINCT FROM NEW.status)
 EXECUTE FUNCTION dfc_private.credit_tournament_copa_hand_candidate();
CREATE FUNCTION dfc_private.credit_tournament_copa_bonus_candidate() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r dfc_private.tournament_copa_hand_rule_candidate%rowtype; n integer; len integer;
BEGIN
 SELECT * INTO r FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=NEW.id;
 IF NOT FOUND OR NEW.status<>'playing' OR NEW.last_play_user_id IS NULL OR NEW.consecutive_passes<>OLD.consecutive_passes+1 THEN RETURN NEW; END IF;
 SELECT count(*) INTO n FROM public.rf_domino_hand_players WHERE hand_id=NEW.id;
 IF n NOT BETWEEN 2 AND 4 OR NOT EXISTS(SELECT 1 FROM public.rf_domino_hand_players WHERE hand_id=NEW.id AND user_id=NEW.last_play_user_id) THEN RETURN NEW; END IF;
 len:=jsonb_array_length(NEW.board);
 IF len=1 AND NEW.board->0->>'a'='6' AND NEW.board->0->>'b'='6' AND NEW.consecutive_passes=1
 AND NEW.turn_user_id IS NOT NULL AND NEW.turn_user_id<>NEW.last_play_user_id THEN
 INSERT INTO dfc_private.tournament_copa_awards_candidate VALUES(r.tournament_id,NEW.id,NEW.last_play_user_id,'opening_pass',1,30) ON CONFLICT DO NOTHING;
 END IF;
 IF n IN(3,4) AND NEW.consecutive_passes=n-1 THEN
 INSERT INTO dfc_private.tournament_copa_awards_candidate VALUES(r.tournament_id,NEW.id,NEW.last_play_user_id,'round_pass',len,30) ON CONFLICT DO NOTHING;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER aaa_dfc_tournament_copa_bonus_candidate AFTER UPDATE OF consecutive_passes ON public.rf_domino_hands
 FOR EACH ROW EXECUTE FUNCTION dfc_private.credit_tournament_copa_bonus_candidate();
REVOKE ALL ON FUNCTION dfc_private.snapshot_tournament_copa_hand_candidate(),dfc_private.credit_tournament_copa_hand_candidate(),
 dfc_private.credit_tournament_copa_bonus_candidate(),dfc_private.is_tournament_free_hand_candidate(bigint) FROM PUBLIC,anon,authenticated;
-- The opted-in free hand shares exactly the same signed ledger. The old free
-- scorer remains available on non-opted-in events for legacy scheduling.
CREATE OR REPLACE FUNCTION dfc_private.tournament_free_hand_signed_candidate(p_hand bigint)
 RETURNS TABLE(user_id uuid,net_points bigint) LANGUAGE sql STABLE SET search_path='' AS $$
 WITH game AS (
  SELECT r.tournament_id,r.hand_id FROM dfc_private.tournament_copa_hand_rule_candidate r
  JOIN public.rf_domino_hands h ON h.id=r.hand_id AND h.status='settled'
  WHERE r.hand_id=p_hand AND dfc_private.is_tournament_free_hand_candidate(p_hand)
 ), moves AS (
  SELECT p.recipient id,p.points delta FROM game g JOIN dfc_private.tournament_copa_pass_review p ON p.hand_id=g.hand_id
  UNION ALL SELECT p.payer,-p.points FROM game g JOIN dfc_private.tournament_copa_pass_review p ON p.hand_id=g.hand_id
  UNION ALL SELECT a.user_id,a.points FROM game g JOIN dfc_private.tournament_copa_awards_candidate a ON a.hand_id=g.hand_id
 ), totals AS (SELECT id,sum(delta)::bigint net FROM moves GROUP BY id)
 SELECT hp.user_id,coalesce(t.net,0) FROM game g JOIN public.rf_domino_hand_players hp ON hp.hand_id=g.hand_id LEFT JOIN totals t ON t.id=hp.user_id
 UNION ALL
 SELECT old.user_id,old.net_points FROM (
  WITH legacy_game AS (
   SELECT f.tournament_id,f.hand_id,f.entrants FROM dfc_private.tournament_free_hand_review f
   JOIN public.rf_domino_hands h ON h.id=f.hand_id AND h.status='settled'
   WHERE f.hand_id=p_hand AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=p_hand)
  ), legacy_moves AS (
   SELECT p.recipient id,p.cup::bigint delta,m.user_id payer
   FROM legacy_game g JOIN dfc_private.tournament_free_pass_review p ON p.hand_id=g.hand_id
   JOIN public.rf_domino_moves m ON m.id=p.move_id AND m.hand_id=g.hand_id
   WHERE m.action IN ('PASS','AUTO_PASS','BOT_PASS') AND m.user_id<>p.recipient AND p.recipient=ANY(g.entrants) AND m.user_id=ANY(g.entrants)
  ), legacy_deltas AS (
   SELECT id,delta FROM legacy_moves UNION ALL SELECT payer,-delta FROM legacy_moves
   UNION ALL SELECT a.user_id,a.points FROM legacy_game g JOIN dfc_private.tournament_copa_awards_candidate a ON a.hand_id=g.hand_id AND a.tournament_id=g.tournament_id WHERE a.user_id=ANY(g.entrants)
  ), legacy_totals AS (SELECT id,sum(delta)::bigint net FROM legacy_deltas GROUP BY id)
  SELECT u.id user_id,coalesce(t.net,0) net_points FROM legacy_game g CROSS JOIN LATERAL unnest(g.entrants) u(id) LEFT JOIN legacy_totals t ON t.id=u.id
 ) old;
$$;
COMMIT;

