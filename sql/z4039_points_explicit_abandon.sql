-- Retain human paid-points seats until an explicit choice at full-match completion.
CREATE OR REPLACE FUNCTION public.rf_domino_settle_v11(p_hand_id bigint, p_winner uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hand public.rf_domino_hands;
  v_cfg public.rf_domino_configs;
  v_win_seat integer;
  v_player_count integer;
  v_prize numeric(18,3);
  v_share numeric(18,3);
  v_rec record;
  v_partner_seat integer;
  v_credit numeric(18,3);
  v_balance_after numeric(18,3);
begin
  IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
    JOIN public.rf_domino_012n_matches m ON m.table_id=h.table_id AND m.status='active'
    WHERE h.id=p_hand_id) THEN
    PERFORM public.rf_domino_012n_settle_points(p_hand_id,p_winner,p_reason);
    RETURN;
  END IF;
  select dh.*
  into v_hand
  from public.rf_domino_hands dh
  where dh.id=p_hand_id
    and dh.status<>'settled'
  for update;

  if not found then
    return;
  end if;

  select dc.*
  into v_cfg
  from public.rf_domino_tables dt
  join public.rf_domino_configs dc on dc.id=dt.config_id
  where dt.id=v_hand.table_id;

  select hp.seat_no
  into v_win_seat
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id
    and hp.user_id=p_winner;

  select count(*)
  into v_player_count
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id;

  v_prize:=round(greatest(v_hand.pot-v_hand.commission,0),3);

  if v_player_count=4 and not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=v_hand.table_id and m.state='playing' and m.scoring_mode='individual') then
    v_partner_seat:=case
      v_win_seat
      when 1 then 3
      when 3 then 1
      when 2 then 4
      else 2
    end;
    v_share:=round(v_prize/2,3);

    for v_rec in
      select hp.user_id,hp.seat_no,hp.left_table
      from public.rf_domino_hand_players hp
      where hp.hand_id=v_hand.id
        and hp.seat_no in (v_win_seat,v_partner_seat)
    loop
      if v_rec.left_table or not exists(
        select 1
        from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id
      ) then
        update public.rf_profiles p
        set balance=p.balance+v_share,
            updated_at=now()
        where p.id=v_rec.user_id
        returning p.balance into v_balance_after;

        perform public.rf_add_ledger(
          v_rec.user_id,
          v_share,
          'DOMINO_PREMIO',
          'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
          auth.uid()
        );
      else
        update public.rf_domino_seats ds
        set table_balance=ds.table_balance+v_share
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id;
      end if;
    end loop;

    -- Redondeo de 0.001, si existiera, queda para el ganador principal.
    if v_share*2<v_prize then
      v_credit:=v_prize-v_share*2;
      if exists(
        select 1 from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id and ds.user_id=p_winner
      ) then
        update public.rf_domino_seats
        set table_balance=table_balance+v_credit
        where table_id=v_hand.table_id and user_id=p_winner;
      else
        update public.rf_profiles
        set balance=balance+v_credit,updated_at=now()
        where id=p_winner;
        perform public.rf_add_ledger(
          p_winner,v_credit,'DOMINO_PREMIO',
          'Ajuste de premio Dominó · Mano '||v_hand.id,auth.uid()
        );
      end if;
    end if;
  else
    if exists(
      select 1
      from public.rf_domino_seats ds
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner
    ) then
      update public.rf_domino_seats ds
      set table_balance=ds.table_balance+v_prize
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner;
    else
      update public.rf_profiles p
      set balance=p.balance+v_prize,
          updated_at=now()
      where p.id=p_winner
      returning p.balance into v_balance_after;

      perform public.rf_add_ledger(
        p_winner,
        v_prize,
        'DOMINO_PREMIO',
        'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
        auth.uid()
      );
    end if;
  end if;

  -- Devuelve el saldo de mesa en custodia a todo jugador que salió,
  -- gane o pierda. El premio se maneja arriba por separado.
  for v_rec in
    select hp.user_id,hp.detached_balance
    from public.rf_domino_hand_players hp
    where hp.hand_id=v_hand.id
      and hp.left_table=true
      and hp.detached_balance<>0
  loop
    perform dfc_private.settle_pass_wallet(v_rec.user_id,v_rec.detached_balance);

    perform public.rf_add_ledger(
      v_rec.user_id,
      v_rec.detached_balance,
      case when v_rec.detached_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,
      'Saldo liquidado al finalizar mano · Mano '||v_hand.id,
      auth.uid()
    );

    update public.rf_domino_hand_players hp
    set detached_balance=0
    where hp.hand_id=v_hand.id
      and hp.user_id=v_rec.user_id;
  end loop;

  update public.rf_domino_hands dh
  set status='settled',
      winner_user_id=p_winner,
      winner_reason=p_reason,
      settled_at=now(),
      turn_user_id=null,
      turn_deadline=null
  where dh.id=v_hand.id;

  insert into public.rf_domino_moves(hand_id,user_id,action,amount)
  values(v_hand.id,p_winner,'WIN',v_prize);

  -- Atrás/Dejar la mano conserva su semántica anterior:
  -- sale al lobby y devuelve saldo al finalizar la mano.
  for v_rec in
    select ds.id
    from public.rf_domino_seats ds
    where ds.table_id=v_hand.table_id
      and (ds.state='leave_after_hand' or (
        ds.table_balance<0 and not exists(
          select 1 from public.dfc_z37_points_matches m
          where m.engine_table_id=v_hand.table_id and m.state in ('playing','settled')
            and exists(select 1 from public.dfc_z37_points_participants p
              where p.match_id=m.id and p.user_id=ds.user_id)
        )
      ))
  loop
    perform public.rf_domino_return_seat_v11(
      v_rec.id,
      'Salida después de mano de dominó'
    );
  end loop;
