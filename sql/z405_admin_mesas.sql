
-- Z40.5 — Administración de mesas guardadas. No borrar registros económicos.
create table if not exists dfc_private.z405_archived_domino_configs (
 config_id smallint primary key references public.rf_domino_configs(id),
 archived_at timestamptz not null default now(),
 archived_by uuid not null
);
alter table dfc_private.z405_archived_domino_configs enable row level security;
revoke all on dfc_private.z405_archived_domino_configs from public, anon, authenticated;

create or replace function dfc_private.z405_regular_config(p_id smallint)
returns boolean language sql stable set search_path='' as $$
 select p_id not in (7,30000) and not exists(
   select 1 from public.rf_domino_tables t where t.config_id=p_id and (
     exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=t.id)
     or exists(select 1 from dfc_private.points_final_players p where p.table_id=t.id)
     or exists(select 1 from public.dfc_z39_tournament_tables x where x.engine_table_id=t.id)
   )
 )
$$;
revoke all on function dfc_private.z405_regular_config(smallint) from public,anon,authenticated;

create or replace function dfc_private.z405_guard_archived_config()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.active and exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=new.id) then
   raise exception 'Configuración eliminada del catálogo. Crea una mesa nueva.';
 end if;
 return new;
end $$;
revoke all on function dfc_private.z405_guard_archived_config() from public,anon,authenticated;
create trigger z405_guard_archived_config before update of active on public.rf_domino_configs
for each row execute function dfc_private.z405_guard_archived_config();

create or replace function dfc_private.z405_guard_archived_visibility()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.is_visible and exists(select 1 from public.rf_domino_tables t join dfc_private.z405_archived_domino_configs a on a.config_id=t.config_id where t.id=new.table_id) then
   raise exception 'Mesa eliminada del catálogo. Crea una mesa nueva.';
 end if;
 return new;
end $$;
revoke all on function dfc_private.z405_guard_archived_visibility() from public,anon,authenticated;
create trigger z405_guard_archived_visibility before insert or update of is_visible on public.rf_domino_012o_table_modes
for each row execute function dfc_private.z405_guard_archived_visibility();

create or replace function public.rf_domino_admin_configs_v11()
returns setof public.rf_domino_configs language sql stable security definer set search_path='' as $$
 select c.* from public.rf_domino_configs c where public.rf_is_leader(auth.uid())
 and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id)
 and (c.id in (7,30000) or dfc_private.z405_regular_config(c.id))
 order by c.id
$$;

create or replace function public.dfc_z37_admin_create_domino_config(p_name text,p_mode text,p_min_entry numeric)
returns smallint language plpgsql security definer set search_path='' as $$
declare v_name text:=pg_catalog.btrim(p_name);v_id smallint;
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder'; end if;
 if v_name is null or pg_catalog.length(v_name) not between 1 and 80 or p_mode is null or p_mode not in ('normal','paid_pass')
 or p_min_entry is null or p_min_entry not between 0.001 and 999999999.999 or p_min_entry<>pg_catalog.round(p_min_entry,3)
 then raise exception 'Nombre, modalidad o entrada mínima inválidos'; end if;
 perform pg_catalog.pg_advisory_xact_lock(1242999999::bigint);
 select c.id into v_id from public.rf_domino_configs c where c.id>7 and c.mode=p_mode and c.name=v_name and c.min_entry=p_min_entry
 and dfc_private.z405_regular_config(c.id)
 and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id)
 order by c.id limit 1;
 if found then return v_id;end if;
 select i::smallint into v_id from pg_catalog.generate_series(8,32767) i where i<>30000 and not exists(select 1 from public.rf_domino_configs c where c.id=i) order by i limit 1;
 if v_id is null then raise exception 'Se alcanzó el límite del catálogo de mesas';end if;
 insert into public.rf_domino_configs(id,name,mode,min_entry,active) values(v_id,v_name,p_mode,p_min_entry,false);
 return v_id;
end $$;

