-- DFC Z40.44. Ejecutar como migración transaccional. No reprocesa torneos históricos.
set local lock_timeout='3s';
lock table public.dfc_z37_tournaments in share row exclusive mode;
do $guard$ begin
if exists(select from public.dfc_z37_tournaments where state not in ('settled','cancelled')) then raise exception 'Hay torneos abiertos'; end if;
end $guard$;
create table dfc_private.dfc_reserve_close_044(
 tournament_id uuid primary key, net bigint not null, outstanding numeric not null check(outstanding>=0),
 closed_at timestamptz not null default clock_timestamp());
alter table dfc_private.dfc_reserve_close_044 enable row level security;
revoke all on dfc_private.dfc_reserve_close_044 from public,anon,authenticated;
alter table public.dfc_z37_tournament_funds drop constraint dfc_z37_tournament_funds_diamond_elimination_reserve_check;
create function dfc_private.collect_reserve_044() returns trigger language plpgsql security definer set search_path='' as $$
declare r record; available numeric; paid numeric; b numeric;
begin
 if new.delta<=0 then return new; end if;
 select least(balance,new.delta) into strict available from public.dfc_z15_admin_diamond_vault where id=1 for update;
 for r in select * from dfc_private.dfc_reserve_close_044 where outstanding>0 order by closed_at,tournament_id for update loop
  exit when available<=0;
  paid:=least(available,r.outstanding);
  update public.dfc_z15_admin_diamond_vault set balance=balance-paid, updated_at=clock_timestamp() where id=1 returning balance into b;
  update dfc_private.dfc_reserve_close_044 set outstanding=outstanding-paid where tournament_id=r.tournament_id;
  insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type)
   values('DFC-DEUDA:'||r.tournament_id||':'||new.id,-paid,b,'TORNEO_PAGO_DEUDA');
  available:=available-paid;
 end loop;
 return new;
end $$;
revoke all on function dfc_private.collect_reserve_044() from public,anon,authenticated;
create trigger dfc_collect_reserve_044 after insert on public.dfc_z15_admin_diamond_ledger for each row when(new.delta>0) execute function dfc_private.collect_reserve_044();
create function dfc_private.close_reserve_044(e uuid) returns void language plpgsql security definer set search_path='' as $$
declare net_amt bigint; b numeric; applied numeric;
begin
 select diamond_elimination_reserve into strict net_amt from public.dfc_z37_tournament_funds where tournament_id=e for update;
 if exists(select 1 from dfc_private.dfc_reserve_close_044 where tournament_id=e) then return; end if;
 select balance into strict b from public.dfc_z15_admin_diamond_vault where id=1 for update;
 applied:=greatest(net_amt,-b);
 insert into dfc_private.dfc_reserve_close_044(tournament_id,net,outstanding) values(e,net_amt,applied-net_amt);
 if applied<>0 then
  update public.dfc_z15_admin_diamond_vault set balance=balance+applied,updated_at=clock_timestamp() where id=1 returning balance into b;
  insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type)
  values('DFC-RESERVA:'||e,applied,b,'TORNEO_RESERVA');
 end if;
 update public.dfc_z37_tournament_funds set diamond_elimination_reserve=0,updated_at=clock_timestamp() where tournament_id=e;
