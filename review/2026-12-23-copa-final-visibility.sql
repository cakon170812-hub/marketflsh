-- REVIEW ONLY: free-hand membership and public-board view, not private tiles.
BEGIN;
CREATE FUNCTION dfc_private.copa_free_seat_candidate(tb bigint,uid uuid,active_only boolean)
 RETURNS boolean LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT uid IS NOT NULL AND EXISTS(
 SELECT 1 FROM dfc_private.tournament_copa_rank_hand_candidate r
 JOIN dfc_private.tournament_copa_rank_band_candidate b ON b.id=r.band_id
 JOIN dfc_private.tournament_copa_ranking_run_candidate f ON f.tournament_id=b.tournament_id AND f.phase<>'ready'
 JOIN public.rf_domino_hands h ON h.id=r.hand_id AND h.table_id=tb
 JOIN public.rf_domino_hand_players p ON p.hand_id=h.id AND p.user_id=uid
 WHERE uid=ANY(r.entrants) AND (h.status IN('shuffling','playing') OR (NOT active_only AND h.status='settled'))
 AND h.id=(SELECT max(id) FROM public.rf_domino_hands WHERE table_id=tb)
 );
$$;
CREATE FUNCTION dfc_private.copa_hand_imports_candidate(h bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path='' AS $$
 WITH amounts AS (
 SELECT 'pass:'||move_id AS id,'pass' AS kind,payer,recipient,points FROM dfc_private.tournament_copa_pass_review WHERE hand_id=h
 AND EXISTS(SELECT 1 FROM dfc_private.tournament_copa_hand_rule_candidate WHERE hand_id=h)
 UNION ALL SELECT kind||':'||source_id||':'||user_id,kind,NULL::uuid,user_id,points FROM dfc_private.tournament_copa_awards_candidate WHERE hand_id=h
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'kind',kind,'payer',payer,'recipient',recipient,'points',points) ORDER BY id),'[]'::jsonb) FROM amounts;
$$;
REVOKE ALL ON FUNCTION dfc_private.copa_free_seat_candidate(bigint,uuid,boolean),dfc_private.copa_hand_imports_candidate(bigint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.rf_domino_resume_v11(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid:=auth.uid();
  v_live boolean:=false;
begin
  if uid is not null and dfc_private.copa_free_seat_candidate(p_table_id,uid,true) then
    update public.rf_domino_seats set last_seen_at=clock_timestamp(),state='active'
    where table_id=p_table_id and user_id=uid and state in('active','leave_after_hand');
    if found then return; end if;
  end if;
  -- Active tournament seats are assigned by the server before a hand starts.
  if uid is not null then
    update public.rf_domino_seats s set last_seen_at=clock_timestamp()
    from public.dfc_z39_tournament_tables t join public.dfc_z37_tournaments ev on ev.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=t.tournament_id and p.seat_table_id=t.id
    where s.table_id=p_table_id and s.user_id=uid and s.state='active' and t.engine_table_id=s.table_id
      and ev.state='running' and p.user_id=uid and p.status in ('playing','rebuy_window')
      and p.signup_cancelled_at is null;
    if found then return; end if;
  end if;

 if uid is not null then
  update public.rf_domino_seats s set last_seen_at=clock_timestamp()
  from dfc_private.tournament_free_hand_review fr
  join public.dfc_z37_tournaments ev on ev.id=fr.tournament_id and ev.state='settlement_pending'
  join public.rf_domino_hands h on h.id=fr.hand_id and h.status in ('playing','shuffling')
  join public.rf_domino_hand_players hp on hp.hand_id=h.id and hp.user_id=uid
  where s.table_id=p_table_id and s.user_id=uid and s.state='active'
  and h.table_id=p_table_id and uid=any(fr.entrants);
  if found then return;end if;
 end if;
  select exists(
    select 1
    from public.rf_domino_hands dh
    join public.rf_domino_hand_players hp
      on hp.hand_id=dh.id
     and hp.user_id=uid
    where dh.table_id=p_table_id
      and dh.status in ('shuffling','playing')
  )
  into v_live;

  if not v_live then
    raise exception 'La mano ya terminó y el asiento fue liberado';
  end if;

  update public.rf_domino_seats
  set state='active',
      last_seen_at=now()
  where table_id=p_table_id
    and user_id=uid
    and state='leave_after_hand';

  if not found then
    raise exception 'Ese asiento ya no está disponible';
  end if;
end
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_tournament_tiebreak_view_review(p_tournament uuid, p_watch bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare viewer uuid:=auth.uid(); tie_group int; active_table bigint;
 tables jsonb; board_show jsonb; watched_hand bigint;
begin
 if viewer is null then return null;end if;
 if exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_tournament) then
  if not exists(select 1 from dfc_private.tournament_copa_ranking_run_candidate r
    join public.dfc_z37_tournaments e on e.id=r.tournament_id
    where r.tournament_id=p_tournament and r.phase<>'ready' and
    (e.visible or exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=e.id and p.user_id=viewer and p.entry_confirmed_at is not null and p.signup_cancelled_at is null)))
  then return null; end if;
  with visible as (
    select h.id,h.table_id,h.status,r.entrants
    from dfc_private.tournament_copa_rank_hand_candidate r
    join dfc_private.tournament_copa_rank_band_candidate b on b.id=r.band_id
    join public.rf_domino_hands h on h.id=r.hand_id
    where b.tournament_id=p_tournament and (h.status in('shuffling','playing') or (h.status='settled' and h.settled_at>statement_timestamp()-interval '8 seconds'))
  )
  select coalesce(jsonb_agg(jsonb_build_object('table_id',table_id,'status',status) order by table_id),'[]'::jsonb),
   min(table_id) filter(where viewer=any(entrants) and status in('shuffling','playing')) into tables,active_table from visible;
  select h.id,(select jsonb_agg(jsonb_build_object('a',(tile->>'a')::int,'b',(tile->>'b')::int,'user_id',tile->>'user_id') order by n)
    from jsonb_array_elements(h.board) with ordinality q(tile,n)) into watched_hand,board_show from public.rf_domino_hands h
  where h.table_id=p_watch and exists(select 1 from jsonb_to_recordset(tables) as t(table_id bigint) where t.table_id=h.table_id)
  order by h.id desc limit 1;
  return jsonb_build_object('state',case when active_table is null then 'waiting' else 'playing' end,
   'assigned_table',active_table,'tables',tables,'board',coalesce(board_show,'[]'::jsonb),
   'imports',dfc_private.copa_hand_imports_candidate(watched_hand));
 end if;

 select d.first_place into tie_group from dfc_private.tournament_tie_draw_review d
 join public.dfc_z37_tournaments e on e.id=d.tournament_id and e.state='settlement_pending'
 where d.tournament_id=p_tournament and viewer=any(d.members);
 if not found then return null;end if;
 with visible as (
  select h.id,h.table_id,h.status,r.entrants
  from dfc_private.tournament_free_hand_review r join public.rf_domino_hands h on h.id=r.hand_id
  join dfc_private.tie_band_review b on b.event_id=r.tournament_id and b.first_place=r.place and b.size=r.band_size
  where b.event_id=p_tournament and b.root_place=tie_group and not b.done and h.status in ('shuffling','playing')
 )
 select coalesce(jsonb_agg(jsonb_build_object('table_id',table_id,'status',status) order by table_id),'[]'::jsonb),
  min(table_id) filter(where viewer=any(entrants)) into tables,active_table from visible;
 select (select jsonb_agg(jsonb_build_object('a',(tile->>'a')::int,'b',(tile->>'b')::int,'user_id',tile->>'user_id') order by n)
          from jsonb_array_elements(h.board) with ordinality as q(tile,n))
 into board_show from public.rf_domino_hands h
 where h.table_id=p_watch and h.status in ('shuffling','playing')
  and exists(select 1 from jsonb_to_recordset(tables) as t(table_id bigint) where t.table_id=h.table_id)
 order by h.id desc limit 1;
 return jsonb_build_object('state',case when active_table is null then 'waiting' else 'playing' end,
 'assigned_table',active_table,'tables',tables,'board',coalesce(board_show,'[]'::jsonb));
end;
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
  ) and not dfc_private.copa_free_seat_candidate(p_table_id,v_uid,false) then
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
    'settled_at',dh.settled_at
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
        'is_tiebreak',exists(select 1 from dfc_private.tournament_finals f where f.tournament_id=event.id and f.hand_id=v_hand.id)
          or dfc_private.is_tournament_free_hand_candidate(coalesce(v_hand.id,(v_lastj->>'id')::bigint)),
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
    'copa_imports',dfc_private.copa_hand_imports_candidate(coalesce(v_hand.id,(v_lastj->>'id')::bigint)),
    'last_move',v_movej,
    'last_result',v_lastj,
    'me',v_uid
  );
end
$function$
;
COMMIT;

