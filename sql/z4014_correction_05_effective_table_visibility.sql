-- Corrección 05: visibilidad efectiva de las mesas normales y Pintintín.
CREATE OR REPLACE FUNCTION dfc_private.z4014_public_regular_table(p_table_id bigint)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 WHERE t.id=p_table_id AND c.active AND coalesce(m.is_visible,true)
 AND dfc_private.z407_regular_table(t.id));
$$;
REVOKE ALL ON FUNCTION dfc_private.z4014_public_regular_table(bigint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.rf_domino_012o_table_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_tables jsonb;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'No autenticado'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'table_id',t.id,'config_id',t.config_id,
  'game_mode',CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END,
  'points_target',coalesce(m.points_target,100),
  'points_seats_target',coalesce(m.points_seats_target,4),
  'capicua_bonus',coalesce(m.capicua_bonus,30),
  'pass_round_bonus',coalesce(m.pass_round_bonus,20),
  'theme',CASE WHEN c.mode='paid_pass' THEN 'gold'
    WHEN coalesce(m.game_mode,'normal')='points' THEN 'diamond' ELSE 'classic' END,
  'is_visible',dfc_private.z4014_public_regular_table(t.id),
  'entry_stake',greatest(c.min_entry,coalesce(m.entry_stake,c.hand_stake)),
  'commission_pct',coalesce(m.commission_pct,c.commission_pct),
  'config_min_entry',c.min_entry,'config_hand_stake',c.hand_stake,
  'config_name',c.name,'paid_pass',c.mode='paid_pass') ORDER BY t.config_id,t.id),'[]'::jsonb)
 INTO v_tables FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id;
 RETURN v_tables;
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012x_browse(p_template_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_cfg smallint;v_mode text;v_rows jsonb;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión';END IF;
 SELECT t.config_id,CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END
 INTO v_cfg,v_mode FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 WHERE t.id=p_template_id AND dfc_private.z4014_public_regular_table(t.id);
 IF v_cfg IS NULL THEN RAISE EXCEPTION 'Mesa inexistente';END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.table_id),'[]'::jsonb) INTO v_rows
 FROM (SELECT dt.id AS table_id,dt.table_no,z.empty_since,coalesce(md.points_seats_target,4) AS capacity,
  CASE WHEN EXISTS(SELECT 1 FROM public.rf_domino_hands h
    WHERE h.table_id=dt.id AND h.status IN('playing','shuffling')) THEN 'jugando' ELSE 'esperando' END AS status,
  (SELECT count(*)::integer FROM public.rf_domino_seats s WHERE s.table_id=dt.id AND s.state IN('active','leave_after_hand')) AS players,
  (SELECT coalesce(jsonb_agg(jsonb_build_object('name',coalesce(to_jsonb(p)->>'full_name','Jugador'),
       'public_id',to_jsonb(p)->>'public_id') ORDER BY s.seat_no),'[]'::jsonb)
   FROM public.rf_domino_seats s JOIN public.rf_profiles p ON p.id=s.user_id
   WHERE s.table_id=dt.id AND s.state IN('active','leave_after_hand')) AS roster
  FROM public.rf_domino_tables dt JOIN public.rf_domino_configs c ON c.id=dt.config_id
  LEFT JOIN public.rf_domino_012o_table_modes md ON md.table_id=dt.id
  LEFT JOIN public.rf_domino_012r_created_tables z ON z.table_id=dt.id
  WHERE dt.config_id=v_cfg AND
  (CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(md.game_mode,'normal') END)=v_mode
  AND dfc_private.z4014_public_regular_table(dt.id) AND z.retired_at IS NULL
  ORDER BY dt.id LIMIT 120) t;
 RETURN jsonb_build_object('ok',true,'mode',v_mode,'tables',v_rows);
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012x_route_any(p_template_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid:=auth.uid();v_cfg smallint;v_kind text;
 v_template public.rf_domino_012o_table_modes%rowtype;v_table_id bigint;
 v_no integer;v_recent integer;v_count integer;v_new bigint;
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión';END IF;
 SELECT t.config_id,CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END
 INTO v_cfg,v_kind FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 WHERE t.id=p_template_id AND dfc_private.z4014_public_regular_table(t.id);
 IF v_cfg IS NULL THEN RAISE EXCEPTION 'Modalidad no disponible';END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=v_uid AND s.state IN('active','leave_after_hand'))
 THEN RAISE EXCEPTION 'Ya tienes una mesa; primero termina la partida anterior';END IF;
 PERFORM pg_advisory_xact_lock(1242990000::bigint+v_cfg::bigint);
 IF NOT dfc_private.z4014_public_regular_table(p_template_id) THEN RAISE EXCEPTION 'Modalidad no disponible'; END IF;
 SELECT dt.id INTO v_table_id FROM public.rf_domino_tables dt
 JOIN public.rf_domino_configs c ON c.id=dt.config_id
 LEFT JOIN public.rf_domino_012o_table_modes md ON md.table_id=dt.id
 LEFT JOIN public.rf_domino_012r_created_tables z ON z.table_id=dt.id
 WHERE dt.config_id=v_cfg AND z.retired_at IS NULL AND dfc_private.z4014_public_regular_table(dt.id)
 AND (CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(md.game_mode,'normal') END)=v_kind
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=dt.id AND h.status IN('playing','shuffling'))
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m WHERE m.table_id=dt.id AND m.status='active')
 AND (SELECT count(*) FROM public.rf_domino_seats s WHERE s.table_id=dt.id AND s.state IN('active','leave_after_hand'))
    BETWEEN 1 AND coalesce(md.points_seats_target,4)-1
 ORDER BY dt.id LIMIT 1;
 IF v_table_id IS NOT NULL THEN RETURN jsonb_build_object('ok',true,'table_id',v_table_id,'created',false);END IF;
 -- Si alguien acaba de pedir crear una sala, evitar fabricar duplicados antes de sentarse.
 SELECT dt.id INTO v_table_id FROM public.rf_domino_tables dt
 JOIN public.rf_domino_012r_created_tables z ON z.table_id=dt.id
 LEFT JOIN public.rf_domino_012o_table_modes md ON md.table_id=dt.id
 WHERE dt.config_id=v_cfg AND z.retired_at IS NULL AND z.created_at>now()-interval '25 seconds'
 AND (CASE WHEN v_kind='paid_pass' THEN 'paid_pass' ELSE coalesce(md.game_mode,'normal') END)=v_kind
 AND dfc_private.z4014_public_regular_table(dt.id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=dt.id AND s.state IN('active','leave_after_hand'))
 ORDER BY dt.id DESC LIMIT 1;
 IF v_table_id IS NOT NULL THEN RETURN jsonb_build_object('ok',true,'table_id',v_table_id,'created',false);END IF;
 SELECT count(*) INTO v_recent FROM public.rf_domino_012r_created_tables WHERE user_id=v_uid AND created_at>now()-interval '1 hour';
 IF v_recent>=3 THEN RAISE EXCEPTION 'Máximo de tres mesas nuevas por hora';END IF;
 SELECT count(*) INTO v_count FROM public.rf_domino_tables t
 LEFT JOIN public.rf_domino_012r_created_tables z ON z.table_id=t.id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 WHERE t.config_id=v_cfg AND coalesce(m.is_visible,true) AND z.retired_at IS NULL;
 IF v_count>=120 THEN RAISE EXCEPTION 'Capacidad de salas alcanzada';END IF;
 SELECT * INTO v_template FROM public.rf_domino_012o_table_modes WHERE table_id=p_template_id;
 SELECT coalesce(max(table_no),0)+1 INTO v_no FROM public.rf_domino_tables WHERE config_id=v_cfg;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(v_cfg,v_no) RETURNING id INTO v_new;
 INSERT INTO public.rf_domino_012o_table_modes(table_id,game_mode,points_target,capicua_bonus,
   pass_round_bonus,theme,is_visible,entry_stake,commission_pct,points_seats_target)
 VALUES(v_new,CASE WHEN v_kind='paid_pass' THEN 'normal' ELSE v_kind END,coalesce(v_template.points_target,100),coalesce(v_template.capicua_bonus,30),
 coalesce(v_template.pass_round_bonus,20),CASE v_kind WHEN 'points' THEN 'diamond' WHEN 'paid_pass' THEN 'gold' ELSE 'classic' END,
 true,v_template.entry_stake,v_template.commission_pct,coalesce(v_template.points_seats_target,4));
 INSERT INTO public.rf_domino_012r_created_tables(table_id,user_id,empty_since)
 VALUES(v_new,v_uid,now());
 RETURN jsonb_build_object('ok',true,'table_id',v_new,'created',true);
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_get_lobby_v11()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  outj jsonb;
begin
  if auth.uid() is null then raise exception 'Sesión requerida'; end if;

  select jsonb_build_object(
    'configs',coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',c.id,'name',c.name,'mode',c.mode,'min_entry',c.min_entry,
          'hand_stake',c.hand_stake,'commission_pct',c.commission_pct,
          'pass_fee',c.pass_fee,'min_continue_balance',c.min_continue_balance,
          'turn_seconds',c.turn_seconds,'shuffle_seconds',c.shuffle_seconds,'active',c.active
        ) order by c.id
      )
      from public.rf_domino_configs c where c.active and dfc_private.z405_regular_config(c.id) and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id)
    ),'[]'::jsonb),
    'tables',coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',t.id,'config_id',t.config_id,'table_no',t.table_no,'is_visible',dfc_private.z4014_public_regular_table(t.id),
          'players',(select count(*) from public.rf_domino_seats s where s.table_id=t.id and s.state='active'),
          'hand_status',(
            select h.status from public.rf_domino_hands h
            where h.table_id=t.id and h.status in ('shuffling','playing')
            order by h.id desc limit 1
          ),
          'playing',exists(
            select 1 from public.rf_domino_hands h
            where h.table_id=t.id and h.status in ('shuffling','playing')
          )
        ) order by t.config_id,t.table_no
      )
      from public.rf_domino_tables t
      left join public.rf_domino_012o_table_modes z20_visibility on z20_visibility.table_id=t.id
      where dfc_private.z4014_public_regular_table(t.id) or exists(
        select 1 from public.rf_domino_seats zs where zs.table_id=t.id
        and zs.user_id=auth.uid() and zs.state in ('active','leave_after_hand')
      )
    ),'[]'::jsonb),
    'my_table',(
      select ds.table_id from public.rf_domino_seats ds
      where ds.user_id=auth.uid() and ds.state in ('active','leave_after_hand') limit 1
    ),
    'my_state',(
      select ds.state from public.rf_domino_seats ds
      where ds.user_id=auth.uid() and ds.state in ('active','leave_after_hand') limit 1
    )
  ) into outj;
  return outj;
