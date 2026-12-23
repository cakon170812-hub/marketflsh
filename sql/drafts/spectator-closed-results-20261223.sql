-- CANDIDATO NO APLICADO: eventos públicos de mano cerrada y bote confirmado de torneo.
-- Conservar permisos existentes; validar con dos sesiones antes de aplicar.

CREATE OR REPLACE FUNCTION public.dfc_points_scoreboard_victory(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  scoreboard jsonb;
  bonus jsonb;
  passes jsonb;
begin
  perform dfc_private.points_register_victory_client(p_table_id,true);
  scoreboard:=dfc_private.points_scoreboard_with_final(p_table_id);
  if scoreboard is not null then
    scoreboard:=scoreboard||coalesce(dfc_private.points_spectator_state(p_table_id),'{}'::jsonb);
  end if;
  if scoreboard is null or auth.uid() is null then return scoreboard; end if;
  if not exists (
    select 1 from jsonb_array_elements(scoreboard->'players') player
    where player->'mine'='true'::jsonb
  ) then
    -- Only the already-authorized public scoreboard's current match.
    -- Reveal only settled hands within the existing result window; never wallets or active hand tiles.
    select jsonb_build_object(
      'id',h.id::text,'settled_at',h.settled_at,'closed',false,
      'points',e.points,'kind',e.event_type,'seat',winner.seat_number,
      'bonus_points',e.bonus_points,'bonus_reason',e.bonus_reason,
      'remaining',coalesce((
        select jsonb_agg(jsonb_build_object('seat',p.seat_number,
          'points',public.rf_domino_tiles_pips_v11(hp.tiles),
          'tiles',coalesce(hp.tiles,'[]'::jsonb)) order by p.seat_number)
        from public.rf_domino_hand_players hp
        join public.dfc_z37_points_participants p on p.match_id=e.match_id and p.user_id=hp.user_id
        where hp.hand_id=h.id
      ),'[]'::jsonb)
    ) into bonus
    from public.dfc_z37_points_events e
    join public.rf_domino_hands h on h.id=e.engine_hand_id and h.table_id=p_table_id and h.status='settled'
    join public.dfc_z37_points_participants winner on winner.match_id=e.match_id and winner.user_id=e.user_id
    where e.match_id=(scoreboard->>'match_id')::uuid
      and h.settled_at between statement_timestamp()-interval '20 seconds' and statement_timestamp()
      and e.event_type in ('domino','capicua','trancazo')
    order by h.id desc limit 1;
    scoreboard:=scoreboard||jsonb_build_object('visual_hand',bonus);
  else
  select jsonb_build_object('bonus_points', coalesce(e.bonus_points,
      case e.event_type when 'capicua' then 30 when 'trancazo' then 0 end),
    'bonus_reason', coalesce(e.bonus_reason,
      case when e.event_type='trancazo' then 'blocked_hand' end))
  into bonus
  from public.dfc_z37_points_events e
  where e.match_id=(scoreboard->>'match_id')::uuid
    and e.engine_hand_id=(scoreboard#>>'{last_hand,id}')::bigint;
  if bonus is not null then
    scoreboard:=jsonb_set(scoreboard,'{last_hand}',scoreboard->'last_hand'||bonus);
  end if;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'id',a.award_id, 'seat',a.seat,'points',a.points,
      'kind',a.kind,'awarded_at',a.awarded_at)
      order by a.awarded_at,a.award_id),'[]'::jsonb)
  into passes
  from (
    select hand_id::text||':'||board_length as award_id,seat,points,'round'::text kind,awarded_at
      from dfc_private.points_round_pass_awards
      where match_id=(scoreboard->>'match_id')::uuid and awarded_at>statement_timestamp()-interval '20 seconds'
    union all
    select hand_id::text||':opening',seat,points,'opening'::text,awarded_at
      from dfc_private.points_opening_pass_awards
      where match_id=(scoreboard->>'match_id')::uuid and awarded_at>statement_timestamp()-interval '20 seconds'
  ) a;
  return scoreboard||jsonb_build_object('round_pass_awards',passes);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.rf_domino_012z8_spectate_state(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cfg jsonb;
  v_seats jsonb;
  v_hand public.rf_domino_hands%ROWTYPE;
  v_handj jsonb;
  v_movej jsonb;
  v_resultj jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión para observar'; END IF;
  IF p_table_id IS NULL OR p_table_id < 1 THEN RAISE EXCEPTION 'Mesa inválida'; END IF;

  SELECT to_jsonb(c) INTO v_cfg
  FROM public.rf_domino_tables t
  JOIN public.rf_domino_configs c ON c.id=t.config_id
  WHERE t.id=p_table_id;
  IF v_cfg IS NULL THEN RAISE EXCEPTION 'Mesa no encontrada'; END IF;

  SELECT * INTO v_hand FROM public.rf_domino_hands
   WHERE table_id=p_table_id AND status IN ('playing','shuffling')
   ORDER BY id DESC LIMIT 1;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'user_id',s.user_id,'seat_no',s.seat_no,'state',s.state,
      'is_ready',s.is_ready,'table_balance',s.table_balance,
      'public_id',p.public_id,
      'name',CASE WHEN bi.user_id IS NOT NULL THEN COALESCE(ba.display_name,'Bot')
             ELSE COALESCE(NULLIF(TRIM(CONCAT_WS(' ',p.first_name,p.last_name)),''),'Jugador') END,
      'avatar_url',CASE WHEN bi.user_id IS NOT NULL THEN COALESCE(NULLIF(ba.avatar_url,''),p.avatar_url)
                     ELSE p.avatar_url END,
      'automated',(bi.user_id IS NOT NULL),
      'tile_count',COALESCE(jsonb_array_length(hp.tiles),0)
    ) ORDER BY s.seat_no),'[]'::jsonb)
  INTO v_seats
  FROM public.rf_domino_seats s
  LEFT JOIN public.rf_profiles p ON p.id=s.user_id
  LEFT JOIN public.rf_domino_bot_instances_v18 bi ON bi.table_id=s.table_id AND bi.user_id=s.user_id
  LEFT JOIN public.rf_domino_bot_agents_v17 ba ON ba.slot=bi.slot
  LEFT JOIN public.rf_domino_hand_players hp ON hp.hand_id=v_hand.id AND hp.user_id=s.user_id
  WHERE s.table_id=p_table_id AND s.state IN ('active','leave_after_hand');

  IF v_hand.id IS NOT NULL THEN
    v_handj := jsonb_build_object(
     'id',v_hand.id,'status',v_hand.status,'board',COALESCE(v_hand.board,'[]'::jsonb),
     'open_left',v_hand.open_left,'open_right',v_hand.open_right,
     'turn_user_id',v_hand.turn_user_id,'turn_deadline',v_hand.turn_deadline,
     'play_starts_at',v_hand.play_starts_at,'pot',v_hand.pot,'commission',v_hand.commission,
     'player_count',(SELECT COUNT(*) FROM public.rf_domino_hand_players WHERE hand_id=v_hand.id),
     'my_tiles','[]'::jsonb,'me_in_hand',false);

    SELECT jsonb_build_object('id',mv.id,'user_id',mv.user_id,
       'action',mv.action,'tile',mv.tile,'amount',mv.amount,'side',mv.side,
       'created_at',mv.created_at)
     INTO v_movej FROM public.rf_domino_moves mv
     WHERE mv.hand_id=v_hand.id ORDER BY mv.id DESC LIMIT 1;
  ELSE
    v_handj:=NULL;
    SELECT jsonb_build_object('id',mv.id,'user_id',mv.user_id,
       'action',mv.action,'tile',mv.tile,'amount',mv.amount,'side',mv.side,
       'created_at',mv.created_at)
      INTO v_movej FROM public.rf_domino_moves mv
      JOIN public.rf_domino_hands h ON h.id=mv.hand_id
      WHERE h.table_id=p_table_id ORDER BY mv.id DESC LIMIT 1;
  END IF;

  SELECT jsonb_build_object(
    'id',h.id,'winner_user_id',h.winner_user_id,'winner_reason',h.winner_reason,
    'pot',h.pot,'commission',h.commission,
    'player_count',(SELECT COUNT(*) FROM public.rf_domino_hand_players WHERE hand_id=h.id),
    'tournament_hand_award',(SELECT f.amount*cardinality(f.players) FROM dfc_private.tournament_hand_fees f WHERE f.hand_id=h.id AND f.settled_at IS NOT NULL AND f.winner_id=h.winner_user_id),
    'settled_at',h.settled_at)
   INTO v_resultj FROM public.rf_domino_hands h
   WHERE h.table_id=p_table_id AND h.status='settled'
     AND h.settled_at IS NOT NULL ORDER BY h.id DESC LIMIT 1;

  RETURN jsonb_build_object('ok',true,'me',v_uid,'config',v_cfg,'tournament_display',case when (v_cfg->>'id')::bigint=30000 then dfc_private.table_gems_045(p_table_id,coalesce(v_hand.id,(v_resultj->>'id')::bigint)) end,
    'tournament_public',case when (v_cfg->>'id')::bigint=30000 then (select jsonb_build_object(
      'id',event.id,'name',event.name,'table_no',tt.table_no,
      'is_tiebreak',exists(select 1 from dfc_private.tournament_finals tf where tf.tournament_id=event.id and tf.hand_id=v_hand.id),
      'confirmed_hand_pot',(select jsonb_build_object('hand_id',f.hand_id,'fee',f.amount,'charged_count',cardinality(f.players),'amount',f.amount*cardinality(f.players),'hands_per_level',event.hand_fee_every,'settled_hands_before',0,'viewer_charged',false) from dfc_private.tournament_hand_fees f where f.hand_id=v_hand.id and f.tournament_id=event.id and f.settled_at is null))
      from public.dfc_z39_tournament_tables tt join public.dfc_z37_tournaments event on event.id=tt.tournament_id where tt.engine_table_id=p_table_id) end,
    'seats',COALESCE(v_seats,'[]'::jsonb),
    'hand',v_handj,'last_move',v_movej,'last_result',v_resultj);
