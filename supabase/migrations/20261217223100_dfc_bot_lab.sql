create table public.dfc_bot_training (
 bot uuid primary key, enabled boolean not null default true, temporary jsonb not null default '{}', permanent jsonb not null default '{}',
 stats jsonb not null default '{}', clean_at timestamptz, days int check(days>0), samples int check(samples>0),
 revision bigint not null default 0
);
create table public.dfc_bot_plan (
 tournament_id uuid primary key references public.dfc_z37_tournaments(id) on delete cascade, max_bots int not null check(max_bots>=0),
 general int not null check(general>=0), overrides jsonb not null default '{}', currency text check(currency in ('fc','diamonds','both','free'))
);
alter table public.dfc_bot_training enable row level security;
revoke all on public.dfc_bot_training from public,authenticated,anon;
grant select,insert,update on public.dfc_bot_training to authenticated;
create policy staff on public.dfc_bot_training for all to authenticated using ((select public.dfc_z37_is_admin())) with check ((select public.dfc_z37_is_admin()));
alter table public.dfc_bot_plan enable row level security;
revoke all on public.dfc_bot_plan from public,authenticated,anon;
grant select,insert,update on public.dfc_bot_plan to authenticated;
create policy staff on public.dfc_bot_plan for all to authenticated using ((select public.dfc_z37_is_admin())) with check ((select public.dfc_z37_is_admin()));
create function public.dfc_bot_admin_report(search_text text default '') returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.dfc_z37_is_admin() then raise exception 'Acceso denegado'; end if;
 return jsonb_build_object(
 'agents',(select jsonb_agg(jsonb_build_object('id',user_id,'name',display_name) order by slot) from public.rf_domino_bot_agents_v17 where enabled and user_id is not null),
 'fc',(select balance from public.rf_domino_bot_fund_v17 limit 1),
 'diamonds',(select balance from public.dfc_bot_diamond_vault_z9 limit 1),
 'tables',(select jsonb_agg(to_jsonb(x)) from (
 select t.id,c.name,c.mode,c.min_entry,c.hand_stake,
 (select sum(greatest(m.delta,0)) from public.rf_domino_bot_fund_moves_v17 m where m.table_id=t.id) returned_fc,
 (select sum(greatest(-m.delta,0)) from public.rf_domino_bot_fund_moves_v17 m where m.table_id=t.id) spent_fc
 from public.rf_domino_tables t join public.rf_domino_configs c on c.id=t.config_id
 where btrim(search_text)<>'' and (t.id::text=btrim(search_text) or strpos(lower(c.name),lower(btrim(search_text)))>0) order by t.id desc limit 50)x));
end $$;
revoke all on function public.dfc_bot_admin_report(text) from public,anon;
grant execute on function public.dfc_bot_admin_report(text) to authenticated;
