-- Stage H.2: fail closed on candidate rematches while preserving legacy exits.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE OR REPLACE FUNCTION dfc_private.points_victory_opens(m dfc_z37_points_matches)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select least(m.settled_at+interval '15 seconds', (
    select min(c.completed_at) from dfc_private.points_panel_closures c
    where c.match_id=m.id and c.phase='hand' and c.is_final))
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_replay_opens(m dfc_z37_points_matches)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select least(dfc_private.points_victory_opens(m)+interval '10 seconds', (
    select c.completed_at from dfc_private.points_panel_closures c
    where c.match_id=m.id and c.hand_id=0 and c.phase='victory'))
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_replay_opens_for(m dfc_z37_points_matches, p_user uuid)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN f.match_id IS NOT NULL THEN coalesce(f.continued_at,f.legacy_until) ELSE dfc_private.points_replay_opens(m) END
  FROM (SELECT 1) seed LEFT JOIN dfc_private.points_final_players f ON f.match_id=m.id AND f.user_id=p_user
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_replay_terms(game dfc_z37_points_matches, cfg dfc_z37_points_configs)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when game.config_id='00000000-0000-0000-0000-000000000099'
   then dfc_private.points_terms(game.players,game.target_points,game.entry_fc,game.entry_diamonds,game.admin_pct,game.diamond_admin_pct,0,game.scoring_mode)
   else coalesce((
     select dfc_private.points_terms(n.players,n.target_points,n.entry_fc,n.entry_diamonds,n.admin_pct,n.diamond_admin_pct,n.pass_fee_fc,n.scoring_mode)
     from public.dfc_z37_points_matches n where n.replay_from=game.id
   ),dfc_private.points_terms(cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,cfg.pass_fee_fc,cfg.scoring_mode))
 end;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_replay_funding_required(m dfc_z37_points_matches, p_user uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.dfc_z37_points_configs c
    JOIN public.dfc_z37_points_participants p ON p.match_id=m.id
    JOIN public.rf_domino_seats s ON s.table_id=m.engine_table_id AND s.user_id=p.user_id
    WHERE c.id=m.config_id AND c.enabled AND c.players=coalesce(m.flexible_capacity,m.players)
      AND p.replay_confirmed_at IS NULL AND s.state='active' AND s.table_balance<c.min_pass_balance_fc
      AND (p_user IS NULL OR p.user_id=p_user)
      AND NOT EXISTS (SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p.user_id)
  )
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_replay_ready(m dfc_z37_points_matches)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select count(*)=m.players
  from public.dfc_z37_points_participants p
  where p.match_id=m.id and p.replay_confirmed_at is not null
    and exists(select 1 from public.rf_domino_seats s
      where s.table_id=m.engine_table_id and s.user_id=p.user_id and s.state='active')
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_replay_can_rotate(m dfc_z37_points_matches)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=m.id) THEN false
  ELSE dfc_private.points_replay_ready(m) OR CASE
    WHEN EXISTS (SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=m.id) THEN NOT EXISTS (
      SELECT 1
      FROM dfc_private.points_final_players f
      JOIN public.dfc_z37_points_participants p ON p.match_id=f.match_id AND p.user_id=f.user_id
      JOIN public.rf_domino_seats s ON s.table_id=m.engine_table_id AND s.user_id=p.user_id AND s.state='active'
      WHERE f.match_id=m.id AND NOT f.auto_mode AND p.replay_confirmed_at IS NULL
        AND NOT EXISTS (SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=p.user_id)
        AND (m.config_id<>'00000000-0000-0000-0000-000000000099' OR coalesce(f.continued_at,f.legacy_until) IS NULL
             OR coalesce(f.continued_at,f.legacy_until)+interval '10 seconds'>clock_timestamp()
             OR dfc_private.points_replay_funding_required(m,p.user_id))
    )
    ELSE dfc_private.points_replay_opens(m)+interval '10 seconds'<=clock_timestamp()
      AND NOT dfc_private.points_replay_funding_required(m)
  END END
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.confirm_points_replay_at_terms(p_match_id uuid, p_terms jsonb, p_funding_required boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare g public.dfc_z37_points_matches%rowtype; n uuid; quoted_terms jsonb; cfg public.dfc_z37_points_configs%rowtype; s public.rf_domino_seats%rowtype; uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Inicia sesión para continuar'; end if;
 select * into g from public.dfc_z37_points_matches where id=p_match_id;
 if not found then raise exception 'Partida no disponible'; end if;
 perform pg_advisory_xact_lock(hashtextextended(g.config_id::text,37));
 select * into strict g from public.dfc_z37_points_matches where id=p_match_id for update;
 IF EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=g.id)
 AND EXISTS(SELECT FROM public.dfc_z37_points_participants WHERE match_id=g.id AND user_id=uid)
 THEN RAISE EXCEPTION 'POINTS_CANDIDATE_REPLAY_NOT_VALIDATED'; END IF;
 if exists(select 1 from public.dfc_z37_points_participants where match_id=g.id and user_id=uid and replay_confirmed_at is not null) then return true; end if;
 if g.state<>'settled' or (not g.replay_v2 and g.config_id<>'00000000-0000-0000-0000-000000000099') or g.engine_table_id is null or g.settled_at is null or dfc_private.points_replay_opens_for(g,uid) is null or clock_timestamp()<dfc_private.points_replay_opens_for(g,uid)
 or (not p_funding_required and clock_timestamp()>=(dfc_private.points_replay_opens_for(g,uid)+interval '10 seconds') and not (
   g.config_id<>'00000000-0000-0000-0000-000000000099' AND EXISTS(SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=g.id AND f.user_id=uid AND NOT f.auto_mode)
 )) or not exists(select 1 from public.dfc_z37_points_configs where id=g.config_id and enabled)
 then raise exception 'La confirmación no está disponible'; end if;
 select * into s from public.rf_domino_seats where table_id=g.engine_table_id and user_id=uid and state='active' for update;
 if not found then raise exception 'Ya no tienes asiento en esta partida'; end if;
 select * into strict cfg from public.dfc_z37_points_configs where id=g.config_id and enabled for share;
 quoted_terms:=dfc_private.points_replay_terms(g,cfg);
 if (quoted_terms->>'players')::int<>coalesce(g.flexible_capacity,g.players) then
  raise exception 'Cambió el cupo de la mesa. Elige la nueva modalidad en Mesas por puntos.';
 end if;
 if quoted_terms is distinct from p_terms then
  raise exception using errcode='DF001',message='Cambiaron las condiciones. Revísalas y confirma de nuevo.';
 end if;
 if s.table_balance<cfg.min_pass_balance_fc then raise exception 'Saldo de mesa insuficiente para la revancha. Recarga primero el importe faltante.'; end if;
 if g.config_id='00000000-0000-0000-0000-000000000099' then
  update public.dfc_z37_points_participants set replay_confirmed_at=clock_timestamp()
  where match_id=g.id and user_id=uid;
  if not found then raise exception 'Ya no tienes asiento en esta partida'; end if;
  return true;
 end if;
 select id into n from public.dfc_z37_points_matches where replay_from=g.id;
 if n is null then
  insert into public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,replay_from,pass_fee_fc)
  values(g.config_id,cfg.players,cfg.target_points,cfg.entry_fc,cfg.entry_diamonds,cfg.admin_pct,cfg.diamond_admin_pct,g.id,cfg.pass_fee_fc) returning id into n;
 end if;
 insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) values(n,uid,s.seat_no,1,true);
 update public.dfc_z37_points_participants set replay_confirmed_at=clock_timestamp() where match_id=g.id and user_id=uid;
 return true;