end
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_spectate_prepare_v110(p_config_id smallint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_id bigint; v_no integer;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_configs
     WHERE id=p_config_id AND active=true) THEN
  RAISE EXCEPTION 'Modalidad de dominó no disponible';
 END IF;
 PERFORM pg_advisory_xact_lock(1242000000::bigint+p_config_id::bigint);
 PERFORM pg_advisory_xact_lock(1242990000::bigint+p_config_id::bigint);
 SELECT t.id INTO v_id FROM public.rf_domino_tables t
 WHERE t.config_id=p_config_id AND dfc_private.z4014_public_regular_table(t.id)
 ORDER BY t.table_no LIMIT 1;
 IF v_id IS NOT NULL THEN RETURN v_id; END IF;
 RAISE EXCEPTION 'No hay mesas habilitadas por administración';
END $function$
;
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
 IF v_seat IS NULL AND NOT v_active AND v_cfg.mode='paid_pass' THEN
  SELECT s.id,s.seat_no INTO v_bot_seat,v_seat
  FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 b ON b.table_id=s.table_id AND b.user_id=s.user_id
  WHERE s.table_id=p_table_id
  ORDER BY s.seat_no DESC LIMIT 1 FOR UPDATE OF s;
  IF FOUND THEN
   PERFORM public.rf_domino_return_seat_v11(v_bot_seat,'Prioridad de asiento para jugador en Pintintín');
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
END $function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_join_v11(p_config_id smallint, p_buyin numeric)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  cfg public.rf_domino_configs;
  v_existing public.rf_domino_seats;
  v_existing_config smallint;
  v_existing_live boolean:=false;
  t_id bigint;
  v_seat_no integer;
  v_existing_players integer:=0;
  v_auto_ready boolean:=false;
  amt numeric(18,3):=round(coalesce(p_buyin,0),3);
  vbal numeric(18,3);
  next_no integer;
