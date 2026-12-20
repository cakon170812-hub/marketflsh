-- Stage E. Reuse exact-source fixture A-D in the disposable transaction only.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE public.dfc_z37_points_configs (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" text NOT NULL,
  "players" smallint NOT NULL,
  "target_points" integer NOT NULL,
  "entry_fc" numeric(20,2) NOT NULL,
  "entry_diamonds" bigint NOT NULL,
  "max_negative_diamonds" bigint DEFAULT 0 NOT NULL,
  "admin_pct" numeric(5,2) NOT NULL,
  "enabled" boolean DEFAULT false NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "diamond_admin_pct" numeric DEFAULT 10 NOT NULL,
  "bots_allowed" boolean DEFAULT false NOT NULL,
  "pass_fee_fc" numeric(18,3) DEFAULT 0 NOT NULL,
  "archived_at" timestamp with time zone,
  "min_pass_balance_fc" numeric(18,3) DEFAULT 0 NOT NULL,
  "allow_short_start" boolean DEFAULT false NOT NULL,
  "scoring_mode" text DEFAULT 'unido'::text NOT NULL
);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_points_archived_disabled" CHECK (archived_at IS NULL OR NOT enabled);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_points_min_pass_balance_valid" CHECK (min_pass_balance_fc >= 0::numeric AND min_pass_balance_fc <= 10000::numeric);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_admin_pct_check" CHECK (admin_pct >= 0::numeric AND admin_pct <= 50::numeric);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_diamond_admin_pct_check" CHECK (diamond_admin_pct >= 0::numeric AND diamond_admin_pct <= 50::numeric);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_entry_diamonds_check" CHECK (entry_diamonds >= 0);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_entry_fc_check" CHECK (entry_fc >= 0::numeric);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_max_negative_diamonds_check" CHECK (max_negative_diamonds >= 0);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_name_check" CHECK (length(TRIM(BOTH FROM name)) >= 1 AND length(TRIM(BOTH FROM name)) <= 160);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_pass_fee_fc_check" CHECK (pass_fee_fc >= 0::numeric);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_pkey" PRIMARY KEY (id);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_players_check" CHECK (players >= 2 AND players <= 4);
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_scoring_mode_check" CHECK (scoring_mode = ANY (ARRAY['individual'::text, 'unido'::text]));
ALTER TABLE public.dfc_z37_points_configs ADD CONSTRAINT "dfc_z37_points_configs_target_points_check" CHECK (target_points > 0);
CREATE TABLE public.dfc_z37_points_diamond_reserves (
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "amount" bigint NOT NULL,
  "debit_key" text NOT NULL,
  "state" text NOT NULL
);
ALTER TABLE public.dfc_z37_points_diamond_reserves ADD CONSTRAINT "dfc_z37_points_diamond_reserves_amount_check" CHECK (amount > 0);
ALTER TABLE public.dfc_z37_points_diamond_reserves ADD CONSTRAINT "dfc_z37_points_diamond_reserves_debit_key_key" UNIQUE (debit_key);
ALTER TABLE public.dfc_z37_points_diamond_reserves ADD CONSTRAINT "dfc_z37_points_diamond_reserves_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_diamond_reserves ADD CONSTRAINT "dfc_z37_points_diamond_reserves_pkey" PRIMARY KEY (match_id, user_id);
ALTER TABLE public.dfc_z37_points_diamond_reserves ADD CONSTRAINT "dfc_z37_points_diamond_reserves_state_check" CHECK (state = ANY (ARRAY['reserved'::text, 'refunded'::text, 'settled'::text]));
ALTER TABLE public.dfc_z37_points_diamond_reserves ADD CONSTRAINT "dfc_z37_points_diamond_reserves_user_id_fkey" FOREIGN KEY (user_id) REFERENCES rf_profiles(id);
CREATE TABLE public.dfc_z37_points_fc_reserves (
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "amount" numeric NOT NULL,
  "status" text NOT NULL
);
ALTER TABLE public.dfc_z37_points_fc_reserves ADD CONSTRAINT "dfc_z37_points_fc_reserves_amount_check" CHECK (amount > 0::numeric);
ALTER TABLE public.dfc_z37_points_fc_reserves ADD CONSTRAINT "dfc_z37_points_fc_reserves_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_fc_reserves ADD CONSTRAINT "dfc_z37_points_fc_reserves_pkey" PRIMARY KEY (match_id, user_id);
ALTER TABLE public.dfc_z37_points_fc_reserves ADD CONSTRAINT "dfc_z37_points_fc_reserves_status_check" CHECK (status = ANY (ARRAY['reserved'::text, 'refunded'::text, 'settled'::text]));
ALTER TABLE public.dfc_z37_points_fc_reserves ADD CONSTRAINT "dfc_z37_points_fc_reserves_user_id_fkey" FOREIGN KEY (user_id) REFERENCES rf_profiles(id);
CREATE TABLE public.dfc_z37_points_payouts (
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "fc_principal" numeric DEFAULT 0 NOT NULL,
  "fc_profit" numeric DEFAULT 0 NOT NULL,
  "paid_at" timestamp with time zone,
  "diamond_principal" numeric DEFAULT 0 NOT NULL,
  "diamond_profit" numeric DEFAULT 0 NOT NULL,
  "fc_card_issued" boolean DEFAULT false NOT NULL
);
ALTER TABLE public.dfc_z37_points_payouts ADD CONSTRAINT "dfc_z37_points_payouts_fc_principal_check" CHECK (fc_principal >= 0::numeric);
ALTER TABLE public.dfc_z37_points_payouts ADD CONSTRAINT "dfc_z37_points_payouts_fc_profit_check" CHECK (fc_profit >= 0::numeric);
ALTER TABLE public.dfc_z37_points_payouts ADD CONSTRAINT "dfc_z37_points_payouts_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_payouts ADD CONSTRAINT "dfc_z37_points_payouts_pkey" PRIMARY KEY (match_id, user_id);
ALTER TABLE public.dfc_z37_points_payouts ADD CONSTRAINT "dfc_z37_points_payouts_user_id_fkey" FOREIGN KEY (user_id) REFERENCES rf_profiles(id);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_engine_hand_id_fkey" FOREIGN KEY (engine_hand_id) REFERENCES rf_domino_hands(id);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_event_type_check" CHECK (event_type = ANY (ARRAY['domino'::text, 'trancazo'::text, 'capicua'::text, 'round_pass'::text, 'tiebreak'::text]));
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_external_request_id_key" UNIQUE (external_request_id);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_one_score_per_hand" UNIQUE (engine_hand_id);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_pkey" PRIMARY KEY (id);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_points_check" CHECK (points >= 0);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_team_check" CHECK (team >= 1 AND team <= 4);
ALTER TABLE public.dfc_z37_points_events ADD CONSTRAINT "dfc_z37_points_events_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id);
CREATE OR REPLACE FUNCTION public.dfc_z37_points_reserve_diamonds()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare game public.dfc_z37_points_matches%rowtype; ref text:='points-diamond:'||gen_random_uuid();
begin
 select * into strict game from public.dfc_z37_points_matches where id=new.match_id for update;
 if game.entry_diamonds=0 or not new.charged then return new; end if;
 if game.state<>'waiting' and not (
    game.state='playing' and exists(select 1 from dfc_private.points_spectator_seats r
      where r.match_id=game.id and r.user_id=new.user_id and r.status='pending' and r.timing='next_hand')
    and not exists(select 1 from public.rf_domino_hands h where h.table_id=game.engine_table_id
      and h.status in ('playing','shuffling'))
  ) then raise exception 'Mesa de diamantes no disponible'; end if;
 insert into public.dfc_z37_points_diamond_reserves values(game.id,new.user_id,game.entry_diamonds,ref,'reserved')
 on conflict(match_id,user_id) do update set amount=excluded.amount,debit_key=excluded.debit_key,state='reserved'
 where dfc_z37_points_diamond_reserves.state='refunded';
 if not found then raise exception 'El aporte de diamantes ya está registrado'; end if;
 if exists(select 1 from public.rf_domino_bot_instances_v18 where user_id=new.user_id) then perform dfc_private.points_bot_diamonds(-game.entry_diamonds,new.user_id,ref); return new; end if;
 if not public.dfc_z9_diamond_transfer(new.user_id,null,game.entry_diamonds,ref,'DOMINO_PUNTOS_APORTE',true,jsonb_build_object('match_id',game.id)) then
  raise exception 'Aporte de diamantes duplicado';
 end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z37_points_reserve_fc()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare game public.dfc_z37_points_matches%rowtype; new_balance numeric;