create or replace function public.dfc_z405_admin_domino_catalog()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'active',c.active,'tables',
 coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'number',t.table_no,
 'visible',coalesce(m.is_visible,true),'legacy_points',c.mode='normal' and coalesce(m.game_mode,'normal')='points',
 'occupied',(select count(*) from public.rf_domino_seats s where s.table_id=t.id),
 'playing',exists(select 1 from public.rf_domino_hands h where h.table_id=t.id and h.status in ('playing','shuffling'))) order by t.table_no,t.id)
 from public.rf_domino_tables t left join public.rf_domino_012o_table_modes m on m.table_id=t.id where t.config_id=c.id),'[]'::jsonb))
 order by c.id) from public.rf_domino_configs c where dfc_private.z405_regular_config(c.id)
 and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id)),'[]'::jsonb);
end $$;
revoke all on function public.dfc_z405_admin_domino_catalog() from public,anon;
grant execute on function public.dfc_z405_admin_domino_catalog() to authenticated;

create or replace function public.dfc_z405_admin_domino_control(p_config_id smallint,p_table_id bigint,p_action text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.rf_domino_configs%rowtype; tid bigint; tcount integer; selected_id bigint:=p_table_id; no integer;
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501'; end if;
 if p_action is null or p_action not in ('enable','disable','archive') then raise exception 'Acción inválida'; end if;
 perform pg_catalog.pg_advisory_xact_lock(1242990000::bigint+p_config_id::bigint);
 select * into c from public.rf_domino_configs where id=p_config_id for update;
 if not found or not dfc_private.z405_regular_config(p_config_id) then raise exception 'Configuración no disponible en esta modalidad';end if;
 if exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=p_config_id) then
   if p_action='archive' then return jsonb_build_object('ok',true,'archived',true);end if;
   raise exception 'Configuración eliminada. Crea una nueva.';
 end if;
 -- Same lock order as the existing join/visibility RPCs.
 for tid in select id from public.rf_domino_tables where config_id=p_config_id order by id loop
   perform pg_catalog.pg_advisory_xact_lock(1242900000::bigint+tid);
 end loop;
 select count(*) into tcount from public.rf_domino_tables where config_id=p_config_id;
 if p_action='archive' then
   if p_table_id is not null then raise exception 'La eliminación corresponde a la configuración guardada'; end if;
   if exists(select 1 from public.rf_domino_tables t join public.rf_domino_seats s on s.table_id=t.id where t.config_id=p_config_id)
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_hands h on h.table_id=t.id where t.config_id=p_config_id and h.status in ('playing','shuffling'))
   then raise exception 'Hay jugadores o una mano activa. Espera a que se desocupen las mesas.';end if;
   update public.rf_domino_configs set active=false,updated_at=now() where id=p_config_id;
   insert into public.rf_domino_012o_table_modes(table_id,is_visible)
   select id,false from public.rf_domino_tables where config_id=p_config_id
   on conflict(table_id) do update set is_visible=false,updated_at=now();
   insert into dfc_private.z405_archived_domino_configs(config_id,archived_by) values(p_config_id,auth.uid());
   return jsonb_build_object('ok',true,'archived',true);
 end if;
 if selected_id is null then
   if tcount>1 then raise exception 'Selecciona la mesa física exacta'; end if;
   select id into selected_id from public.rf_domino_tables where config_id=p_config_id;
   if selected_id is null and p_action='enable' then
     insert into public.rf_domino_tables(config_id,table_no) values(p_config_id,1) returning id into selected_id;
   end if;
 end if;
 if selected_id is not null and not exists(select 1 from public.rf_domino_tables t where t.id=selected_id and t.config_id=p_config_id) then raise exception 'La mesa no pertenece a esta configuración';end if;
 if p_action='enable' then
   if c.mode='normal' and exists(select 1 from public.rf_domino_012o_table_modes m where m.table_id=selected_id and m.game_mode='points') then
     raise exception 'Mesa del sistema antiguo por puntos: crea una nueva en la modalidad Por puntos.';
   end if;
   update public.rf_domino_configs set active=true,updated_at=now() where id=p_config_id;
   insert into public.rf_domino_012o_table_modes(table_id,is_visible) values(selected_id,true)
   on conflict(table_id) do update set is_visible=true,updated_at=now();
 else
   if selected_id is not null then
     if exists(select 1 from public.rf_domino_seats s where s.table_id=selected_id)
       or exists(select 1 from public.rf_domino_hands h where h.table_id=selected_id and h.status in ('playing','shuffling'))
     then raise exception 'Hay jugadores sentados o una mano activa. Espera a que se desocupe.';end if;
     insert into public.rf_domino_012o_table_modes(table_id,is_visible) values(selected_id,false)
     on conflict(table_id) do update set is_visible=false,updated_at=now();
   end if;
   if not exists(select 1 from public.rf_domino_tables t left join public.rf_domino_012o_table_modes m on m.table_id=t.id where t.config_id=p_config_id and coalesce(m.is_visible,true)) then
     if exists(select 1 from public.rf_domino_tables t join public.rf_domino_seats s on s.table_id=t.id where t.config_id=p_config_id)
       or exists(select 1 from public.rf_domino_tables t join public.rf_domino_hands h on h.table_id=t.id where t.config_id=p_config_id and h.status in ('playing','shuffling'))
     then raise exception 'Otra mesa de esta configuración tiene jugadores.';end if;
     update public.rf_domino_configs set active=false,updated_at=now() where id=p_config_id;
   end if;
 end if;
 return jsonb_build_object('ok',true,'table_id',selected_id,'enabled',p_action='enable');
