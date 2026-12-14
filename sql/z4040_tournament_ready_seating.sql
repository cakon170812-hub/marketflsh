CREATE OR REPLACE FUNCTION dfc_private.assign_tournament_tables(p_tournament uuid)
 RETURNS void LANGUAGE plpgsql SET search_path TO ''
AS $function$
DECLARE
 v_players integer; v_tables integer; v_table_no integer; v_table_id uuid;
 v_size integer; ready_count integer; ready_tables integer; ready_size integer;
 ready_ids uuid[]; pending_ids uuid[]; ready_offset integer:=0; pending_offset integer:=0;
BEGIN
 PERFORM 1 FROM public.dfc_z37_tournaments
 WHERE id=p_tournament AND state='locked' AND entry_closed_at IS NOT NULL FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE tournament_id=p_tournament AND engine_table_id IS NOT NULL) THEN RETURN; END IF;
 -- Snapshot confirmed entries once, preserving their order within each group.
 SELECT coalesce(array_agg(p.user_id ORDER BY p.entry_confirmed_at,p.registered_at,p.user_id) FILTER(WHERE s.id IS NULL),'{}'),
        coalesce(array_agg(p.user_id ORDER BY p.entry_confirmed_at,p.registered_at,p.user_id) FILTER(WHERE s.id IS NOT NULL),'{}')
 INTO ready_ids,pending_ids
 FROM public.dfc_z37_tournament_players p
 LEFT JOIN public.rf_domino_seats s ON s.user_id=p.user_id
 WHERE p.tournament_id=p_tournament AND p.status='registered' AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL;
 ready_count:=cardinality(ready_ids); v_players:=ready_count+cardinality(pending_ids);
 IF v_players<2 THEN RETURN; END IF;
 v_tables:=(v_players+3)/4;
 -- Prefer playable groups of 2–4, while reserving the remaining spots
 -- for confirmed entrants finishing their previous game.
 ready_tables:=CASE WHEN ready_count=0 THEN 0 ELSE least(v_tables,greatest(1,ready_count/2)) END;
 FOR v_table_no IN 1..v_tables LOOP
   v_size:=v_players/v_tables+CASE WHEN v_table_no<=v_players%v_tables THEN 1 ELSE 0 END;
   ready_size:=CASE WHEN v_table_no<=ready_tables THEN ready_count/ready_tables+CASE WHEN v_table_no<=ready_count%ready_tables THEN 1 ELSE 0 END ELSE 0 END;
   IF ready_size>v_size THEN RAISE EXCEPTION 'No cabe la distribución del torneo'; END IF;
   INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no) VALUES(p_tournament,v_table_no)
     ON CONFLICT(tournament_id,table_no) DO UPDATE SET table_no=excluded.table_no RETURNING id INTO v_table_id;
   UPDATE public.dfc_z37_tournament_players SET seat_table_id=v_table_id
     WHERE tournament_id=p_tournament AND user_id=ANY(ready_ids[ready_offset+1:ready_offset+ready_size]||pending_ids[pending_offset+1:pending_offset+v_size-ready_size]);
   ready_offset:=ready_offset+ready_size;
   pending_offset:=pending_offset+v_size-ready_size;
 END LOOP;
 IF ready_offset<>ready_count OR pending_offset<>cardinality(pending_ids) THEN RAISE EXCEPTION 'Distribución incompleta'; END IF;
END;
$function$;