end
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_replay_can_rotate(m dfc_z37_points_matches)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT dfc_private.points_replay_ready(m) OR CASE
    WHEN EXISTS (SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=m.id) THEN NOT EXISTS (
      SELECT 1
      FROM dfc_private.points_final_players f
      JOIN public.dfc_z37_points_participants p ON p.match_id=f.match_id AND p.user_id=f.user_id
      JOIN public.rf_domino_seats s ON s.table_id=m.engine_table_id AND s.user_id=p.user_id AND s.state='active'
      WHERE f.match_id=m.id AND NOT f.auto_mode AND p.replay_confirmed_at IS NULL
        AND NOT EXISTS (SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p.user_id)
        AND (m.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200' OR coalesce(f.continued_at,f.legacy_until) IS NULL
             OR coalesce(f.continued_at,f.legacy_until)+interval '10 seconds'>clock_timestamp()
             OR dfc_private.points_replay_funding_required(m,p.user_id))
    )
    ELSE dfc_private.points_replay_opens(m)+interval '10 seconds'<=clock_timestamp()
      AND NOT dfc_private.points_replay_funding_required(m)
  END
$function$;

CREATE OR REPLACE FUNCTION public.dfc_points_replay_choice_with_balance(p_match_id uuid, p_choice text, p_terms jsonb, p_add_fc numeric DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 uid uuid:=auth.uid();
 game public.dfc_z37_points_matches%rowtype;
 cfg public.dfc_z37_points_configs%rowtype;
 seat public.rf_domino_seats%rowtype;
 current_terms jsonb;
 minimum numeric;
 missing numeric;
 funding_required boolean;
 wallet numeric;
 entry numeric;
 total numeric;
 shortage_details text;
BEGIN
 IF uid IS NULL OR p_choice NOT IN ('check','confirm','exit','timeout') THEN
   RAISE EXCEPTION 'Selección de revancha inválida';
 END IF;
 IF p_choice='confirm' AND (p_add_fc IS NULL OR p_add_fc<0 OR p_add_fc>10000
                            OR round(p_add_fc,3)<>p_add_fc) THEN
   RAISE EXCEPTION 'Importe de recarga inválido';
 END IF;
 SELECT * INTO game FROM public.dfc_z37_points_matches WHERE id=p_match_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Partida no disponible'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(game.config_id::text,37));
 SELECT * INTO STRICT game FROM public.dfc_z37_points_matches WHERE id=p_match_id FOR UPDATE;
 IF game.state<>'settled' OR NOT EXISTS(
    SELECT 1 FROM public.dfc_z37_points_participants WHERE match_id=game.id AND user_id=uid
 ) THEN RAISE EXCEPTION 'La revancha no está disponible'; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_participants
           WHERE match_id=game.id AND user_id=uid AND replay_confirmed_at IS NOT NULL) THEN
   RETURN jsonb_build_object('state','confirmed');
 END IF;
 -- Lock profile before seat, consistent with the first-join and cash-transfer flows.
 SELECT balance INTO wallet FROM public.rf_profiles WHERE id=uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Perfil sin cartera de FlashCoin'; END IF;
 SELECT * INTO seat FROM public.rf_domino_seats
 WHERE table_id=coalesce(game.engine_table_id,CASE WHEN p_choice='exit' THEN (
      SELECT f.table_id FROM dfc_private.points_final_players f
      WHERE f.match_id=game.id AND f.user_id=uid
    ) END) AND user_id=uid
   AND (state='active' OR p_choice='exit') FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','left'); END IF;
 funding_required:=dfc_private.points_replay_funding_required(game,uid);
 IF p_choice='timeout' AND game.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200'
   AND EXISTS(SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=game.id AND f.user_id=uid AND NOT f.auto_mode) THEN
   RETURN jsonb_build_object('state','pending');
 END IF;
 IF p_choice='exit' OR (p_choice='timeout' AND NOT funding_required
      AND clock_timestamp()>=(dfc_private.points_replay_opens_for(game,uid)+interval '10 seconds')) THEN
   PERFORM public.rf_domino_return_seat_v11(seat.id,'Salida de la revancha Por puntos');
   IF EXISTS (SELECT 1 FROM public.rf_domino_seats WHERE id=seat.id) THEN
     RETURN jsonb_build_object('state','pending');
   END IF;
   RETURN jsonb_build_object('state','left');
 END IF;
 IF p_choice='confirm' AND dfc_private.points_replay_opens_for(game,uid) IS NULL THEN
   RAISE EXCEPTION 'Toca Continuar para abrir la revancha';
 END IF;
 IF p_choice='timeout' THEN RETURN jsonb_build_object('state','pending'); END IF;
 SELECT * INTO STRICT cfg FROM public.dfc_z37_points_configs WHERE id=game.config_id FOR SHARE;
 current_terms:=dfc_private.points_replay_terms(game,cfg);
 IF NOT cfg.enabled OR (current_terms->>'players')::integer<>coalesce(game.flexible_capacity,game.players) THEN
   IF p_choice='confirm' THEN RAISE EXCEPTION 'La revancha está cerrada. Regresa a Mesas por puntos.'; END IF;
   RETURN jsonb_build_object('state','pending');
 END IF;
 IF current_terms IS DISTINCT FROM p_terms THEN
   IF p_choice='confirm' THEN
     RAISE EXCEPTION USING errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
   END IF;
   RETURN jsonb_build_object('state','pending');
 END IF;
 minimum:=cfg.min_pass_balance_fc;
 missing:=greatest(0,minimum-coalesce(seat.table_balance,0));
 entry:=coalesce((current_terms->>'entry_fc')::numeric,0);
 total:=entry+coalesce(p_add_fc,0);
 IF p_choice='check' THEN
   RETURN jsonb_build_object('state','pending','table_balance',seat.table_balance,
                             'minimum_fc',minimum,'missing_fc',missing,'entry_fc',entry,
                             'wallet_fc',wallet);
 END IF;
 IF p_add_fc<missing THEN
   RETURN jsonb_build_object('state','topup_required','table_balance',seat.table_balance,
                             'minimum_fc',minimum,'missing_fc',missing,'entry_fc',entry);
 END IF;
 BEGIN
  PERFORM dfc_private.points_require_entry_funds(uid,total,(current_terms->>'entry_diamonds')::numeric);
 EXCEPTION WHEN SQLSTATE 'DF004' THEN
  GET STACKED DIAGNOSTICS shortage_details=PG_EXCEPTION_DETAIL;
  RETURN jsonb_build_object('state','insufficient','wallet_fc',wallet,
    'required_fc',total,'entry_fc',entry,'added_fc',p_add_fc,'message',SQLERRM)||shortage_details::jsonb;
 END;
 IF p_add_fc>0 THEN
   UPDATE public.rf_profiles SET balance=balance-p_add_fc,updated_at=now()
   WHERE id=uid AND balance >=entry+p_add_fc;
   IF NOT FOUND THEN RAISE EXCEPTION 'Saldo FlashCoin insuficiente'; END IF;
   UPDATE public.rf_domino_seats SET table_balance=table_balance+p_add_fc WHERE id=seat.id;
   PERFORM public.rf_add_ledger(uid,-p_add_fc,'DOMINO_PUNTOS_RECARGA_REvancha',
                                'Revancha '||game.id,uid);
 END IF;
 PERFORM dfc_private.confirm_points_replay_at_terms(game.id,p_terms,funding_required);
 PERFORM dfc_private.start_confirmed_points_replay(game.id);
 RETURN jsonb_build_object('state','confirmed','added_fc',p_add_fc,
            'table_balance',seat.table_balance+p_add_fc,'entry_fc',entry);
