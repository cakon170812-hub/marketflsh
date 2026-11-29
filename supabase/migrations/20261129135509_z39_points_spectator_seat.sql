-- Admission to three-player points tables. Requests are private and do not
-- affect the roster or balances of the active hand.
create table dfc_private.points_spectator_seats (
  user_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  match_id uuid not null references public.dfc_z37_points_matches(id) on delete cascade,
  table_id bigint not null references public.rf_domino_tables(id) on delete cascade,
  seat_no smallint not null check (seat_no between 1 and 3),
  timing text not null check (timing in ('next_hand','next_match')),
  terms jsonb not null,
  pass_balance numeric not null check (pass_balance between 0 and 10000),
  status text not null default 'pending' check (status in ('pending','seated','failed','cancelled')),
  created_at timestamptz not null default clock_timestamp(),
  primary key (user_id,request_id)
);
alter table dfc_private.points_spectator_seats enable row level security;
revoke all on dfc_private.points_spectator_seats from public,anon,authenticated;
create unique index points_spectator_single_request
  on dfc_private.points_spectator_seats(user_id) where status='pending';
create unique index points_spectator_reserved_position
  on dfc_private.points_spectator_seats(table_id,seat_no) where status='pending';

create function dfc_private.points_spectator_terms(g public.dfc_z37_points_matches)
returns jsonb language sql stable set search_path='' as $$
  select dfc_private.points_terms(coalesce(g.flexible_capacity,g.players)::int,
    g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,
    coalesce(g.pass_fee_fc,c.pass_fee_fc))
  from public.dfc_z37_points_configs c
  where c.id=g.config_id and c.enabled and c.archived_at is null
    and c.players=3 and coalesce(g.flexible_capacity,g.players)=3
$$;

create function dfc_private.points_spectator_position(p_table bigint)
returns table(seat_no smallint,timing text)
language sql stable set search_path='' as $$
  select n::smallint,case when s.id is null then 'next_hand' else 'next_match' end
  from generate_series(1,3) n
  left join public.rf_domino_seats s on s.table_id=p_table and s.seat_no=n
  left join public.rf_domino_bot_instances_v18 b on b.table_id=p_table and b.user_id=s.user_id
  where (s.id is null or b.user_id is not null)
    and not exists(select 1 from dfc_private.points_spectator_seats r
      where r.table_id=p_table and r.seat_no=n and r.status='pending')
  order by (s.id is not null),n limit 1
$$;

create function public.dfc_points_request_spectator_seat(
  p_table bigint,p_request uuid,p_terms jsonb,p_pass_balance numeric
)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  uid uuid:=auth.uid();
  g public.dfc_z37_points_matches%rowtype;
  r dfc_private.points_spectator_seats%rowtype;
  pos record;
  current_terms jsonb;
  minimum numeric;
