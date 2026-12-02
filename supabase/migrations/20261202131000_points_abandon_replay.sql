begin;

alter table public.dfc_z37_points_matches
  add column replay_origin_match_id uuid references public.dfc_z37_points_matches(id) on delete set null;
alter table public.dfc_z37_points_participants
  add column replay_abandoned_at timestamptz;

update public.dfc_z37_points_matches
set replay_origin_match_id = replay_from where replay_from is not null;
create unique index dfc_points_replay_origin on public.dfc_z37_points_matches(replay_origin_match_id)
where replay_origin_match_id is not null;

create function dfc_private.points_remember_replay_origin()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.replay_origin_match_id := coalesce(new.replay_origin_match_id, new.replay_from);
  return new;
end;
$$;
create trigger dfc_points_remember_replay_origin
before insert or update of replay_from on public.dfc_z37_points_matches
for each row execute function dfc_private.points_remember_replay_origin();

create function public.dfc_points_abandon_replay(p_match_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  game public.dfc_z37_points_matches%rowtype;
  next_game public.dfc_z37_points_matches%rowtype;
  player public.dfc_z37_points_participants%rowtype;
  target_table bigint;
  seat_id uuid;
begin
  if uid is null then raise exception 'Sesión requerida'; end if;
  select * into strict game from public.dfc_z37_points_matches where id = p_match_id;
  perform pg_advisory_xact_lock(hashtextextended(game.config_id::text,37));
  select * into strict game from public.dfc_z37_points_matches where id = p_match_id for update;
  select * into player from public.dfc_z37_points_participants
  where match_id = game.id and user_id = uid for update;
  if not found or game.state <> 'settled' then
    raise exception 'La revancha no está disponible';
  end if;
  if player.replay_abandoned_at is not null then return jsonb_build_object('state','left'); end if;

  select m.* into next_game from public.dfc_z37_points_matches m
  where m.replay_origin_match_id = game.id for update;
  if next_game.state in ('playing', 'settled', 'settlement_pending') then
    return jsonb_build_object('state','started');
  end if;

  target_table := coalesce(game.engine_table_id, next_game.engine_table_id, (
    select f.table_id from dfc_private.points_final_players f
    where f.match_id = game.id and f.user_id = uid
  ));
  perform 1 from public.rf_profiles where id = uid for update;
  select s.id into seat_id from public.rf_domino_seats s
  where s.table_id = target_table and s.user_id = uid for update;

  -- Once a board has rotated, only a seat in this very rematch can be released.
  if game.engine_table_id is null and seat_id is not null and (
    next_game.engine_table_id is distinct from target_table or next_game.state is distinct from 'waiting'
    or not exists (
      select 1 from public.dfc_z37_points_participants p where p.match_id = next_game.id and p.user_id = uid
    )
  ) then return jsonb_build_object('state','started'); end if;

  -- Removal from a waiting match uses its existing FlashCoin and diamond refunds.
  if next_game.state = 'waiting' then
    delete from public.dfc_z37_points_participants where match_id = next_game.id and user_id = uid;
  end if;

  update public.dfc_z37_points_participants
  set replay_confirmed_at = null, replay_abandoned_at = clock_timestamp()
  where match_id = game.id and user_id = uid;

  update dfc_private.points_spectator_seats set status = 'cancelled'
  where user_id = uid and status = 'pending'
    and (match_id = game.id or match_id = next_game.id);
  update public.rf_domino_012r_waitlist w set status = 'cancelled'
  where w.user_id = uid and w.table_id = target_table and w.status = 'waiting';

  if seat_id is not null then
    perform public.rf_domino_return_seat_v11(seat_id, 'Abandonar revancha Por puntos');
    if exists (select 1 from public.rf_domino_seats where id = seat_id) then
      raise exception 'El asiento sigue ocupado. Vuelve a tocar Abandonar.';
    end if;
  end if;
  return jsonb_build_object('state','left');
end;
$$;

revoke all on function dfc_private.points_remember_replay_origin(),
  public.dfc_points_abandon_replay(uuid) from public, anon, authenticated;
grant execute on function public.dfc_points_abandon_replay(uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.dfc_points_replay_choice_with_balance(p_match_id uuid, p_choice text, p_terms jsonb, p_add_fc numeric DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 uid uuid:=auth.uid();
 game public.dfc_z37_points_matches%rowtype;
 cfg public.dfc_z37_points_configs%rowtype;
 seat public.rf_domino_seats%rowtype;
 current_terms jsonb;
 minimum numeric;
 missing numeric;
 funding_required boolean;
 wallet numeric;
 entry numeric;
 total numeric;
 shortage_details text;
BEGIN
 IF uid IS NULL OR p_choice NOT IN ('check','confirm','exit','timeout') THEN
   RAISE EXCEPTION 'Selección de revancha inválida';
 END IF;
 IF p_choice='confirm' AND (p_add_fc IS NULL OR p_add_fc<0 OR p_add_fc>10000
                            OR round(p_add_fc,3)<>p_add_fc) THEN
   RAISE EXCEPTION 'Importe de recarga inválido';
 END IF;
 IF p_choice='exit' THEN RETURN public.dfc_points_abandon_replay(p_match_id); END IF;
 SELECT * INTO game FROM public.dfc_z37_points_matches WHERE id=p_match_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Partida no disponible'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(game.config_id::text,37));
 SELECT * INTO STRICT game FROM public.dfc_z37_points_matches WHERE id=p_match_id FOR UPDATE;
 IF game.state<>'settled' OR NOT EXISTS(
    SELECT 1 FROM public.dfc_z37_points_participants WHERE match_id=game.id AND user_id=uid
 ) THEN RAISE EXCEPTION 'La revancha no está disponible'; END IF;
 IF EXISTS (SELECT 1 FROM public.dfc_z37_points_participants
            WHERE match_id=game.id AND user_id=uid AND replay_abandoned_at IS NOT NULL) THEN
   RETURN jsonb_build_object('state','left');
 END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_participants
           WHERE match_id=game.id AND user_id=uid AND replay_confirmed_at IS NOT NULL) THEN
   RETURN jsonb_build_object('state','confirmed');
 END IF;
 -- Lock profile before seat, consistent with the first-join and cash-transfer flows.
 SELECT balance INTO wallet FROM public.rf_profiles WHERE id=uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Perfil sin cartera de FlashCoin'; END IF;
 SELECT * INTO seat FROM public.rf_domino_seats
 WHERE table_id=game.engine_table_id AND user_id=uid AND state='active' FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','left'); END IF;
 funding_required:=dfc_private.points_replay_funding_required(game,uid);
 IF p_choice='timeout' AND NOT funding_required
      AND clock_timestamp()>=(dfc_private.points_replay_opens_for(game,uid)+interval '10 seconds') THEN
   PERFORM public.rf_domino_return_seat_v11(seat.id,'Salida de la revancha Por puntos');
   IF EXISTS (SELECT 1 FROM public.rf_domino_seats WHERE id=seat.id) THEN
     RETURN jsonb_build_object('state','pending');
   END IF;
   RETURN jsonb_build_object('state','left');
 END IF;
 IF p_choice='confirm' AND dfc_private.points_replay_opens_for(game,uid) IS NULL THEN
   RAISE EXCEPTION 'Toca Continuar para abrir la revancha';
 END IF;
 IF p_choice='timeout' THEN RETURN jsonb_build_object('state','pending'); END IF;
 SELECT * INTO STRICT cfg FROM public.dfc_z37_points_configs WHERE id=game.config_id FOR SHARE;
 current_terms:=dfc_private.points_replay_terms(game,cfg);
 IF NOT cfg.enabled OR (current_terms->>'players')::integer<>coalesce(game.flexible_capacity,game.players) THEN
   IF p_choice='confirm' THEN RAISE EXCEPTION 'La revancha está cerrada. Regresa a Mesas por puntos.'; END IF;
   RETURN jsonb_build_object('state','pending');
 END IF;
 IF current_terms IS DISTINCT FROM p_terms THEN
   IF p_choice='confirm' THEN
     RAISE EXCEPTION USING errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
   END IF;
   RETURN jsonb_build_object('state','pending');
 END IF;
 minimum:=cfg.min_pass_balance_fc;
 missing:=greatest(0,minimum-coalesce(seat.table_balance,0));
 entry:=coalesce((current_terms->>'entry_fc')::numeric,0);
 total:=entry+coalesce(p_add_fc,0);
 IF p_choice='check' THEN
   RETURN jsonb_build_object('state','pending','table_balance',seat.table_balance,
                             'minimum_fc',minimum,'missing_fc',missing,'entry_fc',entry,
                             'wallet_fc',wallet);
 END IF;
 IF p_add_fc<missing THEN
   RETURN jsonb_build_object('state','topup_required','table_balance',seat.table_balance,
                             'minimum_fc',minimum,'missing_fc',missing,'entry_fc',entry);
 END IF;
 BEGIN
  PERFORM dfc_private.points_require_entry_funds(uid,total,(current_terms->>'entry_diamonds')::numeric);
 EXCEPTION WHEN SQLSTATE 'DF004' THEN
  GET STACKED DIAGNOSTICS shortage_details=PG_EXCEPTION_DETAIL;
  RETURN jsonb_build_object('state','insufficient','wallet_fc',wallet,
    'required_fc',total,'entry_fc',entry,'added_fc',p_add_fc,'message',SQLERRM)||shortage_details::jsonb;
 END;
 IF p_add_fc>0 THEN
   UPDATE public.rf_profiles SET balance=balance-p_add_fc,updated_at=now()
   WHERE id=uid AND balance >=entry+p_add_fc;
   IF NOT FOUND THEN RAISE EXCEPTION 'Saldo FlashCoin insuficiente'; END IF;
   UPDATE public.rf_domino_seats SET table_balance=table_balance+p_add_fc WHERE id=seat.id;
   PERFORM public.rf_add_ledger(uid,-p_add_fc,'DOMINO_PUNTOS_RECARGA_REvancha',
                                'Revancha '||game.id,uid);
 END IF;
 PERFORM dfc_private.confirm_points_replay_at_terms(game.id,p_terms,funding_required);
 PERFORM dfc_private.start_confirmed_points_replay(game.id);
 RETURN jsonb_build_object('state','confirmed','added_fc',p_add_fc,
            'table_balance',seat.table_balance+p_add_fc,'entry_fc',entry);
END
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_trial_replay_rotate(p_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare game public.dfc_z37_points_matches%rowtype; next_game uuid; occupant record; kept integer; enabled boolean;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('b3abde40-ea42-4a52-ab24-0ce93c090200',37)) then return; end if;
 select m.* into game from public.dfc_z37_points_matches m where engine_table_id=p_table_id
   and config_id='b3abde40-ea42-4a52-ab24-0ce93c090200' and state='settled' and entry_fc=0 and entry_diamonds=0
   and dfc_private.points_replay_can_rotate(m) for update;
 if not found then return; end if;
 select c.enabled into enabled from public.dfc_z37_points_configs c where c.id=game.config_id;

 for occupant in
   select s.id,s.state,p.replay_confirmed_at,
     exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id) as is_bot
   from public.rf_domino_seats s
   left join public.dfc_z37_points_participants p on p.match_id=game.id and p.user_id=s.user_id
   where s.table_id=p_table_id order by s.seat_no for update of s
 loop
   if not enabled or occupant.state<>'active' or occupant.is_bot or occupant.replay_confirmed_at is null then
     perform public.rf_domino_return_seat_v11(occupant.id,'Salida al terminar la partida de prueba por puntos');
   end if;
 end loop;
 select count(*) into kept from public.rf_domino_seats where table_id=p_table_id and state='active';
 update public.dfc_z37_points_matches set engine_table_id=null where id=game.id;
 insert into public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,engine_table_id,state,replay_origin_match_id)
 values(game.config_id,2,game.target_points,0,0,0,p_table_id,case when kept=2 then 'playing' else 'waiting' end,game.id)
 returning id into next_game;
 update public.rf_domino_seats set is_ready=true,last_seen_at=clock_timestamp() where table_id=p_table_id and state='active';
 insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
 select next_game,user_id,seat_no,seat_no,true from public.rf_domino_seats where table_id=p_table_id and state='active';