begin
  if uid is null then
    raise exception 'Sesión requerida';
  end if;

  perform pg_advisory_xact_lock(1242990000::bigint+p_config_id::bigint);

  select dc.*
  into cfg
  from public.rf_domino_configs dc
  where dc.id=p_config_id
    and dc.active=true and dfc_private.z405_regular_config(dc.id)
    and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=dc.id);

  if not found then
    raise exception 'Mesa no disponible';
  end if;

  select ds.*
  into v_existing
  from public.rf_domino_seats ds
  where ds.user_id=uid
  for update;

  if found then
    select dt.config_id
    into v_existing_config
    from public.rf_domino_tables dt
    where dt.id=v_existing.table_id;

    select exists(
      select 1
      from public.rf_domino_hands dh
      join public.rf_domino_hand_players hp
        on hp.hand_id=dh.id
       and hp.user_id=uid
      where dh.table_id=v_existing.table_id
        and dh.status in ('shuffling','playing')
    )
    into v_existing_live;

    if v_existing_live then
      if v_existing_config<>p_config_id then
        raise exception 'Ya estás participando en una mano de Dominó';
      end if;

      update public.rf_domino_seats
      set state='active',
          is_ready=true,
          last_seen_at=now()
      where id=v_existing.id;

      return v_existing.table_id;
    end if;

    perform public.rf_domino_return_seat_v11(
      v_existing.id,
      'Reentrada limpia a Dominó'
    );
  end if;

  if not exists(select 1 from public.rf_domino_tables t where t.config_id=p_config_id and dfc_private.z4014_public_regular_table(t.id)) then
    raise exception 'No hay mesas habilitadas por administración en esta modalidad';
  end if;

  if amt<cfg.min_entry then
    raise exception 'La entrada mínima es % FC',cfg.min_entry;
  end if;

  perform 1
  from public.rf_profiles rp
  where rp.id=uid
  for update;

  update public.rf_profiles rp
  set balance=rp.balance-amt,
      updated_at=now()
  where rp.id=uid
    and rp.balance>=amt
  returning rp.balance into vbal;

  if vbal is null then
    raise exception 'Saldo Flash Coin insuficiente';
  end if;

  perform public.rf_add_ledger(
    uid,-amt,'DOMINO_ENTRADA_MESA','Entrada a Dominó',uid
  );

  -- Prioriza la mesa del mismo modo con más jugadores y espacio,
  -- incluso si ya existe una mano activa.
  select x.table_id,x.occupied
  into t_id,v_existing_players
  from (
    select
      dt.id as table_id,
      dt.table_no,
      count(ds.id)::integer as occupied,
      count(ds.id) filter(where ds.state='active')::integer as active_count
    from public.rf_domino_tables dt
    left join public.rf_domino_seats ds
      on ds.table_id=dt.id
    where dt.config_id=p_config_id
      and dfc_private.z4014_public_regular_table(dt.id)
    group by dt.id,dt.table_no
  ) x
  where x.occupied<4
  order by x.active_count desc,x.occupied desc,x.table_no asc
  limit 1;

  if t_id is null then
    if exists (select 1 from public.rf_domino_tables dt where dt.config_id=p_config_id)
      and not exists (
       select 1 from public.rf_domino_tables dt
       left join public.rf_domino_012o_table_modes md on md.table_id=dt.id
       where dt.config_id=p_config_id and dfc_private.z4014_public_regular_table(dt.id)
      ) then
       raise exception 'No hay mesas habilitadas por administración en esta modalidad';
    end if;
    select coalesce(max(dt.table_no),0)+1
    into next_no
    from public.rf_domino_tables dt
    where dt.config_id=p_config_id;

    insert into public.rf_domino_tables(config_id,table_no)
    values(p_config_id,next_no)
    returning id into t_id;

    v_existing_players:=0;
  end if;

  select gs.n
  into v_seat_no
  from generate_series(1,4) as gs(n)
  where not exists(
    select 1
    from public.rf_domino_seats ds
    where ds.table_id=t_id
      and ds.seat_no=gs.n
  )
  order by gs.n
  limit 1;

  if v_seat_no is null then
    raise exception 'La mesa está llena';
  end if;

  v_auto_ready:=true;

  insert into public.rf_domino_seats(
    table_id,user_id,seat_no,table_balance,state,joined_at,last_seen_at,is_ready
  )
  values(
    t_id,uid,v_seat_no,amt,'active',now(),now(),v_auto_ready
  );

  -- El primer jugador queda listo y espera. El reparto se inicia únicamente
  -- por rf_domino_try_start_v189 cuando existan al menos 2 confirmados.

  return t_id;
end
$function$
;
NOTIFY pgrst,'reload schema';
