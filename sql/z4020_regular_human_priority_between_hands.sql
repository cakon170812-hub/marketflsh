-- Z40.20: extend existing idle bot replacement to Por gane.
-- A full human table and a hand already in progress are unchanged.
-- Existing balance validation, locking, and single accounting transaction retained.
CREATE OR REPLACE FUNCTION public.rf_domino_spectator_join_v110(p_table_id bigint, p_buyin numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 v_uid uuid:=auth.uid(); v_cfg_id smallint; v_cfg public.rf_domino_configs;
 v_amount numeric(18,3); v_balance numeric(18,3); v_seat integer;
 v_existing bigint; v_active boolean; v_bot_seat uuid;
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Inicia sesión para sentarte'; END IF;
 IF p_table_id IS NULL OR p_table_id<=0 THEN
  RAISE EXCEPTION 'ID de mesa inválido';
 END IF;
 SELECT t.config_id INTO v_cfg_id FROM public.rf_domino_tables t
 WHERE t.id=p_table_id;
 IF v_cfg_id IS NULL THEN RAISE EXCEPTION 'La mesa ya no existe'; END IF;
 -- Mismo candado de modalidad usado por rf_domino_join_v11.
 PERFORM pg_advisory_xact_lock(1242000000::bigint+v_cfg_id::bigint);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+v_cfg_id::bigint);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 PERFORM 1 FROM public.rf_domino_tables WHERE id=p_table_id FOR UPDATE;
 SELECT * INTO v_cfg FROM public.rf_domino_configs
 WHERE id=v_cfg_id AND active=true;
 IF v_cfg.id IS NULL THEN RAISE EXCEPTION 'Esta modalidad no está disponible'; END IF;
 -- Serializar intentos repetidos del mismo usuario.
 SELECT rp.balance INTO v_balance FROM public.rf_profiles rp
 WHERE rp.id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró tu perfil'; END IF;
 SELECT s.table_id INTO v_existing FROM public.rf_domino_seats s
 WHERE s.user_id=v_uid FOR UPDATE;
 IF FOUND THEN
  IF v_existing=p_table_id THEN
   RETURN jsonb_build_object('ok',true,'status','already_seated',
          'table_id',p_table_id);
  END IF;
  RAISE EXCEPTION 'Ya tienes un asiento en otra mesa';
 END IF;
 IF NOT dfc_private.z4014_public_regular_table(p_table_id) THEN RAISE EXCEPTION 'Esta mesa no está habilitada'; END IF;
 v_amount:=round(coalesce(p_buyin,0),3);
 IF v_amount<v_cfg.min_entry OR v_amount<=0 THEN
  RAISE EXCEPTION 'La entrada mínima para esta mesa es % FC',v_cfg.min_entry;
 END IF;
 IF v_balance<v_amount THEN
  RETURN jsonb_build_object('ok',false,'status','insufficient_balance',
         'message','Saldo Flash Coin insuficiente');
 END IF;
 -- Entre manos, liberar bot sobrante ANTES de ofrecer asiento humano.
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands h
   WHERE h.table_id=p_table_id AND h.status IN ('playing','shuffling')) INTO v_active;
 IF NOT v_active THEN PERFORM public.rf_domino_bot_reconcile_idle_v199(p_table_id); END IF;
 SELECT n INTO v_seat FROM generate_series(1,4) AS n
 WHERE NOT EXISTS (SELECT 1 FROM public.rf_domino_seats s
                   WHERE s.table_id=p_table_id AND s.seat_no=n)
 ORDER BY n LIMIT 1;
 IF v_seat IS NULL AND NOT v_active AND v_cfg.mode IN ('normal','paid_pass') THEN
  SELECT s.id,s.seat_no INTO v_bot_seat,v_seat
  FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 b ON b.table_id=s.table_id AND b.user_id=s.user_id
  WHERE s.table_id=p_table_id
  ORDER BY s.seat_no DESC LIMIT 1 FOR UPDATE OF s;
  IF FOUND THEN
   PERFORM public.rf_domino_return_seat_v11(v_bot_seat,'Prioridad de asiento humano entre manos');
   PERFORM public.rf_domino_bot_sweep_v18();
  END IF;
 END IF;
 IF v_seat IS NULL THEN
  RETURN jsonb_build_object('ok',false,'status','waiting',
     'message','La mesa está llena. Sigue observando y confirma cuando termine la mano; no se descontó saldo.');
 END IF;
 UPDATE public.rf_profiles
 SET balance=balance-v_amount,updated_at=now()
 WHERE id=v_uid AND balance>=v_amount
 RETURNING balance INTO v_balance;
 IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente. Actualiza tu saldo'; END IF;
 PERFORM public.rf_add_ledger(v_uid,-v_amount,'DOMINO_ENTRADA_MESA',
  'Entrada a la mesa de Dominó como espectador',v_uid);
 INSERT INTO public.rf_domino_seats(
  table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at
 ) VALUES(p_table_id,v_uid,v_seat,v_amount,'active',true,clock_timestamp());
 -- No entrometer al nuevo jugador en una mano repartida: entra en la siguiente.
 IF NOT v_active THEN PERFORM public.rf_domino_maybe_start_hand_v11(p_table_id); END IF;
 RETURN jsonb_build_object('ok',true,'status','joined',
  'table_id',p_table_id,'seat_no',v_seat,'balance_remaining',v_balance);
END $function$;