begin
  if uid is null or p_request is null then raise exception 'Inicia sesión para sentarte'; end if;
  if p_pass_balance is null or p_pass_balance<0 or p_pass_balance>10000
     or round(p_pass_balance,3)<>p_pass_balance then raise exception 'Monto de pases inválido'; end if;
  perform pg_advisory_xact_lock(hashtextextended(uid::text,38));
  select * into r from dfc_private.points_spectator_seats
    where user_id=uid and request_id=p_request;
  if found then
    if r.table_id<>p_table or r.status in ('failed','cancelled') or (r.status='seated' and not exists(
      select 1 from public.rf_domino_seats s where s.user_id=uid and s.table_id=p_table and s.state='active'
    )) then
      raise exception using errcode='DF005',message='Vuelve a confirmar tu solicitud de asiento.';
    end if;
    return jsonb_build_object('state',r.status,'timing',r.timing,'seat_no',r.seat_no,'table_id',r.table_id);
  end if;

  select * into g from public.dfc_z37_points_matches where engine_table_id=p_table;
  if not found then raise exception using errcode='DF002',message='La mesa ya no está disponible.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(g.config_id::text,37));
  select * into g from public.dfc_z37_points_matches where id=g.id and engine_table_id=p_table for update;
  if not found or g.state<>'playing' then
    raise exception using errcode='DF002',message='La mesa cambió. Vuelve a comprobar los puestos.';
  end if;
  current_terms:=dfc_private.points_spectator_terms(g);
  if current_terms is null or current_terms is distinct from p_terms then
    raise exception using errcode='DF001',message='Cambiaron las condiciones de la mesa.';
  end if;
  if exists(select 1 from public.rf_domino_seats where user_id=uid) or
     exists(select 1 from dfc_private.points_spectator_seats where user_id=uid and status='pending') then
    raise exception 'Ya tienes un asiento o una solicitud pendiente.';
  end if;
  select * into pos from dfc_private.points_spectator_position(p_table);
  if not found then raise exception using errcode='DF002',message='Mesa llena. Espera a que se libere un puesto.'; end if;
  select c.min_pass_balance_fc into strict minimum from public.dfc_z37_points_configs c where c.id=g.config_id;
  if p_pass_balance<minimum then raise exception 'El saldo de pases está por debajo del mínimo.'; end if;
  perform dfc_private.points_require_entry_funds(uid,g.entry_fc+p_pass_balance,g.entry_diamonds);
  insert into dfc_private.points_spectator_seats(user_id,request_id,match_id,table_id,seat_no,timing,terms,pass_balance)
  values(uid,p_request,g.id,p_table,pos.seat_no,pos.timing,current_terms,p_pass_balance)
  returning * into r;
  return jsonb_build_object('state',r.status,'timing',r.timing,'seat_no',r.seat_no,'table_id',r.table_id);
end
$$;

create function public.dfc_points_cancel_spectator_seat(p_table bigint)
returns boolean language sql security definer set search_path='' as $$
  with cancelled as (
    update dfc_private.points_spectator_seats set status='cancelled'
    where auth.uid() is not null and user_id=auth.uid() and table_id=p_table and status='pending'
    returning 1
  ) select exists(select 1 from cancelled)
$$;

create function dfc_private.points_spectator_state(p_table bigint)
returns jsonb language sql stable set search_path='' as $$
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
    'reserved_profiles',coalesce((select jsonb_agg(jsonb_build_object('seat',r.seat_no,
      'name',coalesce(nullif(trim(concat_ws(' ',p.first_name,p.last_name)),''),'Jugador'),
      'avatar_url',p.avatar_url))
      from dfc_private.points_spectator_seats r join public.rf_profiles p on p.id=r.user_id
      where r.table_id=p_table and r.match_id=g.id and r.status='pending' and r.timing='next_hand'),'[]'::jsonb)
  )
  from public.dfc_z37_points_matches g
  cross join lateral (select dfc_private.points_spectator_terms(g) as terms) a
  where g.engine_table_id=p_table and auth.uid() is not null
$$;

create function dfc_private.points_activate_spectator_seats(p_table bigint,p_previous uuid default null)
returns void language plpgsql set search_path='' as $$
declare
  g public.dfc_z37_points_matches%rowtype;
  r dfc_private.points_spectator_seats%rowtype;
  current_terms jsonb;
  pos smallint;
  selected_team smallint;
  minimum numeric;
  seated integer;
