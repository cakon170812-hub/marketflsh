-- REVIEW ONLY: authoritative freeze, signed free-hand scheduling and final receipt writer.
-- Activation remains manual in the candidate until all wallet/prize readers and bot payouts are reconciled.
BEGIN;
CREATE TABLE dfc_private.tournament_copa_ranking_run_candidate(
 tournament_id uuid PRIMARY KEY REFERENCES dfc_private.tournament_copa_cutover_candidate(tournament_id),
 phase text NOT NULL CHECK(phase IN('champion','placements','ready')),
 champion uuid,
 frozen_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(phase='champion' OR champion IS NOT NULL)
);
CREATE TABLE dfc_private.tournament_copa_ranking_player_candidate(
 tournament_id uuid NOT NULL REFERENCES dfc_private.tournament_copa_ranking_run_candidate(tournament_id),
 user_id uuid NOT NULL,
 initial_points bigint NOT NULL,
 raw_diamonds bigint NOT NULL,
 active boolean NOT NULL,
 last_group boolean NOT NULL,
 position integer CHECK(position>0),
 PRIMARY KEY(tournament_id,user_id),
 UNIQUE(tournament_id,position),
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id)
);
CREATE TABLE dfc_private.tournament_copa_rank_band_candidate(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 tournament_id uuid NOT NULL REFERENCES dfc_private.tournament_copa_ranking_run_candidate(tournament_id),
 root_place integer NOT NULL CHECK(root_place>0),
 first_place integer NOT NULL CHECK(first_place>=root_place),
 entrants uuid[] NOT NULL CHECK(cardinality(entrants)>0),
 done boolean NOT NULL DEFAULT false
);
CREATE UNIQUE INDEX copa_rank_band_scope_candidate ON dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,cardinality(entrants));
CREATE TABLE dfc_private.tournament_copa_rank_result_candidate(
 tournament_id uuid NOT NULL REFERENCES dfc_private.tournament_copa_ranking_run_candidate(tournament_id),
 root_place integer NOT NULL,
 position integer NOT NULL CHECK(position>=root_place),
 user_id uuid NOT NULL,
 PRIMARY KEY(tournament_id,root_place,position),
 UNIQUE(tournament_id,root_place,user_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES dfc_private.tournament_copa_ranking_player_candidate(tournament_id,user_id)
);
CREATE TABLE dfc_private.tournament_copa_rank_hand_candidate(
 band_id bigint NOT NULL REFERENCES dfc_private.tournament_copa_rank_band_candidate(id),
 slot integer NOT NULL CHECK(slot>0),
 attempt integer NOT NULL CHECK(attempt>0),
 entrants uuid[] NOT NULL CHECK(cardinality(entrants) BETWEEN 2 AND 4),
 hand_id bigint NOT NULL UNIQUE REFERENCES dfc_private.tournament_copa_hand_rule_candidate(hand_id),
 PRIMARY KEY(band_id,slot,attempt)
);
ALTER TABLE dfc_private.tournament_copa_ranking_run_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_copa_ranking_player_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_copa_rank_band_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_copa_rank_result_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.tournament_copa_rank_hand_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.tournament_copa_ranking_run_candidate,dfc_private.tournament_copa_ranking_player_candidate,
 dfc_private.tournament_copa_rank_band_candidate,dfc_private.tournament_copa_rank_result_candidate,dfc_private.tournament_copa_rank_hand_candidate FROM PUBLIC,anon,authenticated;

-- Never turn the new score engine on after a hand exists: historical personal credits cannot be replayed.
CREATE FUNCTION dfc_private.guard_tournament_copa_cutover_candidate() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 PERFORM 1 FROM public.dfc_z37_tournaments WHERE id=NEW.tournament_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t JOIN public.rf_domino_hands h ON h.table_id=t.engine_table_id WHERE t.tournament_id=NEW.tournament_id)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_copa_pass_review WHERE tournament_id=NEW.tournament_id)
 THEN RAISE EXCEPTION 'No se puede cambiar la Copa con manos anteriores'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_tournament_copa_cutover_candidate BEFORE INSERT ON dfc_private.tournament_copa_cutover_candidate
 FOR EACH ROW EXECUTE FUNCTION dfc_private.guard_tournament_copa_cutover_candidate();

