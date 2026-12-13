-- Z40.36: per-match scoring snapshot, individual or united.
ALTER TABLE public.dfc_z37_points_configs ADD COLUMN scoring_mode text NOT NULL DEFAULT 'unido' CHECK(scoring_mode IN ('individual','unido'));
ALTER TABLE public.dfc_z37_points_matches ADD COLUMN scoring_mode text NOT NULL DEFAULT 'unido' CHECK(scoring_mode IN ('individual','unido'));
ALTER TABLE public.dfc_z37_points_matches DROP CONSTRAINT dfc_z37_points_matches_winner_team_check, ADD CONSTRAINT dfc_z37_points_matches_winner_team_check CHECK(winner_team IN (1,2,3) OR (winner_team=4 AND scoring_mode='individual'));
ALTER TABLE public.dfc_z37_points_participants DROP CONSTRAINT dfc_z37_points_participants_team_check, ADD CONSTRAINT dfc_z37_points_participants_team_check CHECK(team BETWEEN 1 AND 4);
ALTER TABLE public.dfc_z37_points_events DROP CONSTRAINT dfc_z37_points_events_team_check, ADD CONSTRAINT dfc_z37_points_events_team_check CHECK(team BETWEEN 1 AND 4);
-- Preserve legacy quotes for united tables and outstanding reservations.
CREATE FUNCTION dfc_private.points_terms(p_players integer, p_target integer, p_fc numeric, p_diamonds bigint, p_admin numeric, p_diamond_admin numeric, p_pass numeric, p_scoring_mode text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO ''
AS $function$
 SELECT dfc_private.points_terms(p_players,p_target,p_fc,p_diamonds,p_admin,p_diamond_admin,p_pass)
 || CASE WHEN p_scoring_mode='individual' THEN jsonb_build_object('scoring_mode','individual') ELSE '{}'::jsonb END
$function$;
REVOKE ALL ON FUNCTION dfc_private.points_terms(integer,integer,numeric,bigint,numeric,numeric,numeric,text) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION dfc_private.snapshot_points_capacity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  SELECT c.scoring_mode INTO NEW.scoring_mode FROM public.dfc_z37_points_configs c WHERE c.id=NEW.config_id;
  IF EXISTS (
    SELECT 1 FROM public.dfc_z37_points_configs c
    WHERE c.id=NEW.config_id AND c.allow_short_start
  ) THEN
    NEW.flexible_capacity:=NEW.players;
  END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_admin_save_points(p_input jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_enabled boolean;
 v_scoring text:=p_input->>'scoring_mode';
 v_pass_fee numeric:=(p_input->>'pass_fee_fc')::numeric;
 v_id uuid; v_name text; v_players smallint; v_target int;
 v_fc numeric; v_diamonds bigint; v_limit bigint; v_pct numeric; v_min_pass numeric;
begin
 if (select auth.uid()) is null or not public.dfc_z37_is_admin() then raise exception 'Acceso no autorizado'; end if;
 IF v_scoring IS NOT NULL AND v_scoring NOT IN ('individual','unido') THEN RAISE EXCEPTION 'Modalidad de puntuación inválida'; END IF;
 v_enabled=false; -- Las nuevas configuraciones nacen deshabilitadas.
 v_name=trim(p_input->>'name');
 v_players=(p_input->>'players')::smallint;
 v_target=(p_input->>'target_points')::int;
 v_fc=(p_input->>'entry_fc')::numeric;
 v_diamonds=(p_input->>'entry_diamonds')::bigint;
 v_limit=0;
 v_pct=(p_input->>'admin_pct')::numeric; v_min_pass=(p_input->>'min_pass_balance_fc')::numeric;
 if v_name is null or v_players is null or v_target is null or v_fc is null or
    v_diamonds is null or v_limit is null or v_pct is null or
    length(v_name) not between 1 and 160 or v_players not between 2 and 4 or v_target<1 or
    (v_pass_fee is not null and (v_pass_fee<0 or v_pass_fee>999999 or round(v_pass_fee,3)<>v_pass_fee)) or
    v_fc<0 or v_diamonds<0 or v_limit<0 or v_pct not between 0 and 50 OR (v_min_pass IS NOT NULL AND (v_min_pass<0 OR v_min_pass>10000 OR round(v_min_pass,3)<>v_min_pass)) then
    raise exception 'Configuración inválida';
 end if;
 if p_input ? 'id' and p_input->>'id' is not null then
  v_id=(p_input->>'id')::uuid;
  -- Serialize visibility changes with seating, bot admission and rematch rotation.
  perform pg_advisory_xact_lock(hashtextextended(v_id::text,37));
  IF v_scoring IS NOT NULL AND EXISTS(SELECT 1 FROM public.dfc_z37_points_configs c WHERE c.id=v_id AND c.scoring_mode<>v_scoring) AND EXISTS(
    SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.config_id=v_id AND ((m.state='waiting' AND EXISTS(SELECT 1 FROM public.dfc_z37_points_participants p WHERE p.match_id=m.id)) OR EXISTS(SELECT 1 FROM dfc_private.points_spectator_seats r WHERE r.match_id=m.id AND r.status='pending'))
  ) THEN RAISE EXCEPTION 'Hay asientos o reservas pendientes. Cambia la puntuación cuando termine esa espera.'; END IF;
  v_enabled:=NULL; -- Guardar reglas no cambia la visibilidad.
  IF v_enabled IS FALSE THEN
   perform pg_advisory_xact_lock(hashtextextended(v_id::text,37));
   if exists(
     select 1 from public.dfc_z37_points_matches m
     join public.dfc_z37_points_participants p on p.match_id=m.id
     join public.dfc_z37_points_configs c on c.id=m.config_id and c.enabled
     where m.config_id=v_id and m.state='waiting' and m.replay_from is null
   ) then
     raise exception 'Hay jugadores esperando. La mesa seguirá visible hasta que comience la partida o se desocupe.';
   end if;
  END IF;
  update public.dfc_z37_points_configs
  set scoring_mode=coalesce(v_scoring,scoring_mode),allow_short_start=coalesce((p_input->>'allow_short_start')::boolean,allow_short_start),min_pass_balance_fc=coalesce(v_min_pass,min_pass_balance_fc),pass_fee_fc=coalesce(v_pass_fee,pass_fee_fc),bots_allowed=coalesce((p_input->>'bots_allowed')::boolean,bots_allowed),name=v_name,players=v_players,target_points=v_target,entry_fc=v_fc,
      entry_diamonds=v_diamonds,max_negative_diamonds=v_limit,admin_pct=v_pct,diamond_admin_pct=coalesce((p_input->>'diamond_admin_pct')::numeric,diamond_admin_pct),
      enabled=coalesce(v_enabled,enabled),updated_at=now()
  where id=v_id and archived_at is null;
  if not found then raise exception 'Mesa por puntos no encontrada'; end if;
 else
  insert into public.dfc_z37_points_configs(scoring_mode,allow_short_start,min_pass_balance_fc,pass_fee_fc,bots_allowed,name,players,target_points,entry_fc,entry_diamonds,max_negative_diamonds,admin_pct,diamond_admin_pct,enabled)
  values(coalesce(v_scoring,'unido'),coalesce((p_input->>'allow_short_start')::boolean,false),coalesce(v_min_pass,0),coalesce(v_pass_fee,0),coalesce((p_input->>'bots_allowed')::boolean,false),v_name,v_players,v_target,v_fc,v_diamonds,v_limit,v_pct,coalesce((p_input->>'diamond_admin_pct')::numeric,v_pct),coalesce(v_enabled,false)) returning id into v_id;
 end if;
 return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_waiting_board_eligible(board dfc_z37_points_matches, cfg dfc_z37_points_configs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select board.state='waiting' and board.replay_from is null and board.scoring_mode=cfg.scoring_mode and (
  exists(select 1 from public.dfc_z37_points_participants p where p.match_id=board.id)
  or (board.players=cfg.players and board.target_points=cfg.target_points and board.entry_fc=cfg.entry_fc
      and board.entry_diamonds=cfg.entry_diamonds and board.admin_pct=cfg.admin_pct
      and board.diamond_admin_pct=cfg.diamond_admin_pct)
 );
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_points_catalog_terms()
 RETURNS TABLE(id uuid, name text, terms jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select c.id,c.name,dfc_private.points_terms(coalesce(waiting.players,c.players),
   coalesce(waiting.target_points,c.target_points),coalesce(waiting.entry_fc,c.entry_fc),coalesce(waiting.entry_diamonds,c.entry_diamonds),
   coalesce(waiting.admin_pct,c.admin_pct),coalesce(waiting.diamond_admin_pct,c.diamond_admin_pct),coalesce(waiting.pass_fee_fc,c.pass_fee_fc),coalesce(waiting.scoring_mode,c.scoring_mode))
 from public.dfc_z37_points_configs c
 left join lateral (
   select m.* from public.dfc_z37_points_matches m
   where m.config_id=c.id and dfc_private.points_waiting_board_eligible(m,c)
     and dfc_private.points_board_can_join(m)
   order by exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id) desc,
            m.created_at,m.id limit 1
 ) waiting on true
 where c.enabled=true order by c.created_at desc limit 100
$function$;

CREATE OR REPLACE FUNCTION dfc_private.join_points_at_terms(p_config uuid, p_request uuid, p_terms jsonb, p_table bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 uid uuid:=auth.uid();
 cfg public.dfc_z37_points_configs%rowtype;
 game public.dfc_z37_points_matches%rowtype;
 previous_match uuid;
 table_key bigint;
 seat_number smallint;
 seated integer;
 bot_seat uuid;
 pass_balance numeric;
begin
 if uid is null or p_request is null then raise exception 'Inicia sesión para sentarte'; end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,38));
 perform pg_advisory_xact_lock(hashtextextended(p_config::text,37));
 select match_id into previous_match from public.dfc_z37_paid_entry_requests
 where user_id=uid and request_id=p_request;
 select m.* into game from public.dfc_z37_points_matches m
 join public.dfc_z37_points_participants p on p.match_id=m.id and p.user_id=uid
 join public.rf_domino_seats s on s.table_id=m.engine_table_id and s.user_id=uid and s.state='active'
 where m.config_id=p_config and m.state in ('waiting','playing','settled')
 and (previous_match is null or m.id=previous_match)
 order by m.created_at desc limit 1 for update of m;
 if found then
   insert into public.dfc_z37_paid_entry_requests values(uid,p_request,game.id) on conflict do nothing;
   return jsonb_build_object('state',game.state,'table_id',game.engine_table_id);
 end if;
 if previous_match is not null then
   raise exception using errcode='DF005',message='Esta confirmación ya fue usada. Vuelve a seleccionar la mesa.';
 end if;
 if exists(select 1 from dfc_private.points_spectator_seats where user_id=uid and status='pending') then
   raise exception 'Cancela tu solicitud de asiento antes de entrar a otra mesa.';
 end if;
 if exists(select 1 from public.rf_domino_seats where user_id=uid) then
   raise exception 'Sal de tu mesa actual antes de sentarte';
 end if;
 select * into cfg from public.dfc_z37_points_configs where id=p_config and enabled and players between 2 and 4
 and id<>'b3abde40-ea42-4a52-ab24-0ce93c090200' for share;
 if not found then raise exception 'Mesa por puntos no disponible'; end if;
 select m.* into game from public.dfc_z37_points_matches m
 where m.config_id=cfg.id and dfc_private.points_waiting_board_eligible(m,cfg)
   and dfc_private.points_board_can_join(m)
   and (p_table is null or m.engine_table_id=p_table)
 order by exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id) desc,
          m.created_at,m.id
 limit 1 for update;
 if not found and p_table is not null then
   raise exception using errcode='DF002',message='Este tablero cambió o ya no admite asientos. Revisa el catálogo.';
 end if;
 if not found then
   insert into public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct)
   values(cfg.id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct)
   returning * into game;
 end if;
 if dfc_private.points_terms(coalesce(game.players,cfg.players),
   coalesce(game.target_points,cfg.target_points),coalesce(game.entry_fc,cfg.entry_fc),coalesce(game.entry_diamonds,cfg.entry_diamonds),
   coalesce(game.admin_pct,cfg.admin_pct),coalesce(game.diamond_admin_pct,cfg.diamond_admin_pct),coalesce(game.pass_fee_fc,cfg.pass_fee_fc),game.scoring_mode) is distinct from p_terms then
   raise exception using errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
 end if;
 if game.pass_fee_fc is null then
   update public.dfc_z37_points_matches set pass_fee_fc=cfg.pass_fee_fc where id=game.id;
 end if;
 table_key:=public.dfc_z37_prepare_points_table_internal(game.id);
 select n into seat_number from generate_series(1,game.players) n where not exists(
   select 1 from public.rf_domino_seats where table_id=table_key and seat_no=n
 ) order by n limit 1;
 if seat_number is null then
   select s.id,s.seat_no into bot_seat,seat_number
   from public.rf_domino_seats s
   join public.rf_domino_bot_instances_v18 b on b.table_id=s.table_id and b.user_id=s.user_id
   where s.table_id=table_key and s.state='active'
   order by s.seat_no desc limit 1 for update of s;
   if found then
     perform public.rf_domino_return_seat_v11(bot_seat,'Prioridad de asiento para jugador en Por puntos');
   end if;
 end if;
 if seat_number is null then raise exception 'La mesa está llena'; end if;
 select coalesce((select amount from dfc_private.points_join_funds_context
                  where transaction_id=txid_current() and user_id=uid),0)
 into pass_balance;
 if pass_balance<cfg.min_pass_balance_fc then
   raise exception 'Debes reservar por lo menos % FC para pagar pases',cfg.min_pass_balance_fc;
 end if;
 if pass_balance>0 then
   perform dfc_private.points_require_entry_funds(uid,game.entry_fc+pass_balance,game.entry_diamonds);
 end if;
 insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready)
 values(table_key,uid,seat_number,0,'active',true);
 -- A confirmed user's chosen pass fund is transferred exactly once here,
 -- before the point-match participant/reservation triggers can start play.
 if pass_balance>0 then
   update public.rf_profiles p set balance=p.balance-pass_balance,updated_at=now()
   where p.id=uid and p.balance>=pass_balance;
   if not found then raise exception 'FlashCoin insuficiente para saldo de pases'; end if;
   update public.rf_domino_seats s set table_balance=s.table_balance+pass_balance
   where s.table_id=table_key and s.user_id=uid;
   perform public.rf_add_ledger(uid,-pass_balance,
      'DOMINO_PUNTOS_SALDO_PASES','Mesa por puntos '||table_key,uid);
 end if;
 insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged)
 values(game.id,uid,seat_number,1,true);
 insert into public.dfc_z37_paid_entry_requests values(uid,p_request,game.id);
 if cfg.bots_allowed then
   perform dfc_private.seat_points_bot(table_key);
 end if;
 select * into strict game from public.dfc_z37_points_matches where id=game.id;
 if game.state='playing' then
   return jsonb_build_object('state',game.state,'table_id',table_key);
 end if;
 select count(*) into seated from public.dfc_z37_points_participants where match_id=game.id;
 if seated>=2 then
   update public.dfc_z37_points_matches
   set starts_at=dfc_private.points_start_time(table_key,game.players,seated,starts_at)
   where id=game.id;
   perform dfc_private.start_waiting_points_match(cfg.id,table_key);
   select * into strict game from public.dfc_z37_points_matches where id=game.id;
 end if;
 return jsonb_build_object('state',game.state,'table_id',table_key);