begin
  select * into g from public.dfc_z37_points_matches where engine_table_id=p_table;
  if not found or (p_previous is null and g.state<>'playing') or
    (p_previous is not null and g.state<>'waiting') or not exists(
      select 1 from dfc_private.points_spectator_seats pending
      where pending.match_id=coalesce(p_previous,g.id) and pending.status='pending'
        and (p_previous is not null or pending.timing='next_hand')
    ) then return; end if;
  -- The dealer already holds its engine lock. Do not wait for a points
  -- transaction that might be holding the configuration lock while it deals.
  if not pg_try_advisory_xact_lock(hashtextextended(g.config_id::text,37)) then
    raise sqlstate 'DF006' using message='Admisión de asiento pendiente';
  end if;
  select * into g from public.dfc_z37_points_matches where id=g.id and engine_table_id=p_table for update;
  if not found or (p_previous is null and g.state<>'playing') or
     (p_previous is not null and g.state<>'waiting') then return; end if;
  if exists(select 1 from public.rf_domino_hands where table_id=p_table and status in ('playing','shuffling'))
  then return; end if;
  if g.state='playing' and g.players<>(
    select count(*) from public.dfc_z37_points_participants p
    join public.rf_domino_seats s on s.user_id=p.user_id and s.table_id=p_table and s.state='active'
    where p.match_id=g.id and p.charged
  ) then return; end if;
  current_terms:=dfc_private.points_spectator_terms(g);
  select c.min_pass_balance_fc into strict minimum from public.dfc_z37_points_configs c where c.id=g.config_id;

  for r in select * from dfc_private.points_spectator_seats
    where match_id=coalesce(p_previous,g.id) and status='pending'
      and (p_previous is not null or timing='next_hand')
    order by created_at,seat_no for update
  loop
    -- Each admission is atomic on its own. Losing funds or taking another
    -- table while waiting must not stop the remaining players from dealing.
    begin
      if r.terms is distinct from current_terms or r.pass_balance<minimum or
         exists(select 1 from public.rf_domino_seats s where s.user_id=r.user_id) then
        raise sqlstate 'DF004';
      end if;
      select n::smallint into pos from generate_series(1,3) n
      where not exists(select 1 from public.rf_domino_seats s where s.table_id=p_table and s.seat_no=n)
        and not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=g.id and p.seat_number=n)
      order by (n<>r.seat_no),n limit 1;
      if pos is null then raise sqlstate 'DF004'; end if;
      if g.state='playing' then
        select n::smallint into selected_team from generate_series(1,3) n
          where not exists(select 1 from public.dfc_z37_points_participants p where p.match_id=g.id and p.team=n)
          limit 1;
        if selected_team is null or g.players>=3 then raise sqlstate 'DF004'; end if;
      else
        selected_team:=1;
      end if;
      perform dfc_private.points_require_entry_funds(r.user_id,g.entry_fc+r.pass_balance,g.entry_diamonds);
      insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
        values(p_table,r.user_id,pos,r.pass_balance,'active',true,clock_timestamp());
      if r.pass_balance>0 then
        update public.rf_profiles set balance=balance-r.pass_balance,updated_at=now()
          where id=r.user_id and balance>=r.pass_balance;
        if not found then raise sqlstate 'DF004'; end if;
        perform public.rf_add_ledger(r.user_id,-r.pass_balance,'DOMINO_PUNTOS_SALDO_PASES','Mesa por puntos '||p_table,r.user_id);
      end if;
      insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
        values(g.id,r.user_id,pos,selected_team,true);
      if g.state='playing' then
        update public.dfc_z37_points_matches set players=3 where id=g.id;
        g.players:=3;
      end if;
      update dfc_private.points_spectator_seats set status='seated',seat_no=pos,match_id=g.id
        where user_id=r.user_id and request_id=r.request_id;
    exception when sqlstate 'DF004' or unique_violation then
      update dfc_private.points_spectator_seats set status='failed',match_id=g.id
        where user_id=r.user_id and request_id=r.request_id;
    end;
  end loop;

  if g.state='waiting' then
    select count(*) into seated from public.dfc_z37_points_participants where match_id=g.id and charged;
    if seated>=2 then
      update public.dfc_z37_points_matches
      set starts_at=dfc_private.points_start_time(p_table,g.players,seated,starts_at) where id=g.id;
    end if;
  end if;
end
$$;

revoke all on function dfc_private.points_spectator_terms(public.dfc_z37_points_matches),
  dfc_private.points_spectator_position(bigint),dfc_private.points_spectator_state(bigint),
  dfc_private.points_activate_spectator_seats(bigint,uuid),
  public.dfc_points_request_spectator_seat(bigint,uuid,jsonb,numeric),
  public.dfc_points_cancel_spectator_seat(bigint) from public,anon,authenticated;
grant execute on function public.dfc_points_request_spectator_seat(bigint,uuid,jsonb,numeric),
  public.dfc_points_cancel_spectator_seat(bigint) to authenticated;

-- Preserve the installed functions, replacing only verified anchors. The
-- contribution triggers retain their existing funds checks and accounting.
do $migration$
declare
  sig regprocedure;
  src text;
  old text;
  new text;
  i integer;
