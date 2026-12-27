CREATE OR REPLACE FUNCTION public.dfc_z11_set_auto_mode(p_table_id bigint, p_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_id uuid:=auth.uid();
BEGIN
 IF v_id IS NULL OR p_table_id IS NULL OR p_enabled IS NULL THEN RAISE EXCEPTION 'Sesion o mesa invalida'; END IF;
 PERFORM pg_advisory_xact_lock(1243000000::bigint+p_table_id);
 PERFORM pg_advisory_xact_lock(1241000000::bigint+p_table_id);
 IF NOT EXISTS (SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=v_id
        AND s.table_id=p_table_id AND s.state='active') THEN
   RAISE EXCEPTION 'No tienes un asiento activo en esta mesa';
 END IF;
 -- Automatic play is not a request to leave. Preserve any explicit departure.
 UPDATE public.rf_domino_seats SET last_seen_at=clock_timestamp()
 WHERE user_id=v_id AND table_id=p_table_id AND state='active';
 IF p_enabled THEN
   INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
   VALUES(v_id,p_table_id,true,NULL,NULL,clock_timestamp())
   ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,inside_table=true,
     pending_hand_id=NULL,left_screen_at=NULL,updated_at=excluded.updated_at
   WHERE dfc_z29_table_presence.table_id IS DISTINCT FROM excluded.table_id;
 ELSE
   UPDATE public.dfc_z37_points_participants p SET absent_at=NULL
   FROM public.dfc_z37_points_matches m
   WHERE m.id=p.match_id AND m.engine_table_id=p_table_id AND m.state='playing'
     AND p.user_id=v_id AND p.absent_at IS NOT NULL;
   UPDATE public.rf_domino_hands h
   SET auto_pass_started_at=NULL,turn_deadline=clock_timestamp()+make_interval(secs=>c.turn_seconds)
   FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
   WHERE h.table_id=p_table_id AND h.table_id=t.id AND h.turn_user_id=v_id
     AND h.status='playing' AND EXISTS (
       SELECT 1 FROM public.dfc_z11_seat_control a
       WHERE a.user_id=v_id AND a.table_id=p_table_id AND a.auto_mode
     );
   UPDATE public.dfc_z29_table_presence
   SET inside_table=true,pending_hand_id=NULL,left_screen_at=NULL,updated_at=clock_timestamp()
   WHERE user_id=v_id AND table_id=p_table_id AND pending_hand_id IS NOT NULL;
 END IF;
 INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
 VALUES(v_id,p_table_id,p_enabled,clock_timestamp())
 ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,
 auto_mode=excluded.auto_mode,updated_at=clock_timestamp();
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'auto_mode',p_enabled);
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.domino_auto_play_takeover()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_table bigint; v_pending bigint;
BEGIN
  SELECT table_id INTO v_table FROM public.rf_domino_hands WHERE id=NEW.hand_id AND status='playing';
  IF v_table IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=v_table AND s.user_id=NEW.user_id AND s.state='active'
  ) OR EXISTS (
    SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.table_id=v_table AND b.user_id=NEW.user_id
  ) THEN RETURN NEW; END IF;
  v_pending:=CASE WHEN EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables t WHERE t.engine_table_id=v_table) THEN NULL ELSE NEW.hand_id END;
  IF EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=NEW.user_id) THEN RETURN NEW;END IF;
  -- Timeout/automatic turn during a connected session must not create a departure.
  IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=v_table AND s.user_id=NEW.user_id
     AND coalesce(s.last_seen_at,s.joined_at)>=clock_timestamp()-interval '30 seconds')
     AND NOT EXISTS(SELECT 1 FROM public.dfc_z11_seat_control c WHERE c.table_id=v_table AND c.user_id=NEW.user_id AND c.auto_mode AND c.updated_at>clock_timestamp()-interval '15 minutes') THEN
    INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
    VALUES(NEW.user_id,v_table,false,v_pending,clock_timestamp(),clock_timestamp())
    ON CONFLICT(user_id) DO UPDATE
    SET inside_table=false,pending_hand_id=excluded.pending_hand_id,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at
    WHERE dfc_z29_table_presence.table_id=excluded.table_id
      AND (dfc_z29_table_presence.pending_hand_id IS DISTINCT FROM excluded.pending_hand_id OR dfc_z29_table_presence.inside_table);
  END IF;
  INSERT INTO public.dfc_z11_seat_control(user_id,table_id,auto_mode,updated_at)
  VALUES(NEW.user_id,v_table,true,clock_timestamp())
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,auto_mode=true,updated_at=excluded.updated_at
  WHERE NOT dfc_z11_seat_control.auto_mode OR dfc_z11_seat_control.table_id IS DISTINCT FROM excluded.table_id;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z29_mark_exit_after_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF EXISTS (SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=NEW.table_id) THEN RETURN NEW; END IF;
 IF NEW.status='settled' AND OLD.status IN ('playing','shuffling') AND NOT exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=NEW.table_id and m.state='playing')
    AND NOT exists(select 1 from public.rf_domino_012n_matches m where m.table_id=NEW.table_id and m.status='active') THEN
  -- A disconnected player may never have received an automatic turn before the hand closed.
  INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  SELECT s.user_id,NEW.table_id,false,NEW.id,clock_timestamp(),clock_timestamp()
  FROM public.rf_domino_seats s JOIN public.rf_domino_hand_players hp ON hp.user_id=s.user_id AND hp.hand_id=NEW.id
  WHERE s.table_id=NEW.table_id AND s.state='active' AND coalesce(s.last_seen_at,s.joined_at)<clock_timestamp()-interval '30 seconds'
   AND NOT EXISTS(SELECT 1 FROM public.dfc_z11_seat_control c WHERE c.user_id=s.user_id AND c.table_id=s.table_id AND c.auto_mode AND c.updated_at>clock_timestamp()-interval '15 minutes')
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=s.user_id)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=s.user_id)
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,inside_table=false,pending_hand_id=excluded.pending_hand_id,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at;
  UPDATE public.rf_domino_seats s
  SET state='leave_after_hand',is_ready=false
  FROM public.dfc_z29_table_presence p
  WHERE p.user_id=s.user_id AND p.table_id=NEW.table_id
    AND p.pending_hand_id=NEW.id AND p.inside_table=false
    AND s.table_id=NEW.table_id AND s.state='active';
 END IF;
 RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.points_mark_auto_departures()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  INSERT INTO public.dfc_z29_table_presence(user_id,table_id,inside_table,pending_hand_id,left_screen_at,updated_at)
  SELECT s.user_id,s.table_id,false,h.id,clock_timestamp(),clock_timestamp()
  FROM dfc_private.points_final_players f JOIN public.rf_domino_seats s ON s.user_id=f.user_id AND s.table_id=NEW.engine_table_id
  CROSS JOIN LATERAL(SELECT hd.id FROM public.rf_domino_hands hd JOIN public.rf_domino_hand_players hp ON hp.hand_id=hd.id AND hp.user_id=s.user_id WHERE hd.table_id=s.table_id ORDER BY hd.id DESC LIMIT 1) h
  WHERE f.match_id=NEW.id AND s.state='active'
   AND (EXISTS(SELECT 1 FROM public.dfc_z29_table_presence p WHERE p.user_id=s.user_id AND p.table_id=s.table_id AND NOT p.inside_table AND p.pending_hand_id IS NOT NULL)
     OR (coalesce(s.last_seen_at,s.joined_at)<clock_timestamp()-interval '30 seconds'
       AND NOT EXISTS(SELECT 1 FROM public.dfc_z11_seat_control c WHERE c.user_id=s.user_id AND c.table_id=s.table_id AND c.auto_mode AND c.updated_at>clock_timestamp()-interval '15 minutes')))
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=s.user_id)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=s.user_id)
  ON CONFLICT(user_id) DO UPDATE SET table_id=excluded.table_id,inside_table=false,pending_hand_id=excluded.pending_hand_id,left_screen_at=excluded.left_screen_at,updated_at=excluded.updated_at;
  UPDATE public.rf_domino_seats s SET state='leave_after_hand',is_ready=false
  FROM dfc_private.points_final_players f
  WHERE f.match_id=NEW.id AND f.user_id=s.user_id AND EXISTS(SELECT 1 FROM public.dfc_z29_table_presence p WHERE p.user_id=s.user_id AND p.table_id=s.table_id AND NOT p.inside_table AND p.pending_hand_id IS NOT NULL)
    AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 b WHERE b.user_id=s.user_id)
    AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=s.user_id)
    AND s.table_id=NEW.engine_table_id AND s.state='active';
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION dfc_private.ordinary_seat_cups_candidate(p_table bigint, p_state jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
 SET plan_cache_mode TO 'force_custom_plan'
AS $function$
DECLARE cfg jsonb; cv bigint; nk text; ck text; mid uuid; current_h bigint; first_join timestamptz; v_rows jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled)
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=p_table)
 THEN RETURN '[]'::jsonb; END IF;
 v_rows:=dfc_private.local_cup_seats(p_table,p_state); IF v_rows IS NOT NULL THEN RETURN v_rows; END IF;
 SELECT id,config_id::text INTO mid,ck FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table;
 IF mid IS NOT NULL THEN nk:='points';
 ELSE
  SELECT config_id::text INTO ck FROM public.rf_domino_tables WHERE id=p_table;
  nk:='normal';
 END IF;
 IF ck IS NULL THEN RETURN '[]'::jsonb; END IF;
 cfg:=dfc_private.ordinary_seat_cup_config_candidate(nk,ck);
 IF NOT coalesce((cfg->>'enabled')::boolean,false) OR NOT coalesce((cfg->>'ready')::boolean,false)
 THEN RETURN '[]'::jsonb; END IF;
 cv:=(cfg->>'config_id')::bigint;
 current_h:=(p_state#>>'{hand,id}')::bigint;
 IF current_h IS NOT NULL THEN
  -- Never show a fabricated cup for an in-progress hand which did not enable points.
  SELECT config_id INTO cv FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=current_h;
  IF cv IS NULL THEN RETURN '[]'::jsonb; END IF;
 ELSIF mid IS NOT NULL THEN
  -- A points match retains its server-snapshotted configuration.
  cv:=coalesce((SELECT config_id FROM dfc_private.personal_copa_match_rule_candidate WHERE match_id=mid),cv);
 END IF;
 SELECT min(s.joined_at) INTO first_join FROM public.rf_domino_seats s
 WHERE s.table_id=p_table AND s.state IN ('active','leave_after_hand')
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v WHERE v->>'user_id'=s.user_id::text);
 IF first_join IS NULL THEN RETURN '[]'::jsonb; END IF;
 -- Bound one hand scan to the earliest visible seating; indexed probes avoid scanning all historical players/deltas.
 WITH active_seats AS MATERIALIZED (
  SELECT s.id,s.user_id,s.seat_no,s.joined_at FROM public.rf_domino_seats s
  WHERE s.table_id=p_table AND s.state IN ('active','leave_after_hand')
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v WHERE v->>'user_id'=s.user_id::text)
 ), recent_hands AS MATERIALIZED (
  SELECT h.id,h.created_at FROM public.rf_domino_hands h
  WHERE h.table_id=p_table AND h.created_at>=first_join
 ), eligible_hands AS MATERIALIZED (
  SELECT s.id seat_id,s.user_id,h.id hand_id FROM active_seats s
  JOIN recent_hands h ON h.created_at>=s.joined_at
  JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id AND hp.user_id=s.user_id
  JOIN dfc_private.personal_copa_hand_rule_candidate r ON r.hand_id=h.id
 ), totals AS (
  SELECT e.seat_id,min(e.hand_id) first_hand,coalesce(sum(d.delta),0) points
  FROM eligible_hands e
  LEFT JOIN dfc_private.personal_copa_delta_candidate d ON d.hand_id=e.hand_id AND d.user_id=e.user_id AND d.kind IN ('pass','hand','capicua','opening_pass','round_pass')
  GROUP BY e.seat_id
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',s.user_id,'points',coalesce(net.points,0)::text)||dfc_private.local_cup_progress(coalesce(first_rule.config_id,cv),greatest(coalesce(net.points,0),0)::bigint,coalesce(net.points,0)::bigint) ORDER BY s.seat_no),'[]'::jsonb)
 INTO v_rows FROM active_seats s
 LEFT JOIN totals net ON net.seat_id=s.id
 LEFT JOIN dfc_private.personal_copa_hand_rule_candidate first_rule ON first_rule.hand_id=net.first_hand
 WHERE coalesce(first_rule.config_id,cv) IS NOT NULL;
 RETURN v_rows;
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.local_cup_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); out jsonb;
begin
 if u is null or dfc_private.copa_is_bot_candidate(u) then raise exception 'Sesión no válida' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('kind',s.kind,'key',s.scope_key,'name',coalesce(dfc_private.local_cup_name(s.kind,s.scope_key),'Mesa retirada'),
 'points',coalesce(a.net_points,0)::text,'available',(coalesce(a.net_points,0)::numeric-coalesce(a.withdrawn,0))::text,'minimum',s.minimum_points::text,'custom',s.custom_enabled,'packages',to_jsonb(s.packages),
 'rewards',coalesce((select jsonb_agg(jsonb_build_object('level',r.level,'amount',r.amount,'currency',r.currency) order by r.level) from dfc_private.local_cup_rewards r where r.user_id=u and r.kind=s.kind and r.scope_key=s.scope_key and r.issued_at is null),'[]'::jsonb))
 ||dfc_private.local_cup_progress(coalesce(a.config_id,(cfg.info->>'config_id')::bigint),coalesce(a.high_points,0),coalesce(a.net_points,0)) order by s.kind,s.scope_key),'[]'::jsonb) into out
 from dfc_private.local_cup_settings s left join dfc_private.local_cup_accounts a on a.kind=s.kind and a.scope_key=s.scope_key and a.user_id=u
 left join lateral (select dfc_private.ordinary_seat_cup_config_candidate(s.kind,s.scope_key) info where a.config_id is null) cfg on true
 where a.user_id is not null or (s.enabled and coalesce((cfg.info->>'ready')::boolean,false));
 return out;
end $function$;