-- Freeze the original roster and ranking keys once; subsequent free-hand gains never
-- move a player into an unrelated original group. Debts remain raw for accounting.
CREATE FUNCTION dfc_private.freeze_tournament_copa_ranking_candidate(ev uuid) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE state_now text; active_count int; ids uuid[]; n int; expected int;
BEGIN
 SELECT state INTO STRICT state_now FROM public.dfc_z37_tournaments WHERE id=ev FOR UPDATE;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_ranking_run_candidate WHERE tournament_id=ev) THEN RETURN true; END IF;
 IF state_now<>'running' OR NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=ev) THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL AND status IN('registered','rebuy_window'))
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t JOIN public.rf_domino_hands h ON h.table_id=t.engine_table_id WHERE t.tournament_id=ev AND h.status IN('shuffling','playing'))
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t CROSS JOIN LATERAL(
  SELECT id,settled_at FROM public.rf_domino_hands WHERE table_id=t.engine_table_id AND status='settled' ORDER BY id DESC LIMIT 1
 ) h WHERE t.tournament_id=ev AND (t.last_balance_hand_id IS DISTINCT FROM h.id OR h.settled_at IS NULL))
 THEN RETURN false; END IF;
 SELECT count(*) FILTER(WHERE status='playing'),count(*) INTO active_count,expected
 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL;
 IF active_count>1 OR expected<2 THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND signup_cancelled_at IS NULL AND entry_confirmed_at IS NOT NULL
   AND (status NOT IN('playing','eliminated') OR (status='playing' AND diamonds_remaining<=0) OR (status='eliminated' AND elimination_order IS NULL)))
 THEN RAISE EXCEPTION 'Falta resolver la eliminación o el saldo del jugador'; END IF;
 INSERT INTO dfc_private.tournament_copa_ranking_run_candidate(tournament_id,phase) VALUES(ev,'champion');
 WITH roster AS(
  SELECT p.user_id,p.diamonds_remaining,p.status,s.net_points,
   p.elimination_order,coalesce((e.metadata->>'hand_id')::bigint,-p.elimination_order) exit_hand
  FROM public.dfc_z37_tournament_players p JOIN dfc_private.tournament_copa_net_candidate(ev) s ON s.user_id=p.user_id
  LEFT JOIN LATERAL(SELECT metadata FROM public.dfc_z37_financial_events WHERE tournament_id=ev AND user_id=p.user_id AND event_type='diamond_elimination' ORDER BY created_at DESC,id DESC LIMIT 1)e ON true
  WHERE p.tournament_id=ev AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL
 ), grouped AS(
  SELECT *,max(elimination_order) OVER(PARTITION BY exit_hand) exit_group,max(elimination_order) OVER() last_exit FROM roster
 )
 INSERT INTO dfc_private.tournament_copa_ranking_player_candidate(tournament_id,user_id,initial_points,raw_diamonds,active,last_group)
 SELECT ev,user_id,net_points,diamonds_remaining,status='playing',coalesce(exit_group=last_exit,false) FROM grouped;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>expected THEN RAISE EXCEPTION 'Falta el resultado de un participante'; END IF;
 WITH eligible AS(
  SELECT user_id,initial_points,greatest(raw_diamonds,0) diamonds FROM dfc_private.tournament_copa_ranking_player_candidate
  WHERE tournament_id=ev AND ((active_count=1 AND active) OR (active_count=0 AND last_group))
 ), ranked AS(SELECT *,rank() OVER(ORDER BY initial_points DESC,diamonds DESC) r FROM eligible)
 SELECT array_agg(user_id ORDER BY random()) INTO ids FROM ranked WHERE r=1;
 IF coalesce(cardinality(ids),0)=0 THEN RAISE EXCEPTION 'Falta candidato al primer lugar'; END IF;
 IF cardinality(ids)=1 THEN
  UPDATE dfc_private.tournament_copa_ranking_run_candidate SET champion=ids[1],phase='placements' WHERE tournament_id=ev;
 ELSE
  INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants) VALUES(ev,1,1,ids);
 END IF;
 -- Stops the old round scheduler. All free hands are explicitly tagged.
 INSERT INTO dfc_private.tournament_finals(tournament_id) VALUES(ev) ON CONFLICT DO NOTHING;
 -- Existing UI already exposes its tie waiting panel in this state. Payout is
 -- held by the candidate final ranking guard until the full ranking is ready.
 UPDATE public.dfc_z37_tournaments SET state='settlement_pending',updated_at=now() WHERE id=ev;
 RETURN true;
