-- Z40: atomic matchmaking for a lone confirmed replay participant.
-- No manual balance updates: existing reservation refund and join functions are used in one transaction.
create or replace function public.dfc_z40_find_replay_table(p_match_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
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
 if src.state<>'waiting' or src.engine_table_id is null or src.replay_from is not null
 or src.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' then return jsonb_build_object('state','waiting'); end if;
 select * into cfg from public.dfc_z37_points_configs where id=src.config_id and enabled for share;
 if not found then return jsonb_build_object('state','waiting'); end if;
 if not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=src.id and p.user_id=uid and p.charged)
 or (select count(*) from public.dfc_z37_points_participants where match_id=src.id)<>1
 or not exists(select 1 from public.dfc_z37_points_participants p join public.dfc_z37_points_matches m on m.id=p.match_id
    where p.user_id=uid and m.config_id=src.config_id and m.state='settled' and m.id<>src.id
      and p.replay_confirmed_at>=src.created_at-interval '1 minute' and p.replay_confirmed_at<=src.created_at+interval '2 minutes')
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
 -- Check the original reservations before moving; failure rolls back every step.
 if (src.entry_fc>0 and not exists(select 1 from public.dfc_z37_points_fc_reserves where match_id=src.id and user_id=uid and status='reserved' and amount=src.entry_fc))
 or (src.entry_diamonds>0 and not exists(select 1 from public.dfc_z37_points_diamond_reserves where match_id=src.id and user_id=uid and state='reserved' and amount=src.entry_diamonds)) then
  return jsonb_build_object('state','waiting');
 end if;
 delete from public.dfc_z37_points_participants where match_id=src.id and user_id=uid;
 perform public.rf_domino_return_seat_v11(oldseat.id,'Traslado de revancha a mesa compatible');
 if exists(select 1 from public.rf_domino_seats where user_id=uid) then raise exception 'No se liberó el asiento anterior'; end if;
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
end $$;
revoke all on function public.dfc_z40_find_replay_table(uuid) from public,anon;
grant execute on function public.dfc_z40_find_replay_table(uuid) to authenticated;
-- Z40: recent confirmed Flash Coin visual events; no writes or balance mutation.
create or replace function public.dfc_z40_fc_visual_events(p_table_id bigint)
returns table(event_key text,kind text,source_user uuid,target_user uuid,amount numeric,destination text,occurred_at timestamptz)
language sql stable security definer set search_path='' as $$
 with allowed as (
   select t.id from public.rf_domino_tables t join public.rf_domino_configs c on c.id=t.config_id
   where t.id=p_table_id and auth.uid() is not null and (c.active or exists(select 1 from public.dfc_z37_points_matches m join public.dfc_z37_points_configs pc on pc.id=m.config_id and pc.enabled where m.engine_table_id=t.id and m.state in ('waiting','playing','settled')) or exists(
     select 1 from public.rf_domino_seats s where s.table_id=t.id and s.user_id=auth.uid()))
 ), moves as (
   select m.*,h.table_id,h.winner_reason,h.winner_user_id,h.settled_at
   from allowed a join public.rf_domino_hands h on h.table_id=a.id
   join public.rf_domino_moves m on m.hand_id=h.id
   where m.created_at>=statement_timestamp()-interval '20 seconds' and m.amount>0
     and m.action in ('PASS','AUTO_PASS','WIN')
 ), pass_events as (
   select 'pass:'||m.id::text as event_key,'pass'::text as kind,m.user_id source_user,prev.user_id target_user,m.amount,'seat'::text destination,m.created_at occurred_at
   from moves m join lateral(
     select p.user_id from public.rf_domino_moves p where p.hand_id=m.hand_id and p.id<m.id and p.action in ('PLAY','AUTO_PLAY') order by p.id desc limit 1
   ) prev on prev.user_id<>m.user_id
   where m.action in ('PASS','AUTO_PASS')
 ), standard_win as (
   select 'win:'||m.id::text||':'||hp.user_id::text,'pot'::text,null::uuid,hp.user_id,
     case when n.count=4 then round(m.amount/2,3)+case when hp.user_id=m.winner_user_id then greatest(0,m.amount-round(m.amount/2,3)*2) else 0 end else m.amount end,
     'seat'::text,m.created_at
   from moves m
   join public.rf_domino_hand_players winner on winner.hand_id=m.hand_id and winner.user_id=m.winner_user_id
   cross join lateral(select count(*) from public.rf_domino_hand_players q where q.hand_id=m.hand_id) n
   join public.rf_domino_hand_players hp on hp.hand_id=m.hand_id and (hp.user_id=m.winner_user_id or (n.count=4 and abs(hp.seat_no-winner.seat_no)=2))
   where m.action='WIN' and m.settled_at is not null
   and not exists(select 1 from public.dfc_z37_points_events e where e.engine_hand_id=m.hand_id)
   and not exists(select 1 from public.rf_domino_tranque_awards_v16 v where v.hand_id=m.hand_id)
   and not hp.left_table and exists(select 1 from public.rf_domino_seats s where s.table_id=m.table_id and s.user_id=hp.user_id)
 ), blocked_win as (
   select 'tranque:'||v.hand_id::text||':'||v.user_id::text,'pot'::text,null::uuid,v.user_id,v.amount,
          case when v.credited_to='mesa' then 'seat' else 'wallet' end,v.created_at
   from allowed a join public.rf_domino_hands h on h.table_id=a.id and h.status='settled'
   join public.rf_domino_tranque_awards_v16 v on v.hand_id=h.id
   where v.amount>0 and v.created_at>=statement_timestamp()-interval '20 seconds'
 ), points_win as (
   select 'points:'||p.match_id::text||':'||p.user_id::text,'pot'::text,null::uuid,p.user_id,
          p.fc_principal+p.fc_profit,case when p.fc_card_issued then 'chest' else 'wallet' end,m.settled_at
   from allowed a join dfc_private.points_final_players f on f.table_id=a.id
   join public.dfc_z37_points_matches m on m.id=f.match_id and m.state='settled'
   join public.dfc_z37_points_payouts p on p.match_id=m.id and p.user_id=f.user_id
   where m.settled_at>=statement_timestamp()-interval '20 seconds' and p.fc_principal+p.fc_profit>0
     and (p.fc_card_issued or p.paid_at is not null)
 ), tourney_win as (
   select 'tournament:'||p.tournament_id::text||':'||p.user_id::text,'pot'::text,null::uuid,p.user_id,p.fc_amount,'chest'::text,p.issued_at
   from allowed a join public.dfc_z39_tournament_tables t on t.engine_table_id=a.id
   join public.dfc_z37_tournament_players u on u.tournament_id=t.tournament_id and u.seat_table_id=t.id
   join public.dfc_z37_tournament_prizes p on p.tournament_id=u.tournament_id and p.user_id=u.user_id
   where p.fc_amount>0 and p.issued_at>=statement_timestamp()-interval '20 seconds' and p.card_reference is not null
 )
 select * from (select * from pass_events union all select * from standard_win union all select * from blocked_win union all select * from points_win union all select * from tourney_win) q
 order by occurred_at,event_key limit 80
$$;
revoke all on function public.dfc_z40_fc_visual_events(bigint) from public,anon;
grant execute on function public.dfc_z40_fc_visual_events(bigint) to authenticated;