end;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_points_join_terms(p_config uuid, p_request uuid, p_terms jsonb, p_table bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg public.dfc_z37_points_configs%rowtype; current_terms jsonb; result jsonb;
begin
 if auth.uid() is null then raise exception 'Inicia sesión para sentarte'; end if;
 if p_config='b3abde40-ea42-4a52-ab24-0ce93c090200' then
   perform pg_advisory_xact_lock(hashtextextended(p_config::text,37));
   select * into cfg from public.dfc_z37_points_configs c where c.id=p_config and c.enabled for share;
   if not found then raise exception 'Mesa de prueba fuera de servicio'; end if;
   if p_table is null then
     select q.terms into current_terms from public.dfc_z37_points_catalog_terms() q where q.id=p_config;
   else
     select dfc_private.points_terms(coalesce(m.players,cfg.players),
   coalesce(m.target_points,cfg.target_points),coalesce(m.entry_fc,cfg.entry_fc),coalesce(m.entry_diamonds,cfg.entry_diamonds),
   coalesce(m.admin_pct,cfg.admin_pct),coalesce(m.diamond_admin_pct,cfg.diamond_admin_pct),coalesce(m.pass_fee_fc,cfg.pass_fee_fc),m.scoring_mode) into current_terms
     from public.dfc_z37_points_matches m where m.config_id=p_config and m.engine_table_id=p_table and m.state='waiting';
   end if;
   if current_terms is null or current_terms is distinct from p_terms then
     raise exception using errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
   end if;
   result:=public.dfc_z37_points_join_engine(p_config,p_request);
 else
   result:=dfc_private.join_points_at_terms(p_config,p_request,p_terms,p_table);
 end if;
 if p_table is not null and (result->>'table_id')::bigint is distinct from p_table then
   raise exception 'Este tablero ya no admite asientos';
 end if;
 return result;
end $function$;

CREATE OR REPLACE FUNCTION dfc_private.points_replay_terms(game dfc_z37_points_matches, cfg dfc_z37_points_configs)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when game.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200'
   then dfc_private.points_terms(game.players,game.target_points,game.entry_fc,game.entry_diamonds,game.admin_pct,game.diamond_admin_pct,0,game.scoring_mode)
   else coalesce((
     select dfc_private.points_terms(n.players,n.target_points,n.entry_fc,n.entry_diamonds,n.admin_pct,n.diamond_admin_pct,n.pass_fee_fc,n.scoring_mode)
     from public.dfc_z37_points_matches n where n.replay_from=game.id
   ),dfc_private.points_terms(cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,cfg.pass_fee_fc,cfg.scoring_mode))
 end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_legacy_replay_terms(p_match uuid, p_pass numeric)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select dfc_private.points_terms(g.players,g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,p_pass,g.scoring_mode)
 from public.dfc_z37_points_matches g where g.id=p_match;
$function$;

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
 terms:=dfc_private.points_terms(src.players,src.target_points,src.entry_fc,src.entry_diamonds,src.admin_pct,src.diamond_admin_pct,coalesce(src.pass_fee_fc,cfg.pass_fee_fc),src.scoring_mode);
 select m.* into dst from public.dfc_z37_points_matches m
 where m.config_id=src.config_id and m.id<>src.id and m.engine_table_id is not null
 and m.state='waiting' and m.replay_from is null and dfc_private.points_waiting_board_eligible(m,cfg)
 and dfc_private.points_terms(m.players,m.target_points,m.entry_fc,m.entry_diamonds,m.admin_pct,m.diamond_admin_pct,coalesce(m.pass_fee_fc,cfg.pass_fee_fc),m.scoring_mode)=terms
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
end $function$;

CREATE OR REPLACE FUNCTION dfc_private.points_spectator_terms(g dfc_z37_points_matches)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select dfc_private.points_terms(coalesce(g.flexible_capacity,g.players)::int,
    g.target_points,g.entry_fc,g.entry_diamonds,g.admin_pct,g.diamond_admin_pct,
    coalesce(g.pass_fee_fc,c.pass_fee_fc),g.scoring_mode)
  from public.dfc_z37_points_configs c
  where c.id=g.config_id and c.enabled and c.archived_at is null and c.scoring_mode=g.scoring_mode
    and ((c.players=3 and coalesce(g.flexible_capacity,g.players)=3)
      or (c.players=4 and coalesce(g.flexible_capacity,g.players)=4))
$function$;

CREATE OR REPLACE FUNCTION dfc_private.points_spectator_position(p_table bigint)
 RETURNS TABLE(seat_no smallint, timing text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select n::smallint,
    'next_match'::text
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

CREATE OR REPLACE FUNCTION dfc_private.points_activate_spectator_seats(p_table bigint, p_previous uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  g public.dfc_z37_points_matches%rowtype;
  r dfc_private.points_spectator_seats%rowtype;
  current_terms jsonb;
  pos smallint;
  selected_team smallint;
  minimum numeric;
  seated integer;
begin
  -- All new admissions wait until a complete match ends.
  IF p_previous IS NULL THEN RETURN; END IF;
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
      select n::smallint into pos from generate_series(1,coalesce(g.flexible_capacity,g.players)) n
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
      where r.table_id=p_table and r.match_id=g.id and r.status='pending'),'[]'::jsonb)
  )
  from public.dfc_z37_points_matches g
  cross join lateral (select dfc_private.points_spectator_terms(g) as terms) a
  where g.engine_table_id=p_table and auth.uid() is not null
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_points_live_boards()
 RETURNS TABLE(config_id uuid, table_id text, state text, can_join boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select m.config_id,m.engine_table_id::text,m.state,
   dfc_private.points_waiting_board_eligible(m,c) and
   dfc_private.points_board_can_join(m)
 from public.dfc_z37_points_matches m
 join public.dfc_z37_points_configs c on c.id=m.config_id and c.enabled
 where auth.uid() is not null and m.engine_table_id is not null and m.scoring_mode=c.scoring_mode and (m.state='playing' or dfc_private.points_waiting_board_eligible(m,c))
 order by m.created_at desc,m.id desc;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.start_waiting_points_match(p_config uuid, p_table bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE game public.dfc_z37_points_matches%rowtype; seated integer; result jsonb;
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended(p_config::text,37)) THEN RETURN false; END IF;
 SELECT m.* INTO game FROM public.dfc_z37_points_matches m
 JOIN public.dfc_z37_points_configs c ON c.id=m.config_id AND c.enabled
 WHERE m.config_id=p_config AND m.state='waiting'
   AND m.starts_at<=clock_timestamp() AND m.engine_table_id=p_table
 ORDER BY m.created_at LIMIT 1 FOR UPDATE OF m;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT count(*) INTO seated FROM public.dfc_z37_points_participants p
 JOIN public.rf_domino_seats s ON s.user_id=p.user_id AND s.table_id=game.engine_table_id AND s.state='active'
 WHERE p.match_id=game.id AND p.charged;
 IF seated<2 OR seated>game.players OR (seated<>game.players AND game.flexible_capacity IS NULL) THEN
  UPDATE public.dfc_z37_points_matches SET starts_at=NULL WHERE id=game.id;
  RETURN false;
 END IF;
 -- Keep the table waiting and eligible for the next server cycle.
 -- The contribution check must use the roster that actually starts.
 game.players:=seated;
 IF NOT dfc_private.points_contributions_ready(game) THEN
  RETURN false;
 END IF;
 -- Keep the confirmed seats if the previous hand is still being shown.
 BEGIN
 UPDATE public.dfc_z37_points_participants p
 SET team=CASE WHEN seated=4 AND game.scoring_mode='unido' THEN 1+mod(p.seat_number+1,2) ELSE ranked.position END
 FROM (
  SELECT user_id,row_number() OVER (ORDER BY seat_number) AS position
  FROM public.dfc_z37_points_participants WHERE match_id=game.id
 ) ranked WHERE p.match_id=game.id AND p.user_id=ranked.user_id;
 UPDATE public.dfc_z37_points_matches SET state='playing',players=seated,starts_at=NULL WHERE id=game.id;
 result:=public.rf_domino_try_start_v189(game.engine_table_id);
 IF result->>'status'='celebration_pending' THEN
  RAISE SQLSTATE 'DF003';
 END IF;
 IF NOT coalesce((result->>'started')::boolean,false) THEN
  RAISE EXCEPTION 'No se pudo iniciar la partida: %',result;
 END IF;
 RETURN true;
 EXCEPTION WHEN SQLSTATE 'DF003' THEN
  RETURN false;
 END;
END;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_record_points_hand()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_match public.dfc_z37_points_matches%rowtype;
  v_team smallint;
  v_points integer;
  v_total integer;
  v_bonus integer:=0;
  v_bonus_reason text;
  v_side text;
  v_tile jsonb;
begin
  if new.status <> 'settled' or old.status is not distinct from new.status
     or new.winner_user_id is null
     or coalesce(new.winner_reason,'') not in ('ULTIMA_FICHA','CAPICUA','TRANQUE_MENOS_PUNTOS') then
    return new;
  end if;

  select m.* into v_match
  from public.dfc_z37_points_matches m
  where m.engine_table_id=new.table_id and m.state='playing'
  for update;
  if not found then return new; end if;

  select p.team into v_team
  from public.dfc_z37_points_participants p
  where p.match_id=v_match.id and p.user_id=new.winner_user_id and p.charged;
  if not found then return new; end if;

  select coalesce(sum(public.rf_domino_tiles_pips_v11(hp.tiles)),0)
  into v_points
  from public.rf_domino_hand_players hp
  join public.dfc_z37_points_participants p
    on p.match_id=v_match.id and p.user_id=hp.user_id and p.charged
  where hp.hand_id=new.id
    and (new.winner_reason='TRANQUE_MENOS_PUNTOS' or p.team<>v_team);

  if new.winner_reason='TRANQUE_MENOS_PUNTOS' then
    v_bonus_reason:='blocked_hand';
  elsif new.winner_reason='CAPICUA' then
    v_bonus_reason:='different_ends_required';
  end if;

  if new.winner_reason in ('ULTIMA_FICHA','CAPICUA') and jsonb_array_length(new.board)>1 then
    select p.points_individual into v_total from public.dfc_z37_points_participants p
    where p.match_id=v_match.id and p.user_id=new.winner_user_id;
    if v_match.players<>3 and v_match.scoring_mode<>'individual' then
      v_total:=case v_team when 1 then v_match.team_a_points else v_match.team_b_points end;
    end if;
    select m.side,m.tile into v_side,v_tile from public.rf_domino_moves m
    where m.hand_id=new.id and m.user_id=new.winner_user_id and m.action in ('PLAY','AUTO_PLAY')
    order by m.id desc limit 1;
    -- The last move stores the tile in board order. The other end did not change.
    if (
       (v_side='right' and new.open_left=(v_tile->>1)::int and new.open_left<>(v_tile->>0)::int)
       or (v_side='left' and new.open_right=(v_tile->>0)::int and new.open_right<>(v_tile->>1)::int)
    ) then
      if v_total+30<v_match.target_points then
        v_bonus:=30;
      else
        v_bonus_reason:='target_reached';
      end if;
    end if;
  end if;
  v_points:=v_points+v_bonus;
  if v_points<=0 and v_bonus_reason is null then return new; end if;

  insert into public.dfc_z37_points_events
    (match_id,external_request_id,user_id,team,event_type,points,engine_hand_id,bonus_points,bonus_reason)
  values(v_match.id,pg_catalog.gen_random_uuid(),new.winner_user_id,v_team,
    case when new.winner_reason='TRANQUE_MENOS_PUNTOS' then 'trancazo' when v_bonus>0 then 'capicua' else 'domino' end,
    v_points,new.id,case when v_bonus>0 or v_bonus_reason is not null then v_bonus end,
    case when v_bonus=0 then v_bonus_reason end)
  on conflict (engine_hand_id) do nothing;
  if not found or v_points<=0 then return new; end if;

  update public.dfc_z37_points_participants
  set points_individual=points_individual+v_points
  where match_id=v_match.id and user_id=new.winner_user_id;

  if v_match.players=3 or v_match.scoring_mode='individual' then
    select p.points_individual into strict v_total
    from public.dfc_z37_points_participants p
    where p.match_id=v_match.id and p.user_id=new.winner_user_id;
  else
    v_total:=(case v_team when 1 then v_match.team_a_points else v_match.team_b_points end)+v_points;
  end if;

  update public.dfc_z37_points_matches
  set team_a_points=team_a_points+case when v_team=1 then v_points else 0 end,
      team_b_points=team_b_points+case when v_team=2 then v_points else 0 end,
      winner_team=case when v_total>=target_points then v_team else winner_team end,
      state=case when v_total>=target_points then 'settled' else state end,
      settled_at=case when v_total>=target_points then now() else settled_at end
  where id=v_match.id;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION dfc_private.credit_points_opening_pass()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE game public.dfc_z37_points_matches%rowtype;
 player public.dfc_z37_points_participants%rowtype;
 score int;
BEGIN
 IF new.last_play_user_id IS NULL OR new.status<>'playing'
    OR jsonb_array_length(new.board)<>1 OR old.consecutive_passes<>0 OR new.consecutive_passes<>1
    OR new.turn_user_id IS NULL OR new.turn_user_id=new.last_play_user_id THEN RETURN new; END IF;
 SELECT * INTO game FROM public.dfc_z37_points_matches
 WHERE engine_table_id=new.table_id AND state='playing' AND players BETWEEN 2 AND 4 FOR UPDATE;
 IF NOT FOUND THEN RETURN new; END IF;
 SELECT * INTO player FROM public.dfc_z37_points_participants
 WHERE match_id=game.id AND user_id=new.last_play_user_id AND charged;
 IF NOT FOUND THEN RETURN new; END IF;
 -- La meta se conserva: una bonificación por sí sola no termina la partida,
 -- igual que las bonificaciones existentes de capicúa y pase redondo.
 score:=CASE WHEN game.players=3 OR game.scoring_mode='individual' THEN player.points_individual WHEN player.team=1 THEN game.team_a_points ELSE game.team_b_points END;
 IF score+30>=game.target_points THEN RETURN new; END IF;
 INSERT INTO dfc_private.points_opening_pass_awards(match_id,hand_id,seat,points)
 VALUES(game.id,new.id,player.seat_number,30) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN new; END IF;
 UPDATE public.dfc_z37_points_participants SET points_individual=points_individual+30
 WHERE match_id=game.id AND user_id=player.user_id;
 UPDATE public.dfc_z37_points_matches SET
 team_a_points=team_a_points+CASE WHEN player.team=1 THEN 30 ELSE 0 END,
 team_b_points=team_b_points+CASE WHEN player.team=2 THEN 30 ELSE 0 END
 WHERE id=game.id;
 RETURN new;
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.credit_points_round_pass()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 game public.dfc_z37_points_matches%rowtype;
 player public.dfc_z37_points_participants%rowtype;
 score integer;
begin
 if new.last_play_user_id is null then return new; end if;
 select * into game from public.dfc_z37_points_matches
 where engine_table_id=new.table_id and state='playing' and players in (3,4) for update;
 if not found or new.consecutive_passes<>game.players-1 then return new; end if;
 select * into player from public.dfc_z37_points_participants
 where match_id=game.id and user_id=new.last_play_user_id and charged;
 if not found then return new; end if;
 score:=case when game.players=3 OR game.scoring_mode='individual' then player.points_individual
     when player.team=1 then game.team_a_points else game.team_b_points end;
 if score+30>=game.target_points then return new; end if;

 insert into dfc_private.points_round_pass_awards(match_id,hand_id,board_length,seat,points)
 values (game.id,new.id,jsonb_array_length(new.board),player.seat_number,30)
 on conflict do nothing;
 if not found then return new; end if;

 update public.dfc_z37_points_participants set points_individual=points_individual+30
 where match_id=game.id and user_id=player.user_id;
 update public.dfc_z37_points_matches
 set team_a_points=team_a_points+case when player.team=1 then 30 else 0 end,
     team_b_points=team_b_points+case when player.team=2 then 30 else 0 end
 where id=game.id;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_points_blocked_winner(p_hand_id bigint)
 RETURNS uuid
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with players as (
   select hp.user_id,hp.seat_no,
     public.rf_domino_tiles_pips_v11(hp.tiles) as pips,
     case when m.players=4 AND m.scoring_mode='unido' then p.team end as team
   from public.rf_domino_hand_players hp
   join public.rf_domino_hands h on h.id=hp.hand_id
   left join public.dfc_z37_points_matches m on m.engine_table_id=h.table_id and m.state='playing'
   left join public.dfc_z37_points_participants p on p.match_id=m.id and p.user_id=hp.user_id
   where hp.hand_id=p_hand_id
 ), last_play as (
   select move.user_id from public.rf_domino_moves move
   where move.hand_id=p_hand_id and move.action in ('PLAY','AUTO_PLAY')
   order by move.id desc limit 1
 )
 select player.user_id
 from players player
 order by case when player.team is not null then sum(player.pips) over (partition by player.team)
               else player.pips end,
          case when player.user_id=(select user_id from last_play) then 0 else 1 end,
          player.pips,
          player.seat_no
 limit 1;
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_points_close_fc()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 prize_user uuid; entries integer; gross numeric; commission numeric; principal numeric;
winners integer; winner record; net numeric; share numeric; payment numeric;
begin
 if new.state=old.state or new.entry_fc=0 then return new; end if;
 if new.state='cancelled' then
  perform public.dfc_z37_points_release_fc(new.id);
  return new;
 end if;
 if new.state<>'settled' then return new; end if;
 select count(*),sum(r.amount) into entries,gross from public.dfc_z37_points_fc_reserves r
 where r.match_id=new.id and r.status='reserved';
 if entries<>new.players or gross<>new.entry_fc*new.players then
  raise exception 'Aportes de FlashCoin de la partida incompletos';
 end if;
 select count(*) into winners
 from public.dfc_z37_points_participants p
 join public.dfc_z37_points_fc_reserves r using(match_id,user_id)
 where p.match_id=new.id and p.team=new.winner_team and r.status='reserved';
 if winners<>(case when new.players=4 AND new.scoring_mode='unido' then 2 else 1 end) then
  raise exception 'La cantidad de ganadores no coincide con los puestos de la partida';
 end if;
 commission:=round(gross*new.admin_pct/100,3);
 net:=gross-commission;
 share:=trunc(net/winners,3);
 for winner in
  select p.user_id,r.amount
  from public.dfc_z37_points_participants p
  join public.dfc_z37_points_fc_reserves r using(match_id,user_id)
  where p.match_id=new.id and p.team=new.winner_team and r.status='reserved'
  order by p.seat_number
 loop
  prize_user:=coalesce(prize_user,winner.user_id);
  payment:=share;
  if winner.user_id=prize_user then payment:=payment+net-share*winners; end if;
  principal:=least(winner.amount,payment);
  insert into public.dfc_z37_points_payouts(match_id,user_id,fc_principal,fc_profit)
  values(new.id,winner.user_id,principal,payment-principal)
  on conflict(match_id,user_id) do update
   set fc_principal=excluded.fc_principal,fc_profit=excluded.fc_profit;
 end loop;
 update public.dfc_z37_points_fc_reserves set status='settled' where match_id=new.id and status='reserved';
 if commission>0 then
   perform public.rf_domino_credit_admin_v11(commission,'DOMINO_PUNTOS_COMISION','PUNTOS:'||new.id,prize_user);
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION public.dfc_z37_points_process_diamonds()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prize_user uuid; gross numeric; entries int; commission numeric; principal numeric; admin_balance numeric;
winners integer; winner record; net numeric; share numeric; payment numeric;
begin
 if tg_op='DELETE' then
  if exists(select 1 from public.dfc_z37_points_matches where id=old.match_id and state='waiting' and entry_diamonds>0) then
   perform public.dfc_z37_points_refund_diamonds(old.match_id,old.user_id);
  end if;
  return old;
 end if;
 if new.state=old.state or new.entry_diamonds=0 then return new; end if;
 if new.state='cancelled' then perform public.dfc_z37_points_refund_diamonds(new.id,null); return new; end if;
 if new.state<>'settled' then return new; end if;
 select count(*),sum(amount) into entries,gross from public.dfc_z37_points_diamond_reserves where match_id=new.id and state='reserved';
 if entries<>new.players or gross<>new.entry_diamonds*new.players then
  raise exception 'Aportes de diamantes de la partida incompletos';
 end if;
 select count(*) into winners
 from public.dfc_z37_points_participants p
 join public.dfc_z37_points_diamond_reserves r using(match_id,user_id)
 where p.match_id=new.id and p.team=new.winner_team and r.state='reserved';
 if winners<>(case when new.players=4 AND new.scoring_mode='unido' then 2 else 1 end) then
  raise exception 'La cantidad de ganadores no coincide con los puestos de la partida';
 end if;
 commission:=round(gross*new.diamond_admin_pct/100,3);
 net:=gross-commission;
 share:=trunc(net/winners,3);
 for winner in
  select p.user_id,r.amount
  from public.dfc_z37_points_participants p
  join public.dfc_z37_points_diamond_reserves r using(match_id,user_id)
  where p.match_id=new.id and p.team=new.winner_team and r.state='reserved'
  order by p.seat_number
 loop
  prize_user:=coalesce(prize_user,winner.user_id);
  payment:=share;
  if winner.user_id=prize_user then payment:=payment+net-share*winners; end if;
  principal:=least(winner.amount,payment);
  insert into public.dfc_z37_points_payouts(match_id,user_id,diamond_principal,diamond_profit)
  values(new.id,winner.user_id,principal,payment-principal)
  on conflict(match_id,user_id) do update
   set diamond_principal=excluded.diamond_principal,diamond_profit=excluded.diamond_profit;
 end loop;
 update public.dfc_z37_points_diamond_reserves set state='settled' where match_id=new.id and state='reserved';
 if commission>0 then
  update public.dfc_z15_admin_diamond_vault set balance=balance+commission,updated_at=clock_timestamp()
  where id=1 returning balance into strict admin_balance;
  insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id)
  values('points-diamond-admin:'||new.id,commission,admin_balance,'DOMINO_PUNTOS_COMISION',prize_user);
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION dfc_private.issue_points_fc_card()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE payout record; paid_balance numeric;
BEGIN
 INSERT INTO dfc_private.points_final_players(match_id,user_id,seat_number,table_id,place,table_balance,auto_mode)
 SELECT new.id,p.user_id,p.seat_number,new.engine_table_id,
   dense_rank() OVER (ORDER BY (p.team IS NOT DISTINCT FROM new.winner_team) DESC,
     CASE WHEN new.players=4 AND new.scoring_mode='unido' THEN CASE p.team WHEN 1 THEN new.team_a_points ELSE new.team_b_points END
          ELSE p.points_individual END DESC),
   s.table_balance,
   (p.absent_at IS NOT NULL OR coalesce(ctrl.auto_mode,false)) AND NOT EXISTS (
     SELECT 1 FROM public.rf_domino_moves move
     WHERE move.hand_id=(
       SELECT max(e.engine_hand_id) FROM public.dfc_z37_points_events e WHERE e.match_id=new.id
     ) AND move.user_id=p.user_id AND move.action IN ('PLAY','PASS')
   )
 FROM public.dfc_z37_points_participants p
 LEFT JOIN public.rf_domino_seats s ON s.table_id=new.engine_table_id AND s.user_id=p.user_id
 LEFT JOIN public.dfc_z11_seat_control ctrl ON ctrl.table_id=new.engine_table_id AND ctrl.user_id=p.user_id
 WHERE p.match_id=new.id
 ON CONFLICT (match_id,user_id) DO NOTHING;

 FOR payout IN
   SELECT p.* FROM public.dfc_z37_points_payouts p
   JOIN dfc_private.points_final_players f USING(match_id,user_id)
   WHERE p.match_id=new.id AND f.auto_mode AND p.paid_at IS NULL AND NOT p.fc_card_issued
     AND NOT EXISTS (SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p.user_id)
   ORDER BY p.user_id FOR UPDATE OF p
 LOOP
   IF payout.fc_principal+payout.fc_profit>0 THEN
     UPDATE public.rf_profiles SET balance=balance+payout.fc_principal+payout.fc_profit,updated_at=clock_timestamp()
     WHERE id=payout.user_id RETURNING balance INTO STRICT paid_balance;
     INSERT INTO public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
     VALUES(payout.user_id,payout.fc_principal+payout.fc_profit,paid_balance,
       'DOMINO_PUNTOS_PREMIO_AUTOMATICO','PUNTOS-AUTO:'||new.id||':'||payout.user_id);
   END IF;
   IF payout.diamond_principal+payout.diamond_profit>0 THEN
     PERFORM public.dfc_z9_diamond_transfer(NULL,payout.user_id,payout.diamond_principal+payout.diamond_profit,
       'points-diamond-auto:'||new.id||':'||payout.user_id,'DOMINO_PUNTOS_PREMIO_AUTOMATICO',false,'{}');
   END IF;
   UPDATE public.dfc_z37_points_payouts SET paid_at=clock_timestamp()
   WHERE match_id=new.id AND user_id=payout.user_id;
 END LOOP;

 insert into public.dfc_z31_gift_cards(points_match_id,recipient_id,amount,origin_name,origin_detail,expires_at,points_full_prize)
 select new.id,p.user_id,p.fc_principal+p.fc_profit,'Premio de mesa por puntos',c.name,
 case when e.expiry_days is not null then clock_timestamp()+make_interval(days=>e.expiry_days) end,true
 from public.dfc_z37_points_payouts p
 join public.dfc_z37_points_configs c on c.id=new.config_id
 left join dfc_private.z32_gift_expiry_config e on e.id=1
 where p.match_id=new.id and p.paid_at is null and p.fc_principal+p.fc_profit>0
 and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=p.user_id)
 on conflict do nothing;
 update public.dfc_z37_points_payouts p set fc_card_issued=true where p.match_id=new.id and exists(select 1 from public.dfc_z31_gift_cards g where g.points_match_id=p.match_id and g.recipient_id=p.user_id and g.points_full_prize);
 return new;
