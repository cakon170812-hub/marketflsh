-- REVIEW ONLY: real prize settlement with candidate bot prize routing and
-- nonnegative available diamonds for an all-eliminated champion. Legacy tournaments unchanged.
BEGIN;
CREATE TABLE dfc_private.tournament_bot_prize_receipt_candidate(
 tournament_id uuid NOT NULL,
 user_id uuid NOT NULL,
 fc_amount numeric(18,3) NOT NULL CHECK(fc_amount>=0),
 normal_diamonds numeric(18,3) NOT NULL CHECK(normal_diamonds>=0),
 extra_diamonds numeric(18,3) NOT NULL CHECK(extra_diamonds>=0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(tournament_id,user_id),
 FOREIGN KEY(tournament_id,user_id) REFERENCES public.dfc_z37_tournament_players(tournament_id,user_id)
);
ALTER TABLE dfc_private.tournament_bot_prize_receipt_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.tournament_bot_prize_receipt_candidate FROM PUBLIC,anon,authenticated;
CREATE FUNCTION dfc_private.credit_tournament_bot_prize_candidate(ev uuid,uid uuid,fc numeric,normal_d numeric,extra_d numeric)
 RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE b numeric;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE id=ev AND state='settlement_pending')
 OR NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=ev)
 OR NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 WHERE user_id=uid)
 THEN RAISE EXCEPTION 'Premio de bot no autorizado'; END IF;
 INSERT INTO dfc_private.tournament_bot_prize_receipt_candidate(tournament_id,user_id,fc_amount,normal_diamonds,extra_diamonds)
 VALUES(ev,uid,fc,normal_d,extra_d);
 IF fc>0 THEN
  UPDATE public.rf_domino_bot_fund_v17 SET balance=balance+fc,updated_at=clock_timestamp() WHERE id=1 RETURNING balance INTO b;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta la cartera Flash Coin de bots'; END IF;
  INSERT INTO public.rf_domino_bot_fund_moves_v17(delta,balance_after,movement_type,user_id) VALUES(fc,b,'TORNEO_BOT_PREMIO',uid);
 END IF;
 IF normal_d+extra_d>0 THEN
  UPDATE public.dfc_bot_diamond_vault_z9 SET balance=balance+normal_d+extra_d,updated_at=clock_timestamp() WHERE id=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Falta la cartera de diamantes de bots'; END IF;
 END IF;
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate WHERE tournament_id=ev AND user_id=uid) THEN
  INSERT INTO dfc_private.tournament_bot_funds_candidate(id,tournament_id,user_id,operation,fc_amount,diamond_amount)
  VALUES(md5('DFC-BOT-PRIZE:'||ev||':'||uid)::uuid,ev,uid,'prize',fc,normal_d+extra_d);
 END IF;
