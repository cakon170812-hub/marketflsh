-- Z40.40: initial tournament seating with confirmed entrants still in other games.
-- Synthetic users, tables, matches, and wallets are reverted in the subtransaction.
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; evt uuid; normal_id bigint; no int; i int; j int; case_no int; table_no int; waiting integer[]; expected integer[]; actual integer[]; h bigint; dest bigint; response jsonb; admitted integer;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar prueba con torneos activos'; END IF;
 BEGIN
  FOR i IN 1..8 LOOP
   uid:=gen_random_uuid();u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4040-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
  END LOOP;
  FOR case_no IN 1..3 LOOP
   BEGIN
    waiting:=CASE case_no WHEN 1 THEN ARRAY[2,3,4,6,7,8] WHEN 2 THEN ARRAY[1,2,8] ELSE ARRAY[2,4,6,8] END;
    expected:=CASE case_no WHEN 1 THEN ARRAY[2,0] WHEN 2 THEN ARRAY[3,2] ELSE ARRAY[2,2] END;
    PERFORM pg_advisory_xact_lock(1242990003::bigint);
    SELECT coalesce(max(t.table_no),0)+1 INTO no FROM public.rf_domino_tables t WHERE config_id=3;
    FOR j IN 1..cardinality(waiting) LOOP
      IF (j-1)%4=0 THEN
       INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(3,no) RETURNING id INTO normal_id;
       no:=no+1;
       INSERT INTO public.rf_domino_hands(table_id,status) VALUES(normal_id,'shuffling');
      END IF;
      INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
       VALUES(normal_id,u[waiting[j]],(j-1)%4+1,0,'active',true,now());
    END LOOP;
    INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,signup_mode,entry_fc,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_minutes)
     VALUES('Prueba Z40.40 reparto diferido','gold_blue',now()-interval '5 minutes',now()-interval '6 minutes',2,'fc',1,100,1,1,1,0,'[100]','locked',true,3) RETURNING id INTO evt;
    INSERT INTO public.dfc_z37_tournament_funds(tournament_id,fc_signup_gross) VALUES(evt,8);
    FOR i IN 1..8 LOOP
     INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,signup_currency,signup_amount,entry_confirmed_at)
      VALUES(evt,u[i],'registered','fc',1,now()-interval '4 minutes'+make_interval(secs=>i));
    END LOOP;
    IF dfc_private.close_tournament_entry(evt)<>'closed' OR dfc_private.activate_tournament_engine(evt)<>'running' THEN RAISE EXCEPTION 'No inició caso %',case_no; END IF;
    SELECT array_agg(num ORDER BY tn) INTO actual FROM (
      SELECT tt.table_no tn,count(s.id)::int num FROM public.dfc_z39_tournament_tables tt LEFT JOIN public.rf_domino_seats s ON s.table_id=tt.engine_table_id AND s.state='active'
      WHERE tt.tournament_id=evt GROUP BY tt.table_no
    ) counts;
    IF actual IS DISTINCT FROM expected THEN RAISE EXCEPTION 'Reparto disponible incorrecto caso %, actual %, esperado %',case_no,actual,expected; END IF;
    IF EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables tt WHERE tt.tournament_id=evt AND
      (SELECT count(*) FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=evt AND p.seat_table_id=tt.id)<>4) THEN RAISE EXCEPTION 'No reservó cuatro plazas por mesa'; END IF;
    IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=evt AND p.user_id IN(SELECT u[x] FROM unnest(waiting) x)
       AND (p.status<>'registered' OR p.signup_cancelled_at IS NOT NULL)) THEN RAISE EXCEPTION 'Jugador ocupado admitido o cancelado'; END IF;
    SELECT engine_table_id INTO dest FROM public.dfc_z39_tournament_tables WHERE tournament_id=evt AND public.dfc_z39_tournament_tables.table_no=1;
    response:=dfc_private.start_tournament_hand(dest);
    IF response->>'started'<>'true' THEN RAISE EXCEPTION 'No inició mano con jugadores libres: %',response; END IF;
    -- Free one confirmed late player assigned to that table. A live hand blocks insertion, but not preservation of registration.
    SELECT p.user_id INTO uid FROM public.dfc_z37_tournament_players p JOIN public.dfc_z39_tournament_tables tt ON tt.id=p.seat_table_id WHERE p.tournament_id=evt AND tt.engine_table_id=dest AND p.status='registered' ORDER BY p.entry_confirmed_at LIMIT 1;
    IF uid IS NOT NULL THEN
     SELECT s.table_id INTO normal_id FROM public.rf_domino_seats s WHERE s.user_id=uid;
     DELETE FROM public.rf_domino_hands WHERE table_id=normal_id;
     PERFORM dfc_private.admit_waiting_tournament_players(evt);
     IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=evt AND user_id=uid AND status='registered' AND signup_cancelled_at IS NULL) THEN RAISE EXCEPTION 'Entrada durante la mano del torneo'; END IF;
     DELETE FROM public.rf_domino_hands WHERE table_id=dest;
     PERFORM dfc_private.admit_waiting_tournament_players(evt);
     IF NOT EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE table_id=dest AND user_id=uid) THEN RAISE EXCEPTION 'Reserva no se activó entre manos'; END IF;
    END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir todos los datos';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END $test$;