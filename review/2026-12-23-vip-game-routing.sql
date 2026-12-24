-- REVIEW ONLY: connect trusted game events to signed personal and tournament VIP paths.
-- Existing games with no snapshotted VIP rule retain their legacy scoring.
BEGIN;
ALTER TABLE dfc_private.copa_vip_config_candidate ADD COLUMN legacy_personal_user uuid;
DO $$ DECLARE c text;BEGIN
 SELECT conname INTO STRICT c FROM pg_constraint WHERE conrelid='dfc_private.copa_vip_config_candidate'::regclass AND contype='c' AND pg_get_constraintdef(oid) LIKE '%num_nonnulls%';
 EXECUTE format('ALTER TABLE dfc_private.copa_vip_config_candidate DROP CONSTRAINT %I',c);
END $$;
ALTER TABLE dfc_private.copa_vip_config_candidate ADD CHECK(num_nonnulls(normal_config_id,points_config_id,tournament_id,legacy_personal_user)=1);
CREATE UNIQUE INDEX copa_vip_legacy_personal_user_candidate ON dfc_private.copa_vip_config_candidate(legacy_personal_user) WHERE legacy_personal_user IS NOT NULL;
ALTER TABLE dfc_private.copa_vip_level_candidate DROP CONSTRAINT copa_vip_level_candidate_reward_currency_check;
ALTER TABLE dfc_private.copa_vip_level_candidate ADD CHECK(reward_currency IN('none','fc','diamonds','fc_chest'));

CREATE TABLE dfc_private.personal_copa_match_rule_candidate(
 match_id uuid PRIMARY KEY REFERENCES public.dfc_z37_points_matches(id),
 config_id bigint NOT NULL REFERENCES dfc_private.copa_vip_config_candidate(id)
);
CREATE TABLE dfc_private.personal_copa_hand_rule_candidate(
 hand_id bigint PRIMARY KEY REFERENCES public.rf_domino_hands(id),
 config_id bigint NOT NULL REFERENCES dfc_private.copa_vip_config_candidate(id),
 mode text NOT NULL CHECK(mode IN('normal','paid_pass','points')),
 team_points boolean NOT NULL,
 points_per_pass bigint NOT NULL CHECK(points_per_pass>=0)
);
CREATE TABLE dfc_private.personal_copa_delta_candidate(
 hand_id bigint NOT NULL REFERENCES dfc_private.personal_copa_hand_rule_candidate(hand_id),
 user_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN('pass','hand','capicua','opening_pass','round_pass')),
 source_id bigint NOT NULL,
 delta bigint NOT NULL CHECK(delta<>0),
 PRIMARY KEY(hand_id,user_id,kind,source_id)
);
CREATE INDEX personal_copa_delta_user_candidate ON dfc_private.personal_copa_delta_candidate(user_id);
ALTER TABLE dfc_private.personal_copa_match_rule_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.personal_copa_hand_rule_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.personal_copa_delta_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.personal_copa_match_rule_candidate,dfc_private.personal_copa_hand_rule_candidate,dfc_private.personal_copa_delta_candidate FROM PUBLIC,anon,authenticated;

CREATE FUNCTION dfc_private.copa_config_complete_candidate(p_config bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM dfc_private.copa_vip_config_candidate c WHERE c.id=p_config
 AND c.level_count=(SELECT count(*) FROM dfc_private.copa_vip_level_candidate l WHERE l.config_id=c.id));
$$;
CREATE FUNCTION dfc_private.copa_is_bot_candidate(p_user uuid) RETURNS boolean
 LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate WHERE user_id=p_user);
$$;
CREATE OR REPLACE FUNCTION dfc_private.cup_effective_points_candidate(p_user uuid) RETURNS bigint
 LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce((SELECT total_points FROM dfc_private.cup_score_totals WHERE user_id=p_user),0)
 +coalesce((SELECT sum(net_points)::bigint FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE user_id=p_user AND applied_at IS NOT NULL),0)
 +coalesce((SELECT sum(delta)::bigint FROM dfc_private.personal_copa_delta_candidate WHERE user_id=p_user),0);
$$;

-- For a user already filling the old 10,000-point cup, freeze that cup and its
-- existing reward. Historical awarded cycles are deliberately left on legacy
-- until reconciled; do not create a second prize for those users.
CREATE FUNCTION dfc_private.refresh_personal_copa_path_candidate(p_user uuid,p_config bigint,p_before bigint,p_after bigint)
 RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE sid bigint; current_version bigint; seed bigint; cfg dfc_private.cup_reward_config%rowtype;