end $$;
revoke all on function public.dfc_z405_admin_domino_control(smallint,bigint,text) from public,anon;
grant execute on function public.dfc_z405_admin_domino_control(smallint,bigint,text) to authenticated;

create or replace function public.dfc_z405_admin_points_control(p_config uuid,p_action text)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 if p_action is null or p_action not in ('enable','disable','archive') then raise exception 'Acción inválida';end if;
 perform pg_catalog.pg_advisory_xact_lock(hashtextextended(p_config::text,37));
 if not exists(select 1 from public.dfc_z37_points_configs c where c.id=p_config and c.archived_at is null) then raise exception 'Mesa no encontrada';end if;
 if p_action<>'enable' and exists(
  select 1 from public.dfc_z37_points_matches m where m.config_id=p_config and m.state in ('waiting','playing')
  and (exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id)
    or exists(select 1 from public.rf_domino_seats s where s.table_id=m.engine_table_id))
 ) then raise exception 'Hay jugadores en una partida o esperando. Espera a que se desocupe.';end if;
 if p_action='archive' then perform public.dfc_z37_admin_archive_points(p_config);
 else update public.dfc_z37_points_configs set enabled=p_action='enable',updated_at=now() where id=p_config and archived_at is null;end if;
 return true;
end $$;
revoke all on function public.dfc_z405_admin_points_control(uuid,text) from public,anon;
grant execute on function public.dfc_z405_admin_points_control(uuid,text) to authenticated;

create or replace function public.dfc_z405_admin_tournament_visibility(p_tournament uuid,p_visible boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare t public.dfc_z37_tournaments%rowtype;
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 if p_visible is null then raise exception 'Visibilidad inválida';end if;
 select * into t from public.dfc_z37_tournaments where id=p_tournament and archived_at is null for update;
 if not found then raise exception 'Torneo no encontrado';end if;
 if t.state not in ('draft','open') or exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id) then
   raise exception 'Hay inscritos o el torneo ya está en curso. Usa el procedimiento de torneo, que conserva los fondos.';
 end if;
 if p_visible and (least(t.registration_closes_at,t.starts_at)<=clock_timestamp() or t.entry_diamonds>0 or (t.entry_fc=0 and (t.guaranteed_fc<=0 or t.funded_fc<t.guaranteed_fc))) then
   raise exception 'Comprueba las fechas, la inscripción y la reserva del premio antes de habilitar.';
 end if;
 update public.dfc_z37_tournaments set visible=p_visible,state=case when not p_visible and t.state='open' then 'draft' else t.state end,updated_at=now() where id=t.id;
 return true;
end $$;
revoke all on function public.dfc_z405_admin_tournament_visibility(uuid,boolean) from public,anon;
grant execute on function public.dfc_z405_admin_tournament_visibility(uuid,boolean) to authenticated;
notify pgrst, 'reload schema';
