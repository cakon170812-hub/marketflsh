begin;

create function public.dfc_z39_tournament_leaderboard(p_id uuid)
returns table (
  "position" bigint,
  player_name text,
  avatar_url text,
  diamonds bigint,
  is_me boolean
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  player uuid := auth.uid();
begin
  if player is null or not exists (
    select 1
    from public.dfc_z37_tournaments t
    join public.dfc_z37_tournament_players p on p.tournament_id = t.id
    where t.id = p_id and t.state = 'running' and p.user_id = player
      and p.checked_in_at is not null and p.refunded_at is null
      and p.status in ('playing', 'rebuy_window')
  ) then
    raise exception 'La clasificación está disponible para los jugadores del torneo activo'
      using errcode = '42501';
  end if;

  return query
  select rank() over (order by p.diamonds_remaining desc),
         coalesce(nullif(trim(concat_ws(' ', profile.first_name, profile.last_name)), ''), 'Jugador'),
         profile.avatar_url, p.diamonds_remaining, p.user_id = player
  from public.dfc_z37_tournament_players p
  left join public.rf_profiles profile on profile.id = p.user_id
  where p.tournament_id = p_id and p.checked_in_at is not null and p.refunded_at is null
    and p.status in ('playing', 'rebuy_window')
  order by p.diamonds_remaining desc, p.registered_at, p.user_id;
end;
$$;

revoke all on function public.dfc_z39_tournament_leaderboard(uuid) from public, anon, authenticated;
grant execute on function public.dfc_z39_tournament_leaderboard(uuid) to authenticated;

commit;
