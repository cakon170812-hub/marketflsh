create or replace function public.dfc_z405_admin_points_control(p_config uuid,p_action text)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501';end if;
 if p_action is null or p_action not in ('enable','disable','archive') then raise exception 'Acción inválida';end if;
 perform pg_catalog.pg_advisory_xact_lock(hashtextextended(p_config::text,37));
 if not exists(select 1 from public.dfc_z37_points_configs c where c.id=p_config and c.archived_at is null) then raise exception 'Mesa no encontrada';end if;
 if p_action<>'enable' and exists(
  select 1 from public.dfc_z37_points_matches m where m.config_id=p_config and (exists(select 1 from public.rf_domino_seats s where s.table_id=m.engine_table_id)
  or (m.state in ('waiting','playing') and exists(select 1 from public.dfc_z37_points_participants p where p.match_id=m.id)))
 ) then raise exception 'Hay jugadores en una partida o esperando. Espera a que se desocupe.';end if;
 if p_action='archive' then perform public.dfc_z37_admin_archive_points(p_config);
 else update public.dfc_z37_points_configs set enabled=p_action='enable',updated_at=now() where id=p_config and archived_at is null;end if;
 return true;
end $$;
revoke all on function public.dfc_z405_admin_points_control(uuid,text) from public,anon;
grant execute on function public.dfc_z405_admin_points_control(uuid,text) to authenticated;

