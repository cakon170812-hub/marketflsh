-- Z40.24: real redistribution checks, entirely rolled back.
DO $test$
DECLARE users uuid[]:='{}'; uid uuid; item record; event_id uuid; table_id uuid; engine_id bigint; next_no integer; pos integer; ix integer; j integer; k integer; actual integer[]; expected_moves integer; moved boolean;
BEGIN
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('open','locked','running','settlement_pending')) THEN RAISE EXCEPTION 'No ejecutar prueba con torneos activos'; END IF;
 BEGIN
  FOR k IN 1..9 LOOP
   uid:=gen_random_uuid(); users:=array_append(users,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data) VALUES(uid,'authenticated','authenticated','z4024-test-'||uid||'@example.invalid','{}'::jsonb,'{}'::jsonb);
  END LOOP;
  FOR item IN SELECT * FROM (VALUES
   ('dos parejas en torneo mayor',ARRAY[2,2,2],ARRAY[2,2,2],0),
   ('dos grupos de tres',ARRAY[3,3],ARRAY[2,4],1),
   ('cuatro más un solo jugador',ARRAY[4,1],ARRAY[2,3],1),
   ('tres, dos y un solo jugador',ARRAY[3,2,1],ARRAY[2,4],1),
   ('dos parejas finales',ARRAY[2,2],ARRAY[4],2),
   ('dos mesas llenas y un solo jugador',ARRAY[4,4,1],ARRAY[2,3,4],1)
   ) v(label,sizes,expected,expected_moves)
  LOOP
   BEGIN
    INSERT INTO public.dfc_z37_tournaments(name,artwork_key,starts_at,registration_closes_at,min_players,entry_fc,entry_diamonds,signup_mode,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,signup_admin_pct,prize_pct,state,visible,entry_closed_at)
    VALUES('Prueba rollback Z40.24 '||item.label,'gold_blue',now()-interval '10 minutes',now()-interval '11 minutes',2,0,0,'free',100,1,10,1,0,'[100]'::jsonb,'running',false,now()-interval '5 minutes') RETURNING id INTO event_id;
    INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(event_id);
    SELECT coalesce(max(table_no),0) INTO next_no FROM public.rf_domino_tables WHERE config_id=30000;
    ix:=0;
    FOR j IN 1..cardinality(item.sizes) LOOP
     next_no:=next_no+1;
     INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(30000,next_no) RETURNING id INTO engine_id;
     INSERT INTO public.dfc_z39_tournament_tables(tournament_id,table_no,engine_table_id) VALUES(event_id,j,engine_id) RETURNING id INTO table_id;
     FOR pos IN 1..item.sizes[j] LOOP
      ix:=ix+1; uid:=users[ix];
      INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,status,seat_table_id,diamonds_remaining,signup_currency,signup_amount,entry_confirmed_at) VALUES(event_id,uid,'playing',table_id,100,'free',0,now());
      INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(engine_id,uid,pos,0,'active',true,now());
     END LOOP;
    END LOOP;
    SELECT count(*) INTO expected_moves FROM dfc_private.plan_tournament_seat_moves(event_id);
    IF expected_moves<>item.expected_moves THEN RAISE EXCEPTION 'Plan incorrecto %: %',item.label,expected_moves; END IF;
    IF expected_moves>0 THEN
     -- A current hand in an involved table must block every transfer.
     SELECT from_engine INTO engine_id FROM dfc_private.plan_tournament_seat_moves(event_id) LIMIT 1;
     BEGIN
      INSERT INTO public.rf_domino_hands(table_id,status,pot,commission,play_starts_at) VALUES(engine_id,'shuffling',0,0,now()+interval '1 minute');
      IF dfc_private.consolidate_tournament_tables(event_id) THEN RAISE EXCEPTION 'Traslado permitido durante mano activa'; END IF;
      RAISE SQLSTATE 'DF998' USING MESSAGE='Revertir mano de prueba';
     EXCEPTION WHEN SQLSTATE 'DF998' THEN NULL;
     END;
     moved:=dfc_private.consolidate_tournament_tables(event_id);
     IF NOT moved THEN RAISE EXCEPTION 'No trasladó %',item.label; END IF;
    ELSE
     IF dfc_private.consolidate_tournament_tables(event_id) THEN RAISE EXCEPTION 'Traslado innecesario %',item.label; END IF;
    END IF;
    SELECT array_agg(n ORDER BY n) INTO actual FROM (SELECT count(*)::int n FROM public.rf_domino_seats s JOIN public.dfc_z39_tournament_tables t ON t.engine_table_id=s.table_id WHERE t.tournament_id=event_id GROUP BY s.table_id) a;
    IF actual IS DISTINCT FROM item.expected THEN RAISE EXCEPTION 'Distribución incorrecta %, obtuve %, esperaba %',item.label,actual,item.expected; END IF;
    IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p JOIN public.dfc_z39_tournament_tables t ON t.id=p.seat_table_id WHERE p.tournament_id=event_id AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=p.user_id AND s.table_id=t.engine_table_id AND s.state='active')) THEN RAISE EXCEPTION 'Desincronización de asiento'; END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir este caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir perfiles y datos temporales';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;
