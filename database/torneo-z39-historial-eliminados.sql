begin;

create or replace function public.dfc_z39_tournament_ranking_panel(p_id uuid, p_history boolean)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $function$
declare
  v_ranking jsonb;
  v_eliminated bigint;
  v_participants bigint;
  v_history jsonb;
begin
  -- The existing leaderboard checks that the caller is still in this tournament.
  select coalesce(jsonb_agg(to_jsonb(r) - 'ordinality' order by r.ordinality), '[]'::jsonb)
    into v_ranking
  from public.dfc_z39_tournament_leaderboard(p_id) with ordinality r;

  select count(*) filter (where status = 'eliminated'), count(*)
    into v_eliminated, v_participants
  from public.dfc_z37_tournament_players
  where tournament_id = p_id and entry_confirmed_at is not null and signup_cancelled_at is null
    and status in ('playing','rebuy_window','eliminated','champion');

  if p_history then
    select coalesce(jsonb_agg(jsonb_build_object(
      'position', coalesce(p.final_position::bigint, case when p.elimination_order between 1 and v_participants
        then v_participants - p.elimination_order + 1 end),
      'player_name', coalesce(nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''), 'Jugador'),
      'public_id', profile.public_id::text,
      'avatar_url', profile.avatar_url
    ) order by p.elimination_order nulls last, p.eliminated_at, p.user_id), '[]'::jsonb)
      into v_history
    from public.dfc_z37_tournament_players p
    left join public.rf_profiles profile on profile.id = p.user_id
    where p.tournament_id = p_id and p.status = 'eliminated'
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null;
  end if;

  return jsonb_build_object('ranking', v_ranking, 'eliminated', v_eliminated, 'history', v_history);
end;
$function$;

revoke all on function public.dfc_z39_tournament_ranking_panel(uuid,boolean) from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_ranking_panel(uuid,boolean) to authenticated;

commit;
