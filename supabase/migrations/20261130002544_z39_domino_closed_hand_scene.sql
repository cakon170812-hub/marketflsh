-- Read the exact settled board and final move for the shared closing preview.
create function public.dfc_domino_closed_hand_scene(p_table_id bigint, p_hand_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'hand_id', h.id::text,
    'board', h.board,
    'move', case when h.winner_reason in ('ULTIMA_FICHA', 'CAPICUA')
      then jsonb_build_object('tile', m.tile, 'side', m.side) end,
    'rows', public.dfc_domino_closed_hand_tiles(p_table_id, p_hand_id)
  )
  from public.rf_domino_hands h
  join public.rf_domino_tables t on t.id = h.table_id
  join public.rf_domino_configs c on c.id = t.config_id
  left join lateral (
    select dm.tile, dm.side
    from public.rf_domino_moves dm
    where dm.hand_id = h.id and dm.action in ('PLAY', 'AUTO_PLAY')
    order by dm.id desc limit 1
  ) m on h.winner_reason in ('ULTIMA_FICHA', 'CAPICUA')
  where auth.uid() is not null
    and h.id = p_hand_id and h.table_id = p_table_id
    and h.status = 'settled'
    and h.winner_reason in ('ULTIMA_FICHA', 'CAPICUA', 'TRANQUE_MENOS_PUNTOS')
    and h.settled_at between statement_timestamp() - interval '35 seconds' and statement_timestamp()
    and (c.active or exists (
      select 1 from public.rf_domino_hand_players hp
      where hp.hand_id = h.id and hp.user_id = auth.uid()
    ));
$$;

revoke all on function public.dfc_domino_closed_hand_scene(bigint, bigint) from public, anon;
grant execute on function public.dfc_domino_closed_hand_scene(bigint, bigint) to authenticated;