end $$;
revoke all on function dfc_private.close_reserve_044(uuid) from public,anon,authenticated;
alter table dfc_private.tournament_finalists add column exit_group bigint;
do $patch$ declare src text; begin
select pg_get_functiondef(oid) into strict src from pg_proc where proname='finish_tournament_table_round' and pronamespace='dfc_private'::regnamespace;
if md5(src)<>'b95fff0e72b7f9a977d2e13bc95b1569' then raise exception 'Revisar versión de finish_tournament_table_round'; end if;
if strpos(src,$before$<=v_event.paid_places$before$)=0 then raise exception 'Falta bloque finish_tournament_table_round'; end if;
src:=replace(src,$before$<=v_event.paid_places$before$,$after$<=1$after$);
if strpos(src,$before$(hp.user_id is not null and dfc_private$before$)=0 then raise exception 'Falta bloque finish_tournament_table_round'; end if;
src:=replace(src,$before$(hp.user_id is not null and dfc_private$before$,$after$(s.state='active' and dfc_private$after$);
if strpos(src,$before$< -v_event.max_negative_diamonds$before$)=0 then raise exception 'Falta bloque finish_tournament_table_round'; end if;
src:=replace(src,$before$< -v_event.max_negative_diamonds$before$,$after$< 0$after$);
if strpos(src,$before$    if v_player.seat_id is not null then$before$)=0 then raise exception 'Falta bloque finish_tournament_table_round'; end if;
src:=replace(src,$before$    if v_player.seat_id is not null then$before$,$after$    update public.dfc_z37_tournament_funds set diamond_elimination_reserve=diamond_elimination_reserve+v_player.diamonds_remaining,updated_at=now() where tournament_id=v_event.id;
    if not found then raise exception 'Faltan fondos del torneo'; end if;
    if v_player.seat_id is not null then$after$);
execute src;
select pg_get_functiondef(oid) into strict src from pg_proc where proname='dfc_z39_buy_tournament_rebuy' and pronamespace='public'::regnamespace;
if md5(src)<>'52230dcaa695e065cc71ed04dd1775ca' then raise exception 'Revisar versión de dfc_z39_buy_tournament_rebuy'; end if;
if strpos(src,$before$>=-v_t.max_negative_diamonds$before$)=0 then raise exception 'Falta bloque dfc_z39_buy_tournament_rebuy'; end if;
src:=replace(src,$before$>=-v_t.max_negative_diamonds$before$,$after$>=0$after$);
execute src;
select pg_get_functiondef(oid) into strict src from pg_proc where proname='charge_tournament_hand_fee' and pronamespace='dfc_private'::regnamespace;
if md5(src)<>'489501cd5dc898a7940cdfa1ef41fd8f' then raise exception 'Revisar versión de charge_tournament_hand_fee'; end if;
if strpos(src,$before$diamonds_remaining::numeric-v_fee < -v_event.max_negative_diamonds$before$)=0 then raise exception 'Falta bloque charge_tournament_hand_fee'; end if;
src:=replace(src,$before$diamonds_remaining::numeric-v_fee < -v_event.max_negative_diamonds$before$,$after$diamonds_remaining < v_fee$after$);
execute src;
select pg_get_functiondef(oid) into strict src from pg_proc where proname='charge_tournament_diamond_pass' and pronamespace='dfc_private'::regnamespace;
if md5(src)<>'cc023bdce6777631398ac23c05f79d65' then raise exception 'Revisar versión de charge_tournament_diamond_pass'; end if;
if strpos(src,$before$  -- The dealer$before$)=0 then raise exception 'Falta bloque charge_tournament_diamond_pass'; end if;
src:=replace(src,$before$  -- The dealer$before$,$after$  if exists(select 1 from dfc_private.tournament_finals where hand_id=new.hand_id) then return new; end if;
  -- The dealer$after$);
execute src;
select pg_get_functiondef(oid) into strict src from pg_proc where proname='advance_tournament_finals' and pronamespace='dfc_private'::regnamespace;
if md5(src)<>'ce79e84343c423ce732e75bf7904cc43' then raise exception 'Revisar versión de advance_tournament_finals'; end if;
if strpos(src,$before$<=t.paid_places)$before$)=0 then raise exception 'Falta bloque advance_tournament_finals'; end if;
src:=replace(src,$before$<=t.paid_places)$before$,$after$<=1 or (t.state='running' and exists(select 1 from dfc_private.tournament_finals where tournament_id=t.id)))$after$);
execute src;
select pg_get_functiondef(oid) into strict src from pg_proc where proname='advance_tournament_final' and pronamespace='dfc_private'::regnamespace;
if md5(src)<>'d79cd4bb9c6bf4d36e5776f8a33d8782' then raise exception 'Revisar versión de advance_tournament_final'; end if;
if strpos(src,$before$>v_event.paid_places$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$>v_event.paid_places$before$,$after$>1$after$);
if strpos(src,$before$  v_balance bigint;$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$  v_balance bigint;$before$,$after$  v_balance bigint; v_group bigint;$after$);
if strpos(src,$before$    insert into dfc_private.tournament_finalists(tournament_id,user_id,diamonds)
    select p_event,user_id,diamonds_remaining from public.dfc_z37_tournament_players
    where tournament_id=p_event and entry_confirmed_at is not null and signup_cancelled_at is null and status='playing';
$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$    insert into dfc_private.tournament_finalists(tournament_id,user_id,diamonds)
    select p_event,user_id,diamonds_remaining from public.dfc_z37_tournament_players
    where tournament_id=p_event and entry_confirmed_at is not null and signup_cancelled_at is null and status='playing';
$before$,$after$    insert into dfc_private.tournament_finalists(tournament_id,user_id,diamonds,exit_group)
    select p_event,p.user_id,p.diamonds_remaining,
      case when p.status='playing' then 9223372036854775807::bigint else
      max(p.elimination_order) over(partition by coalesce((e.metadata->>'hand_id')::bigint,-p.elimination_order)) end
    from public.dfc_z37_tournament_players p left join public.dfc_z37_financial_events e
    on e.tournament_id=p_event and e.user_id=p.user_id and e.event_type='diamond_elimination'
    where p.tournament_id=p_event and p.entry_confirmed_at is not null and p.signup_cancelled_at is null and p.status in ('playing','eliminated');
$after$);
if strpos(src,$before$    select count(*) filter(where final_position is not null)+1,max(diamonds) filter(where final_position is null)$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$    select count(*) filter(where final_position is not null)+1,max(diamonds) filter(where final_position is null)$before$,$after$    select max(exit_group) into v_group from dfc_private.tournament_finalists where tournament_id=p_event and final_position is null;
    select count(*) filter(where final_position is not null)+1,max(diamonds) filter(where final_position is null and exit_group=v_group)$after$);