END
$function$;

CREATE OR REPLACE FUNCTION dfc_private.confirm_points_replay_at_terms(p_match_id uuid, p_terms jsonb, p_funding_required boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare g public.dfc_z37_points_matches%rowtype; n uuid; quoted_terms jsonb; cfg public.dfc_z37_points_configs%rowtype; s public.rf_domino_seats%rowtype; uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Inicia sesión para continuar'; end if;
 select * into g from public.dfc_z37_points_matches where id=p_match_id;
 if not found then raise exception 'Partida no disponible'; end if;
 perform pg_advisory_xact_lock(hashtextextended(g.config_id::text,37));
 select * into strict g from public.dfc_z37_points_matches where id=p_match_id for update;
 if exists(select 1 from public.dfc_z37_points_participants where match_id=g.id and user_id=uid and replay_confirmed_at is not null) then return true; end if;
 if g.state<>'settled' or (not g.replay_v2 and g.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200') or g.engine_table_id is null or g.settled_at is null or dfc_private.points_replay_opens_for(g,uid) is null or clock_timestamp()<dfc_private.points_replay_opens_for(g,uid)
 or (not p_funding_required and clock_timestamp()>=(dfc_private.points_replay_opens_for(g,uid)+interval '10 seconds') and not (
   g.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200' AND EXISTS(SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=g.id AND f.user_id=uid AND NOT f.auto_mode)
 )) or not exists(select 1 from public.dfc_z37_points_configs where id=g.config_id and enabled)
 then raise exception 'La confirmación no está disponible'; end if;
 select * into s from public.rf_domino_seats where table_id=g.engine_table_id and user_id=uid and state='active' for update;
 if not found then raise exception 'Ya no tienes asiento en esta partida'; end if;
 select * into strict cfg from public.dfc_z37_points_configs where id=g.config_id and enabled for share;
 quoted_terms:=dfc_private.points_replay_terms(g,cfg);
 if (quoted_terms->>'players')::int<>coalesce(g.flexible_capacity,g.players) then
  raise exception 'Cambió el cupo de la mesa. Elige la nueva modalidad en Mesas por puntos.';
 end if;
 if quoted_terms is distinct from p_terms then
  raise exception using errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
 end if;
 if s.table_balance<cfg.min_pass_balance_fc then raise exception 'Saldo de mesa insuficiente para la revancha. Recarga primero el importe faltante.'; end if;
 if g.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' then
  update public.dfc_z37_points_participants set replay_confirmed_at=clock_timestamp()
  where match_id=g.id and user_id=uid;
  if not found then raise exception 'Ya no tienes asiento en esta partida'; end if;
  return true;
 end if;
 select id into n from public.dfc_z37_points_matches where replay_from=g.id;
 if n is null then
  insert into public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,replay_from,pass_fee_fc)
  values(g.config_id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,g.id,cfg.pass_fee_fc) returning id into n;
 end if;
 insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) values(n,uid,s.seat_no,1,true);
 update public.dfc_z37_points_participants set replay_confirmed_at=clock_timestamp() where match_id=g.id and user_id=uid;
 return true;