END $$;

-- Once the champion is known, fix the other positions using the ORIGINAL keys.
-- A tie below tenth place is recorded deterministically; it cannot change a paid top-ten place.
CREATE FUNCTION dfc_private.plan_tournament_copa_placements_candidate(ev uuid) RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE champ uuid; grp record; i int;
BEGIN
 SELECT champion INTO STRICT champ FROM dfc_private.tournament_copa_ranking_run_candidate WHERE tournament_id=ev AND phase='placements' FOR UPDATE;
 IF champ IS NULL THEN RAISE EXCEPTION 'Falta campeón'; END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_ranking_player_candidate WHERE tournament_id=ev AND position=1) THEN RETURN; END IF;
 UPDATE dfc_private.tournament_copa_ranking_player_candidate SET position=1 WHERE tournament_id=ev AND user_id=champ;
 FOR grp IN WITH rankings AS(
  SELECT user_id,1+rank() OVER(ORDER BY initial_points DESC,greatest(raw_diamonds,0) DESC) slot
  FROM dfc_private.tournament_copa_ranking_player_candidate WHERE tournament_id=ev AND user_id<>champ
 ) SELECT slot::integer first_place,array_agg(user_id ORDER BY user_id) ids FROM rankings GROUP BY slot ORDER BY slot LOOP
  IF cardinality(grp.ids)=1 OR grp.first_place>10 THEN
   FOR i IN 1..cardinality(grp.ids) LOOP
    UPDATE dfc_private.tournament_copa_ranking_player_candidate SET position=grp.first_place+i-1 WHERE tournament_id=ev AND user_id=grp.ids[i];
   END LOOP;
  ELSE
   INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants)
   SELECT ev,grp.first_place,grp.first_place,array_agg(id ORDER BY random()) FROM unnest(grp.ids) id;
  END IF;
 END LOOP;
END $$;

-- Produce a single free hand through the real dealer. Existing tournament event
-- records stay intact; classification is persisted on the hand snapshot.
CREATE FUNCTION dfc_private.deal_copa_rank_hand_candidate(band bigint,slot_no integer,attempt_no integer,ids uuid[]) RETURNS bigint LANGUAGE plpgsql SET search_path='' AS $$
DECLARE ev uuid; h bigint;
BEGIN
 SELECT tournament_id INTO STRICT ev FROM dfc_private.tournament_copa_rank_band_candidate WHERE id=band;
 h:=dfc_private.deal_tournament_tiebreak(ev,ids);
 UPDATE dfc_private.tournament_copa_hand_rule_candidate SET is_free=true WHERE hand_id=h AND tournament_id=ev;
 IF NOT FOUND THEN RAISE EXCEPTION 'La mano gratis no tiene configuración de Copa'; END IF;
 INSERT INTO dfc_private.tournament_copa_rank_hand_candidate VALUES(band,slot_no,attempt_no,ids,h);
 -- Existing diamond trigger excludes tournament_finals.hand_id when running.
 UPDATE dfc_private.tournament_finals SET hand_id=h,place_in_play=(SELECT first_place FROM dfc_private.tournament_copa_rank_band_candidate WHERE id=band) WHERE tournament_id=ev;
 IF NOT FOUND THEN RAISE EXCEPTION 'Falta el registro de la final'; END IF;
 RETURN h;
END $$;

-- Sequential stable draw; 2-4 players per table. For a large band, only each
-- table's lowest score falls to the lower band; the other players continue.
-- Repeated equal scores accumulate from the same slot, not from unrelated bands.
CREATE FUNCTION dfc_private.advance_copa_rank_band_candidate(ev uuid) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE b record; f record; g uuid[]; low uuid[]; high uuid[]; losers uuid[]:='{}'; part record;
 at_seat int:=1; slot_no int:=0; group_size int; remain int; n int; known int; distinct_n int; min_n int; ordered uuid[]; scores jsonb;
