-- Candidate only: apply and test on isolated database before production.
begin;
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
  IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players p WHERE p.tournament_id=p_tournament AND p.final_position=1 AND p.status='champion' AND p.diamonds_remaining>0 AND p.elimination_order IS NULL AND p.signup_cancelled_at IS NULL AND p.entry_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'No hay campeón válido con diamantes'; END IF;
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
    -- All newly settled human prizes become claimable chests. Never create a
    -- second receipt for previously settled events (the row lock and settled
    -- guard above preserve that invariant).
    if v_prize.amount_diamonds>0 then
      insert into dfc_private.tournament_diamond_chests_review(id,tournament_id,user_id,source,position,origin,amount)
      values(md5('DFC-TORNEO-COFRE-NORMAL:'||p_tournament||':'||v_prize.final_position)::uuid,p_tournament,v_prize.user_id,'normal',v_prize.final_position,'Premio de torneo · '||v_event.name||' · Puesto '||v_prize.final_position||'.º',v_prize.amount_diamonds);
    end if;
    if new_flow and v_prize.extra_diamonds>0 then
      insert into dfc_private.tournament_diamond_chests_review(id,tournament_id,user_id,source,position,origin,amount)
      values(md5('DFC-TORNEO-COFRE-EXTRA:'||p_tournament||':'||v_prize.final_position)::uuid,p_tournament,v_prize.user_id,'extra',v_prize.final_position,'Premio extra de torneo · '||v_event.name||' · Puesto '||v_prize.final_position||'.º',v_prize.extra_diamonds);
    end if;
    end if; -- human prize path
    insert into public.dfc_z37_tournament_prizes(tournament_id,position,user_id,fc_amount,diamond_amount,card_reference,settlement_status,issued_at)
    values(p_tournament,v_prize.final_position,v_prize.user_id,v_prize.total,v_prize.amount_diamonds,v_card::text,'settled',now());
  end loop;

  if (select count(*) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_event.paid_places
     or (select sum(fc_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_base+v_bonus or (select sum(diamond_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_dbase then
    raise exception 'La suma de los cofres no coincide con el fondo del torneo';
  end if;
  if (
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
$function$;

CREATE OR REPLACE FUNCTION public.dfc_push_batch42(candidate jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare priv text; pub text; batch jsonb;
begin
 perform pg_advisory_xact_lock(72424551);
 select decrypted_secret into priv from vault.decrypted_secrets where name='dfc42_vapid';
 if priv is null then
  perform vault.create_secret(candidate->>'privateKey','dfc42_vapid');
  priv:=candidate->>'privateKey';
  update public.dfc_z39_push_config set enabled=true,public_key=candidate->>'publicKey' where singleton;
 end if;
 select public_key into pub from public.dfc_z39_push_config where singleton;
 with devices as materialized (
 select d.*,encode(sha256(convert_to(d.endpoint,'UTF8')),'hex') device
 from public.dfc_z39_web_push_devices d join auth.sessions s on s.id=d.session_id and s.user_id=d.user_id
 where (s.not_after is null or s.not_after>now()) and exists(select 1 from public.dfc_z39_push_config where enabled)),
 recipients as (select distinct user_id from devices),
 stages as materialized (select * from dfc_private.tournament_notice_stages_r24()),
 eligible as (
 select u.user_id, x.reward from recipients u cross join lateral (
 select 'flash:'||g.id reward from public.dfc_z31_gift_cards g where g.recipient_id=u.user_id and g.redeemed_at is null and g.refund_at is null and g.expired_acknowledged_at is null and (g.expires_at is null or g.expires_at>now())
 union all select 'prize:'||id from public.dfc_z37_points_diamond_cards where user_id=u.user_id and claimed_at is null
 union all select 'prize:'||id from dfc_private.cup_exchanges where user_id=u.user_id and claimed_at is null
 union all select 'prize:'||id from dfc_private.tournament_diamond_chests_review where user_id=u.user_id and claimed_at is null
 union all select 'copa:'||tournament_id from dfc_private.tournament_copa_personal_receipt_candidate where user_id=u.user_id and net_points<>0 and applied_at is not null and notice_read_at is null
 union all select 'transfer:'||id from public.rf_incoming_promoter_notifications where recipient_id=u.user_id and read_at is null
 union all select 'daily:'||w.last_day::text from public.dfc_z9_card_window(u.user_id) w where w.last_day>=w.first_day and dfc_private.z40_diamond_eligible(u.user_id,w.last_day) and not exists(select 1 from public.dfc_diamond_cards_z9 c where c.user_id=u.user_id and c.claim_day=w.last_day)
 union all select 'countdown:'||s.event_id from stages s where dfc_private.tournament_notice_eligible_r24(u.user_id,s.tournament_id,s.state,s.registration_closes_at,s.minutes) and not exists(select 1 from dfc_private.tournament_notice_reads_r24 r where r.user_id=u.user_id and r.event_id=s.event_id)
 ) x),
 ready as (select d.user_id,d.device,e.reward from eligible e join devices d using(user_id)
 left join dfc_private.push42_log l on l.owner=d.user_id and l.device=d.device and l.reward=e.reward
 where l.ticket is null or (l.attempt<4 and coalesce(l.code,0) not between 200 and 299 and l.ts<now()-interval '3 minutes')
 order by l.ts nulls first limit 24),
 claimed as (insert into dfc_private.push42_log as l(owner,device,reward) select * from ready
 on conflict(owner,device,reward) do update set ts=now(),attempt=l.attempt+1,code=null,ticket=gen_random_uuid()
 returning ticket,owner,device,reward)
 select jsonb_agg(jsonb_build_object('ticket',c.ticket,'owner',c.owner,'reward',c.reward,'endpoint',d.endpoint,'p256dh',d.p256dh,'auth_key',d.auth_key,'countdown',case when s.event_id is not null then jsonb_build_object('tournament_id',s.tournament_id,'name',s.tournament_name,'starts_at',s.starts_at,'expires_at',s.expires_at,'minutes',s.minutes) end)) into batch from claimed c join devices d on d.device=c.device and d.user_id=c.owner left join stages s on c.reward='countdown:'||s.event_id;
 return jsonb_build_object('publicKey',pub,'privateKey',priv,'jobs',coalesce(batch,'[]'::jsonb));
end $function$;


-- Presentation receipts are separate from monetary claims and may be retried.
create table if not exists dfc_private.tournament_reward_visual_seen_r28(
 tournament_id uuid not null,
 user_id uuid not null,
 seen_at timestamptz not null default clock_timestamp(),
 primary key(tournament_id,user_id)
);
alter table dfc_private.tournament_reward_visual_seen_r28 enable row level security;
revoke all on dfc_private.tournament_reward_visual_seen_r28 from public,anon,authenticated;

create or replace function public.dfc_tournament_reward_visuals_r28()
returns jsonb language sql stable security definer set search_path to '' as $fn$
 select coalesce(jsonb_agg(to_jsonb(v) order by v.issued_at),'[]'::jsonb)
 from (
  select p.tournament_id,t.name as tournament_name,p.position,p.issued_at,
   coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'amount',d.amount,'origin',d.origin) order by d.source,d.id)
    from dfc_private.tournament_diamond_chests_review d where d.tournament_id=p.tournament_id and d.user_id=p.user_id and d.claimed_at is null),'[]'::jsonb) as diamonds,
   (select jsonb_build_object('id',g.id,'amount',g.amount,'origin_name',g.origin_name,'origin_detail',g.origin_detail)
    from public.dfc_z31_gift_cards g where g.tournament_id=p.tournament_id and g.recipient_id=p.user_id
     and g.id::text=p.card_reference and g.redeemed_at is null and g.refund_at is null and (g.expires_at is null or g.expires_at>now())) as flash
  from public.dfc_z37_tournament_prizes p join public.dfc_z37_tournaments t on t.id=p.tournament_id
  where p.user_id=auth.uid() and t.state='settled'
   and not exists(select 1 from dfc_private.tournament_reward_visual_seen_r28 k where k.tournament_id=p.tournament_id and k.user_id=p.user_id)
   and not exists(select 1 from dfc_private.tournament_copa_personal_receipt_candidate c where c.tournament_id=p.tournament_id and c.user_id=p.user_id and c.net_points<>0 and c.visual_seen_at is null)
   and (exists(select 1 from dfc_private.tournament_diamond_chests_review d where d.tournament_id=p.tournament_id and d.user_id=p.user_id and d.claimed_at is null)
   or exists(select 1 from public.dfc_z31_gift_cards g where g.tournament_id=p.tournament_id and g.recipient_id=p.user_id and g.id::text=p.card_reference and g.redeemed_at is null and g.refund_at is null and (g.expires_at is null or g.expires_at>now())))
  order by p.issued_at,p.tournament_id limit 3
 ) v
$fn$;

create or replace function public.dfc_tournament_reward_visual_seen_r28(p_event uuid)
returns boolean language plpgsql security definer set search_path to '' as $fn$
declare uid uuid:=auth.uid();
begin
 if uid is null or not exists(select 1 from public.dfc_z37_tournament_prizes p join public.dfc_z37_tournaments t on t.id=p.tournament_id
 where p.tournament_id=p_event and p.user_id=uid and t.state='settled') then return false; end if;
 insert into dfc_private.tournament_reward_visual_seen_r28(tournament_id,user_id) values(p_event,uid) on conflict do nothing;
 return true;
end $fn$;
revoke all on function public.dfc_tournament_reward_visuals_r28() from public,anon;
revoke all on function public.dfc_tournament_reward_visual_seen_r28(uuid) from public,anon;
grant execute on function public.dfc_tournament_reward_visuals_r28() to authenticated;
grant execute on function public.dfc_tournament_reward_visual_seen_r28(uuid) to authenticated;

commit;
