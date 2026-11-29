-- Allow the existing points bot cycle to fill enabled waiting boards, even
-- when every seated player is a bot. Keep the configured target, financial
-- reservations, start timer, and existing human-seat priority.
do $migration$
declare
  src text:=pg_get_functiondef('dfc_private.seat_points_bot(bigint)'::regprocedure);
  human_required constant text:=$old$ if humans=0 then return 0; end if;
$old$;
  config_guard constant text:=$old$if g.state<>'waiting' or not exists(select 1 from public.dfc_z37_points_configs where id=g.config_id and enabled and bots_allowed)$old$;
  eligible_config constant text:=$new$if not exists(
   select 1 from public.dfc_z37_points_configs c
   where c.id=g.config_id and c.enabled and c.bots_allowed and c.archived_at is null
     and dfc_private.points_waiting_board_eligible(g,c)
 )$new$;
begin
  -- Eligibility keeps the worker out of stale empty boards and replays
  -- whose players have not yet been transferred to the physical table.
  if length(src)-length(replace(src,human_required,''))<>length(human_required)
     or length(src)-length(replace(src,config_guard,''))<>length(config_guard) then
    raise exception 'No se pudo verificar la función de admisión de bots en Por puntos';
  end if;
  execute replace(replace(src,human_required,''),config_guard,eligible_config);
end
$migration$;
