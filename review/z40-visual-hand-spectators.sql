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
          'points',public.rf_domino_tiles_pips_v11(hp.tiles)) order by p.seat_number)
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
    return scoreboard||jsonb_build_object('visual_hand',bonus);
  end if;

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

  select coalesce(jsonb_agg(jsonb_build_object(
      'id',a.hand_id::text||':'||a.board_length, 'seat',a.seat,'points',a.points)
      order by a.hand_id,a.board_length),'[]'::jsonb)
  into passes
  from dfc_private.points_round_pass_awards a
  where a.match_id=(scoreboard->>'match_id')::uuid
    and a.awarded_at>statement_timestamp()-interval '8 seconds';
  return scoreboard||jsonb_build_object('round_pass_awards',passes);
end;
$function$
;
