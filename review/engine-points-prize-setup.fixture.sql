-- Stage H setup: install inspected award paths before the genuine Stage G
-- terminal hand. Dedicated synthetic PostgreSQL server, no external dispatch.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Not disposable engine fixture';END IF;END $guard$;
CREATE TABLE dfc_private.cup_exchanges (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "request_id" uuid NOT NULL,
  "package_id" uuid,
  "points" bigint NOT NULL,
  "diamonds" integer NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "claimed_at" timestamp with time zone
);
CREATE TABLE dfc_private.points_final_players (
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "seat_number" smallint NOT NULL,
  "table_id" bigint,
  "place" integer NOT NULL,
  "table_balance" numeric,
  "auto_mode" boolean NOT NULL,
  "continued_at" timestamp with time zone,
  "legacy_until" timestamp with time zone,
  "manual_client" boolean DEFAULT false NOT NULL
);
CREATE TABLE dfc_private.z32_gift_expiry_config (
  "id" smallint NOT NULL,
  "expiry_days" integer,
  "updated_by" uuid,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
CREATE TABLE public.dfc_z11_seat_control (
  "user_id" uuid NOT NULL,
  "table_id" bigint NOT NULL,
  "auto_mode" boolean DEFAULT false NOT NULL,
  "updated_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);
CREATE TABLE public.dfc_z31_gift_campaigns (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "request_id" uuid NOT NULL,
  "administrator_id" uuid,
  "amount" numeric(18,3) NOT NULL,
  "audience_all" boolean NOT NULL,
  "audience_ids" text[] DEFAULT '{}'::text[] NOT NULL,
  "recipient_count" integer NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);
CREATE TABLE public.dfc_z31_gift_cards (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "campaign_id" uuid,
  "recipient_id" uuid NOT NULL,
  "amount" numeric(18,3) NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "redeemed_at" timestamp with time zone,
  "expires_at" timestamp with time zone,
  "expired_at" timestamp with time zone,
  "expired_acknowledged_at" timestamp with time zone,
  "refund_at" timestamp with time zone,
  "origin_name" text,
  "origin_detail" text,
  "trash_cleared_at" timestamp with time zone,
  "points_match_id" uuid,
  "points_full_prize" boolean DEFAULT false NOT NULL,
  "tournament_id" uuid,
  "refund_tournament_id" uuid
);
CREATE TABLE public.dfc_z37_points_diamond_cards (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "match_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "amount" numeric NOT NULL,
  "origin" text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "claimed_at" timestamp with time zone
);
ALTER TABLE dfc_private.cup_exchanges ADD CONSTRAINT "cup_exchanges_diamonds_check" CHECK (diamonds >= 1 AND diamonds <= 1000000);
ALTER TABLE dfc_private.cup_exchanges ADD CONSTRAINT "cup_exchanges_pkey" PRIMARY KEY (id);
ALTER TABLE dfc_private.cup_exchanges ADD CONSTRAINT "cup_exchanges_points_check" CHECK (points > 0);
ALTER TABLE dfc_private.cup_exchanges ADD CONSTRAINT "cup_exchanges_user_id_request_id_key" UNIQUE (user_id, request_id);
ALTER TABLE dfc_private.points_final_players ADD CONSTRAINT "points_final_players_pkey" PRIMARY KEY (match_id, user_id);
ALTER TABLE dfc_private.z32_gift_expiry_config ADD CONSTRAINT "z32_gift_expiry_config_expiry_days_check" CHECK (expiry_days = ANY (ARRAY[1, 3, 7, 15, 30]));
ALTER TABLE dfc_private.z32_gift_expiry_config ADD CONSTRAINT "z32_gift_expiry_config_id_check" CHECK (id = 1);
ALTER TABLE dfc_private.z32_gift_expiry_config ADD CONSTRAINT "z32_gift_expiry_config_pkey" PRIMARY KEY (id);
ALTER TABLE public.dfc_z11_seat_control ADD CONSTRAINT "dfc_z11_seat_control_pkey" PRIMARY KEY (user_id);
ALTER TABLE public.dfc_z31_gift_campaigns ADD CONSTRAINT "dfc_z31_gift_campaigns_amount_check" CHECK (amount > 0::numeric AND amount = round(amount, 3));
ALTER TABLE public.dfc_z31_gift_campaigns ADD CONSTRAINT "dfc_z31_gift_campaigns_pkey" PRIMARY KEY (id);
ALTER TABLE public.dfc_z31_gift_campaigns ADD CONSTRAINT "dfc_z31_gift_campaigns_recipient_count_check" CHECK (recipient_count >= 1 AND recipient_count <= 10000);
ALTER TABLE public.dfc_z31_gift_campaigns ADD CONSTRAINT "dfc_z31_gift_campaigns_request_id_key" UNIQUE (request_id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_gift_one_points_prize" UNIQUE (points_match_id, recipient_id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_gift_single_origin" CHECK (num_nonnulls(campaign_id, points_match_id, tournament_id, refund_tournament_id) = 1);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_refund_once" UNIQUE (refund_tournament_id, recipient_id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_amount_check" CHECK (amount > 0::numeric);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_campaign_id_recipient_id_key" UNIQUE (campaign_id, recipient_id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_pkey" PRIMARY KEY (id);
ALTER TABLE public.dfc_z37_points_diamond_cards ADD CONSTRAINT "dfc_z37_points_diamond_cards_amount_check" CHECK (amount > 0::numeric);
ALTER TABLE public.dfc_z37_points_diamond_cards ADD CONSTRAINT "dfc_z37_points_diamond_cards_match_id_user_id_key" UNIQUE (match_id, user_id);
ALTER TABLE public.dfc_z37_points_diamond_cards ADD CONSTRAINT "dfc_z37_points_diamond_cards_pkey" PRIMARY KEY (id);
ALTER TABLE dfc_private.cup_exchanges ADD CONSTRAINT "cup_exchanges_user_id_fkey" FOREIGN KEY (user_id) REFERENCES rf_profiles(id);
ALTER TABLE dfc_private.points_final_players ADD CONSTRAINT "points_final_players_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id) ON DELETE CASCADE;
ALTER TABLE public.dfc_z11_seat_control ADD CONSTRAINT "dfc_z11_seat_control_user_id_fkey" FOREIGN KEY (user_id) REFERENCES rf_profiles(id) ON DELETE CASCADE;
ALTER TABLE public.dfc_z31_gift_campaigns ADD CONSTRAINT "dfc_z31_gift_campaigns_administrator_id_fkey" FOREIGN KEY (administrator_id) REFERENCES rf_profiles(id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_campaign_id_fkey" FOREIGN KEY (campaign_id) REFERENCES dfc_z31_gift_campaigns(id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_points_match_id_fkey" FOREIGN KEY (points_match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_recipient_id_fkey" FOREIGN KEY (recipient_id) REFERENCES rf_profiles(id);
ALTER TABLE public.dfc_z37_tournaments ADD CONSTRAINT dfc_z37_tournaments_pkey PRIMARY KEY (id);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT "dfc_z31_gift_cards_tournament_id_fkey" FOREIGN KEY (tournament_id) REFERENCES dfc_z37_tournaments(id);
ALTER TABLE public.dfc_z37_points_diamond_cards ADD CONSTRAINT "dfc_z37_points_diamond_cards_match_id_fkey" FOREIGN KEY (match_id) REFERENCES dfc_z37_points_matches(id);
ALTER TABLE public.dfc_z37_points_diamond_cards ADD CONSTRAINT "dfc_z37_points_diamond_cards_user_id_fkey" FOREIGN KEY (user_id) REFERENCES rf_profiles(id);
CREATE INDEX points_final_players_auto_table_idx ON dfc_private.points_final_players USING btree (user_id, table_id, match_id) WHERE auto_mode;
CREATE INDEX dfc_z31_campaigns_admin_idx ON public.dfc_z31_gift_campaigns USING btree (administrator_id, created_at DESC);
CREATE INDEX dfc_z31_gift_cards_pending_expiry_idx ON public.dfc_z31_gift_cards USING btree (expires_at) WHERE ((redeemed_at IS NULL) AND (expires_at IS NOT NULL));
CREATE UNIQUE INDEX dfc_z39_one_tournament_chest_per_player ON public.dfc_z31_gift_cards USING btree (tournament_id, recipient_id) WHERE (tournament_id IS NOT NULL);
CREATE INDEX dfc_z40_opened_gifts_idx ON public.dfc_z31_gift_cards USING btree (recipient_id, redeemed_at DESC, id) WHERE (redeemed_at IS NOT NULL);
CREATE INDEX dfc_z31_cards_pending_idx ON public.dfc_z31_gift_cards USING btree (recipient_id, created_at) WHERE (redeemed_at IS NULL);
CREATE INDEX dfc_z40_diamond_cards_user_idx ON public.dfc_z37_points_diamond_cards USING btree (user_id, created_at DESC);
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
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_z37_points_pay_on_exit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare payout record; wallet numeric; days integer;
begin
 if tg_op='UPDATE' and (new.state='active' or new.state=old.state) then return new; end if;
 for payout in
   select p.*,c.name room from public.dfc_z37_points_payouts p
   join public.dfc_z37_points_matches m on m.id=p.match_id and m.engine_table_id=old.table_id and m.state='settled'
   join public.dfc_z37_points_configs c on c.id=m.config_id
   where p.user_id=old.user_id and p.paid_at is null
   for update of p
 loop
   if exists(select 1 from public.rf_domino_bot_instances_v18 where user_id=payout.user_id) then
    if payout.fc_principal+payout.fc_profit>0 then perform public.rf_domino_bot_book_v17(payout.fc_principal+payout.fc_profit,'DOMINO_PUNTOS_BOT',payout.user_id,old.table_id); end if;
    if payout.diamond_principal+payout.diamond_profit>0 then perform dfc_private.points_bot_diamonds(payout.diamond_principal+payout.diamond_profit,payout.user_id,'points-bot-prize:'||payout.match_id||':'||payout.user_id); end if;
    update public.dfc_z37_points_payouts set paid_at=clock_timestamp() where match_id=payout.match_id and user_id=payout.user_id;
    continue;
   end if;
   if not payout.fc_card_issued then
   if payout.fc_principal>0 then
    update public.rf_profiles set balance=balance+payout.fc_principal,updated_at=now()
     where id=payout.user_id returning balance into strict wallet;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
     values(payout.user_id,payout.fc_principal,wallet,'DOMINO_PUNTOS_RETORNO_APORTE','PUNTOS:'||payout.match_id);
   end if;
   if payout.fc_profit>0 then
    select expiry_days into days from dfc_private.z32_gift_expiry_config where id=1;
    insert into public.dfc_z31_gift_cards(points_match_id,recipient_id,amount,origin_name,origin_detail,expires_at)
    values(payout.match_id,payout.user_id,payout.fc_profit,'Premio de mesa por puntos',payout.room,
     case when days is not null then now()+make_interval(days=>days) end);
   end if;
   end if;
   if payout.diamond_principal>0 and not public.dfc_z9_diamond_transfer(null,payout.user_id,payout.diamond_principal,
      'points-diamond-principal:'||payout.match_id||':'||payout.user_id,'DOMINO_PUNTOS_RETORNO_APORTE',false,'{}') then
    raise exception 'Aporte de diamantes ya devuelto';
   end if;
   if payout.diamond_profit>0 then
    insert into public.dfc_z37_points_diamond_cards(match_id,user_id,amount,origin)
    values(payout.match_id,payout.user_id,payout.diamond_profit,'Premio · '||payout.room);
   end if;
   update public.dfc_z37_points_payouts set paid_at=clock_timestamp() where match_id=payout.match_id and user_id=payout.user_id;
 end loop;
 if tg_op='DELETE' then return old; end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION dfc_private.z32_set_new_card_expiry()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_days integer;
begin
 if new.expires_at is null then
  select expiry_days into v_days from dfc_private.z32_gift_expiry_config where id=1;
  if v_days is not null then new.expires_at:=coalesce(new.created_at,now())+(v_days||' days')::interval;end if;
 end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_lab_gift_redeem_v008(p_gift_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_user uuid:=auth.uid(); v_card public.dfc_z31_gift_cards%rowtype;
 v_balance numeric; v_ref text;
begin
 if v_user is null then raise exception 'Debes iniciar sesión'; end if;
 select * into v_card from public.dfc_z31_gift_cards
 where id=p_gift_id and recipient_id=v_user for update;
 if not found then raise exception 'Tarjeta no encontrada'; end if;
 if v_card.redeemed_at is not null then
  return jsonb_build_object('ok',false,'gift_id',v_card.id,'already_redeemed',true);
 end if;
 if v_card.refund_at is not null or (v_card.expires_at is not null and v_card.expires_at <= clock_timestamp()) then
   update public.dfc_z31_gift_cards
   set expired_at=coalesce(expired_at,clock_timestamp()),
       expired_acknowledged_at=coalesce(expired_acknowledged_at,clock_timestamp())
   where id=v_card.id;
   return jsonb_build_object('ok',false,'gift_id',v_card.id,
    'expired',true,'message','Esta tarjeta FlashCoin ha vencido por caducidad.');
 end if;
 update public.rf_profiles set balance=balance+v_card.amount,updated_at=now()
 where id=v_user returning balance into v_balance;
 if not found then raise exception 'Perfil inexistente'; end if;
 update public.dfc_z31_gift_cards set redeemed_at=now() where id=v_card.id;
 v_ref:='DFC-Z31-CARD:'||v_card.id::text;
 insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
 values(v_user,v_card.amount,v_balance,'REGALO_TARJETA_FLASHCOIN',v_ref,
 (select administrator_id from public.dfc_z31_gift_campaigns where id=v_card.campaign_id));
 return jsonb_build_object('ok',true,'gift_id',v_card.id,'amount',v_card.amount,
 'balance_after',v_balance,'message','Tarjeta FlashCoin acreditada');
end $function$
;
CREATE OR REPLACE FUNCTION public.dfc_z37_diamond_prize_redeem(p_prize_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare x dfc_private.cup_exchanges%rowtype;card public.dfc_z37_points_diamond_cards%rowtype;
begin
 update dfc_private.cup_exchanges set claimed_at=now() where id=p_prize_id and user_id=auth.uid() and claimed_at is null returning * into x;
 if found then
 if not public.dfc_z9_diamond_transfer(null,x.user_id,x.diamonds,'cup-shop:'||x.id,'CANJE_COPA',false,jsonb_build_object('exchange_id',x.id)) then raise exception 'Canje ya acreditado';end if;
 return jsonb_build_object('redeemed',true,'amount',x.diamonds);
 end if;
 update public.dfc_z37_points_diamond_cards set claimed_at=now()
 where id=p_prize_id and user_id=auth.uid() and claimed_at is null returning * into card;
 if not found then return jsonb_build_object('redeemed',false); end if;
 if not public.dfc_z9_diamond_transfer(null,card.user_id,card.amount,'points-card:'||card.id,'DOMINO_PUNTOS_TARJETA',false,jsonb_build_object('match_id',card.match_id)) then
  raise exception 'Ya se acreditó este premio';
 end if;
 return jsonb_build_object('redeemed',true,'amount',card.amount);
end $function$
;
CREATE OR REPLACE FUNCTION dfc_private.enable_points_replay_on_close()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 new.replay_v2:=true;
 return new;
end $function$
;
CREATE TRIGGER dfc_points_enable_replay BEFORE UPDATE OF state ON dfc_z37_points_matches FOR EACH ROW WHEN (old.state IS DISTINCT FROM new.state AND new.state = 'settled'::text) EXECUTE FUNCTION dfc_private.enable_points_replay_on_close();
CREATE TRIGGER zy_dfc_points_fc_card AFTER UPDATE OF state ON dfc_z37_points_matches FOR EACH ROW WHEN (old.state IS DISTINCT FROM new.state AND new.state = 'settled'::text) EXECUTE FUNCTION dfc_private.issue_points_fc_card();
CREATE TRIGGER dfc_z32_gift_expiry_on_create BEFORE INSERT ON dfc_z31_gift_cards FOR EACH ROW EXECUTE FUNCTION dfc_private.z32_set_new_card_expiry();
ALTER TRIGGER fixture_z16_diamonds_seat_delete ON public.rf_domino_seats RENAME TO dfc_z16_diamonds_seat_delete;
CREATE TRIGGER dfc_z37_points_pay_on_exit AFTER DELETE OR UPDATE OF state ON rf_domino_seats FOR EACH ROW EXECUTE FUNCTION dfc_z37_points_pay_on_exit();
REVOKE ALL ON FUNCTION public.dfc_lab_gift_redeem_v008(uuid),public.dfc_z37_diamond_prize_redeem(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.dfc_lab_gift_redeem_v008(uuid),public.dfc_z37_diamond_prize_redeem(uuid) TO dfc_fixture_points_client;
REVOKE ALL ON public.dfc_z31_gift_cards,public.dfc_z37_points_diamond_cards,dfc_private.cup_exchanges,dfc_private.points_final_players FROM PUBLIC;
SELECT set_config('fixture.verify_awards','on',true);