BEGIN
 IF dfc_private.copa_is_bot_candidate(p_user) THEN RETURN false;END IF;
 PERFORM dfc_private.cup_user_lock_candidate(p_user);
 SELECT id INTO sid FROM dfc_private.copa_vip_scope_candidate WHERE user_id=p_user AND tournament_id IS NULL;
 IF NOT dfc_private.copa_config_complete_candidate(p_config) THEN
  SELECT config_id INTO p_config FROM dfc_private.copa_vip_path_candidate WHERE scope_id=sid ORDER BY vip_level DESC LIMIT 1;
 END IF;
 IF p_config IS NULL THEN RETURN false; END IF;
 IF sid IS NULL THEN
  IF EXISTS(SELECT 1 FROM dfc_private.cup_cycle_rewards WHERE user_id=p_user) OR p_before>=10000 THEN RETURN false;END IF;
  IF p_before>0 THEN
   SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
   INSERT INTO dfc_private.copa_vip_config_candidate(legacy_personal_user,points_per_pass,level_count,created_by)
   VALUES(p_user,0,1,coalesce(cfg.updated_by,p_user)) ON CONFLICT DO NOTHING;
   SELECT id INTO STRICT seed FROM dfc_private.copa_vip_config_candidate WHERE legacy_personal_user=p_user;
   INSERT INTO dfc_private.copa_vip_level_candidate(config_id,vip_level,target_points,reward_amount,reward_currency)
   VALUES(seed,1,10000,cfg.cup_reward,cfg.cup_currency) ON CONFLICT DO NOTHING;
   PERFORM dfc_private.advance_copa_vip_path_candidate(p_user,NULL,seed,p_before);
  END IF;
 END IF;
 PERFORM dfc_private.advance_copa_vip_path_candidate(p_user,NULL,p_config,p_after);
 RETURN true;
END $$;

CREATE FUNCTION dfc_private.snapshot_personal_copa_hand_candidate() RETURNS trigger
 LANGUAGE plpgsql SET search_path='' AS $$
DECLARE mid uuid; pc uuid; scoring text; cv bigint; m text; team boolean;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RETURN NEW;END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=NEW.table_id) THEN RETURN NEW;END IF;
 SELECT id,config_id,scoring_mode INTO mid,pc,scoring FROM public.dfc_z37_points_matches WHERE engine_table_id=NEW.table_id AND state IN('waiting','playing') LIMIT 1;
 IF mid IS NOT NULL THEN
  SELECT config_id INTO cv FROM dfc_private.personal_copa_match_rule_candidate WHERE match_id=mid;
  IF cv IS NULL THEN
   -- A match already in progress keeps the old scoring through its settlement.
   IF EXISTS(SELECT 1 FROM public.rf_domino_hands WHERE table_id=NEW.table_id AND id<NEW.id) THEN RETURN NEW;END IF;
   SELECT id INTO cv FROM dfc_private.copa_vip_config_candidate WHERE points_config_id=pc ORDER BY id DESC LIMIT 1;
   IF NOT dfc_private.copa_config_complete_candidate(cv) THEN RETURN NEW;END IF;
   INSERT INTO dfc_private.personal_copa_match_rule_candidate VALUES(mid,cv);
  END IF;
  m:='points';team:=scoring='unido';
 ELSE
  IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=NEW.table_id)
    OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches WHERE table_id=NEW.table_id AND status='active') THEN RETURN NEW;END IF;
  SELECT coalesce(tmode.game_mode,c.mode),v.id INTO m,cv
  FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
  LEFT JOIN public.rf_domino_012o_table_modes tmode ON tmode.table_id=t.id
  LEFT JOIN LATERAL(SELECT id FROM dfc_private.copa_vip_config_candidate WHERE normal_config_id=c.id ORDER BY id DESC LIMIT 1) v ON true
  WHERE t.id=NEW.table_id;
  IF m NOT IN('normal','paid_pass') OR NOT dfc_private.copa_config_complete_candidate(cv) THEN RETURN NEW;END IF;
  team:=true;
 END IF;
 INSERT INTO dfc_private.personal_copa_hand_rule_candidate(hand_id,config_id,mode,team_points,points_per_pass)
 SELECT NEW.id,cv,m,team,points_per_pass FROM dfc_private.copa_vip_config_candidate WHERE id=cv;
 RETURN NEW;
