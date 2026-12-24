-- REVIEW ONLY: same championship eligibility and ranking keys as the final engine.
BEGIN;
CREATE FUNCTION dfc_private.copa_live_ranking_candidate(ev uuid)
RETURNS TABLE("position" bigint,player_name text,avatar_url text,diamonds bigint,is_me boolean,points bigint,player_status text,tie_pending boolean,position_final boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); st text; shown boolean;
BEGIN
 SELECT t.state,t.visible INTO st,shown FROM public.dfc_z37_tournaments t WHERE t.id=ev;
 IF uid IS NULL OR st IS NULL OR st NOT IN('running','settlement_pending','settled') OR
 (NOT shown AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=ev AND p.user_id=uid AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL))
 THEN RAISE EXCEPTION 'La clasificación no está disponible' USING errcode='42501'; END IF;
 RETURN QUERY
 WITH roster AS(
 SELECT p.user_id,p.status,p.final_position,coalesce(f.raw_diamonds,p.diamonds_remaining)::bigint gems,
 n.net_points score, f.position frozen_position,
 CASE WHEN p.status='playing' AND p.diamonds_remaining>0 THEN 0 ELSE 1 END eligibility,
 b.first_place pending_place
 FROM public.dfc_z37_tournament_players p
 JOIN dfc_private.tournament_copa_net_candidate(ev) n ON n.user_id=p.user_id
 LEFT JOIN dfc_private.tournament_copa_ranking_player_candidate f ON f.tournament_id=ev AND f.user_id=p.user_id
 LEFT JOIN LATERAL (SELECT min(z.first_place) first_place FROM dfc_private.tournament_copa_rank_band_candidate z
 WHERE z.tournament_id=ev AND NOT z.done AND p.user_id=ANY(z.entrants)) b ON true
 WHERE p.tournament_id=ev AND p.entry_confirmed_at IS NOT NULL AND p.signup_cancelled_at IS NULL
 AND (st<>'running' OR p.status IN('playing','rebuy_window'))
 ), ranked AS(
 SELECT r.*,rank() OVER(ORDER BY eligibility,score DESC,greatest(gems,0) DESC) live_pos,
 count(*) OVER(PARTITION BY eligibility,score,greatest(gems,0)) peers
 FROM roster r
 ), result AS(
 SELECT r.*,CASE WHEN st='running' THEN live_pos ELSE coalesce(final_position,frozen_position,pending_place)::bigint END pos
 FROM ranked r
 )
 SELECT r.pos,coalesce(nullif(trim(concat_ws(' ',p.first_name,p.last_name)),''),'Jugador'),p.avatar_url::text,
 r.gems,r.user_id=uid,r.score,r.status,
 CASE WHEN st='running' THEN r.peers>1 ELSE r.pending_place IS NOT NULL AND r.final_position IS NULL AND r.frozen_position IS NULL END,
 st='settled' OR (st='settlement_pending' AND coalesce(r.final_position,r.frozen_position) IS NOT NULL)
 FROM result r LEFT JOIN public.rf_profiles p ON p.id=r.user_id
 ORDER BY r.pos NULLS LAST,r.user_id;