BEGIN
 SELECT * INTO b FROM dfc_private.tournament_copa_rank_band_candidate
 WHERE tournament_id=ev AND NOT done ORDER BY root_place,first_place,id LIMIT 1 FOR UPDATE;
 IF NOT FOUND THEN RETURN true; END IF;
 n:=cardinality(b.entrants);
 IF n=1 THEN
  INSERT INTO dfc_private.tournament_copa_rank_result_candidate VALUES(ev,b.root_place,b.first_place,b.entrants[1]);
  UPDATE dfc_private.tournament_copa_rank_band_candidate SET done=true WHERE id=b.id; RETURN false;
 END IF;
 WHILE at_seat<=n LOOP
  remain:=n-at_seat+1;group_size:=CASE WHEN remain=5 THEN 3 ELSE least(remain,4) END;
  slot_no:=slot_no+1;g:=b.entrants[at_seat:at_seat+group_size-1];at_seat:=at_seat+group_size;
  SELECT r.*,h.status,h.table_id,h.settled_at INTO f FROM dfc_private.tournament_copa_rank_hand_candidate r
  JOIN public.rf_domino_hands h ON h.id=r.hand_id WHERE r.band_id=b.id AND r.slot=slot_no ORDER BY r.attempt DESC LIMIT 1;
  IF NOT FOUND THEN PERFORM dfc_private.deal_copa_rank_hand_candidate(b.id,slot_no,1,g);RETURN false;END IF;
  IF f.status IN('shuffling','playing') THEN PERFORM public.rf_domino_tick_v11(f.table_id);RETURN false;END IF;
  IF f.status<>'settled' OR f.settled_at IS NULL OR f.entrants IS DISTINCT FROM g
  OR (SELECT array_agg(user_id ORDER BY user_id) FROM public.rf_domino_hand_players WHERE hand_id=f.hand_id)
  IS DISTINCT FROM (SELECT array_agg(id ORDER BY id) FROM unnest(g) id) THEN RAISE EXCEPTION 'Resultado incompleto de desempate';END IF;
  WITH cumulative AS(
   SELECT s.user_id,sum(s.net_points)::bigint points FROM dfc_private.tournament_copa_rank_hand_candidate r
   CROSS JOIN LATERAL dfc_private.tournament_free_hand_signed_candidate(r.hand_id) s WHERE r.band_id=b.id AND r.slot=slot_no GROUP BY s.user_id
  )
  SELECT count(*),count(DISTINCT points),count(*) FILTER(WHERE points=(SELECT min(points) FROM cumulative)),
   array_agg(user_id ORDER BY points DESC,user_id),jsonb_agg(jsonb_build_object('id',user_id,'points',points))
  INTO known,distinct_n,min_n,ordered,scores FROM cumulative;
  IF known<>group_size OR NOT ordered @> g THEN RAISE EXCEPTION 'Faltan puntos firmados del desempate'; END IF;
  IF (n<=4 AND distinct_n=1) OR (n>4 AND min_n<>1) THEN
   PERFORM dfc_private.deal_copa_rank_hand_candidate(b.id,slot_no,f.attempt+1,g);RETURN false;
  END IF;
  IF n>4 THEN losers:=array_append(losers,ordered[known]);END IF;
 END LOOP;
 IF n<=4 THEN
  -- Only the still-tied subset plays again; fixed positions remain fixed.
  FOR part IN WITH rank_rows AS(SELECT id,points,rank() OVER(ORDER BY points DESC) r FROM jsonb_to_recordset(scores) x(id uuid,points bigint))
  SELECT r,array_agg(id ORDER BY array_position(b.entrants,id)) ids FROM rank_rows GROUP BY r ORDER BY r LOOP
   IF cardinality(part.ids)=1 THEN INSERT INTO dfc_private.tournament_copa_rank_result_candidate VALUES(ev,b.root_place,b.first_place+part.r::integer-1,part.ids[1]);
   ELSE INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants)
     VALUES(ev,b.root_place,b.first_place+part.r::integer-1,part.ids); END IF;
  END LOOP;
 ELSE
  SELECT array_agg(id ORDER BY k) FILTER(WHERE id=ANY(losers)),array_agg(id ORDER BY k) FILTER(WHERE NOT id=ANY(losers))
  INTO low,high FROM unnest(b.entrants) WITH ORDINALITY x(id,k);
  INSERT INTO dfc_private.tournament_copa_rank_band_candidate(tournament_id,root_place,first_place,entrants)
  VALUES(ev,b.root_place,b.first_place,high),(ev,b.root_place,b.first_place+cardinality(high),low);
 END IF;
 UPDATE dfc_private.tournament_copa_rank_band_candidate SET done=true WHERE id=b.id;
 RETURN false;