END $$;
CREATE TRIGGER zzz_dfc_personal_copa_snapshot_candidate AFTER INSERT ON public.rf_domino_hands FOR EACH ROW EXECUTE FUNCTION dfc_private.snapshot_personal_copa_hand_candidate();

CREATE FUNCTION dfc_private.add_personal_copa_delta_candidate(p_hand bigint,p_user uuid,p_kind text,p_source bigint,p_delta bigint)
 RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE cv bigint; before_points bigint; after_points bigint;
BEGIN
 IF p_delta=0 OR p_user IS NULL THEN RETURN;END IF;
 SELECT config_id INTO STRICT cv FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=p_hand;
 PERFORM dfc_private.cup_user_lock_candidate(p_user);
 before_points:=dfc_private.cup_effective_points_candidate(p_user);
 INSERT INTO dfc_private.personal_copa_delta_candidate VALUES(p_hand,p_user,p_kind,p_source,p_delta) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN;END IF;
 IF dfc_private.copa_is_bot_candidate(p_user) THEN RETURN;END IF;
 after_points:=before_points+p_delta;
 IF NOT dfc_private.refresh_personal_copa_path_candidate(p_user,cv,before_points,after_points) AND p_delta>0 THEN
  PERFORM dfc_private.cup_sync_legacy_cycles_candidate(p_user,after_points);
 END IF;
END $$;

CREATE FUNCTION dfc_private.personal_copa_pass_candidate() RETURNS trigger
 LANGUAGE plpgsql SET search_path='' AS $$
DECLARE r record; who uuid;
BEGIN
 SELECT h.last_play_user_id recipient,c.points_per_pass pass INTO r
 FROM dfc_private.personal_copa_hand_rule_candidate c JOIN public.rf_domino_hands h ON h.id=c.hand_id
 WHERE c.hand_id=NEW.hand_id AND h.status='playing' AND h.last_play_user_id<>NEW.user_id AND c.points_per_pass>0
 AND EXISTS(SELECT 1 FROM public.rf_domino_hand_players WHERE hand_id=h.id AND user_id=NEW.user_id)
 AND EXISTS(SELECT 1 FROM public.rf_domino_hand_players WHERE hand_id=h.id AND user_id=h.last_play_user_id);
 IF NOT FOUND THEN RETURN NEW;END IF;
 -- Stable lock order for both parties, including independent bot identities.
 FOR who IN SELECT unnest(ARRAY[NEW.user_id,r.recipient]) ORDER BY 1 LOOP PERFORM dfc_private.cup_user_lock_candidate(who);END LOOP;
 PERFORM dfc_private.add_personal_copa_delta_candidate(NEW.hand_id,NEW.user_id,'pass',NEW.id,-r.pass);
 PERFORM dfc_private.add_personal_copa_delta_candidate(NEW.hand_id,r.recipient,'pass',NEW.id,r.pass);
 RETURN NEW;
END $$;
CREATE TRIGGER zzz_dfc_personal_copa_pass_candidate AFTER INSERT ON public.rf_domino_moves
FOR EACH ROW WHEN(NEW.action IN('PASS','AUTO_PASS','BOT_PASS')) EXECUTE FUNCTION dfc_private.personal_copa_pass_candidate();

CREATE FUNCTION dfc_private.personal_copa_award_candidate() RETURNS trigger
 LANGUAGE plpgsql SET search_path='' AS $$