end $function$
;
CREATE OR REPLACE FUNCTION dfc_private.confirm_points_replay_at_terms(p_match_id uuid, p_terms jsonb)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT dfc_private.confirm_points_replay_at_terms(p_match_id,p_terms,false)
$function$
;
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
 SELECT * INTO game FROM public.dfc_z37_points_matches WHERE id=p_match_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Partida no disponible'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(game.config_id::text,37));
 SELECT * INTO STRICT game FROM public.dfc_z37_points_matches WHERE id=p_match_id FOR UPDATE;
 IF game.state<>'settled' OR NOT EXISTS(
    SELECT 1 FROM public.dfc_z37_points_participants WHERE match_id=game.id AND user_id=uid
 ) THEN RAISE EXCEPTION 'La revancha no está disponible'; END IF;
 -- Gate comes before profile/seat locks, topups, or prior confirmation.
 IF p_choice IN ('check','confirm') AND EXISTS(SELECT FROM dfc_private.fixture_points_fee WHERE match_id=game.id)
 THEN
  IF p_choice='check' THEN RETURN jsonb_build_object('state','replay_currency_validation_required');END IF;
  RAISE EXCEPTION 'POINTS_CANDIDATE_REPLAY_NOT_VALIDATED';
 END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_participants
           WHERE match_id=game.id AND user_id=uid AND replay_confirmed_at IS NOT NULL) THEN
   RETURN jsonb_build_object('state','confirmed');
 END IF;
 -- Lock profile before seat, consistent with the first-join and cash-transfer flows.
 SELECT balance INTO wallet FROM public.rf_profiles WHERE id=uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Perfil sin cartera de FlashCoin'; END IF;
 SELECT * INTO seat FROM public.rf_domino_seats
 WHERE table_id=coalesce(game.engine_table_id,CASE WHEN p_choice='exit' THEN (
      SELECT f.table_id FROM dfc_private.points_final_players f
      WHERE f.match_id=game.id AND f.user_id=uid
    ) END) AND user_id=uid
   AND (state='active' OR p_choice='exit') FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','left'); END IF;
 funding_required:=dfc_private.points_replay_funding_required(game,uid);
 IF p_choice='timeout' AND game.config_id<>'00000000-0000-0000-0000-000000000099'
   AND EXISTS(SELECT 1 FROM dfc_private.points_final_players f WHERE f.match_id=game.id AND f.user_id=uid AND NOT f.auto_mode) THEN
   RETURN jsonb_build_object('state','pending');
 END IF;
 IF p_choice='exit' OR (p_choice='timeout' AND NOT funding_required
      AND clock_timestamp()>=(dfc_private.points_replay_opens_for(game,uid)+interval '10 seconds')) THEN
   IF current_setting('fixture.verify_rematch_confirm',true)='on' THEN
    PERFORM dfc_private.fixture_replay_abort_on_exit(game.id,uid);
   END IF;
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
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_points_replay_choice_terms(p_match_id uuid, p_choice text, p_terms jsonb)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT public.dfc_points_replay_choice_with_balance(p_match_id,p_choice,p_terms,0);
$function$
;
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
  if EXISTS (SELECT 1 FROM public.dfc_z37_tournament_players tp JOIN public.dfc_z37_tournaments te ON te.id=tp.tournament_id WHERE tp.user_id=s.user_id AND tp.status='registered' AND tp.entry_confirmed_at IS NOT NULL AND tp.signup_cancelled_at IS NULL AND te.state IN ('open','locked','running')) or not enabled or s.state<>'active'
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
end $function$
;
REVOKE ALL ON FUNCTION public.dfc_points_replay_choice_with_balance(uuid,text,jsonb,numeric),public.dfc_points_replay_choice_terms(uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.dfc_points_replay_choice_with_balance(uuid,text,jsonb,numeric),public.dfc_points_replay_choice_terms(uuid,text,jsonb) TO dfc_fixture_points_client;
REVOKE ALL ON FUNCTION dfc_private.confirm_points_replay_at_terms(uuid,jsonb,boolean),dfc_private.confirm_points_replay_at_terms(uuid,jsonb),dfc_private.rotate_paid_points(bigint),dfc_private.points_replay_can_rotate(public.dfc_z37_points_matches) FROM PUBLIC;
SELECT set_config('fixture.verify_rematch_guard','on',true);