end
$function$;

CREATE OR REPLACE FUNCTION dfc_private.cup_credit_points_match()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p record; v_points integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled) THEN RETURN NEW; END IF;
 IF NEW.state<>'settled' OR OLD.state IS NOT DISTINCT FROM NEW.state OR NEW.winner_team IS NULL THEN RETURN NEW; END IF;
 FOR p IN SELECT user_id,points_individual FROM public.dfc_z37_points_participants
 WHERE match_id=NEW.id AND charged AND team=NEW.winner_team ORDER BY user_id
 LOOP
   v_points:=CASE WHEN NEW.players=4 AND NEW.scoring_mode='unido' THEN CASE NEW.winner_team WHEN 1 THEN NEW.team_a_points ELSE NEW.team_b_points END ELSE p.points_individual END;
   IF v_points>=NEW.target_points THEN
     PERFORM dfc_private.cup_credit_score(p.user_id,'match',NEW.id::text,'points',v_points);
   END IF;
 END LOOP;
 RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION dfc_private.points_scoreboard_with_final(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select jsonb_build_object(
  'entry_terms',dfc_private.points_terms(coalesce(m.players,c.players),
   coalesce(m.target_points,c.target_points),coalesce(m.entry_fc,c.entry_fc),coalesce(m.entry_diamonds,c.entry_diamonds),
   coalesce(m.admin_pct,c.admin_pct),coalesce(m.diamond_admin_pct,c.diamond_admin_pct),coalesce(m.pass_fee_fc,c.pass_fee_fc),m.scoring_mode),
  'scoring_mode',m.scoring_mode,'points_are_paired',m.players=4 AND m.scoring_mode='unido',
  'config_id',m.config_id,'table_name',c.name,'pass_fee_fc',coalesce(m.pass_fee_fc,c.pass_fee_fc),
  'replay_can_confirm',c.enabled and (replay.terms->>'players')::int=coalesce(m.flexible_capacity,m.players),
  'replay_closed_reason',case when not c.enabled then 'disabled' when (replay.terms->>'players')::int<>coalesce(m.flexible_capacity,m.players) then 'capacity' end,
  'replay_terms',case when m.state='settled' and viewer.is_participant then replay.terms end,
  'replay_pass_fee_fc',(replay.terms->>'pass_fee_fc')::numeric,
  'can_join',c.enabled and dfc_private.points_waiting_board_eligible(m,c) and
    dfc_private.points_board_can_join(m),
  'my_prize',(select jsonb_build_object('id',g.id,'amount',g.amount,'redeemed',g.redeemed_at is not null) from public.dfc_z31_gift_cards g where g.points_match_id=m.id and g.recipient_id=auth.uid() and g.points_full_prize),
  'allow_short_start',m.flexible_capacity is not null,
  'waiting_for_next',c.enabled and m.flexible_capacity is not null and m.state in ('playing','settled') and not viewer.is_participant,
  'capacity',coalesce(m.flexible_capacity,m.players),'entry_fc',m.entry_fc,'entry_diamonds',m.entry_diamonds,'starts_at',m.starts_at,'match_id',m.id,'target',m.target_points,'state',m.state,'winner_team',m.winner_team,
  'replay_seat_released',m.state='settled' and not exists(
     select 1 from public.rf_domino_seats s where s.table_id=m.engine_table_id and s.user_id=auth.uid() and s.state='active'
  ),
  'replay_fc_missing',case when m.state='settled' and (replay.terms->>'entry_fc')::numeric>0
    then greatest(0,(replay.terms->>'entry_fc')::numeric-coalesce((select u.balance from public.rf_profiles u where u.id=auth.uid()),0)) else 0 end,
  'verifying_contributions',CASE WHEN m.state='waiting' AND (
    SELECT count(*) FROM public.dfc_z37_points_participants p
    JOIN public.rf_domino_seats s
      ON s.table_id=m.engine_table_id AND s.user_id=p.user_id AND s.state='active'
    WHERE p.match_id=m.id AND p.charged
  )=m.players THEN NOT dfc_private.points_contributions_ready(m) ELSE false END,
  'live_pot_fc',coalesce((select sum(r.amount) from public.dfc_z37_points_fc_reserves r where r.match_id=m.id and r.status='reserved'),0),
  'live_pot_diamonds',coalesce((select sum(r.amount) from public.dfc_z37_points_diamond_reserves r where r.match_id=m.id and r.state='reserved'),0),
  'pot_fc',coalesce((select sum(p.fc_principal+p.fc_profit) from public.dfc_z37_points_payouts p where p.match_id=m.id),0),
  'pot_diamonds',coalesce((select sum(p.diamond_principal+p.diamond_profit) from public.dfc_z37_points_payouts p where p.match_id=m.id),0),
  'victory_manual',viewer.is_participant AND EXISTS (SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=m.id),
  'victory_auto',viewer.is_participant AND EXISTS (SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=m.id AND f.user_id=auth.uid() AND f.auto_mode),
  'replay_opens',case when viewer.is_participant and m.state='settled' and (m.replay_v2 or m.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200') then dfc_private.points_replay_opens_for(m,auth.uid()) end,
  'replay_funding_required',viewer.is_participant and m.state='settled' and dfc_private.points_replay_funding_required(m,auth.uid()),
  'replay_deadline',case when viewer.is_participant and m.state='settled' and (m.replay_v2 or m.config_id='b3abde40-ea42-4a52-ab24-0ce93c090200') then dfc_private.points_replay_opens_for(m,auth.uid())+interval '10 seconds' end,
  'match_settled_at',case when viewer.is_participant and m.state='settled' then m.settled_at end,
  'victory_opens',case when viewer.is_participant and m.state='settled' then dfc_private.points_victory_opens(m) end,
  'victory_closed',viewer.is_participant and (exists (
    SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=m.id AND f.user_id=auth.uid() AND f.continued_at IS NOT NULL
  ) OR exists(
    select 1 from dfc_private.points_panel_closures c where c.match_id=m.id and c.hand_id=0
      and c.phase='victory' and auth.uid()=any(c.closed_by))),
  'server_time',statement_timestamp(),
  'my_table_funding',case when viewer.is_participant then (
    select jsonb_build_object('table_balance',s.table_balance,'wallet_fc',profile.balance,
      'missing_fc',greatest(0,c.min_pass_balance_fc-s.table_balance))
    from public.rf_domino_seats s
    join public.rf_profiles profile on profile.id=s.user_id
    where s.table_id=m.engine_table_id and s.user_id=auth.uid() and s.state='active'
  ) end,
  'replay_confirmed',exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id and p.user_id=auth.uid() and p.replay_confirmed_at is not null),
  'players',coalesce((
    select jsonb_agg(jsonb_build_object('seat',p.seat_number,'team',p.team,
      'avatar',CASE WHEN viewer.is_participant AND m.state='settled' THEN u.avatar_url END,
      'place',f.place,'final_table_balance',f.table_balance,
      'points',case when m.players=4 AND m.scoring_mode='unido' then case p.team when 1 then m.team_a_points else m.team_b_points end else p.points_individual end,'mine',p.user_id=auth.uid(),
      'name',coalesce(nullif(trim(concat_ws(' ',u.first_name,u.last_name)),''),'Jugador '||p.seat_number))
      order by p.seat_number)
    from public.dfc_z37_points_participants p left join public.rf_profiles u on u.id=p.user_id
    left join dfc_private.points_final_players f on f.match_id=p.match_id and f.user_id=p.user_id and viewer.is_participant
    where p.match_id=m.id
  ),'[]'::jsonb),
  'last_hand',case when viewer.is_participant then (
    select jsonb_build_object('id',h.id::text,'settled_at',h.settled_at,'closed',exists(
        select 1 from dfc_private.points_panel_closures c where c.match_id=m.id and c.hand_id=h.id
          and c.phase='hand' and auth.uid()=any(c.closed_by)), 'points',e.points,'kind',e.event_type,
      'seat',winner.seat_number,'deciding_tile',(
         select mv.tile from public.rf_domino_moves mv where mv.hand_id=h.id and mv.action in ('PLAY','AUTO_PLAY')
         order by mv.id desc limit 1
      ),'remaining',coalesce((
         select jsonb_agg(jsonb_build_object('seat',p.seat_number,'tiles',hp.tiles,
            'points',public.rf_domino_tiles_pips_v11(hp.tiles)) order by p.seat_number)
         from public.rf_domino_hand_players hp
         join public.dfc_z37_points_participants p on p.match_id=m.id and p.user_id=hp.user_id
         where hp.hand_id=h.id
      ),'[]'::jsonb))
    from public.dfc_z37_points_events e join public.rf_domino_hands h on h.id=e.engine_hand_id and h.status='settled'
    join public.dfc_z37_points_participants winner on winner.match_id=m.id and winner.user_id=e.user_id
    where e.match_id=m.id order by h.id desc limit 1
  ) end)
 from public.dfc_z37_points_matches m
 join public.dfc_z37_points_configs c on c.id=m.config_id
 cross join lateral (select exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id and p.user_id=auth.uid()) as is_participant) viewer
 cross join lateral (select dfc_private.points_replay_terms(m,c) as terms) replay
 where auth.uid() is not null and (
   (m.engine_table_id=p_table_id and m.state in ('waiting','playing','settled')
      and (viewer.is_participant or (c.enabled and m.state in ('waiting','playing','settled'))))
   or (m.engine_table_id is null and m.state='settled' and m.settled_at>statement_timestamp()-interval '1 day'
     and exists (select 1 from dfc_private.points_final_players f
       where f.match_id=m.id and f.table_id=p_table_id and f.user_id=auth.uid() and f.auto_mode))
 )
 order by (m.engine_table_id is not null and viewer.is_participant) desc, viewer.is_participant desc, m.created_at desc
 limit 1;