END $$;
REVOKE ALL ON FUNCTION dfc_private.credit_tournament_bot_prize_candidate(uuid,uuid,numeric,numeric,numeric) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.settle_tournament_prizes(p_tournament uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_funds public.dfc_z37_tournament_funds%rowtype;
  v_base numeric;
  v_bonus numeric;
  v_admin numeric;
  v_prize record;
  v_card uuid;
  v_dadmin numeric;
  v_dbase numeric;
  new_config dfc_private.tournament_diamond_close_config_review%rowtype;
  new_flow boolean:=false;
  extra_prize numeric:=0;
  surplus numeric:=0;
  diamond_gross numeric;
  v_dremaining numeric;
  v_part numeric;
  v_chunk int;
  v_vault numeric;
  v_sum_fc numeric;
  v_sum_d numeric;
  copa_cutover boolean;
  v_bot_prize boolean;
begin
  select * into strict v_event from public.dfc_z37_tournaments where id=p_tournament for update;
  if v_event.state='settled' then return; end if;
  if v_event.state<>'settlement_pending' then raise exception 'El torneo todavía no tiene puestos definitivos'; end if;
  select exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_tournament) into copa_cutover;
  perform dfc_private.apply_tournament_copa_ranking_review(p_tournament);
  select * into strict v_funds from public.dfc_z37_tournament_funds where tournament_id=p_tournament for update;
  select coalesce(sum(case when signup_currency in ('fc','both') then signup_amount else 0 end),0),
    coalesce(sum(case when signup_currency='diamonds' then signup_amount when signup_currency='both' then signup_both_diamonds else 0 end),0)
    into v_sum_fc,v_sum_d from public.dfc_z37_tournament_players
    where tournament_id=p_tournament and signup_cancelled_at is null;
  if v_sum_fc<>v_funds.fc_signup_gross or v_sum_d<>v_funds.diamond_signup_gross then
    raise exception 'Los recibos de inscripción no coinciden con los fondos';
  end if;
  select * into new_config from dfc_private.tournament_diamond_close_config_review where tournament_id=p_tournament for update;
  new_flow:=found;
  diamond_gross:=v_funds.diamond_signup_gross;
  if new_flow then
    if new_config.champion is null then
      select p.user_id,case when copa_cutover then greatest(p.diamonds_remaining,0) else p.diamonds_remaining end into strict new_config.champion,new_config.gross
        from public.dfc_z37_tournament_players p where p.tournament_id=p_tournament and p.final_position=1;
      if new_config.gross is null or new_config.gross<0 then raise exception 'Saldo final del campeón sin confirmar'; end if;
      update dfc_private.tournament_diamond_close_config_review set champion=new_config.champion,gross=new_config.gross where tournament_id=p_tournament;
    end if;
    if not exists(select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id=p_tournament and p.final_position=1 and p.user_id=new_config.champion
      and (v_funds.diamond_signup_gross>0 or (case when copa_cutover then greatest(p.diamonds_remaining,0) else p.diamonds_remaining end)=new_config.gross)) then
      raise exception 'Los diamantes finales del campeón no están conciliados';
    end if;
    -- Paid diamond entries retain the existing prize origin, including mixed entry.
    -- Never add or substitute the playing balance in that case.
    if v_funds.diamond_signup_gross=0 then diamond_gross:=new_config.gross; end if;
    if new_config.consumed_at is not null or new_config.released_at is not null or new_config.reserved<>new_config.extra_fixed then
      raise exception 'Reserva del premio extra no confirmada';
    end if;
    update dfc_private.tournament_diamond_close_config_review set consumed_at=clock_timestamp(),reserved=0 where tournament_id=p_tournament;
    extra_prize:=least(new_config.extra_fixed,new_config.extra_cap);
    surplus:=new_config.extra_fixed-extra_prize;
  end if;
  v_dadmin:=round(diamond_gross*(dfc_private.tournament_payout_effective_z40(p_tournament,'diamonds')->>'admin_pct')::numeric/100,3);
  v_dbase:=diamond_gross-v_dadmin;
  if new_flow then
    insert into dfc_private.tournament_diamond_close_receipts_review(tournament_id,champion,gross,normal_prizes,commission,extra_fixed,extra_prizes,extra_surplus)
      values(p_tournament,new_config.champion,diamond_gross,v_dbase,v_dadmin,new_config.extra_fixed,extra_prize,surplus);
  end if;
  if (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_tournament
    and final_position between 1 and v_event.paid_places)<>v_event.paid_places then
    raise exception 'Faltan puestos premiados por confirmar';
  end if;
  if v_event.signup_mode='free' then
    if v_event.funded_fc<=0 or v_event.funded_fc<>v_event.guaranteed_fc or v_event.prize_sponsor_id is null
      or v_funds.fc_signup_gross<>0 or v_funds.diamond_signup_gross<>0 or v_event.signup_admin_pct<>0 then
      raise exception 'La reserva de Administración no coincide con el premio';
    end if;

  else
    if v_event.funded_fc<>0 or (v_funds.fc_signup_gross<=0 and v_funds.diamond_signup_gross<=0) then
      raise exception 'El fondo de inscripciones está incompleto';
    end if;

  end if;
  select base_fc,bonus_fc,admin_fc into strict v_base,v_bonus,v_admin
    from dfc_private.tournament_prize_budget(p_tournament);

  for v_prize in
    select p.user_id,p.final_position,base.amount_fc+bonus.amount_fc as total, diamond.amount_diamonds, coalesce(extra.amount_diamonds,0) as extra_diamonds
    from public.dfc_z37_tournament_players p
    join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(v_base,dfc_private.tournament_payout_effective_z40(p_tournament,'fc')->'prize_pct'))
      as base(position integer,amount_fc numeric) on base.position=p.final_position
    join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(v_bonus,dfc_private.tournament_payout_effective_z40(p_tournament,'fc')->'prize_pct'))
      as bonus(position integer,amount_fc numeric) on bonus.position=p.final_position
    join jsonb_to_recordset(dfc_private.tournament_allocate_diamonds(v_dbase,dfc_private.tournament_payout_effective_z40(p_tournament,'diamonds')->'prize_pct'))
      as diamond(position integer,amount_diamonds numeric) on diamond.position=p.final_position
    left join jsonb_to_recordset(dfc_private.tournament_allocate_diamonds(extra_prize,dfc_private.tournament_payout_effective_z40(p_tournament,'diamonds')->'prize_pct'))
      as extra(position integer,amount_diamonds numeric) on extra.position=p.final_position
    where p.tournament_id=p_tournament and p.final_position between 1 and v_event.paid_places
    order by p.final_position
  loop
    v_card:=null;
    v_bot_prize:=copa_cutover and exists(select 1 from public.rf_domino_bot_claims_v17 b where b.user_id=v_prize.user_id);
    if v_bot_prize then
      perform dfc_private.credit_tournament_bot_prize_candidate(p_tournament,v_prize.user_id,v_prize.total,v_prize.amount_diamonds,v_prize.extra_diamonds);
    else
    if v_prize.total>0 then
      v_card:=md5('DFC-Z39-TORNEO-PREMIO:'||p_tournament||':'||v_prize.final_position)::uuid;
      insert into public.dfc_z31_gift_cards(id,tournament_id,recipient_id,amount,origin_name,origin_detail,expires_at)
      values(v_card,p_tournament,v_prize.user_id,v_prize.total,v_event.name,
        'Premio de torneo · Puesto '||v_prize.final_position||'.º',now()+make_interval(days=>v_event.card_expiry_days));
      insert into public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,fc_delta,metadata)
      values(p_tournament,v_prize.user_id,v_card,'prize_card',v_prize.total,jsonb_build_object('position',v_prize.final_position));
    end if;
    if new_flow then
      if v_prize.amount_diamonds>0 then
        insert into dfc_private.tournament_diamond_chests_review(id,tournament_id,user_id,source,position,origin,amount)
        values(gen_random_uuid(),p_tournament,v_prize.user_id,'normal',v_prize.final_position,'Premio de torneo · '||v_event.name,v_prize.amount_diamonds);
      end if;
      if v_prize.extra_diamonds>0 then
        insert into dfc_private.tournament_diamond_chests_review(id,tournament_id,user_id,source,position,origin,amount)
        values(gen_random_uuid(),p_tournament,v_prize.user_id,'extra',v_prize.final_position,'Premio extra de torneo · '||v_event.name,v_prize.extra_diamonds);
      end if;
    else
    v_dremaining:=v_prize.amount_diamonds;
    v_chunk:=0;
    while v_dremaining>0 loop
      v_part:=least(v_dremaining,1000000); v_chunk:=v_chunk+1;
      if not public.dfc_z9_diamond_transfer(null,v_prize.user_id,v_part,
        'DFC-TORNEO-DIAMANTES:'||p_tournament||':'||v_prize.final_position||':'||v_chunk,
        'TORNEO_PREMIO_DIAMANTES',false,jsonb_build_object('tournament_id',p_tournament,'position',v_prize.final_position)) then
        raise exception 'Premio de diamantes duplicado';
      end if;
      v_dremaining:=v_dremaining-v_part;
    end loop;
    end if;
    end if; -- human prize path
    insert into public.dfc_z37_tournament_prizes(tournament_id,position,user_id,fc_amount,diamond_amount,card_reference,settlement_status,issued_at)
    values(p_tournament,v_prize.final_position,v_prize.user_id,v_prize.total,v_prize.amount_diamonds,v_card::text,'settled',now());
  end loop;

  if (select count(*) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_event.paid_places
     or (select sum(fc_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_base+v_bonus or (select sum(diamond_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_dbase then
    raise exception 'La suma de los cofres no coincide con el fondo del torneo';
  end if;
  if new_flow and (
    coalesce((select sum(amount) from dfc_private.tournament_diamond_chests_review where tournament_id=p_tournament and source='normal'),0)
    +coalesce((select sum(normal_diamonds) from dfc_private.tournament_bot_prize_receipt_candidate where tournament_id=p_tournament),0)<>v_dbase
    or coalesce((select sum(amount) from dfc_private.tournament_diamond_chests_review where tournament_id=p_tournament and source='extra'),0)
    +coalesce((select sum(extra_diamonds) from dfc_private.tournament_bot_prize_receipt_candidate where tournament_id=p_tournament),0)<>extra_prize
  ) then raise exception 'No cuadra el saldo de los cofres de diamantes'; end if;
  if surplus>0 then
    update public.dfc_z15_admin_diamond_vault set balance=balance+surplus,updated_at=clock_timestamp() where id=1 returning balance into v_vault;
    if not found then raise exception 'Cartera administrativa de diamantes no disponible'; end if;
    insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type)
      values('DFC-TORNEO-FONDO-EXCEDENTE:'||p_tournament,surplus,v_vault,'TORNEO_FONDO_EXCEDENTE');
  end if;
  if v_admin>0 then
    perform public.rf_domino_credit_admin_v11(v_admin,'TORNEO_COMISION','DFC-Z39-TORNEO:'||p_tournament,null);
    insert into public.dfc_z37_financial_events(tournament_id,external_request_id,event_type,fc_delta,metadata)
    values(p_tournament,md5('DFC-Z39-TORNEO-ADMIN:'||p_tournament)::uuid,'admin_share',v_admin,
      jsonb_build_object('signup_fc',v_funds.fc_signup_gross,'rebuy_fc',v_funds.fc_rebuy_gross));
  end if;
  if v_dadmin>0 then
    update public.dfc_z15_admin_diamond_vault set balance=balance+v_dadmin,updated_at=clock_timestamp() where id=1 returning balance into v_vault;
    if not found then raise exception 'Cartera administrativa de diamantes no disponible'; end if;
    insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type) values('DFC-TORNEO-ADMIN-DIAMANTES:'||p_tournament,v_dadmin,v_vault,'TORNEO_COMISION_DIAMANTES');
  end if;
  update public.dfc_z37_tournament_funds set fc_admin_share=v_admin,fc_prize_share=v_base+v_bonus,diamond_admin_share=v_dadmin,diamond_prize_share=v_dbase,
    updated_at=now() where tournament_id=p_tournament;
  INSERT INTO dfc_private.tournament_payout_history_z40(tournament_id,currency,source,rule) SELECT p_tournament,c,'settlement',dfc_private.tournament_payout_effective_z40(p_tournament,c) FROM (VALUES ('fc'),('diamonds')) x(c);
  perform dfc_private.close_reserve_044(p_tournament);
  update public.dfc_z37_tournaments set state='settled',updated_at=now() where id=p_tournament;
end;
$function$
;
COMMIT;