END $$;

-- Process frozen ranks, write authoritative per-player net totals and seal the result.
-- The caller owns table locks; payout is still separate and must succeed atomically.
CREATE FUNCTION dfc_private.advance_copa_ranking_candidate(ev uuid) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE run record; champ uuid; n int; reserve_delta bigint;
BEGIN
 IF NOT dfc_private.freeze_tournament_copa_ranking_candidate(ev) THEN RETURN false; END IF;
 SELECT * INTO STRICT run FROM dfc_private.tournament_copa_ranking_run_candidate WHERE tournament_id=ev FOR UPDATE;
 IF run.phase='ready' THEN RETURN true; END IF;
 IF run.phase='champion' THEN
  IF NOT dfc_private.advance_copa_rank_band_candidate(ev) THEN RETURN false; END IF;
  SELECT user_id INTO STRICT champ FROM dfc_private.tournament_copa_rank_result_candidate WHERE tournament_id=ev AND root_place=1 AND position=1;
  UPDATE dfc_private.tournament_copa_ranking_run_candidate SET phase='placements',champion=champ WHERE tournament_id=ev;
 ELSE champ:=run.champion; END IF;
 PERFORM dfc_private.plan_tournament_copa_placements_candidate(ev);
 IF NOT dfc_private.advance_copa_rank_band_candidate(ev) THEN RETURN false; END IF;
 UPDATE dfc_private.tournament_copa_ranking_player_candidate p SET position=r.position FROM dfc_private.tournament_copa_rank_result_candidate r
 WHERE r.tournament_id=ev AND r.root_place>1 AND p.tournament_id=ev AND p.user_id=r.user_id;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_ranking_player_candidate WHERE tournament_id=ev AND position IS NULL) THEN RAISE EXCEPTION 'Faltan puestos del torneo'; END IF;
 -- Preserve raw accounting. A negative remaining diamond balance requires the
 -- existing reserve/debt reconciliation, never manufacture a positive prize.
 SELECT raw_diamonds INTO STRICT reserve_delta FROM dfc_private.tournament_copa_ranking_player_candidate WHERE tournament_id=ev AND user_id=champ;
 -- A champion with no available diamonds may still win the ranking. Keep any
 -- negative diamond debt in the already recorded elimination reserve.
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=ev AND user_id=champ AND elimination_order IS NOT NULL) THEN
  UPDATE public.dfc_z37_tournament_funds SET diamond_elimination_reserve=diamond_elimination_reserve-greatest(reserve_delta,0) WHERE tournament_id=ev;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta el fondo del torneo'; END IF;
 END IF;
 UPDATE public.dfc_z37_tournament_players p SET final_position=r.position,
 status=CASE WHEN r.user_id=champ THEN 'champion' ELSE 'eliminated' END,
 eliminated_at=CASE WHEN r.user_id=champ THEN NULL ELSE p.eliminated_at END,
 elimination_order=CASE WHEN r.user_id=champ THEN NULL ELSE p.elimination_order END
 FROM dfc_private.tournament_copa_ranking_player_candidate r WHERE p.tournament_id=ev AND r.tournament_id=ev AND r.user_id=p.user_id;
 INSERT INTO dfc_private.tournament_copa_final_snapshot_candidate(tournament_id,user_id,net_points,is_bot)
 SELECT ev,s.user_id,s.net_points,EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=s.user_id)
 FROM dfc_private.tournament_copa_net_candidate(ev) s;
 SELECT count(*) INTO n FROM dfc_private.tournament_copa_ranking_player_candidate WHERE tournament_id=ev;
 IF (SELECT count(*) FROM dfc_private.tournament_copa_final_snapshot_candidate WHERE tournament_id=ev)<>n THEN RAISE EXCEPTION 'Faltan saldos finales de Copa'; END IF;
 UPDATE dfc_private.tournament_finals SET hand_id=NULL,place_in_play=NULL,last_winner=champ WHERE tournament_id=ev;
 UPDATE dfc_private.tournament_copa_ranking_run_candidate SET phase='ready' WHERE tournament_id=ev;
 UPDATE public.dfc_z37_tournaments SET state='settlement_pending',updated_at=now() WHERE id=ev;
 RETURN true;