if strpos(src,$before$and diamonds=v_balance$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$and diamonds=v_balance$before$,$after$and exit_group=v_group and diamonds=v_balance$after$);
if strpos(src,$before$      update dfc_private.tournament_finals set hand_id=dfc_private.deal$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$      update dfc_private.tournament_finals set hand_id=dfc_private.deal$before$,$after$      if exists(select 1 from public.rf_domino_seats s where s.user_id=any(v_candidates) and not exists(select 1 from public.dfc_z39_tournament_tables t where t.tournament_id=p_event and t.engine_table_id=s.table_id)) then return; end if;
      update public.dfc_z37_tournament_players set status='playing' where tournament_id=p_event and user_id=any(v_candidates);
      update dfc_private.tournament_finals set hand_id=dfc_private.deal$after$);
if strpos(src,$before$  with eligible as (
    select count(*) as total from public.dfc_z37_tournament_players
    where tournament_id=p_event and entry_confirmed_at is not null and signup_cancelled_at is null
      and status in ('playing','eliminated')
  )
  update public.dfc_z37_tournament_players set final_position=(eligible.total-elimination_order+1)::integer
  from eligible where tournament_id=p_event and status='eliminated' and signup_cancelled_at is null
    and entry_confirmed_at is not null and elimination_order between 1 and eligible.total;
$before$)=0 then raise exception 'Falta bloque advance_tournament_final'; end if;
src:=replace(src,$before$  with eligible as (
    select count(*) as total from public.dfc_z37_tournament_players
    where tournament_id=p_event and entry_confirmed_at is not null and signup_cancelled_at is null
      and status in ('playing','eliminated')
  )
  update public.dfc_z37_tournament_players set final_position=(eligible.total-elimination_order+1)::integer
  from eligible where tournament_id=p_event and status='eliminated' and signup_cancelled_at is null
    and entry_confirmed_at is not null and elimination_order between 1 and eligible.total;
$before$,$after$  if not exists(select 1 from public.dfc_z37_tournament_players where tournament_id=p_event and final_position=1) then raise exception 'Falta campeón'; end if;
  update public.dfc_z37_tournament_funds f set diamond_elimination_reserve=f.diamond_elimination_reserve-p.diamonds_remaining
    from public.dfc_z37_tournament_players p where p.tournament_id=p_event and p.final_position=1 and p.elimination_order is not null and f.tournament_id=p_event;
  update public.dfc_z37_tournament_players set status=case when final_position=1 then 'champion' else 'eliminated' end,
   eliminated_at=case when final_position=1 then null else eliminated_at end,
   elimination_order=case when final_position=1 then null else elimination_order end
   where tournament_id=p_event and final_position is not null;
$after$);
execute src;
select pg_get_functiondef(oid) into strict src from pg_proc where proname='settle_tournament_prizes' and pronamespace='dfc_private'::regnamespace;
if md5(src)<>'1ad387efa63f8d1d205e0965573bab07' then raise exception 'Revisar versión de settle_tournament_prizes'; end if;
if strpos(src,$before$  update public.dfc_z37_tournaments set state='settled'$before$)=0 then raise exception 'Falta bloque settle_tournament_prizes'; end if;
src:=replace(src,$before$  update public.dfc_z37_tournaments set state='settled'$before$,$after$  perform dfc_private.close_reserve_044(p_tournament);
  update public.dfc_z37_tournaments set state='settled'$after$);
execute src;
end $patch$;