$function$;

CREATE OR REPLACE FUNCTION public.rf_domino_settle_v11(p_hand_id bigint, p_winner uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hand public.rf_domino_hands;
  v_cfg public.rf_domino_configs;
  v_win_seat integer;
  v_player_count integer;
  v_prize numeric(18,3);
  v_share numeric(18,3);
  v_rec record;
  v_partner_seat integer;
  v_credit numeric(18,3);
  v_balance_after numeric(18,3);
begin
  IF EXISTS(SELECT 1 FROM public.rf_domino_hands h
    JOIN public.rf_domino_012n_matches m ON m.table_id=h.table_id AND m.status='active'
    WHERE h.id=p_hand_id) THEN
    PERFORM public.rf_domino_012n_settle_points(p_hand_id,p_winner,p_reason);
    RETURN;
  END IF;
  select dh.*
  into v_hand
  from public.rf_domino_hands dh
  where dh.id=p_hand_id
    and dh.status<>'settled'
  for update;

  if not found then
    return;
  end if;

  select dc.*
  into v_cfg
  from public.rf_domino_tables dt
  join public.rf_domino_configs dc on dc.id=dt.config_id
  where dt.id=v_hand.table_id;

  select hp.seat_no
  into v_win_seat
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id
    and hp.user_id=p_winner;

  select count(*)
  into v_player_count
  from public.rf_domino_hand_players hp
  where hp.hand_id=v_hand.id;

  v_prize:=round(greatest(v_hand.pot-v_hand.commission,0),3);

  if v_player_count=4 and not exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=v_hand.table_id and m.state='playing' and m.scoring_mode='individual') then
    v_partner_seat:=case
      v_win_seat
      when 1 then 3
      when 3 then 1
      when 2 then 4
      else 2
    end;
    v_share:=round(v_prize/2,3);

    for v_rec in
      select hp.user_id,hp.seat_no,hp.left_table
      from public.rf_domino_hand_players hp
      where hp.hand_id=v_hand.id
        and hp.seat_no in (v_win_seat,v_partner_seat)
    loop
      if v_rec.left_table or not exists(
        select 1
        from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id
      ) then
        update public.rf_profiles p
        set balance=p.balance+v_share,
            updated_at=now()
        where p.id=v_rec.user_id
        returning p.balance into v_balance_after;

        perform public.rf_add_ledger(
          v_rec.user_id,
          v_share,
          'DOMINO_PREMIO',
          'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
          auth.uid()
        );
      else
        update public.rf_domino_seats ds
        set table_balance=ds.table_balance+v_share
        where ds.table_id=v_hand.table_id
          and ds.user_id=v_rec.user_id;
      end if;
    end loop;

    -- Redondeo de 0.001, si existiera, queda para el ganador principal.
    if v_share*2<v_prize then
      v_credit:=v_prize-v_share*2;
      if exists(
        select 1 from public.rf_domino_seats ds
        where ds.table_id=v_hand.table_id and ds.user_id=p_winner
      ) then
        update public.rf_domino_seats
        set table_balance=table_balance+v_credit
        where table_id=v_hand.table_id and user_id=p_winner;
      else
        update public.rf_profiles
        set balance=balance+v_credit,updated_at=now()
        where id=p_winner;
        perform public.rf_add_ledger(
          p_winner,v_credit,'DOMINO_PREMIO',
          'Ajuste de premio Dominó · Mano '||v_hand.id,auth.uid()
        );
      end if;
    end if;
  else
    if exists(
      select 1
      from public.rf_domino_seats ds
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner
    ) then
      update public.rf_domino_seats ds
      set table_balance=ds.table_balance+v_prize
      where ds.table_id=v_hand.table_id
        and ds.user_id=p_winner;
    else
      update public.rf_profiles p
      set balance=p.balance+v_prize,
          updated_at=now()
      where p.id=p_winner
      returning p.balance into v_balance_after;

      perform public.rf_add_ledger(
        p_winner,
        v_prize,
        'DOMINO_PREMIO',
        'Premio de Dominó acreditado fuera de la mesa · Mano '||v_hand.id,
        auth.uid()
      );
    end if;
  end if;

  -- Devuelve el saldo de mesa en custodia a todo jugador que salió,
  -- gane o pierda. El premio se maneja arriba por separado.
  for v_rec in
    select hp.user_id,hp.detached_balance
    from public.rf_domino_hand_players hp
    where hp.hand_id=v_hand.id
      and hp.left_table=true
      and hp.detached_balance<>0
  loop
    perform dfc_private.settle_pass_wallet(v_rec.user_id,v_rec.detached_balance);

    perform public.rf_add_ledger(
      v_rec.user_id,
      v_rec.detached_balance,
      case when v_rec.detached_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,
      'Saldo liquidado al finalizar mano · Mano '||v_hand.id,
      auth.uid()
    );

    update public.rf_domino_hand_players hp
    set detached_balance=0
    where hp.hand_id=v_hand.id
      and hp.user_id=v_rec.user_id;
  end loop;

  update public.rf_domino_hands dh
  set status='settled',
      winner_user_id=p_winner,
      winner_reason=p_reason,
      settled_at=now(),
      turn_user_id=null,
      turn_deadline=null
  where dh.id=v_hand.id;

  insert into public.rf_domino_moves(hand_id,user_id,action,amount)
  values(v_hand.id,p_winner,'WIN',v_prize);

  -- Atrás/Dejar la mano conserva su semántica anterior:
  -- sale al lobby y devuelve saldo al finalizar la mano.
  for v_rec in
    select ds.id
    from public.rf_domino_seats ds
    where ds.table_id=v_hand.table_id
      and (ds.state='leave_after_hand' or (
        ds.table_balance<0 and not exists(
          select 1 from public.dfc_z37_points_matches m
          where m.engine_table_id=v_hand.table_id and m.state='playing'
        )
      ))
  loop
    perform public.rf_domino_return_seat_v11(
      v_rec.id,
      'Salida después de mano de dominó'
    );
  end loop;
end
$function$;

UPDATE dfc_private.points_spectator_seats SET timing='next_match' WHERE status='pending' AND timing='next_hand';
