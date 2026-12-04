begin;

alter table public.dfc_z37_tournaments add column rebuy_prize_pct numeric(5,2) not null default 50
  check (rebuy_prize_pct between 0 and 100);

create function dfc_private.tournament_prize_budget(p_id uuid)
returns table (signup_fc numeric,sponsor_fc numeric,signup_admin_fc numeric,rebuy_fc numeric,
  rebuy_pct numeric,base_fc numeric,bonus_fc numeric,admin_fc numeric)
language sql stable set search_path = ''
as $function$
  select f.fc_signup_gross,t.funded_fc,parts.signup_admin,coalesce(f.fc_rebuy_gross,0),
    t.rebuy_prize_pct,f.fc_signup_gross+t.funded_fc-parts.signup_admin,parts.bonus,
    parts.signup_admin+f.fc_rebuy_gross-parts.bonus
  from public.dfc_z37_tournaments t
  join public.dfc_z37_tournament_funds f on f.tournament_id=t.id
  cross join lateral (select round(f.fc_signup_gross*t.signup_admin_pct/100,2) as signup_admin,
    ceil(f.fc_rebuy_gross*t.rebuy_prize_pct)/100 as bonus) parts
  where t.id=p_id
$function$;

create function dfc_private.tournament_prize_snapshot(p_id uuid)
returns jsonb
language sql stable set search_path = ''
as $function$
  select jsonb_build_object(
    'total_fc',b.base_fc+b.bonus_fc,
    'signup_fc',b.signup_fc,
    'signup_admin_fc',b.signup_admin_fc,
    'sponsor_fc',b.sponsor_fc,
    'rebuy_bonus_fc',b.bonus_fc,
    'rebuy_pct',b.rebuy_pct,
    'registered_count',(select count(*) from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.signup_cancelled_at is null),
    'settled',t.state='settled',
    'positions',coalesce((
      select jsonb_agg(jsonb_build_object('position',x.position,'amount_fc',x.amount_fc) order by x.position)
      from (
        select p.position,p.fc_amount as amount_fc from public.dfc_z37_tournament_prizes p
        where t.state='settled' and p.tournament_id=t.id
        union all
        select base.position,base.amount_fc+bonus.amount_fc
        from jsonb_to_recordset(dfc_private.tournament_allocate_prizes(b.base_fc,t.prize_pct)) as base(position int,amount_fc numeric)
        join jsonb_to_recordset(dfc_private.tournament_allocate_prizes(b.bonus_fc,t.prize_pct)) as bonus(position int,amount_fc numeric)
          using(position)
        where t.state<>'settled'
      ) x),'[]'::jsonb)
  )
  from public.dfc_z37_tournaments t cross join lateral dfc_private.tournament_prize_budget(t.id) b
  where t.id=p_id and t.state<>'cancelled'
$function$;

revoke all on function dfc_private.tournament_prize_budget(uuid) from public,anon,authenticated;
revoke all on function dfc_private.tournament_prize_snapshot(uuid) from public,anon,authenticated;

do $migration$
declare v_patch record; v_sql text;
begin
  for v_patch in select * from (values
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  v_rebuy_max smallint := (p_input->>'rebuy_max')::smallint;$$,
      $$  v_rebuy_max smallint := (p_input->>'rebuy_max')::smallint;
  v_rebuy_pct numeric := (p_input->>'rebuy_prize_pct')::numeric;$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  v_diamonds := coalesce(v_diamonds, 0);$$,
      $$  v_diamonds := coalesce(v_diamonds, 0);
  if v_rebuy_pct is not null and (v_rebuy_pct not between 0 and 100 or trunc(v_rebuy_pct,2)<>v_rebuy_pct) then
    raise exception 'Indica un porcentaje de recompra entre 0 y 100, con hasta dos decimales';
  end if;$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$      rebuy_max=coalesce(v_rebuy_max,t.rebuy_max),$$,
      $$      rebuy_max=coalesce(v_rebuy_max,t.rebuy_max),
      rebuy_prize_pct=coalesce(v_rebuy_pct,t.rebuy_prize_pct),$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$paid_places,signup_admin_pct,prize_pct,card_expiry_days,visible,entry_minutes,max_negative_diamonds,rebuy_max$$,
      $$paid_places,signup_admin_pct,prize_pct,card_expiry_days,visible,entry_minutes,max_negative_diamonds,rebuy_max,rebuy_prize_pct$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$coalesce(v_negative_limit,0),coalesce(v_rebuy_max,2)$$,
      $$coalesce(v_negative_limit,0),coalesce(v_rebuy_max,2),coalesce(v_rebuy_pct,50)$$),
    ('dfc_private.settle_tournament_prizes(uuid)',
      $$    v_base:=v_event.funded_fc;
    v_admin:=0;$$,$$$$),
    ('dfc_private.settle_tournament_prizes(uuid)',
      $$    v_admin:=round(v_funds.fc_signup_gross*v_event.signup_admin_pct/100,2);
    v_base:=v_funds.fc_signup_gross-v_admin;$$,$$$$),
    ('dfc_private.settle_tournament_prizes(uuid)',
      $$  v_bonus:=ceil(v_funds.fc_rebuy_gross*50)/100;
  v_admin:=v_admin+v_funds.fc_rebuy_gross-v_bonus;$$,
      $$  select base_fc,bonus_fc,admin_fc into strict v_base,v_bonus,v_admin
    from dfc_private.tournament_prize_budget(p_tournament);$$),
    ('dfc_private.settle_tournament_prizes(uuid)',
      $$dfc_private.tournament_rebuy_prizes(v_funds.fc_rebuy_gross,v_event.prize_pct)$$,
      $$dfc_private.tournament_allocate_prizes(v_bonus,v_event.prize_pct)$$),
    ('public.dfc_z39_tournament_entry_catalog()',
      $$    'rebuy_prizes', dfc_private.tournament_rebuy_prizes(funds.fc_rebuy_gross,t.prize_pct),
    'rebuy_prizes_total_fc', ceil(coalesce(funds.fc_rebuy_gross,0) * 50) / 100,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join public.dfc_z37_tournament_funds funds on funds.tournament_id = t.id$$,
      $$    'prize_pool', dfc_private.tournament_prize_snapshot(t.id),
    'rebuy_prizes', dfc_private.tournament_allocate_prizes(budget.bonus_fc,t.prize_pct),
    'rebuy_prizes_total_fc', budget.bonus_fc,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join lateral dfc_private.tournament_prize_budget(t.id) budget on true$$),
    ('public.dfc_z39_tournament_ranking_panel(uuid,boolean)',
      $$  return jsonb_build_object('ranking', v_ranking, 'eliminated', v_eliminated, 'history', v_history);$$,
      $$  return jsonb_build_object('ranking', v_ranking, 'eliminated', v_eliminated, 'history', v_history,
    'prize_pool', dfc_private.tournament_prize_snapshot(p_id));$$)
  ) as patches(signature,anchor,replacement)
  loop
    v_sql:=pg_get_functiondef(to_regprocedure(v_patch.signature));
    if v_sql is null or (length(v_sql)-length(replace(v_sql,v_patch.anchor,'')))<>length(v_patch.anchor) then
      raise exception 'Cambió el punto de integración: %',v_patch.signature;
    end if;
    execute replace(v_sql,v_patch.anchor,v_patch.replacement);
  end loop;
end;
$migration$;

commit;