begin
  for i in 1..8 loop
    case i
      when 1,2 then
        sig:=case i when 1 then 'public.dfc_z37_points_reserve_fc()'
          else 'public.dfc_z37_points_reserve_diamonds()' end::regprocedure;
        old:=$old$if game.state<>'waiting' then$old$;
        new:=$new$if game.state<>'waiting' and not (
    game.state='playing' and exists(select 1 from dfc_private.points_spectator_seats r
      where r.match_id=game.id and r.user_id=new.user_id and r.status='pending' and r.timing='next_hand')
    and not exists(select 1 from public.rf_domino_hands h where h.table_id=game.engine_table_id
      and h.status in ('playing','shuffling'))
  ) then$new$;
      when 3 then
        sig:='public.rf_domino_try_start_v189(bigint)'::regprocedure;
        old:=$old$    SELECT m.id,m.players INTO v_z37_match_id,v_z37_players$old$;
        new:=$new$    BEGIN
      PERFORM dfc_private.points_activate_spectator_seats(p_table_id);
    EXCEPTION WHEN SQLSTATE 'DF006' THEN
      RETURN jsonb_build_object('ok',true,'started',false,'status','celebration_pending');
    END;
    SELECT m.id,m.players INTO v_z37_match_id,v_z37_players$new$;
      when 4 then
        sig:='public.dfc_points_scoreboard_victory(bigint)'::regprocedure;
        old:=$old$scoreboard:=dfc_private.points_scoreboard_with_final(p_table_id);$old$;
        new:=$new$scoreboard:=dfc_private.points_scoreboard_with_final(p_table_id);
  if scoreboard is not null then
    scoreboard:=scoreboard||coalesce(dfc_private.points_spectator_state(p_table_id),'{}'::jsonb);
  end if;$new$;
      when 5 then
        sig:='dfc_private.rotate_paid_points(bigint)'::regprocedure;
        old:=$old$when kept>=2 then clock_timestamp() end where id=n;
   return;$old$;
        new:=$new$when kept>=2 then clock_timestamp() end where id=n;
   perform dfc_private.points_activate_spectator_seats(p_table,g.id);
   return;$new$;
      when 6 then
        sig:='dfc_private.rotate_paid_points(bigint)'::regprocedure;
        old:=$old$IF enabled AND g.flexible_capacity IS NOT NULL AND cfg.allow_short_start THEN$old$;
        new:=$new$IF enabled AND ((g.flexible_capacity IS NOT NULL AND cfg.allow_short_start)
   OR (cfg.players=3 AND EXISTS(select 1 from dfc_private.points_spectator_seats r
     where r.match_id=g.id and r.status='pending'))) THEN$new$;
      when 7 then
        sig:='dfc_private.rotate_paid_points(bigint)'::regprocedure;
        old:=$old$VALUES (cfg.id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,cfg.pass_fee_fc,p_table);
 END IF;$old$;
        new:=$new$VALUES (cfg.id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,cfg.pass_fee_fc,p_table);
   perform dfc_private.points_activate_spectator_seats(p_table,g.id);
 ELSE
   update dfc_private.points_spectator_seats set status='failed' where match_id=g.id and status='pending';
 END IF;$new$;
      when 8 then
        sig:='dfc_private.join_points_at_terms(uuid,uuid,jsonb,bigint)'::regprocedure;
        old:=$old$if exists(select 1 from public.rf_domino_seats where user_id=uid) then$old$;
        new:=$new$if exists(select 1 from dfc_private.points_spectator_seats where user_id=uid and status='pending') then
   raise exception 'Cancela tu solicitud de asiento antes de entrar a otra mesa.';
 end if;
 if exists(select 1 from public.rf_domino_seats where user_id=uid) then$new$;
    end case;
    src:=pg_get_functiondef(sig);
    if (length(src)-length(replace(src,old,'')))<>length(old) then
      raise exception 'No se pudo verificar el punto de integración % (%)',i,sig;
    end if;
    execute replace(src,old,new);
  end loop;
end
$migration$;