END
$function$
;

CREATE OR REPLACE FUNCTION public.rf_domino_get_state_v160(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_hand public.rf_domino_hands;
  v_mytiles jsonb:='[]'::jsonb;
  v_cfg jsonb;
  v_seats jsonb;
  v_handj jsonb;
  v_lastj jsonb;
  v_movej jsonb;
  v_final_result jsonb;
begin
  select jsonb_build_object('state',event.state,'place',p.final_position,'amount_fc',prize.fc_amount,'amount_diamonds',prize.diamond_amount)
    into v_final_result
  from public.dfc_z39_tournament_tables t
  join public.dfc_z37_tournaments event on event.id=t.tournament_id
  join public.dfc_z37_tournament_players p on p.tournament_id=event.id and p.user_id=v_uid
  left join public.dfc_z37_tournament_prizes prize on prize.tournament_id=event.id and prize.user_id=v_uid
  where t.engine_table_id=p_table_id and event.state in ('settlement_pending','settled')
    and p.seat_table_id=t.id and p.final_position is not null and p.status<>'eliminated';
  if v_final_result is not null then
    return jsonb_build_object('me',v_uid,'seats','[]'::jsonb,'tournament_result',v_final_result);
  end if;
  if exists (
    select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where t.engine_table_id=p_table_id and p.user_id=v_uid and p.status='eliminated'
  ) then
    return jsonb_build_object('me',v_uid,'seats','[]'::jsonb,'tournament_eliminated',true,
      'tournament_elimination_detail',(
        select jsonb_strip_nulls(jsonb_build_object('reason',ev.metadata->'reason',
          'balance',ev.metadata->'balance','required_diamonds',ev.metadata->'required_diamonds',
          'next_hand_fee',ev.metadata->'next_hand_fee','occurred_at',ev.created_at))
        from public.dfc_z39_tournament_tables t
        join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
        join public.dfc_z37_financial_events ev on ev.tournament_id=t.tournament_id and ev.user_id=p.user_id
        where t.engine_table_id=p_table_id and p.user_id=v_uid and p.status='eliminated' and ev.event_type='diamond_elimination'
        order by ev.created_at desc limit 1));
  end if;
  if not exists(
    select 1
    from public.rf_domino_seats ds
    where ds.table_id=p_table_id
      and ds.user_id=v_uid
      and ds.state='active'
  ) and not public.rf_is_leader(v_uid) then
    raise exception 'No perteneces a esta mesa';
  end if;

  select row_to_json(dc)::jsonb
  into v_cfg
  from public.rf_domino_tables dt
  join public.rf_domino_configs dc on dc.id=dt.config_id
  where dt.id=p_table_id;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'user_id',ds.user_id,
        'seat_no',ds.seat_no,
        'table_balance',ds.table_balance,
        'state',ds.state,
        'is_ready',ds.is_ready,
        'auto_mode',case when ds.user_id=v_uid then exists (
          select 1 from public.dfc_z11_seat_control a
          where a.user_id=ds.user_id and a.table_id=ds.table_id and a.auto_mode
        ) end,
        'public_id',rp.public_id,
        'name',trim(rp.first_name||' '||rp.last_name),
        'avatar_url',rp.avatar_url,
        'tile_count',coalesce((
          select jsonb_array_length(dhp.tiles)
          from public.rf_domino_hands dhh
          join public.rf_domino_hand_players dhp
            on dhp.hand_id=dhh.id
          where dhh.table_id=p_table_id
            and dhh.status in ('shuffling','playing')
            and dhp.user_id=ds.user_id
          order by dhh.id desc
          limit 1
        ),0)
      )
      order by ds.seat_no
    ),
    '[]'::jsonb
  )
  into v_seats
  from public.rf_domino_seats ds
  join public.rf_profiles rp on rp.id=ds.user_id
  where ds.table_id=p_table_id
    and ds.state='active';

  select dh.*
  into v_hand
  from public.rf_domino_hands dh
  where dh.table_id=p_table_id
    and dh.status in ('shuffling','playing')
  order by dh.id desc
  limit 1;

  if found then
    select dhp.tiles
    into v_mytiles
    from public.rf_domino_hand_players dhp
    where dhp.hand_id=v_hand.id
      and dhp.user_id=v_uid;

    v_handj:=jsonb_build_object(
      'id',v_hand.id,
      'status',v_hand.status,
      'board',v_hand.board,
      'open_left',v_hand.open_left,
      'open_right',v_hand.open_right,
      'turn_user_id',v_hand.turn_user_id,
      'last_play_user_id',v_hand.last_play_user_id,
      'turn_deadline',v_hand.turn_deadline,
      'play_starts_at',v_hand.play_starts_at,
      'pot',v_hand.pot,
      'commission',v_hand.commission,
      'player_count',(
        select count(*)
        from public.rf_domino_hand_players hp
        where hp.hand_id=v_hand.id
      ),
      'me_in_hand',exists(
        select 1
        from public.rf_domino_hand_players hp
        where hp.hand_id=v_hand.id
          and hp.user_id=v_uid
      ),
      'my_tiles',coalesce(v_mytiles,'[]'::jsonb)
    );

    select jsonb_build_object(
      'id',dm.id,
      'user_id',dm.user_id,
      'action',dm.action,
      'tile',dm.tile,
      'amount',dm.amount,
      'recipient_user_id',case when upper(dm.action) in ('PASS','AUTO_PASS') and coalesce(dm.amount,0)>0 then v_hand.last_play_user_id else null end,
      'side',dm.side,
      'created_at',dm.created_at
    )
    into v_movej
    from public.rf_domino_moves dm
    where dm.hand_id=v_hand.id
    order by dm.id desc
    limit 1;
  else
    v_handj:=null;

    select jsonb_build_object(
      'id',dm.id,
      'user_id',dm.user_id,
      'action',dm.action,
      'tile',dm.tile,
      'amount',dm.amount,
      'recipient_user_id',case when upper(dm.action) in ('PASS','AUTO_PASS') and coalesce(dm.amount,0)>0 then dhm.last_play_user_id else null end,
      'side',dm.side,
      'created_at',dm.created_at
    )
    into v_movej
    from public.rf_domino_moves dm
    join public.rf_domino_hands dhm
      on dhm.id=dm.hand_id
    where dhm.table_id=p_table_id
    order by dm.id desc
    limit 1;
  end if;

  select jsonb_build_object(
    'id',dh.id,
    'winner_user_id',dh.winner_user_id,
    'winner_reason',dh.winner_reason,
    'pot',dh.pot,
    'commission',dh.commission,
    'player_count',(
      select count(*)
      from public.rf_domino_hand_players hp
      where hp.hand_id=dh.id
    ),
    'settled_at',dh.settled_at,
    'tournament_hand_award',(select f.amount*cardinality(f.players) from dfc_private.tournament_hand_fees f where f.hand_id=dh.id and f.settled_at is not null and f.winner_id=dh.winner_user_id)
  )
  into v_lastj
  from public.rf_domino_hands dh
  where dh.table_id=p_table_id
    and dh.status='settled'
  order by dh.id desc
  limit 1;

  return jsonb_build_object(
    'points_exit_v1',dfc_private.points_exit_contract_web_candidate(p_table_id,v_hand.id),
    'config',v_cfg,'tournament_display',case when (v_cfg->>'id')::bigint=30000 then dfc_private.table_gems_045(p_table_id,coalesce(v_hand.id,(v_lastj->>'id')::bigint)) end,
    'tournament', (
      select jsonb_build_object('id',event.id,'name',event.name,'table_no',t.table_no,
        'diamonds',p.diamonds_remaining,'rebuy_fc',event.rebuy_fc,'rebuy_diamonds',event.rebuy_diamonds,
        'rebuys_used',p.rebuys_used,'rebuys_left',greatest(0,event.rebuy_max-p.rebuys_used),
        'rebuy_deadline',p.rebuy_deadline,'player_status',p.status,
        'is_tiebreak',exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id and f.hand_id=v_hand.id),
        'current_hand_fee',(select amount from dfc_private.tournament_hand_fees where hand_id=v_hand.id and settled_at is null),
        'confirmed_hand_pot',(select jsonb_build_object(
          'hand_id',f.hand_id,'fee',f.amount,'charged_count',cardinality(f.players),
          'amount',f.amount*cardinality(f.players),'viewer_charged',coalesce(auth.uid()=any(f.players),false),
          'hands_per_level',event.hand_fee_every,
          'settled_hands_before',case when auth.uid()=any(f.players) then (select count(*) from public.rf_domino_hands h
            where h.table_id=p_table_id and h.id<f.hand_id and h.status='settled') end)
          from dfc_private.tournament_hand_fees f
          where f.hand_id=v_hand.id and f.tournament_id=event.id and f.settled_at is null
          and cardinality(f.players) between 2 and 4
          and v_hand.table_id=p_table_id and v_hand.status in ('shuffling','playing')),
        'previous_hand_fee',(select amount from dfc_private.tournament_hand_fees where hand_id=(v_lastj->>'id')::bigint),
        'next_hand_fee',case when not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id)
          then dfc_private.tournament_next_hand_fee(p_table_id) end,
        'can_rebuy',event.state='running' and event.rebuy_diamonds>0 and
          not exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id) and
          (p.status='playing' or (p.status='rebuy_window' and p.rebuy_deadline>now())))
      from public.dfc_z39_tournament_tables t
      join public.dfc_z37_tournaments event on event.id = t.tournament_id
      join public.dfc_z37_tournament_players p on p.tournament_id = t.tournament_id
        and p.seat_table_id = t.id and p.user_id = v_uid
      where t.engine_table_id = p_table_id
    ),
    'seats',v_seats,
    'hand',v_handj,
    'last_move',v_movej,
    'last_result',v_lastj,
    'me',v_uid
  );
end
$function$
;
