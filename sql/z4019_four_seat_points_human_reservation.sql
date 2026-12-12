-- Z40.19: reserve human seats occupied by bots in four-seat points games.
-- No existing seats, balances or matches are changed by this patch.
-- Reservations for four-seat games take effect at the next match, not mid-game.
CREATE OR REPLACE FUNCTION dfc_private.points_spectator_position(p_table bigint)
 RETURNS TABLE(seat_no smallint, timing text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select n::smallint,
    case when coalesce(g.flexible_capacity,g.players)=4 or s.id is not null
      then 'next_match' else 'next_hand' end
  from public.dfc_z37_points_matches g
  cross join lateral generate_series(1,coalesce(g.flexible_capacity,g.players)) n
  left join public.rf_domino_seats s on s.table_id=p_table and s.seat_no=n
  left join public.rf_domino_bot_instances_v18 b on b.table_id=p_table and b.user_id=s.user_id
  where g.engine_table_id=p_table and g.state='playing'
    and dfc_private.points_spectator_terms(g) is not null
    and (s.id is null or (coalesce(g.flexible_capacity,g.players) in (3,4) and b.user_id is not null))
    and not exists(select 1 from dfc_private.points_spectator_seats r
      where r.table_id=p_table and r.seat_no=n and r.status='pending')
  order by (s.id is not null),n limit 1
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_spectator_state(p_table bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'spectator_terms',a.terms,
    'spectator_admission',case when a.terms is not null and g.state='playing'
      then (select pos.timing from dfc_private.points_spectator_position(p_table) pos) end,
    'spectator_request',(select jsonb_build_object('status',r.status,'timing',r.timing,'seat_no',r.seat_no)
      from dfc_private.points_spectator_seats r
      where r.table_id=p_table and r.user_id=auth.uid() and
        (r.match_id=g.id or (r.status='seated' and exists(
          select 1 from public.rf_domino_seats s where s.table_id=p_table and s.user_id=r.user_id and s.state='active')))
      order by r.created_at desc limit 1),
    'reserved_profiles',coalesce((select jsonb_agg(jsonb_build_object('seat',r.seat_no,'timing',r.timing,
      'name',coalesce(nullif(trim(concat_ws(' ',p.first_name,p.last_name)),''),'Jugador'),
      'avatar_url',p.avatar_url))
      from dfc_private.points_spectator_seats r join public.rf_profiles p on p.id=r.user_id
      where r.table_id=p_table and r.match_id=g.id and r.status='pending' and (r.timing='next_hand' or coalesce(g.flexible_capacity,g.players)=4)),'[]'::jsonb)
  )
  from public.dfc_z37_points_matches g
  cross join lateral (select dfc_private.points_spectator_terms(g) as terms) a
  where g.engine_table_id=p_table and auth.uid() is not null
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_spectator_terms(g dfc_z37_points_matches)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select dfc_private.points_terms(coalesce(g.flexible_capacity,g.players)::int,
    g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,
    coalesce(g.pass_fee_fc,c.pass_fee_fc))
  from public.dfc_z37_points_configs c
  where c.id=g.config_id and c.enabled and c.archived_at is null
    and ((c.players=3 and coalesce(g.flexible_capacity,g.players)=3)
      or (c.players=4 and coalesce(g.flexible_capacity,g.players)=4))
$function$;

CREATE OR REPLACE FUNCTION dfc_private.rotate_paid_points(p_table bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare g public.dfc_z37_points_matches%rowtype; n uuid; s record; kept int; enabled boolean; cfg public.dfc_z37_points_configs%rowtype; next_game public.dfc_z37_points_matches%rowtype;
begin
 select * into g from public.dfc_z37_points_matches where engine_table_id=p_table and state='settled';
 if not found or not pg_try_advisory_xact_lock(hashtextextended(g.config_id::text,37)) then return; end if;
 select * into strict g from public.dfc_z37_points_matches where id=g.id for update;
 if g.engine_table_id is distinct from p_table or not dfc_private.points_replay_can_rotate(g) then return; end if;
 select * into strict cfg from public.dfc_z37_points_configs c where c.id=g.config_id;
 enabled:=cfg.enabled;
 select id into n from public.dfc_z37_points_matches where replay_from=g.id;

 -- Preserve the configuration when the settled match loses its board.
 insert into dfc_private.points_bot_catalog(user_id,config_id)
 select b.user_id,g.config_id from public.rf_domino_bot_instances_v18 b
 where b.table_id=p_table and b.user_id is not null
 on conflict(user_id) do update set config_id=excluded.config_id;

 if n is not null then
  select * into strict next_game from public.dfc_z37_points_matches where id=n;
 end if;

 for s in select id,user_id,state,seat_no,table_balance from public.rf_domino_seats where table_id=p_table order by seat_no for update loop
  if not enabled or s.state<>'active'
     or exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id)
     or not exists(select 1 from public.dfc_z37_points_participants where match_id=n and user_id=s.user_id) then
   perform public.rf_domino_return_seat_v11(s.id,'Salida al terminar Por puntos');
  else
   -- Closing an old seat must still emit payouts, but its pass wallet belongs
   -- to the same user across paid-points replay. Reverse the automatic cash-out
   -- in the same transaction and carry the exact seat balance forward.
   perform public.rf_domino_return_seat_v11(s.id,'Cierre de partida Por puntos');
   if s.table_balance<>0 then
     perform dfc_private.settle_pass_wallet(s.user_id,-s.table_balance);
     perform public.rf_add_ledger(s.user_id,-s.table_balance,
       'DOMINO_PUNTOS_SALDO_TRASLADO','Saldo de pases conservado en revancha · Mesa '||p_table,s.user_id);
   end if;
   insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
   values(p_table,s.user_id,s.seat_no,0,'active',true,clock_timestamp());
   if s.table_balance>0 then
     update public.rf_domino_seats set table_balance=s.table_balance
     where table_id=p_table and user_id=s.user_id and state='active';
   elsif s.table_balance<0 then
     perform dfc_private.debit_pass_seat(
       (select id from public.rf_domino_seats where table_id=p_table and user_id=s.user_id and state='active'),
       -s.table_balance);
   end if;
  end if;
 end loop;
 if n is not null then
  delete from public.dfc_z37_points_participants p where p.match_id=n and (not enabled or not exists(
    select 1 from public.rf_domino_seats a where a.table_id=p_table and a.user_id=p.user_id and a.state='active'));
  select count(*) into kept from public.dfc_z37_points_participants where match_id=n;
  if kept=0 then update public.dfc_z37_points_matches set state='cancelled' where id=n;
  else
   update public.dfc_z37_points_matches set engine_table_id=null where id=g.id;
   update public.dfc_z37_points_matches set engine_table_id=p_table,replay_from=null where id=n;
   update public.dfc_z37_points_matches set
    starts_at=case when next_game.flexible_capacity is not null and kept<next_game.players
                        and kept>=2 then clock_timestamp()+interval '10 seconds'
                   when next_game.players in (3,4) then dfc_private.points_start_time(p_table,next_game.players,kept,null)
                   when kept>=2 then clock_timestamp() end where id=n;
   perform dfc_private.points_activate_spectator_seats(p_table,g.id);
   return;
  end if;
 end if;
 update public.dfc_z37_points_matches set engine_table_id=null where id=g.id;
 IF enabled AND ((g.flexible_capacity IS NOT NULL AND cfg.allow_short_start)
   OR (cfg.players IN (3,4) AND EXISTS(select 1 from dfc_private.points_spectator_seats r
     where r.match_id=g.id and r.status='pending'))) THEN
   INSERT INTO public.dfc_z37_points_matches
     (config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,engine_table_id)
   VALUES (cfg.id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,cfg.pass_fee_fc,p_table);
   perform dfc_private.points_activate_spectator_seats(p_table,g.id);
 ELSE
   update dfc_private.points_spectator_seats set status='failed' where match_id=g.id and status='pending';
 END IF;
end $function$;