END $$;

-- The receipt is created only in the transaction that makes the tournament settled.
-- A failed claim or illegal historical credit rolls the transaction back.
CREATE FUNCTION dfc_private.copa_receipt_on_settled_candidate() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF NEW.state='settled' AND OLD.state IS DISTINCT FROM NEW.state AND EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=NEW.id) THEN
  IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_ranking_run_candidate WHERE tournament_id=NEW.id AND phase='ready')
  THEN RAISE EXCEPTION 'No se puede liquidar antes de cerrar la clasificación de Copa'; END IF;
  PERFORM dfc_private.prepare_tournament_copa_receipts_candidate(NEW.id);
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER zzz_copa_receipt_on_settled_candidate AFTER UPDATE OF state ON public.dfc_z37_tournaments
 FOR EACH ROW EXECUTE FUNCTION dfc_private.copa_receipt_on_settled_candidate();
REVOKE ALL ON FUNCTION dfc_private.guard_tournament_copa_cutover_candidate(),dfc_private.freeze_tournament_copa_ranking_candidate(uuid),
 dfc_private.plan_tournament_copa_placements_candidate(uuid),dfc_private.deal_copa_rank_hand_candidate(bigint,integer,integer,uuid[]),
 dfc_private.advance_copa_rank_band_candidate(uuid),dfc_private.advance_copa_ranking_candidate(uuid),dfc_private.copa_receipt_on_settled_candidate()
 FROM PUBLIC,anon,authenticated;
-- Keep all legacy functions for non-opted-in tournaments; only route candidate events.
CREATE OR REPLACE FUNCTION dfc_private.apply_tournament_copa_ranking_review(p_event uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg dfc_private.tournament_copa_rule_review%rowtype; champ uuid; payload jsonb; ranked jsonb; grp record; tiebreak uuid[];
begin
 if exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_event) then
  if not exists(select 1 from dfc_private.tournament_copa_ranking_run_candidate where tournament_id=p_event and phase='ready')
    or exists(select 1 from dfc_private.tournament_copa_ranking_player_candidate r
      join public.dfc_z37_tournament_players p using(tournament_id,user_id)
      where r.tournament_id=p_event and r.position is distinct from p.final_position)
  then raise exception 'Clasificación de Copa no cerrada o alterada'; end if;
  return;
 end if;
 select * into cfg from dfc_private.tournament_copa_rule_review where tournament_id=p_event;
 if not found then return; end if;
 -- The caller already locks the tournament row. No payouts can occur before the ranking is fixed.
 select p.user_id into strict champ from public.dfc_z37_tournament_players p where p.tournament_id=p_event and p.final_position=1;
 select dfc_private.tournament_copa_rank_input_review(p_event) into payload;
 select coalesce(jsonb_agg(jsonb_build_object('id',r.user_id,'place',r.provisional_place)) filter (where not r.needs_free_hand),'[]'::jsonb)
 into ranked from dfc_private.rank_tournament_runner_ups_review(champ,payload,cfg.cup_goal,cfg.diamond_goal) r;
 for grp in
   select r.provisional_place, array_agg(r.user_id order by r.user_id) as players
   from dfc_private.rank_tournament_runner_ups_review(champ,payload,cfg.cup_goal,cfg.diamond_goal) r
   where r.needs_free_hand group by r.provisional_place
 loop
   tiebreak:=dfc_private.read_tournament_free_hand_review(p_event,grp.provisional_place::int,grp.players);
   if tiebreak is null then raise exception 'Clasificación pendiente: falta la mano gratis'; end if;
   select ranked||coalesce(jsonb_agg(jsonb_build_object('id',p.id,'place',grp.provisional_place+p.n-1)),'[]'::jsonb)
   into ranked from unnest(tiebreak) with ordinality p(id,n) where grp.provisional_place+p.n-1<=10;
 end loop;
 if ranked='[]'::jsonb then return; end if;
 -- Positions have a unique constraint. Stage both old and new values in the transaction before reassigning.
 with slots as (
   select p.user_id, row_number() over(order by p.final_position)+10 as place
   from public.dfc_z37_tournament_players p
   where p.tournament_id=p_event and p.final_position>1
     and not exists(select 1 from jsonb_to_recordset(ranked) as w(id uuid,place int) where w.id=p.user_id)
 )
 select ranked||coalesce(jsonb_agg(jsonb_build_object('id',slots.user_id,'place',slots.place)),'[]'::jsonb) into ranked from slots;
 update public.dfc_z37_tournament_players set final_position=null where tournament_id=p_event and final_position>1;
 update public.dfc_z37_tournament_players p set final_position=w.place
 from jsonb_to_recordset(ranked) as w(id uuid,place int) where p.tournament_id=p_event and p.user_id=w.id;