begin
 select * into strict game from public.dfc_z37_points_matches where id=new.match_id for update;
 if game.entry_fc=0 or not new.charged then return new; end if;
 if game.state<>'waiting' and not (
    game.state='playing' and exists(select 1 from dfc_private.points_spectator_seats r
      where r.match_id=game.id and r.user_id=new.user_id and r.status='pending' and r.timing='next_hand')
    and not exists(select 1 from public.rf_domino_hands h where h.table_id=game.engine_table_id
      and h.status in ('playing','shuffling'))
  ) then raise exception 'La mesa no admite este aporte'; end if;
 insert into public.dfc_z37_points_fc_reserves(match_id,user_id,amount,status)
 values(game.id,new.user_id,game.entry_fc,'reserved')
 on conflict(match_id,user_id) do update set amount=excluded.amount,status='reserved'
 where dfc_z37_points_fc_reserves.status='refunded';
 if not found then raise exception 'El aporte de esta partida ya está registrado'; end if;
 if exists(select 1 from public.rf_domino_bot_instances_v18 where user_id=new.user_id) then perform public.rf_domino_bot_book_v17(-game.entry_fc,'DOMINO_PUNTOS_BOT',new.user_id,game.engine_table_id); return new; end if;
 update public.rf_profiles set balance=balance-game.entry_fc,updated_at=now()
 where id=new.user_id and balance>=game.entry_fc returning balance into new_balance;
 if not found then raise exception 'FlashCoin insuficiente para sentarse'; end if;
 insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
 values(new.user_id,-game.entry_fc,new_balance,'DOMINO_PUNTOS_APORTE','PUNTOS:'||game.id);
 return new;
