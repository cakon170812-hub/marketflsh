create table public.dfc_orbita_config(
 tournament_id uuid primary key references public.dfc_z37_tournaments(id) on delete cascade,
 enabled boolean not null default false,
 minutes integer not null default 30 check(minutes between 1 and 10080),
 design text not null default 'Órbita' check(design in ('Nebulosa','Órbita','Eclipse')),
 note text not null default '' check(length(note)<=240)
);
alter table public.dfc_orbita_config enable row level security;
revoke all on public.dfc_orbita_config from public,anon,authenticated;
grant select,insert,update on public.dfc_orbita_config to authenticated;
create policy orbit_manage on public.dfc_orbita_config for all to authenticated using ((select public.dfc_z37_is_admin())) with check ((select public.dfc_z37_is_admin()));
create function public.dfc_orbita_feed() returns setof jsonb language sql stable security definer set search_path='' as $$
 select to_jsonb(c) || jsonb_build_object('server_now',now(),'starts_at',t.starts_at)
 from public.dfc_orbita_config c join public.dfc_z37_tournaments t on t.id=c.tournament_id
 where auth.uid() is not null and c.enabled and t.visible and t.archived_at is null
 and t.state in ('scheduled','open','locked','running')
 and t.starts_at - make_interval(mins=>c.minutes)<=now()
 and now()<coalesce(t.entry_closed_at,t.starts_at+make_interval(mins=>coalesce(t.entry_minutes,3)))
 order by t.starts_at,t.id
$$;
revoke all on function public.dfc_orbita_feed() from public,anon;
grant execute on function public.dfc_orbita_feed() to authenticated;