END $$;
REVOKE ALL ON FUNCTION dfc_private.copa_live_ranking_candidate(uuid) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_leaderboard(p_id uuid)
 RETURNS TABLE("position" bigint, player_name text, avatar_url text, diamonds bigint, is_me boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_state text;
begin
 if exists(select 1 from dfc_private.tournament_copa_cutover_candidate c where c.tournament_id=p_id) then
   return query select r.position,r.player_name,r.avatar_url,r.diamonds,r.is_me from dfc_private.copa_live_ranking_candidate(p_id) r;
   return;
 end if;
 select t.state into v_state from public.dfc_z37_tournaments t
 join public.dfc_z37_tournament_players p on p.tournament_id=t.id and p.user_id=v_user
 where t.id=p_id and t.state in ('running','settlement_pending','settled')
 and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
 and p.status in ('playing','rebuy_window','eliminated','champion');
 if not found or v_user is null then raise exception 'La clasificación está disponible para participantes confirmados' using errcode='42501'; end if;
 return query
 select case when v_state in ('settlement_pending','settled') then p.final_position::bigint
             else row_number() over(order by f.final_position nulls last,coalesce(f.diamonds,p.diamonds_remaining) desc,p.registered_at,p.user_id) end,
    coalesce(nullif(trim(concat_ws(' ',profile.first_name,profile.last_name)),''),'Jugador'),
    profile.avatar_url::text,coalesce(f.diamonds,p.diamonds_remaining)::bigint,p.user_id=v_user
 from public.dfc_z37_tournament_players p
 left join public.rf_profiles profile on profile.id=p.user_id
 left join dfc_private.tournament_finalists f on f.tournament_id=p.tournament_id and f.user_id=p.user_id
 where p.tournament_id=p_id and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
 and ((v_state='running' and p.status in ('playing','rebuy_window')) or (v_state in ('settlement_pending','settled') and p.final_position is not null))
 order by 1;
end
$function$;
CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_ranking_panel(p_id uuid, p_history boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ranking jsonb;
  v_eliminated bigint;
  v_participants bigint;
  v_history jsonb;
begin
  if exists(select 1 from dfc_private.tournament_copa_cutover_candidate c where c.tournament_id=p_id) then
    select coalesce(jsonb_agg(to_jsonb(r)-'ordinality' order by r.ordinality),'[]'::jsonb)
      into v_ranking from dfc_private.copa_live_ranking_candidate(p_id) with ordinality r;
    select count(*) into v_eliminated from public.dfc_z37_tournament_players p
      where p.tournament_id=p_id and p.status='eliminated' and p.entry_confirmed_at is not null and p.signup_cancelled_at is null;
    if p_history then
      select coalesce(jsonb_agg(jsonb_build_object(
        'position',p.final_position,'player_name',coalesce(nullif(trim(concat_ws(' ',profile.first_name,profile.last_name)),''),'Jugador'),
        'public_id',profile.public_id::text,'avatar_url',profile.avatar_url,'points',n.net_points,
        'level',(select e.metadata->'level' from public.dfc_z37_financial_events e where e.tournament_id=p_id and e.user_id=p.user_id and e.event_type='diamond_elimination' order by e.created_at desc,e.id desc limit 1)
      ) order by p.final_position nulls last,p.elimination_order),'[]'::jsonb) into v_history
      from public.dfc_z37_tournament_players p
      join dfc_private.tournament_copa_net_candidate(p_id) n on n.user_id=p.user_id
      left join public.rf_profiles profile on profile.id=p.user_id
      where p.tournament_id=p_id and p.status='eliminated' and p.entry_confirmed_at is not null and p.signup_cancelled_at is null;
    end if;
    return jsonb_build_object('ranking',v_ranking,'eliminated',v_eliminated,'history',v_history,
      'prize_pool',dfc_private.tournament_prize_snapshot(p_id),
      'state',(select t.state from public.dfc_z37_tournaments t where t.id=p_id),'ranking_mode','copa_points',
      'my_final_position',(select p.final_position from public.dfc_z37_tournament_players p where p.tournament_id=p_id and p.user_id=auth.uid()));
  end if;
  -- The existing leaderboard checks that the caller is still in this tournament.
  select coalesce(jsonb_agg(to_jsonb(r) - 'ordinality' order by r.ordinality), '[]'::jsonb)
    into v_ranking
  from public.dfc_z39_tournament_leaderboard(p_id) with ordinality r;

  select count(*) filter (where status = 'eliminated'), count(*)
    into v_eliminated, v_participants
  from public.dfc_z37_tournament_players
  where tournament_id = p_id and entry_confirmed_at is not null and signup_cancelled_at is null
    and status in ('registered','playing','rebuy_window','eliminated','champion');

  if p_history then
    select coalesce(jsonb_agg(jsonb_build_object(
      'position', coalesce(p.final_position::bigint, case when p.elimination_order between 1 and v_participants
        then v_participants - p.elimination_order + 1 end),
      'player_name', coalesce(nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''), 'Jugador'),
      'public_id', profile.public_id::text,
      'level', (select e.metadata->'level' from public.dfc_z37_financial_events e where e.tournament_id=p_id and e.user_id=p.user_id and e.event_type='diamond_elimination' limit 1),
      'avatar_url', profile.avatar_url
    ) order by p.elimination_order nulls last, p.eliminated_at, p.user_id), '[]'::jsonb)
      into v_history
    from public.dfc_z37_tournament_players p
    left join public.rf_profiles profile on profile.id = p.user_id
    where p.tournament_id = p_id and p.status = 'eliminated'
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null;
  end if;

  return jsonb_build_object('ranking', v_ranking, 'eliminated', v_eliminated, 'history', v_history,
    'prize_pool', dfc_private.tournament_prize_snapshot(p_id),
    'state',(select t.state from public.dfc_z37_tournaments t where t.id=p_id),
    'my_final_position',(select p.final_position from public.dfc_z37_tournament_players p where p.tournament_id=p_id and p.user_id=auth.uid()));
end;
$function$;
REVOKE EXECUTE ON FUNCTION public.dfc_z39_tournament_leaderboard(uuid),public.dfc_z39_tournament_ranking_panel(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z39_tournament_leaderboard(uuid),public.dfc_z39_tournament_ranking_panel(uuid,boolean) TO authenticated;
COMMIT;
