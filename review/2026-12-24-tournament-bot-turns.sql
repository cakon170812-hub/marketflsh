-- REVIEW ONLY: independent bot turn uses own tiles and public move history.
BEGIN;
CREATE FUNCTION dfc_private.play_tournament_bot_turn_candidate(tb bigint) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE h public.rf_domino_hands%rowtype; i record; own_tiles jsonb; chosen jsonb; seconds_limit integer;
BEGIN
 IF NOT pg_try_advisory_xact_lock(1241000000::bigint+tb) THEN RETURN true;END IF;
 SELECT * INTO h FROM public.rf_domino_hands WHERE table_id=tb AND status='playing' ORDER BY id DESC LIMIT 1 FOR UPDATE;
 IF NOT FOUND THEN RETURN false;END IF;
 SELECT x.difficulty,e.state,p.status,p.entry_confirmed_at,p.signup_cancelled_at INTO i
 FROM public.dfc_z39_tournament_tables t JOIN public.dfc_z37_tournaments e ON e.id=t.tournament_id
 JOIN dfc_private.tournament_bot_instances_candidate x ON x.tournament_id=e.id AND x.user_id=h.turn_user_id AND x.withdrawn_at IS NULL
 JOIN public.dfc_z37_tournament_players p ON p.tournament_id=e.id AND p.user_id=x.user_id AND p.seat_table_id=t.id
 JOIN public.rf_domino_seats s ON s.table_id=tb AND s.user_id=x.user_id AND s.state='active'
 WHERE t.engine_table_id=tb;
 IF NOT FOUND OR i.entry_confirmed_at IS NULL OR i.signup_cancelled_at IS NOT NULL OR
 NOT ((i.state='running' AND i.status='playing') OR (i.state='settlement_pending' AND dfc_private.copa_free_seat_candidate(tb,h.turn_user_id,true))) THEN RETURN false;END IF;
 SELECT hp.tiles INTO own_tiles FROM public.rf_domino_hand_players hp WHERE hp.hand_id=h.id AND hp.user_id=h.turn_user_id;
 IF own_tiles IS NULL OR jsonb_array_length(own_tiles)=0 OR h.turn_deadline IS NULL THEN RETURN false;END IF;
 SELECT c.turn_seconds INTO STRICT seconds_limit FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=tb;
 IF clock_timestamp()<h.turn_deadline-make_interval(secs=>greatest(seconds_limit-2.5,0)) THEN RETURN true;END IF;
 -- Existing strategy estimates opponent tiles from the public history; it never reads opponent hands.
 chosen:=dfc_private.domino_bot_choose_turn(h.id,h.turn_user_id,own_tiles,CASE WHEN jsonb_array_length(h.board)=0 THEN -1 ELSE h.open_left END,CASE WHEN jsonb_array_length(h.board)=0 THEN -1 ELSE h.open_right END,i.difficulty);
 IF chosen IS NULL THEN PERFORM public.rf_domino_pass_internal_v11(h.id,h.turn_user_id,true);
 ELSE PERFORM public.rf_domino_play_internal_v11(h.id,h.turn_user_id,(chosen->>0)::integer,chosen->>1,true);END IF;
 RETURN true;
END $$;
CREATE FUNCTION dfc_private.tournament_tick_with_bots_candidate(tb bigint) RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF NOT dfc_private.play_tournament_bot_turn_candidate(tb) THEN PERFORM public.rf_domino_tick_v11(tb);END IF;
END $$;
REVOKE ALL ON FUNCTION dfc_private.play_tournament_bot_turn_candidate(bigint),dfc_private.tournament_tick_with_bots_candidate(bigint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.advance_tournament_engine()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_event uuid; v_engine bigint;
begin
  for v_event in
    select id from public.dfc_z37_tournaments
    where state = 'locked' and entry_closed_at is not null order by starts_at, id
  loop
    begin
      perform dfc_private.activate_tournament_engine(v_event);
    exception when others then
      raise warning 'Arranque del torneo % [%]: %', v_event, sqlstate, sqlerrm;
    end;
  end loop;

  for v_event in select id from public.dfc_z37_tournaments t where state='running'
    and exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.status='registered' and p.entry_confirmed_at is not null and p.signup_cancelled_at is null)
  loop
    begin
      perform dfc_private.admit_waiting_tournament_players(v_event);
    exception when others then
      raise warning 'Ingreso diferido al torneo % [%]: %',v_event,sqlstate,sqlerrm;
    end;
  end loop;

  for v_engine in
    select t.engine_table_id from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
    where t.engine_table_id is not null
      and (exists (select 1 from public.rf_domino_seats s where s.table_id = t.engine_table_id and s.state = 'active')
        or exists (select 1 from public.rf_domino_hands h where h.table_id=t.engine_table_id and h.status in ('shuffling','playing'))
        or exists (select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.tournament_id and p.seat_table_id=t.id and p.status in ('playing','rebuy_window') and p.signup_cancelled_at is null))
    order by t.engine_table_id
  loop
    begin
      -- Server tick takes the move lock, then the dealer may request the
      -- configuration lock. Try the configuration lock first to avoid cycles.
      if not pg_try_advisory_xact_lock(1242990000::bigint + 30000) or
         not pg_try_advisory_xact_lock(1241000000::bigint + v_engine) then
        raise lock_not_available;
      end if;
      if not dfc_private.finish_tournament_table_round(v_engine) then
        perform dfc_private.tournament_tick_with_bots_candidate(v_engine);
      end if;
    exception when lock_not_available then
      null;
    when others then
      raise warning 'Avance de la mesa de torneo % [%]: %', v_engine, sqlstate, sqlerrm;
    end;
  end loop;
end;
$function$;
CREATE OR REPLACE FUNCTION dfc_private.advance_copa_rank_band_candidate(ev uuid) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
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
  IF f.status IN('shuffling','playing') THEN PERFORM dfc_private.tournament_tick_with_bots_candidate(f.table_id);RETURN false;END IF;
  IF f.status='settled' AND dfc_private.domino_result_waiting_candidate(f.hand_id,clock_timestamp()) THEN RETURN false;END IF;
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

COMMIT;
