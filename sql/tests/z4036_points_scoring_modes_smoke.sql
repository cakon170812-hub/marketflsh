-- Z40.36 database smoke test (all synthetic data is rolled back).
DO $test$
DECLARE u uuid[]:='{}'; uid uuid; cfg uuid; m uuid; eng bigint; engcfg bigint; h bigint; i int; mode text; expected_winners int; amount numeric; expected_team int; reply jsonb; old_fc numeric; old_d numeric; before_match uuid; next_match uuid; reservation uuid; admin_cfg uuid; settings jsonb; admin_uid uuid;
BEGIN
 BEGIN
  FOR i IN 1..4 LOOP
   uid:=gen_random_uuid(); u:=array_append(u,uid);
   INSERT INTO auth.users(id,aud,role,email,raw_user_meta_data,raw_app_meta_data)
    VALUES(uid,'authenticated','authenticated','z4036-test-'||uid||'@example.invalid','{}','{}');
   UPDATE public.rf_profiles SET balance=100 WHERE id=uid;
   PERFORM public.dfc_z9_diamond_transfer(NULL,uid,100,'Z4036-TEST:'||uid,'TEST',false,'{}');
  END LOOP;
  SELECT id INTO STRICT admin_uid FROM public.rf_profiles WHERE role='leader';
  PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
  settings:=jsonb_build_object('name','Prueba admin Z40.36','players',4,'target_points',200,'entry_fc',1,'entry_diamonds',10,'admin_pct',0,'diamond_admin_pct',0,'min_pass_balance_fc',0,'pass_fee_fc',0,'allow_short_start',true,'bots_allowed',false,'scoring_mode','individual');
  admin_cfg:=public.dfc_z37_admin_save_points(settings);
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_configs WHERE id=admin_cfg AND scoring_mode='individual' AND NOT enabled) THEN RAISE EXCEPTION 'Guardado administrativo individual incorrecto'; END IF;
  PERFORM public.dfc_z37_admin_save_points(settings||jsonb_build_object('id',admin_cfg,'scoring_mode','unido'));
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_configs WHERE id=admin_cfg AND scoring_mode='unido' AND NOT enabled) THEN RAISE EXCEPTION 'Guardado administrativo unido incorrecto'; END IF;
  PERFORM set_config('request.jwt.claim.sub',u[3]::text,true);
  BEGIN
    PERFORM public.dfc_z37_admin_save_points(settings||jsonb_build_object('id',admin_cfg));
    RAISE SQLSTATE 'DF998' USING MESSAGE='Acceso administrativo de usuario no autorizado';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM<>'Acceso no autorizado' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
  FOREACH mode IN ARRAY ARRAY['individual','unido'] LOOP
   BEGIN
    INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,enabled,bots_allowed,allow_short_start,scoring_mode)
    VALUES('Prueba rollback Z40.36',4,200,1,10,0,0,true,false,true,mode) RETURNING id INTO cfg;
    SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
    INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee)
     VALUES(engcfg,'Prueba rollback Z40.36','normal',false,0,0);
    INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO eng;
    INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,starts_at)
    VALUES(cfg,4,200,1,10,0,0,'waiting',eng,0,now()-interval '1 second') RETURNING id INTO m;
    IF (SELECT scoring_mode FROM public.dfc_z37_points_matches WHERE id=m)<>mode THEN RAISE EXCEPTION 'Snapshot incorrecto %',mode; END IF;
    FOR i IN 1..4 LOOP
      INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
        VALUES(eng,u[i],i,0,'active',true,now());
      INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
        VALUES(m,u[i],i,1,true);
    END LOOP;
    IF NOT dfc_private.start_waiting_points_match(cfg,eng) THEN RAISE EXCEPTION 'No empezó prueba %',mode; END IF;
    IF (SELECT count(DISTINCT team) FROM public.dfc_z37_points_participants WHERE match_id=m)<>(CASE WHEN mode='individual' THEN 4 ELSE 2 END) THEN RAISE EXCEPTION 'Asignación de equipos incorrecta %',mode; END IF;
    SELECT id INTO STRICT h FROM public.rf_domino_hands WHERE table_id=eng AND status IN ('shuffling','playing');
    IF (SELECT count(*) FROM public.dfc_z37_points_fc_reserves WHERE match_id=m AND status='reserved')<>4 OR
       (SELECT count(*) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=m AND state='reserved')<>4 THEN RAISE EXCEPTION 'Reservas incompletas %',mode; END IF;
    -- Validate individual fourth-seat bonuses and blocked scoring with real triggers.
    UPDATE public.rf_domino_hands SET board='[[6,6]]',open_left=6,open_right=6,status='playing',last_play_user_id=u[4],turn_user_id=u[1],consecutive_passes=0 WHERE id=h;
    UPDATE public.rf_domino_hands SET consecutive_passes=1 WHERE id=h;
    UPDATE public.rf_domino_hands SET consecutive_passes=2 WHERE id=h;
    UPDATE public.rf_domino_hands SET consecutive_passes=3 WHERE id=h;
    IF (SELECT points_individual FROM public.dfc_z37_points_participants WHERE match_id=m AND user_id=u[4])<>60 THEN RAISE EXCEPTION 'Bonos del cuarto asiento incorrectos %',mode; END IF;
    UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=u[1] THEN '[[0,1]]'::jsonb WHEN user_id=u[3] THEN '[[5,5]]'::jsonb WHEN user_id=u[2] THEN '[[2,2]]'::jsonb ELSE '[[2,3]]'::jsonb END WHERE hand_id=h;
    uid:=public.dfc_z37_points_blocked_winner(h);
    IF (mode='individual' AND uid IS DISTINCT FROM u[1]) OR (mode='unido' AND uid NOT IN (u[2],u[4])) THEN RAISE EXCEPTION 'Tranque no respeta modalidad %',mode; END IF;
    -- The configuration can change while an existing match retains its snapshot.
    PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
    PERFORM public.dfc_z37_admin_save_points(settings||jsonb_build_object('id',cfg,'name','Prueba rollback Z40.36','scoring_mode',CASE WHEN mode='individual' THEN 'unido' ELSE 'individual' END));
    PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
    IF (SELECT scoring_mode FROM public.dfc_z37_points_matches WHERE id=m)<>mode THEN RAISE EXCEPTION 'Cambio retroactivo de modo'; END IF;
    -- A normal win by seat four, using deterministic pips and no bonus.
    UPDATE public.rf_domino_hands SET board='[[6,5]]',open_left=6,open_right=5,status='playing' WHERE id=h;
    UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=u[4] THEN '[]'::jsonb ELSE '[[1,2]]'::jsonb END WHERE hand_id=h;
    UPDATE public.dfc_z37_points_participants SET points_individual=CASE WHEN user_id=u[4] THEN 195 ELSE 0 END WHERE match_id=m;
    UPDATE public.dfc_z37_points_matches SET team_a_points=0,team_b_points=195 WHERE id=m;
    UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[4],winner_reason='ULTIMA_FICHA',settled_at=now() WHERE id=h;
    expected_team:=CASE WHEN mode='individual' THEN 4 ELSE 2 END;
    expected_winners:=CASE WHEN mode='individual' THEN 1 ELSE 2 END;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE id=m AND state='settled' AND winner_team=expected_team) THEN RAISE EXCEPTION 'Ganador incorrecto %',mode; END IF;
    IF (SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=m)<>expected_winners THEN RAISE EXCEPTION 'Número de pagos incorrecto %',mode; END IF;
    IF (SELECT sum(fc_principal+fc_profit) FROM public.dfc_z37_points_payouts WHERE match_id=m)<>4 OR (SELECT sum(diamond_principal+diamond_profit) FROM public.dfc_z37_points_payouts WHERE match_id=m)<>40 THEN RAISE EXCEPTION 'Bote no conservado %',mode; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_payouts WHERE match_id=m AND user_id=u[4] AND fc_principal+fc_profit=4.0/expected_winners AND diamond_principal+diamond_profit=40/expected_winners) THEN RAISE EXCEPTION 'Premio individual/pareja incorrecto %',mode; END IF;
    IF mode='individual' AND EXISTS(SELECT 1 FROM public.dfc_z37_points_payouts WHERE match_id=m AND user_id<>u[4]) THEN RAISE EXCEPTION 'Pagó a un compañero'; END IF;
    IF mode='unido' AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_payouts WHERE match_id=m AND user_id=u[2]) THEN RAISE EXCEPTION 'Falta pareja ganadora'; END IF;
    SELECT dfc_private.points_scoreboard_with_final(eng) INTO reply;
    IF reply IS NULL OR reply->>'scoring_mode' IS DISTINCT FROM mode OR (reply->>'points_are_paired')::boolean IS DISTINCT FROM (mode='unido') THEN RAISE EXCEPTION 'Marcador incorrecto %',mode; END IF;
    IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(reply->'players') p WHERE (p->>'seat')::int=2 AND (p->>'points')::int=CASE WHEN mode='individual' THEN 0 ELSE 201 END) THEN RAISE EXCEPTION 'Marcador del compañero incorrecto %',mode; END IF;
    UPDATE public.rf_domino_hands SET status='settled' WHERE id=h;
    IF (SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=m)<>expected_winners THEN RAISE EXCEPTION 'Repetición de premio %',mode; END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  FOREACH mode IN ARRAY ARRAY['individual','unido'] LOOP
   BEGIN
    INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,enabled,bots_allowed,allow_short_start,scoring_mode)
    VALUES('Prueba reserva Z40.36',4,200,1,10,0,0,true,false,true,mode) RETURNING id INTO cfg;
    SELECT coalesce(max(id),0)+1 INTO engcfg FROM public.rf_domino_configs;
    INSERT INTO public.rf_domino_configs(id,name,mode,active,hand_stake,pass_fee) VALUES(engcfg,'Prueba reserva Z40.36','normal',false,0,0);
    INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(engcfg,1) RETURNING id INTO eng;
    INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,starts_at)
    VALUES(cfg,4,200,1,10,0,0,'waiting',eng,0,now()-interval '1 second') RETURNING id INTO before_match;
    FOR i IN 1..2 LOOP
      INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at) VALUES(eng,u[i],i,0,'active',true,now());
      INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) VALUES(before_match,u[i],i,1,true);
    END LOOP;
    IF NOT dfc_private.start_waiting_points_match(cfg,eng) THEN RAISE EXCEPTION 'Inicio corto incorrecto'; END IF;
    IF (SELECT players FROM public.dfc_z37_points_matches WHERE id=before_match)<>2 THEN RAISE EXCEPTION 'No empezó con dos'; END IF;
    IF NOT EXISTS(SELECT 1 FROM dfc_private.points_spectator_position(eng) WHERE timing='next_match') THEN RAISE EXCEPTION 'La reserva no espera partida completa'; END IF;
    PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
    SELECT balance INTO old_fc FROM public.rf_profiles WHERE id=u[4];
    SELECT balance INTO old_d FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[4];
    reservation:=gen_random_uuid();
    reply:=public.dfc_points_request_spectator_seat(eng,reservation,(SELECT dfc_private.points_spectator_terms(g) FROM public.dfc_z37_points_matches g WHERE id=before_match),0);
    IF reply->>'timing'<>'next_match' THEN RAISE EXCEPTION 'Solicitud incorrecta'; END IF;
    PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
    BEGIN
      PERFORM public.dfc_z37_admin_save_points(settings||jsonb_build_object('id',cfg,'scoring_mode',CASE WHEN mode='individual' THEN 'unido' ELSE 'individual' END));
      RAISE SQLSTATE 'DF998' USING MESSAGE='Permitió cambiar modalidad con reserva pendiente';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
      IF SQLERRM NOT LIKE 'Hay asientos o reservas pendientes.%' THEN RAISE; END IF;
    END;
    PERFORM set_config('request.jwt.claim.sub',u[4]::text,true);
    PERFORM dfc_private.points_activate_spectator_seats(eng);
    IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=u[4]) OR (SELECT balance FROM public.rf_profiles WHERE id=u[4])<>old_fc OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[4])<>old_d THEN RAISE EXCEPTION 'La reserva admitió o cobró antes de tiempo'; END IF;
    PERFORM set_config('request.jwt.claim.sub',u[3]::text,true);
    reply:=public.dfc_points_request_spectator_seat(eng,gen_random_uuid(),(SELECT dfc_private.points_spectator_terms(g) FROM public.dfc_z37_points_matches g WHERE id=before_match),0);
    IF reply->>'timing'<>'next_match' THEN RAISE EXCEPTION 'Segunda reserva incorrecta'; END IF;
    SELECT id INTO STRICT h FROM public.rf_domino_hands WHERE table_id=eng AND status IN ('playing','shuffling');
    UPDATE public.rf_domino_hands SET board='[[6,5]]',open_left=6,open_right=5,status='playing' WHERE id=h;
    UPDATE public.rf_domino_hand_players SET tiles=CASE WHEN user_id=u[1] THEN '[]'::jsonb ELSE '[[1,2]]'::jsonb END WHERE hand_id=h;
    UPDATE public.dfc_z37_points_participants SET points_individual=199 WHERE match_id=before_match AND user_id=u[1];
    UPDATE public.dfc_z37_points_matches SET team_a_points=199 WHERE id=before_match;
    UPDATE public.rf_domino_hands SET status='settled',winner_user_id=u[1],winner_reason='ULTIMA_FICHA',settled_at=now()-interval '2 min' WHERE id=h;
    IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE id=before_match AND state='settled') THEN RAISE EXCEPTION 'Partida anterior no terminó'; END IF;
    UPDATE public.rf_domino_seats SET state='leave_after_hand',is_ready=false WHERE table_id=eng;
    PERFORM dfc_private.rotate_paid_points(eng);
    SELECT id INTO STRICT next_match FROM public.dfc_z37_points_matches WHERE engine_table_id=eng AND state='waiting';
    IF next_match=before_match OR (SELECT scoring_mode FROM public.dfc_z37_points_matches WHERE id=next_match)<>mode THEN RAISE EXCEPTION 'No creó siguiente partida compatible'; END IF;
    IF (SELECT count(*) FROM public.dfc_z37_points_participants WHERE match_id=next_match AND user_id IN (u[3],u[4]) AND charged)<>2 THEN RAISE EXCEPTION 'No admitió los dos solicitantes'; END IF;
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[4])<>old_fc-1 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[4])<>old_d-10 THEN RAISE EXCEPTION 'El aporte no se descontó exactamente una vez'; END IF;
    PERFORM dfc_private.points_activate_spectator_seats(eng,before_match);
    IF (SELECT balance FROM public.rf_profiles WHERE id=u[4])<>old_fc-1 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=u[4])<>old_d-10 THEN RAISE EXCEPTION 'Cobro duplicado al activar'; END IF;
    UPDATE public.dfc_z37_points_matches SET starts_at=clock_timestamp()-interval '1 second' WHERE id=next_match;
    IF NOT dfc_private.start_waiting_points_match(cfg,eng) THEN RAISE EXCEPTION 'No repartió en la nueva partida'; END IF;
    IF (SELECT count(*) FROM public.rf_domino_hand_players p JOIN public.rf_domino_hands h2 ON h2.id=p.hand_id WHERE h2.table_id=eng AND h2.status IN ('playing','shuffling') AND p.user_id IN (u[3],u[4]))<>2 THEN RAISE EXCEPTION 'Faltan fichas de nuevos jugadores'; END IF;
    RAISE SQLSTATE 'DF997' USING MESSAGE='Revertir caso';
   EXCEPTION WHEN SQLSTATE 'DF997' THEN NULL;
   END;
  END LOOP;
  RAISE SQLSTATE 'DF999' USING MESSAGE='Revertir usuarios de prueba';
 EXCEPTION WHEN SQLSTATE 'DF999' THEN NULL;
 END;
END
$test$;