end;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_final(p_event uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_final dfc_private.tournament_finals%rowtype;
  v_hand public.rf_domino_hands%rowtype;
  v_table bigint;
  v_seat uuid;
  v_place integer;
  v_balance bigint; v_group bigint;
  v_candidates uuid[];
begin
  if not pg_try_advisory_xact_lock(1242990000::bigint+30000) then return; end if;
  select * into v_event from public.dfc_z37_tournaments
   where id=p_event and state in ('running','settlement_pending') for update skip locked;
  if not found then return; end if;
  if v_event.state='running' and exists(select 1 from public.dfc_z37_tournament_players
    where tournament_id=p_event and status='registered' and entry_confirmed_at is not null and signup_cancelled_at is null) then return; end if;

  for v_table in select engine_table_id from public.dfc_z39_tournament_tables
    where tournament_id=p_event and engine_table_id is not null order by engine_table_id
  loop
    if not pg_try_advisory_xact_lock(1241000000::bigint+v_table)
       or not pg_try_advisory_xact_lock(1242900000::bigint+v_table) then raise lock_not_available; end if;
  end loop;

  if exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_event) then
    if not dfc_private.advance_copa_ranking_candidate(p_event) then return; end if;
    begin
      perform dfc_private.settle_tournament_prizes(p_event);
      for v_seat in select s.id from public.rf_domino_seats s
        join public.dfc_z39_tournament_tables t on t.engine_table_id=s.table_id
        where t.tournament_id=p_event order by s.id
      loop
        perform public.rf_domino_return_seat_v11(v_seat,'Cierre del torneo');
        if exists(select 1 from public.rf_domino_seats where id=v_seat) then
          raise exception 'No se pudo liberar el asiento de torneo';
        end if;
      end loop;
    exception when others then
      raise warning 'Liquidación de Copa pendiente % [%]: %',p_event,sqlstate,sqlerrm;
    end;
    return;
  end if;

  if v_event.state='settlement_pending' then
    if not dfc_private.advance_copa_free_hand_review(p_event) then return; end if;
    begin
      perform dfc_private.settle_tournament_prizes(p_event);
      for v_seat in select s.id from public.rf_domino_seats s
        join public.dfc_z39_tournament_tables t on t.engine_table_id=s.table_id
        where t.tournament_id=p_event order by s.id
      loop
        perform public.rf_domino_return_seat_v11(v_seat,'Cierre del torneo');
        if exists(select 1 from public.rf_domino_seats where id=v_seat) then
          raise exception 'No se pudo liberar el asiento de torneo';
        end if;
      end loop;
    exception when others then
      raise warning 'Liquidación de torneo pendiente % [%]: %',p_event,sqlstate,sqlerrm;
    end;
    return;
  end if;

  select * into v_final from dfc_private.tournament_finals where tournament_id=p_event;
  if not found then
    if exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_event and status='rebuy_window')
       or (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_event and status='playing')>1
       or exists (
         select 1 from public.dfc_z39_tournament_tables t
         join public.rf_domino_hands h on h.table_id=t.engine_table_id
         where t.tournament_id=p_event and h.status in ('shuffling','playing')
       )
       or exists (
         select 1 from public.dfc_z39_tournament_tables t
         cross join lateral (
           select id, settled_at from public.rf_domino_hands where table_id=t.engine_table_id and status='settled'
           order by id desc limit 1
         ) last_hand
         where t.tournament_id=p_event and (t.last_balance_hand_id is distinct from last_hand.id or last_hand.settled_at>clock_timestamp()-interval '30 seconds')
       ) then return; end if;
    insert into dfc_private.tournament_finals(tournament_id) values(p_event) returning * into v_final;
    insert into dfc_private.tournament_finalists(tournament_id,user_id,diamonds,exit_group)
    select p_event,p.user_id,p.diamonds_remaining,
      case when p.status='playing' then 9223372036854775807::bigint else
      max(p.elimination_order) over(partition by coalesce((e.metadata->>'hand_id')::bigint,-p.elimination_order)) end
    from public.dfc_z37_tournament_players p left join public.dfc_z37_financial_events e
    on e.tournament_id=p_event and e.user_id=p.user_id and e.event_type='diamond_elimination'
    where p.tournament_id=p_event and p.entry_confirmed_at is not null and p.signup_cancelled_at is null and p.status in ('playing','eliminated');
  end if;

  if v_final.hand_id is not null then
    select * into strict v_hand from public.rf_domino_hands where id=v_final.hand_id;
    if v_hand.status in ('shuffling','playing') then
      perform public.rf_domino_tick_v11(v_hand.table_id);
      return;
    end if;
    if v_hand.status='settled' and v_hand.settled_at>clock_timestamp()-interval '30 seconds' then return; end if;
    if v_hand.status='settled' and exists(select 1 from public.rf_domino_hand_players
      where hand_id=v_hand.id and user_id=v_hand.winner_user_id) then
      update dfc_private.tournament_finalists f set competed_for=v_final.place_in_play
        from public.rf_domino_hand_players hp
        where hp.hand_id=v_hand.id and f.tournament_id=p_event and f.user_id=hp.user_id;
      v_final.last_winner:=v_hand.winner_user_id;
    end if;
    update dfc_private.tournament_finals set hand_id=null,last_winner=v_final.last_winner
      where tournament_id=p_event;
  end if;

  loop
    select max(exit_group) into v_group from dfc_private.tournament_finalists where tournament_id=p_event and final_position is null;
    select count(*) filter(where final_position is not null)+1,max(diamonds) filter(where final_position is null and exit_group=v_group)
      into v_place,v_balance from dfc_private.tournament_finalists where tournament_id=p_event;
    exit when v_balance is null;
    select array_agg(user_id order by priority,user_id) into v_candidates from (
      select user_id,case when user_id=v_final.last_winner then 0 else 1 end as priority
      from dfc_private.tournament_finalists
      where tournament_id=p_event and final_position is null and exit_group=v_group and diamonds=v_balance
        and (competed_for is distinct from v_place or user_id=v_final.last_winner)
      order by priority,user_id limit 4
    ) ready;
    if cardinality(v_candidates)>1 then
      if exists(select 1 from public.rf_domino_seats s where s.user_id=any(v_candidates) and not exists(select 1 from public.dfc_z39_tournament_tables t where t.tournament_id=p_event and t.engine_table_id=s.table_id)) then return; end if;
      update public.dfc_z37_tournament_players set status='playing' where tournament_id=p_event and user_id=any(v_candidates);
      update dfc_private.tournament_finals set hand_id=dfc_private.deal_tournament_tiebreak(p_event,v_candidates),
        place_in_play=v_place,last_winner=v_final.last_winner where tournament_id=p_event;
      return;
    end if;
    if cardinality(v_candidates) is distinct from 1 then raise exception 'Falta un finalista en el desempate'; end if;
    update dfc_private.tournament_finalists set final_position=v_place
      where tournament_id=p_event and user_id=v_candidates[1];
    v_final.last_winner:=null;
    update dfc_private.tournament_finals set last_winner=null where tournament_id=p_event;
  end loop;

  update public.dfc_z37_tournament_players p set final_position=f.final_position
    from dfc_private.tournament_finalists f where p.tournament_id=p_event and f.tournament_id=p_event and p.user_id=f.user_id;
  if not exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_event and final_position=1) then raise exception 'Falta campeón'; end if;
  update public.dfc_z37_tournament_funds f set diamond_elimination_reserve=f.diamond_elimination_reserve-p.diamonds_remaining
    from public.dfc_z37_tournament_players p where p.tournament_id=p_event and p.final_position=1 and p.elimination_order is not null and f.tournament_id=p_event;
  update public.dfc_z37_tournament_players set status=case when final_position=1 then 'champion' else 'eliminated' end,
   eliminated_at=case when final_position=1 then null else eliminated_at end,
   elimination_order=case when final_position=1 then null else elimination_order end
   where tournament_id=p_event and final_position is not null;
  update public.dfc_z37_tournaments set state='settlement_pending',updated_at=now() where id=p_event;
exception when lock_not_available then
  return;
end;
$function$
;
COMMIT;