end $function$
;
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
    select m.side,m.tile into v_side,v_tile from public.rf_domino_moves m
    where m.hand_id=new.id and m.user_id=new.winner_user_id and m.action in ('PLAY','AUTO_PLAY')
    order by m.id desc limit 1;
    -- The last move stores the tile in board order. The other end did not change.
    if (
       (v_side='right' and new.open_left=(v_tile->>1)::int and new.open_left<>(v_tile->>0)::int)
       or (v_side='left' and new.open_right=(v_tile->>0)::int and new.open_right<>(v_tile->>1)::int)
    ) then
      v_bonus:=30;
    end if;
  end if;
  v_points:=v_points+v_bonus;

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
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_require_entry_funds(p_user uuid, p_fc numeric, p_diamonds numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE wallet_fc numeric; wallet_diamonds numeric; missing_fc numeric:=0; missing_diamonds numeric:=0;
BEGIN
 IF p_fc>0 THEN
  SELECT p.balance INTO wallet_fc FROM public.rf_profiles p WHERE p.id=p_user FOR UPDATE;
  missing_fc:=greatest(0,p_fc-coalesce(wallet_fc,0));
 END IF;
 IF p_diamonds>0 THEN
  SELECT d.balance INTO wallet_diamonds FROM public.dfc_diamond_wallet_z9 d WHERE d.user_id=p_user FOR UPDATE;
  missing_diamonds:=greatest(0,p_diamonds-coalesce(wallet_diamonds,0));
 END IF;
 IF missing_fc>0 OR missing_diamonds>0 THEN
  RAISE EXCEPTION USING
   ERRCODE='DF004',
   MESSAGE='Saldo insuficiente para sentarte. Te faltan '||concat_ws(' y ',
     CASE WHEN missing_fc>0 THEN replace(trim_scale(missing_fc)::text,'.',',')||' FC' END,
     CASE WHEN missing_diamonds>0 THEN replace(trim_scale(missing_diamonds)::text,'.',',')||
       CASE WHEN missing_diamonds=1 THEN ' diamante' ELSE ' diamantes' END END)||'.',
   DETAIL=jsonb_build_object('missing_fc',missing_fc,'missing_diamonds',missing_diamonds)::text;
 END IF;
END;
$function$
;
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
end $function$
;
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
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z9_diamond_transfer(p_sender uuid, p_recipient uuid, p_amount numeric, p_event text, p_category text, p_require_funds boolean DEFAULT false, p_details jsonb DEFAULT '{}'::jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_count integer; r record;v_old numeric(18,3);v_new numeric(18,3);v_peak numeric(18,3);
BEGIN
 IF p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR round(p_amount,3)<>p_amount
   OR nullif(trim(p_event),'') IS NULL THEN RAISE EXCEPTION 'Transferencia de diamantes inválida';END IF;
 IF p_sender IS NOT NULL AND p_sender=p_recipient THEN RAISE EXCEPTION 'Emisor y destinatario iguales';END IF;
 -- Identificador único contra reintentos concurrentes y eventos duplicados.
 INSERT INTO public.dfc_diamond_moves_z9(event_key,sender,recipient,amount,category,details)
 VALUES(p_event,p_sender,p_recipient,p_amount,p_category,coalesce(p_details,'{}'::jsonb))
 ON CONFLICT(event_key) DO NOTHING;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_count=0 THEN RETURN false; END IF;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id)
 SELECT user_id FROM (SELECT p_sender AS user_id UNION SELECT p_recipient) ids
 WHERE user_id IS NOT NULL ON CONFLICT DO NOTHING;
 -- Bloqueos estables: reduce interbloqueos al transferir en direcciones opuestas.
 FOR r IN SELECT user_id FROM public.dfc_diamond_wallet_z9
 WHERE user_id=p_sender OR user_id=p_recipient ORDER BY user_id FOR UPDATE LOOP
   NULL;
 END LOOP;
 IF p_sender IS NOT NULL THEN
   SELECT balance INTO v_old FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_sender;
   IF p_require_funds AND v_old<p_amount THEN RAISE EXCEPTION 'Diamantes azules insuficientes';END IF;
   UPDATE public.dfc_diamond_wallet_z9 SET balance=balance-p_amount,updated_at=now() WHERE user_id=p_sender;
 END IF;
 IF p_recipient IS NOT NULL THEN
   SELECT balance,high_water INTO v_old,v_peak FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_recipient;
   v_new:=v_old+p_amount;
   UPDATE public.dfc_diamond_wallet_z9 SET balance=v_new,
      high_water=greatest(v_peak,v_new),updated_at=now() WHERE user_id=p_recipient;
   IF v_new>v_peak THEN PERFORM public.dfc_z9_level_progress(p_recipient,v_new-v_peak);END IF;
 END IF;
 RETURN true;
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_check_funds_before_confirmation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE game public.dfc_z37_points_matches%rowtype;
BEGIN
 IF EXISTS (SELECT 1 FROM public.rf_domino_bot_instances_v18 b WHERE b.user_id=NEW.user_id) THEN
  RETURN NEW;
 END IF;
 SELECT * INTO STRICT game FROM public.dfc_z37_points_matches WHERE id=NEW.match_id FOR UPDATE;
 PERFORM dfc_private.points_require_entry_funds(NEW.user_id,game.entry_fc,game.entry_diamonds);
 RETURN NEW;
END;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.points_require_confirmed_reservations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE game public.dfc_z37_points_matches%rowtype; fc numeric; diamonds numeric;
BEGIN
 SELECT * INTO STRICT game FROM public.dfc_z37_points_matches WHERE id=NEW.match_id FOR UPDATE;
 SELECT f.amount INTO fc FROM public.dfc_z37_points_fc_reserves f
 WHERE f.match_id=NEW.match_id AND f.user_id=NEW.user_id AND f.status='reserved';
 SELECT d.amount INTO diamonds FROM public.dfc_z37_points_diamond_reserves d
 WHERE d.match_id=NEW.match_id AND d.user_id=NEW.user_id AND d.state='reserved';
 IF fc IS DISTINCT FROM (CASE WHEN game.entry_fc>0 THEN game.entry_fc END)
 OR diamonds IS DISTINCT FROM (CASE WHEN game.entry_diamonds>0 THEN game.entry_diamonds END) THEN
  RAISE EXCEPTION 'No se pudo confirmar el aporte completo. Vuelve a intentar.';
 END IF;
 RETURN NEW;
END;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.set_points_pass_fee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 update public.rf_domino_configs engine
 set pass_fee=coalesce(new.pass_fee_fc,cfg.pass_fee_fc)
 from public.rf_domino_tables board,public.dfc_z37_points_configs cfg
 where board.id=new.engine_table_id and board.config_id=engine.id and cfg.id=new.config_id;
 return new;
end $function$
;
CREATE TRIGGER dfc_points_pass_fee_at_start BEFORE UPDATE OF state ON dfc_z37_points_matches FOR EACH ROW WHEN (old.state IS DISTINCT FROM new.state AND new.state = 'playing'::text) EXECUTE FUNCTION dfc_private.set_points_pass_fee();
CREATE TRIGGER dfc_z37_close_diamonds AFTER UPDATE OF state ON dfc_z37_points_matches FOR EACH ROW EXECUTE FUNCTION dfc_z37_points_process_diamonds();
CREATE TRIGGER dfc_z37_close_fc AFTER UPDATE OF state ON dfc_z37_points_matches FOR EACH ROW EXECUTE FUNCTION dfc_z37_points_close_fc();
CREATE TRIGGER dfc_z37_check_funds_before_confirmation BEFORE INSERT ON dfc_z37_points_participants FOR EACH ROW WHEN (new.charged) EXECUTE FUNCTION dfc_private.points_check_funds_before_confirmation();
CREATE TRIGGER dfc_z37_reserve_diamonds AFTER INSERT ON dfc_z37_points_participants FOR EACH ROW EXECUTE FUNCTION dfc_z37_points_reserve_diamonds();
CREATE TRIGGER dfc_z37_reserve_fc AFTER INSERT ON dfc_z37_points_participants FOR EACH ROW EXECUTE FUNCTION dfc_z37_points_reserve_fc();
CREATE TRIGGER dfc_z37_verify_reservations_after_confirmation AFTER INSERT ON dfc_z37_points_participants FOR EACH ROW WHEN (new.charged) EXECUTE FUNCTION dfc_private.points_require_confirmed_reservations();
CREATE TRIGGER dfc_z37_score_completed_hand AFTER UPDATE OF status ON rf_domino_hands FOR EACH ROW WHEN (old.status IS DISTINCT FROM new.status AND new.status = 'settled'::text) EXECUTE FUNCTION dfc_z37_record_points_hand();
-- This baseline deliberately does not create extra pass charges. Payout
-- records are checked, but card issuance/claim, replay, bots and exits
-- are not enabled: triggers outside the audited closure are omitted.
DO $points$
DECLARE cfg uuid; g uuid; v_h bigint; v_mode text; table_no integer:=10; i int; actor uuid; winner uuid; other uuid; team_no int;
 v_h_gross numeric; initial_vault numeric; expected_score int; expected_winners int; trial_failed bool;
BEGIN
 SELECT balance INTO STRICT initial_vault FROM public.dfc_z15_admin_diamond_vault WHERE id=1;
 FOREACH v_mode IN ARRAY ARRAY['individual','unido'] LOOP
   table_no:=table_no+1;
   INSERT INTO public.rf_domino_configs(id,name,mode,hand_stake,commission_pct) VALUES(table_no,'Synthetic points '||v_mode,'normal',0,0);
   INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(table_no,table_no,1);
   INSERT INTO public.dfc_z37_points_configs(name,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,pass_fee_fc,scoring_mode)
   VALUES('Synthetic '||v_mode,4,10,0.50,5,0,10,0.125,v_mode) RETURNING id INTO cfg;
   INSERT INTO public.dfc_z37_points_matches(config_id,players,target_points,entry_fc,entry_diamonds,admin_pct,diamond_admin_pct,state,engine_table_id,pass_fee_fc,scoring_mode)
   VALUES(cfg,4,10,0.50,5,0,10,'waiting',table_no,0.125,v_mode) RETURNING id INTO g;
   FOR i IN 1..4 LOOP
      actor:=('00000000-0000-0000-0000-'||lpad((table_no*10+i)::text,12,'0'))::uuid;
      IF i=1 THEN winner:=actor; ELSIF i=3 THEN other:=actor;END IF;
      INSERT INTO auth.users VALUES(actor);
      INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(actor,lpad((table_no*10+i)::text,6,'0'),20);
      INSERT INTO public.dfc_diamond_wallet_z9(user_id,balance,high_water) VALUES(actor,CASE WHEN i=1 THEN 4 ELSE 20 END,100);
      team_no:=CASE WHEN v_mode='individual' THEN i ELSE 1+((i-1)%2) END;
      IF i=1 THEN
       BEGIN
        INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) VALUES(g,actor,i,team_no,true);
        RAISE EXCEPTION 'expected missing diamond precheck';
       EXCEPTION WHEN SQLSTATE 'DF004' THEN NULL;END;
       IF (SELECT balance FROM public.rf_profiles WHERE id=actor)<>20 OR EXISTS(SELECT FROM public.dfc_z37_points_fc_reserves WHERE match_id=g AND user_id=actor)
       OR EXISTS(SELECT FROM public.dfc_z37_points_diamond_reserves WHERE match_id=g AND user_id=actor)
       THEN RAISE EXCEPTION 'partial points join';END IF;
       UPDATE public.dfc_diamond_wallet_z9 SET balance=20 WHERE user_id=actor;
      END IF;
      INSERT INTO public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) VALUES(g,actor,i,team_no,true);
      IF (SELECT balance FROM public.rf_profiles WHERE id=actor)<>19.500 OR (SELECT balance FROM public.dfc_diamond_wallet_z9 WHERE user_id=actor)<>15 THEN
       RAISE EXCEPTION 'missing exact dual entry reserves';END IF;
      INSERT INTO public.rf_domino_seats(table_id,seat_no,user_id,table_balance) VALUES(table_no,i,actor,1);
      INSERT INTO public.dfc_z16_table_diamond_wallet(seat_id,table_id,user_id)
      SELECT id,table_id,user_id FROM public.rf_domino_seats WHERE table_id=table_no AND user_id=actor;
   END LOOP;
   UPDATE public.dfc_z37_points_matches SET state='playing' WHERE id=g;
   IF (SELECT pass_fee FROM public.rf_domino_configs WHERE id=table_no)<>0.125 THEN RAISE EXCEPTION 'existing FC-only pass setup not installed';END IF;
   -- Controlled normal-engine snapshot, above actual points reservations.
   -- Each fake match makes exact last tile trigger close/score once.
   INSERT INTO public.rf_domino_hands(table_id,status,board,open_left,open_right,last_play_user_id,turn_user_id)
    VALUES(table_no,'playing','[{"a":6,"b":6}]',6,6,winner,winner) RETURNING id INTO v_h;
   INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles)
    SELECT v_h,user_id,seat_no,CASE seat_no WHEN 1 THEN '[[5,6]]'::jsonb WHEN 2 THEN '[[5,6]]'::jsonb WHEN 3 THEN '[[2,3]]'::jsonb ELSE '[[1,2]]'::jsonb END
    FROM public.rf_domino_seats WHERE table_id=table_no;
   -- No duplicate physical tile: opponent seat 2 holds a same-pip alternative.
   UPDATE public.rf_domino_hand_players SET tiles='[[6,6]]' WHERE hand_id=v_h AND seat_no=2;
   PERFORM public.rf_domino_play_internal_v11(v_h,winner,0,'right',false);
   PERFORM public.rf_domino_settle_v11(v_h,winner,'CAPICUA');
   expected_score:=CASE WHEN v_mode='individual' THEN 20 ELSE 15 END;
   expected_winners:=CASE WHEN v_mode='unido' THEN 2 ELSE 1 END;
   IF NOT EXISTS(SELECT FROM public.dfc_z37_points_matches WHERE id=g AND state='settled' AND winner_team=1 AND team_a_points=expected_score)
   OR (SELECT count(*) FROM public.dfc_z37_points_events WHERE engine_hand_id=v_h AND points=expected_score)<>1
   OR (SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=g)<>expected_winners
   OR (SELECT count(*) FROM public.dfc_z37_points_fc_reserves WHERE match_id=g AND status='settled')<>4
   OR (SELECT count(*) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=g AND state='settled')<>4
   OR EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=g AND (fc_principal<>0.500 OR diamond_principal<>5 OR paid_at IS NOT NULL))
   OR NOT EXISTS(SELECT FROM public.dfc_z37_points_payouts WHERE match_id=g AND user_id=winner AND fc_principal+fc_profit=2.0/expected_winners
      AND diamond_principal+diamond_profit=18.0/expected_winners)
   OR ((SELECT count(*) FROM public.dfc_z37_points_payouts WHERE match_id=g AND user_id=other)<>expected_winners-1)
   OR (SELECT count(*) FROM public.dfc_z15_admin_diamond_ledger WHERE event_key='points-diamond-admin:'||g)<>1
   THEN RAISE EXCEPTION 'points score, winner, split, commission, payout card staging or reserve replay: %',v_mode;END IF;
 END LOOP;
 IF (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>initial_vault+4 THEN RAISE EXCEPTION 'incorrect points diamond commissions';END IF;
END
$points$;