end $function$;

CREATE OR REPLACE FUNCTION public.rf_domino_012p_autostand_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_needed numeric(18,3);v_points boolean;v_cfg public.rf_domino_configs%rowtype;
BEGIN
 IF NEW.status<>'settled' OR OLD.status='settled' THEN RETURN NEW; END IF;
 -- Z37 points boards need not have a legacy table-mode row; end-of-match
 -- decisions and funding belong to the points replay flow, not classic autostand.
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m
           WHERE m.engine_table_id=NEW.table_id AND m.state IN ('playing','settled')) THEN RETURN NEW; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m
           WHERE m.table_id=NEW.table_id AND m.status='active') THEN RETURN NEW; END IF;
 SELECT c.* INTO v_cfg FROM public.rf_domino_tables t JOIN public.rf_domino_configs c
 ON c.id=t.config_id WHERE t.id=NEW.table_id;
 SELECT coalesce(m.game_mode='points',false),greatest(v_cfg.min_entry,coalesce(m.entry_stake,v_cfg.hand_stake))
 INTO v_points,v_needed FROM public.rf_domino_012o_table_modes m WHERE m.table_id=NEW.table_id;
 IF coalesce(v_points,false) THEN
   -- Final de una partida por puntos: lo maneja el trigger sobre matches.
   RETURN NEW;
 END IF;
 v_needed:=greatest(v_cfg.min_continue_balance,v_cfg.hand_stake);
 UPDATE public.rf_domino_seats s SET state='leave_after_hand',is_ready=false
 WHERE s.table_id=NEW.table_id AND s.state='active' AND s.table_balance<v_needed;
 RETURN NEW;
END $function$;