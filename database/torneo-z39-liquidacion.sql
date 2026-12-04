begin;

alter table public.dfc_z31_gift_cards
  add column tournament_id uuid references public.dfc_z37_tournaments(id),
  drop constraint dfc_gift_single_origin,
  add constraint dfc_gift_single_origin check (num_nonnulls(campaign_id,points_match_id,tournament_id)=1);

create unique index dfc_z39_one_tournament_chest_per_player on public.dfc_z31_gift_cards(tournament_id,recipient_id)
  where tournament_id is not null;

create or replace function dfc_private.tournament_allocate_prizes(p_total numeric,p_percentages jsonb)
returns jsonb
language sql immutable set search_path = ''
as $function$
  with quotas as (
    select position, round(p_total*100,0) as cents,
      round(p_total*100,0) * value::numeric / nullif(sum(value::numeric) over (),0) as quota
    from jsonb_array_elements_text(p_percentages) with ordinality p(value,position)
  ), rounded as (
    select position,floor(quota) as whole,
      cents-sum(floor(quota)) over () as cents_left,
      row_number() over (order by quota-floor(quota) desc,position) as remainder_order
    from quotas
  )
  select coalesce(jsonb_agg(jsonb_build_object('position',position,'amount_fc',
    (whole+case when remainder_order<=cents_left then 1 else 0 end)/100) order by position),'[]'::jsonb)
  from rounded
$function$;

create or replace function dfc_private.tournament_rebuy_prizes(p_gross numeric,p_percentages jsonb)
returns jsonb
language sql immutable set search_path = ''
as $function$
  select dfc_private.tournament_allocate_prizes(ceil(coalesce(p_gross,0)*50)/100,p_percentages)
$function$;

create or replace function dfc_private.settle_tournament_prizes(p_tournament uuid)
returns void
language plpgsql security definer set search_path = ''
as $function$
declare
  v_event public.dfc_z37_tournaments%rowtype;
  v_funds public.dfc_z37_tournament_funds%rowtype;
  v_base numeric;
  v_bonus numeric;
  v_admin numeric;
  v_prize record;
  v_card uuid;
begin
  select * into strict v_event from public.dfc_z37_tournaments where id=p_tournament for update;
  if v_event.state='settled' then return; end if;
  if v_event.state<>'settlement_pending' then raise exception 'El torneo todavía no tiene puestos definitivos'; end if;
  select * into strict v_funds from public.dfc_z37_tournament_funds where tournament_id=p_tournament for update;
  if v_event.entry_diamonds<>0 or v_funds.diamond_signup_gross<>0 then
    raise exception 'Hay inscripciones en una moneda diferente a Flash Coin';
  end if;
  if (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_tournament
    and final_position between 1 and v_event.paid_places)<>v_event.paid_places then
    raise exception 'Faltan puestos premiados por confirmar';
  end if;
  if v_event.entry_fc=0 then
    if v_event.funded_fc<=0 or v_event.funded_fc<>v_event.guaranteed_fc or v_event.prize_sponsor_id is null
      or v_funds.fc_signup_gross<>0 or v_event.signup_admin_pct<>0 then
      raise exception 'La reserva de Administración no coincide con el premio';
    end if;
    v_base:=v_event.funded_fc;
    v_admin:=0;
  else
    if v_event.funded_fc<>0 or v_funds.fc_signup_gross<=0 then
      raise exception 'El fondo de inscripciones está incompleto';
    end if;
    v_admin:=round(v_funds.fc_signup_gross*v_event.signup_admin_pct/100,2);
    v_base:=v_funds.fc_signup_gross-v_admin;
  end if;
  v_bonus:=ceil(v_funds.fc_rebuy_gross*50)/100;
  v_admin:=v_admin+v_funds.fc_rebuy_gross-v_bonus;

  for v_prize in
    select p.user_id,p.final_position,base.amount_fc+bonus.amount_fc as total
    from public.dfc_z37_tournament_players p
    join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(v_base,v_event.prize_pct))
      as base(position integer,amount_fc numeric) on base.position=p.final_position
    join jsonb_to_recordset(dfc_private.tournament_rebuy_prizes(v_funds.fc_rebuy_gross,v_event.prize_pct))
      as bonus(position integer,amount_fc numeric) on bonus.position=p.final_position
    where p.tournament_id=p_tournament and p.final_position between 1 and v_event.paid_places
    order by p.final_position
  loop
    v_card:=null;
    if v_prize.total>0 then
      v_card:=md5('DFC-Z39-TORNEO-PREMIO:'||p_tournament||':'||v_prize.final_position)::uuid;
      insert into public.dfc_z31_gift_cards(id,tournament_id,recipient_id,amount,origin_name,origin_detail,expires_at)
      values(v_card,p_tournament,v_prize.user_id,v_prize.total,v_event.name,
        'Premio de torneo · Puesto '||v_prize.final_position||'.º',now()+make_interval(days=>v_event.card_expiry_days));
      insert into public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,fc_delta,metadata)
      values(p_tournament,v_prize.user_id,v_card,'prize_card',v_prize.total,jsonb_build_object('position',v_prize.final_position));
    end if;
    insert into public.dfc_z37_tournament_prizes(tournament_id,position,user_id,fc_amount,card_reference,settlement_status,issued_at)
    values(p_tournament,v_prize.final_position,v_prize.user_id,v_prize.total,v_card::text,'settled',now());
  end loop;

  if (select count(*) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_event.paid_places
     or (select sum(fc_amount) from public.dfc_z37_tournament_prizes where tournament_id=p_tournament)<>v_base+v_bonus then
    raise exception 'La suma de los cofres no coincide con el fondo del torneo';
  end if;
  if v_admin>0 then
    perform public.rf_domino_credit_admin_v11(v_admin,'TORNEO_COMISION','DFC-Z39-TORNEO:'||p_tournament,null);
    insert into public.dfc_z37_financial_events(tournament_id,external_request_id,event_type,fc_delta,metadata)
    values(p_tournament,md5('DFC-Z39-TORNEO-ADMIN:'||p_tournament)::uuid,'admin_share',v_admin,
      jsonb_build_object('signup_fc',v_funds.fc_signup_gross,'rebuy_fc',v_funds.fc_rebuy_gross));
  end if;
  update public.dfc_z37_tournament_funds set fc_admin_share=v_admin,fc_prize_share=v_base+v_bonus,
    updated_at=now() where tournament_id=p_tournament;
  update public.dfc_z37_tournaments set state='settled',updated_at=now() where id=p_tournament;
end;
$function$;

revoke all on function dfc_private.tournament_allocate_prizes(numeric,jsonb) from public,anon,authenticated;
revoke all on function dfc_private.settle_tournament_prizes(uuid) from public,anon,authenticated;

commit;
