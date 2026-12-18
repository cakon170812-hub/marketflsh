CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_entry_catalog()
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select to_jsonb(s) || jsonb_build_object(
    'signup_mode',t.signup_mode,
    'my_signup_currency',p.signup_currency,
    'my_signup_amount',p.signup_amount,
    'my_signup_both_diamonds',p.signup_both_diamonds,
    'my_prize_diamonds',(select award.diamond_amount from public.dfc_z37_tournament_prizes award where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_minutes', t.entry_minutes,
    'archived_at', t.archived_at,
    'max_negative_diamonds', t.max_negative_diamonds,
    'rebuy_max', t.rebuy_max,
    'entry_deadline', t.starts_at + make_interval(mins => t.entry_minutes),
    'entry_closed_at', t.entry_closed_at,
    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_eliminated_at', p.eliminated_at,
    'final_position', p.final_position,
    'my_prize_fc', (select award.fc_amount from public.dfc_z37_tournament_prizes award
      where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_missed', p.signup_cancelled_at is not null and t.state <> 'cancelled',
    'entry_declined', p.signup_cancelled_at is not null and p.signup_cancelled_at < t.starts_at + make_interval(mins => t.entry_minutes) and t.state <> 'cancelled',
    'entry_table_no', seat.table_no,
    'entry_engine_table_id', live.table_id,
    'playing_auto',coalesce(p.status='playing' and p.entry_confirmed_at is not null and live.table_id is not null and exists(select 1 from public.dfc_z11_seat_control a where a.table_id=live.table_id and a.user_id=p.user_id and a.auto_mode),false),
    'entry_other_table', (t.state in ('open','locked') and t.entry_closed_at is null and now()>=t.starts_at and now()<t.starts_at+make_interval(mins=>t.entry_minutes) OR t.state in ('locked','running') and p.entry_confirmed_at is not null)
      and p.status='registered' and p.signup_cancelled_at is null
      and exists (select 1 from public.rf_domino_seats old_seat where old_seat.user_id = p.user_id),
    'prize_pool', dfc_private.tournament_prize_snapshot(t.id),
    'rebuy_prizes', dfc_private.tournament_allocate_prizes(budget.bonus_fc,dfc_private.tournament_payout_effective_z40(t.id,'fc')->'prize_pct'),
    'rebuy_prizes_total_fc', budget.bonus_fc,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join lateral dfc_private.tournament_prize_budget(t.id) budget on true
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z39_tournament_tables seat on seat.tournament_id = p.tournament_id
    and seat.id = p.seat_table_id and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  left join public.rf_domino_seats live on t.state = 'running'
    and live.table_id = seat.engine_table_id and live.user_id = p.user_id and live.state = 'active'
  order by case when t.state in ('open','locked','running','settlement_pending') then 0 when t.state='draft' then 1 else 2 end,
    case when t.state in ('open','locked','running','settlement_pending','draft') then t.starts_at end,
    case when t.state in ('settled','cancelled') then t.starts_at end desc,t.id
$function$
;
create or replace function public.dfc_roster_041(p_event uuid) returns table(player_name text,avatar text,phase text,place bigint)
language sql stable security definer set search_path='' as $$
 select coalesce(nullif(trim(concat_ws(' ',r.first_name,r.last_name)),''),'Jugador'),r.avatar_url::text,
 case when p.final_position=1 then 'Campeón' when p.status='eliminated' then 'Eliminado'
 when p.status='rebuy_window' then 'Recompra' when p.status='playing' and a.auto_mode then 'Automático'
 when p.status='playing' then 'Jugando' when p.entry_confirmed_at is not null then 'Confirmado' else 'Inscrito' end,
 p.final_position::bigint
 from public.dfc_z37_tournaments e join public.dfc_z37_tournament_players p on p.tournament_id=e.id
 left join public.rf_profiles r on r.id=p.user_id
 left join public.dfc_z39_tournament_tables t on t.id=p.seat_table_id and t.tournament_id=e.id
 left join public.dfc_z11_seat_control a on a.user_id=p.user_id and a.table_id=t.engine_table_id
 where auth.uid() is not null and e.id=p_event and p.signup_cancelled_at is null
 and ((e.visible and e.archived_at is null and e.state in ('scheduled','open','locked','running')) or exists(select 1 from public.dfc_z37_tournament_players me where me.tournament_id=e.id and me.user_id=auth.uid() and me.signup_cancelled_at is null))
 order by p.final_position nulls last,p.registered_at,p.user_id
$$;
revoke all on function public.dfc_roster_041(uuid) from public,anon;
grant execute on function public.dfc_roster_041(uuid) to authenticated;