DECLARE r dfc_private.personal_copa_hand_rule_candidate%rowtype; n integer; winner_seat integer; pips bigint; who uuid; len integer;
BEGIN
 SELECT * INTO r FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=NEW.id;
 IF NOT FOUND THEN RETURN NEW;END IF;
 IF NEW.status='settled' AND OLD.status IS DISTINCT FROM NEW.status AND NEW.winner_user_id IS NOT NULL
 AND NEW.winner_reason IN('ULTIMA_FICHA','CAPICUA','TRANQUE_MENOS_PUNTOS') THEN
  SELECT count(*),max(seat_no) FILTER(WHERE user_id=NEW.winner_user_id),coalesce(sum(public.rf_domino_tiles_pips_v11(tiles)),0)
  INTO n,winner_seat,pips FROM public.rf_domino_hand_players WHERE hand_id=NEW.id;
  IF n NOT BETWEEN 2 AND 4 OR winner_seat IS NULL THEN RAISE EXCEPTION 'Falta resultado de Copa';END IF;
  FOR who IN SELECT user_id FROM public.rf_domino_hand_players WHERE hand_id=NEW.id AND
  (user_id=NEW.winner_user_id OR (r.team_points AND n=4 AND seat_no=CASE winner_seat WHEN 1 THEN 3 WHEN 3 THEN 1 WHEN 2 THEN 4 WHEN 4 THEN 2 END)) ORDER BY user_id LOOP
   PERFORM dfc_private.add_personal_copa_delta_candidate(NEW.id,who,'hand',NEW.id,pips);
   IF NEW.winner_reason='CAPICUA' THEN PERFORM dfc_private.add_personal_copa_delta_candidate(NEW.id,who,'capicua',NEW.id,30);END IF;
  END LOOP;
 ELSIF NEW.status='playing' AND NEW.consecutive_passes=OLD.consecutive_passes+1 AND NEW.last_play_user_id IS NOT NULL THEN
  SELECT count(*) INTO n FROM public.rf_domino_hand_players WHERE hand_id=NEW.id;
  IF n NOT BETWEEN 2 AND 4 OR NOT EXISTS(SELECT 1 FROM public.rf_domino_hand_players WHERE hand_id=NEW.id AND user_id=NEW.last_play_user_id) THEN RETURN NEW;END IF;
  len:=jsonb_array_length(NEW.board);
  IF len=1 AND NEW.board->0->>'a'='6' AND NEW.board->0->>'b'='6' AND NEW.consecutive_passes=1 AND NEW.turn_user_id IS NOT NULL AND NEW.turn_user_id<>NEW.last_play_user_id THEN
   PERFORM dfc_private.add_personal_copa_delta_candidate(NEW.id,NEW.last_play_user_id,'opening_pass',1,30);
  END IF;
  IF n IN(3,4) AND NEW.consecutive_passes=n-1 THEN PERFORM dfc_private.add_personal_copa_delta_candidate(NEW.id,NEW.last_play_user_id,'round_pass',len,30);END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER zzz_dfc_personal_copa_award_candidate AFTER UPDATE OF status,consecutive_passes ON public.rf_domino_hands
FOR EACH ROW EXECUTE FUNCTION dfc_private.personal_copa_award_candidate();

-- Tournament scope uses tournament-only net points and its own immutable cup
-- configuration, not the initial play allowance or the personal wallet.
CREATE FUNCTION dfc_private.refresh_tournament_vip_candidate() RETURNS trigger
 LANGUAGE plpgsql SET search_path='' AS $$
DECLARE r record; p record;
BEGIN
 IF NEW.status<>'settled' OR OLD.status IS NOT DISTINCT FROM NEW.status THEN RETURN NEW;END IF;
 SELECT tournament_id,config_id INTO r FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=NEW.id;
 IF NOT FOUND OR NOT dfc_private.copa_config_complete_candidate(r.config_id) THEN RETURN NEW;END IF;
 FOR p IN SELECT n.user_id,n.net_points FROM dfc_private.tournament_copa_net_candidate(r.tournament_id) n
 JOIN public.rf_domino_hand_players hp ON hp.hand_id=NEW.id AND hp.user_id=n.user_id ORDER BY n.user_id LOOP
  IF NOT dfc_private.copa_is_bot_candidate(p.user_id) THEN PERFORM dfc_private.advance_copa_vip_path_candidate(p.user_id,r.tournament_id,r.config_id,p.net_points);END IF;
 END LOOP;
 RETURN NEW;
END $$;
CREATE TRIGGER zzz_dfc_tournament_vip_candidate AFTER UPDATE OF status ON public.rf_domino_hands FOR EACH ROW EXECUTE FUNCTION dfc_private.refresh_tournament_vip_candidate();

-- A player with a versioned path never also earns a legacy 10k cycle.
CREATE OR REPLACE FUNCTION dfc_private.cup_snapshot_cycles() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE total bigint; previous bigint;
BEGIN
 total:=dfc_private.cup_effective_points_candidate(NEW.user_id);
 previous:=total-NEW.total_points+CASE WHEN TG_OP='UPDATE' THEN OLD.total_points ELSE 0 END;
 IF NOT dfc_private.refresh_personal_copa_path_candidate(NEW.user_id,NULL,previous,total) THEN
  PERFORM dfc_private.cup_sync_legacy_cycles_candidate(NEW.user_id,total);
 END IF;
 RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION dfc_private.cup_snapshot_receipt_cycles_candidate() RETURNS trigger
 LANGUAGE plpgsql SET search_path='' AS $$
