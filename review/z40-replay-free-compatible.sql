CREATE OR REPLACE FUNCTION public.dfc_z40_find_replay_table(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); src public.dfc_z37_points_matches%rowtype;
 cfg public.dfc_z37_points_configs%rowtype; dst public.dfc_z37_points_matches%rowtype;
 oldseat public.rf_domino_seats%rowtype; terms jsonb; response jsonb;
begin
 if uid is null then raise exception 'Inicia sesión' using errcode='42501'; end if;
 select * into src from public.dfc_z37_points_matches where id=p_match_id;
 if not found then return jsonb_build_object('state','waiting'); end if;
 -- The same locks, in the same order, as the normal paid entry RPC.
 perform pg_advisory_xact_lock(hashtextextended(uid::text,38));
 perform pg_advisory_xact_lock(hashtextextended(src.config_id::text,37));
 select * into strict src from public.dfc_z37_points_matches where id=p_match_id for update;
 if src.state<>'waiting' or src.engine_table_id is null or src.replay_from is not null then return jsonb_build_object('state','waiting'); end if;
 select * into cfg from public.dfc_z37_points_configs where id=src.config_id and enabled for share;
 if not found then return jsonb_build_object('state','waiting'); end if;
 if not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=src.id and p.user_id=uid and p.charged)
 or (select count(*) from public.dfc_z37_points_participants where match_id=src.id)<>1
 or not exists(select 1 from public.dfc_z37_points_participants p join public.dfc_z37_points_matches m on m.id=p.match_id
    where p.user_id=uid and m.config_id=src.config_id and m.state='settled' and m.id<>src.id
      and p.replay_confirmed_at>=src.created_at-(case when src.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' then interval '15 minutes' else interval '1 minute' end) and p.replay_confirmed_at<=src.created_at+interval '2 minutes')
 or exists(select 1 from public.rf_domino_hands h where h.table_id=src.engine_table_id and h.status in ('playing','shuffling'))
 or (select count(*) from public.rf_domino_seats s where s.table_id=src.engine_table_id)<>1 then
  return jsonb_build_object('state','waiting');
 end if;
 select * into oldseat from public.rf_domino_seats where table_id=src.engine_table_id and user_id=uid and state='active' for update;
 if not found or oldseat.table_balance<0 or oldseat.table_balance>10000 then return jsonb_build_object('state','waiting'); end if;
 terms:=dfc_private.points_terms(src.players,src.target_points,src.entry_fc,src.entry_diamonds,src.admin_pct,src.diamond_admin_pct,coalesce(src.pass_fee_fc,cfg.pass_fee_fc));
 select m.* into dst from public.dfc_z37_points_matches m
 where m.config_id=src.config_id and m.id<>src.id and m.engine_table_id is not null
 and m.state='waiting' and m.replay_from is null and dfc_private.points_waiting_board_eligible(m,cfg)
 and dfc_private.points_terms(m.players,m.target_points,m.entry_fc,m.entry_diamonds,m.admin_pct,m.diamond_admin_pct,coalesce(m.pass_fee_fc,cfg.pass_fee_fc))=terms
 and (select count(*) from public.rf_domino_seats s where s.table_id=m.engine_table_id)<m.players
 and exists(select 1 from public.dfc_z37_points_participants p join public.rf_domino_seats s on s.table_id=m.engine_table_id and s.user_id=p.user_id and s.state='active'
   where p.match_id=m.id and p.charged and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=p.user_id))
 and not exists(select 1 from public.rf_domino_hands h where h.table_id=m.engine_table_id and h.status in ('playing','shuffling'))
 and not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id and p.user_id=uid)
 order by m.created_at,m.id limit 1 for update of m;
 if not found then return jsonb_build_object('state','waiting'); end if;
 -- The trial join engine selects the oldest waiting game. Only transfer if its
 -- choice after excluding this source will be exactly the compatible occupied destination.
 if src.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200'
 and (select m.id from public.dfc_z37_points_matches m
      where m.config_id=src.config_id and m.state='waiting' and m.id<>src.id
      order by m.created_at,m.id limit 1) is distinct from dst.id then
   return jsonb_build_object('state','waiting');
 end if;
 -- Check the original reservations before moving; failure rolls back every step.
 if (src.entry_fc>0 and not exists(select 1 from public.dfc_z37_points_fc_reserves where match_id=src.id and user_id=uid and status='reserved' and amount=src.entry_fc))
 or (src.entry_diamonds>0 and not exists(select 1 from public.dfc_z37_points_diamond_reserves where match_id=src.id and user_id=uid and state='reserved' and amount=src.entry_diamonds)) then
  return jsonb_build_object('state','waiting');
 end if;
 delete from public.dfc_z37_points_participants where match_id=src.id and user_id=uid;
 perform public.rf_domino_return_seat_v11(oldseat.id,'Traslado de revancha a mesa compatible');
 if exists(select 1 from public.rf_domino_seats where user_id=uid) then raise exception 'No se liberó el asiento anterior'; end if;
 if src.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' then
   -- The source must no longer be selectable by the trial join engine. This
   -- update and the rejoin are atomic: any exception restores the seat and wallet.
   update public.dfc_z37_points_matches set state='cancelled',engine_table_id=null,starts_at=null
   where id=src.id and state='waiting' and not exists(select 1 from public.dfc_z37_points_participants where match_id=src.id)
   and not exists(select 1 from public.rf_domino_seats where table_id=src.engine_table_id);
   if not found then raise exception 'El tablero de origen cambió'; end if;
 end if;
 response:=public.dfc_z37_points_join_with_balance(src.config_id,pg_catalog.gen_random_uuid(),terms,dst.engine_table_id,oldseat.table_balance);
 if (response->>'table_id')::bigint is distinct from dst.engine_table_id then raise exception 'No se confirmó la mesa compatible'; end if;
 if exists(select 1 from public.dfc_z37_points_fc_reserves where match_id=src.id and user_id=uid and status='reserved')
 or exists(select 1 from public.dfc_z37_points_diamond_reserves where match_id=src.id and user_id=uid and state='reserved') then
   raise exception 'La reserva anterior no se liberó';
 end if;
 if not exists(select 1 from public.dfc_z37_points_participants where match_id=src.id)
 and not exists(select 1 from public.rf_domino_seats where table_id=src.engine_table_id) then
   update public.dfc_z37_points_matches set state='cancelled',engine_table_id=null,starts_at=null where id=src.id and state='waiting';
 end if;
 return response||jsonb_build_object('moved',true);
end $function$
;
revoke all on function public.dfc_z40_find_replay_table(uuid) from public,anon;
grant execute on function public.dfc_z40_find_replay_table(uuid) to authenticated;