end $function$;

CREATE OR REPLACE FUNCTION public.dfc_points_scoreboard_victory(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  scoreboard jsonb;
  bonus jsonb;
  passes jsonb;
  origin uuid;
begin
  perform dfc_private.points_register_victory_client(p_table_id,true);
  scoreboard:=dfc_private.points_scoreboard_with_final(p_table_id);
  if scoreboard is not null then
    scoreboard:=scoreboard||coalesce(dfc_private.points_spectator_state(p_table_id),'{}'::jsonb);
  end if;
  if scoreboard is null or auth.uid() is null or not exists (
    select 1 from jsonb_array_elements(scoreboard->'players') player
    where player->'mine'='true'::jsonb
  ) then return scoreboard; end if;

  if scoreboard->>'state'='waiting' then
    select m.replay_origin_match_id into origin
    from public.dfc_z37_points_matches m
    join public.dfc_z37_points_participants p on p.match_id=m.id and p.user_id=auth.uid()
    where m.id=(scoreboard->>'match_id')::uuid and m.engine_table_id=p_table_id;
    if origin is not null then
      scoreboard:=scoreboard||jsonb_build_object('replay_abandon_origin',origin);
    end if;
  end if;

  select jsonb_build_object('bonus_points', coalesce(e.bonus_points,
      case e.event_type when 'capicua' then 30 when 'trancazo' then 0 end),
    'bonus_reason', coalesce(e.bonus_reason,
      case when e.event_type='trancazo' then 'blocked_hand' end))
  into bonus
  from public.dfc_z37_points_events e
  where e.match_id=(scoreboard->>'match_id')::uuid
    and e.engine_hand_id=(scoreboard#>>'{last_hand,id}')::bigint;
  if bonus is not null then
    scoreboard:=jsonb_set(scoreboard,'{last_hand}',scoreboard->'last_hand'||bonus);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'id',a.hand_id::text||':'||a.board_length, 'seat',a.seat,'points',a.points)
      order by a.hand_id,a.board_length),'[]'::jsonb)
  into passes
  from dfc_private.points_round_pass_awards a
  where a.match_id=(scoreboard->>'match_id')::uuid
    and a.awarded_at>statement_timestamp()-interval '8 seconds';
  return scoreboard||jsonb_build_object('round_pass_awards',passes);
end;
$function$;

commit;