DECLARE cv bigint; total bigint;
BEGIN
 IF NEW.applied_at IS NOT NULL AND (TG_OP='INSERT' OR OLD.applied_at IS NULL) AND NEW.net_points<>0 THEN
  SELECT id INTO cv FROM dfc_private.copa_vip_config_candidate WHERE tournament_id=NEW.tournament_id ORDER BY id DESC LIMIT 1;
  total:=dfc_private.cup_effective_points_candidate(NEW.user_id);
  IF NOT dfc_private.refresh_personal_copa_path_candidate(NEW.user_id,cv,total-NEW.net_points,total) AND NEW.net_points>0 THEN
   PERFORM dfc_private.cup_sync_legacy_cycles_candidate(NEW.user_id,total);
  END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION dfc_private.copa_config_complete_candidate(bigint),dfc_private.copa_is_bot_candidate(uuid),dfc_private.refresh_personal_copa_path_candidate(uuid,bigint,bigint,bigint),dfc_private.snapshot_personal_copa_hand_candidate(),dfc_private.add_personal_copa_delta_candidate(bigint,uuid,text,bigint,bigint),dfc_private.personal_copa_pass_candidate(),dfc_private.personal_copa_award_candidate(),dfc_private.refresh_tournament_vip_candidate() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.cup_credit_standard_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_mode text; v_count integer; v_seat integer; v_points integer; v_user uuid;
BEGIN
 IF EXISTS(SELECT 1 FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=NEW.id) THEN RETURN NEW; END IF;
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

CREATE OR REPLACE FUNCTION dfc_private.cup_credit_points_match()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p record; v_points integer;
BEGIN
 IF EXISTS(SELECT 1 FROM dfc_private.personal_copa_match_rule_candidate WHERE match_id=NEW.id) THEN RETURN NEW;END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RETURN NEW; END IF;
 IF NEW.state<>'settled' OR OLD.state IS NOT DISTINCT FROM NEW.state OR NEW.winner_team IS NULL THEN RETURN NEW; END IF;
 FOR p IN SELECT user_id,points_individual FROM public.dfc_z37_points_participants
 WHERE match_id=NEW.id AND charged AND team=NEW.winner_team ORDER BY user_id
 LOOP
   v_points:=CASE WHEN NEW.players=4 AND NEW.scoring_mode='unido' THEN CASE NEW.winner_team WHEN 1 THEN NEW.team_a_points ELSE NEW.team_b_points END ELSE p.points_individual END;
   IF v_points>=NEW.target_points THEN
     PERFORM dfc_private.cup_credit_score(p.user_id,'match',NEW.id::text,'points',v_points);
   END IF;
 END LOOP;
 RETURN NEW;
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.copa_hand_imports_candidate(h bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path='' AS $$
 WITH amounts AS (
 SELECT 'pass:'||move_id AS id,'pass' AS kind,payer,recipient,points FROM dfc_private.tournament_copa_pass_review WHERE hand_id=h
 AND EXISTS(SELECT 1 FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=h)
 UNION ALL SELECT kind||':'||source_id||':'||user_id,kind,NULL::uuid,user_id,points FROM dfc_private.tournament_copa_awards_candidate WHERE hand_id=h
 UNION ALL SELECT 'personal-pass:'||a.source_id,'pass',b.user_id,a.user_id,a.delta FROM dfc_private.personal_copa_delta_candidate a JOIN dfc_private.personal_copa_delta_candidate b ON a.hand_id=b.hand_id AND a.source_id=b.source_id AND b.kind='pass' AND b.delta=-a.delta WHERE a.hand_id=h AND a.kind='pass' AND a.delta>0
 UNION ALL SELECT 'personal:'||kind||':'||source_id||':'||user_id,kind,NULL::uuid,user_id,delta FROM dfc_private.personal_copa_delta_candidate WHERE hand_id=h AND kind<>'pass' AND delta>0
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'kind',kind,'payer',payer,'recipient',recipient,'points',points) ORDER BY id),'[]'::jsonb) FROM amounts;
$$;
COMMIT;
