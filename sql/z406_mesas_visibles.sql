CREATE TABLE IF NOT EXISTS dfc_private.z406_pinned_domino_tables (table_id bigint PRIMARY KEY REFERENCES public.rf_domino_tables(id) ON DELETE CASCADE);
REVOKE ALL ON dfc_private.z406_pinned_domino_tables FROM PUBLIC, anon, authenticated;
ALTER TABLE dfc_private.z406_pinned_domino_tables ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.dfc_z405_admin_domino_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'active',c.active,'tables',
 coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'number',t.table_no,
 'visible',coalesce(m.is_visible,true),'legacy_points',c.mode='normal' and coalesce(m.game_mode,'normal')='points',
 'occupied',(select count(*) from public.rf_domino_seats s where s.table_id=t.id),
 'playing',exists(select 1 from public.rf_domino_hands h where h.table_id=t.id and h.status in ('playing','shuffling'))) order by t.table_no,t.id)
 from public.rf_domino_tables t left join public.rf_domino_012o_table_modes m on m.table_id=t.id where t.config_id=c.id and not exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=t.id and z.retired_at is not null)),'[]'::jsonb))
 order by c.id) from public.rf_domino_configs c where dfc_private.z405_regular_config(c.id)
 and not exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=c.id)),'[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.dfc_z405_admin_domino_control(p_config_id smallint, p_table_id bigint, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 select count(*) into tcount from public.rf_domino_tables t where config_id=p_config_id and not exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=t.id and z.retired_at is not null);
 if p_action='archive' then
   if p_table_id is not null then raise exception 'La eliminación corresponde a la configuración guardada'; end if;
   if exists(select 1 from public.rf_domino_tables t join public.rf_domino_seats s on s.table_id=t.id where t.config_id=p_config_id)
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_hands h on h.table_id=t.id where t.config_id=p_config_id and h.status in ('playing','shuffling'))
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_012n_matches m on m.table_id=t.id where t.config_id=p_config_id and m.status='active')
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_012r_escrow e on e.table_id=t.id where t.config_id=p_config_id and e.status in ('reserved','committed'))
   then raise exception 'Hay jugadores, partidas o fondos pendientes. Espera a que se desocupen las mesas.';end if;
   update public.rf_domino_configs set active=false,updated_at=now() where id=p_config_id;
   insert into public.rf_domino_012o_table_modes(table_id,is_visible)
   select id,false from public.rf_domino_tables where config_id=p_config_id
   on conflict(table_id) do update set is_visible=false,updated_at=now();
   delete from dfc_private.z406_pinned_domino_tables p using public.rf_domino_tables t where p.table_id=t.id and t.config_id=p_config_id;
   insert into dfc_private.z405_archived_domino_configs(config_id,archived_by) values(p_config_id,auth.uid());
   return jsonb_build_object('ok',true,'archived',true);
 end if;
 if selected_id is null then
   if tcount>1 then raise exception 'Selecciona la mesa física exacta'; end if;
   select t.id into selected_id from public.rf_domino_tables t where config_id=p_config_id and not exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=t.id and z.retired_at is not null);
   if selected_id is null and p_action='enable' then
     select coalesce(max(table_no),0)+1 into no from public.rf_domino_tables where config_id=p_config_id;
     insert into public.rf_domino_tables(config_id,table_no) values(p_config_id,no) returning id into selected_id;
   end if;
 end if;
 if selected_id is not null and not exists(select 1 from public.rf_domino_tables t where t.id=selected_id and t.config_id=p_config_id) then raise exception 'La mesa no pertenece a esta configuración';end if;
 if selected_id is not null then perform 1 from public.rf_domino_012r_created_tables where table_id=selected_id for update; end if;
 if selected_id is not null and exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=selected_id and z.retired_at is not null) then raise exception 'Mesa retirada. Crea o selecciona una mesa vigente.'; end if;
 if p_action='enable' then
   if c.mode='normal' and exists(select 1 from public.rf_domino_012o_table_modes m where m.table_id=selected_id and m.game_mode='points') then
     raise exception 'Mesa del sistema antiguo por puntos: crea una nueva en la modalidad Por puntos.';
   end if;
   update public.rf_domino_configs set active=true,updated_at=now() where id=p_config_id;
   insert into dfc_private.z406_pinned_domino_tables(table_id) values(selected_id) on conflict do nothing;
   update public.rf_domino_012r_created_tables set empty_since=null where table_id=selected_id and retired_at is null;
   insert into public.rf_domino_012o_table_modes(table_id,is_visible) values(selected_id,true)
   on conflict(table_id) do update set is_visible=true,updated_at=now();
 else
   if selected_id is not null then
     if exists(select 1 from public.rf_domino_seats s where s.table_id=selected_id)
       or exists(select 1 from public.rf_domino_hands h where h.table_id=selected_id and h.status in ('playing','shuffling'))
       or exists(select 1 from public.rf_domino_012n_matches m where m.table_id=selected_id and m.status='active')
       or exists(select 1 from public.rf_domino_012r_escrow e where e.table_id=selected_id and e.status in ('reserved','committed'))
     then raise exception 'Hay jugadores, partidas o fondos pendientes. Espera a que se desocupe.';end if;
     delete from dfc_private.z406_pinned_domino_tables where table_id=selected_id;
     insert into public.rf_domino_012o_table_modes(table_id,is_visible) values(selected_id,false)
     on conflict(table_id) do update set is_visible=false,updated_at=now();
   end if;
   if not exists(select 1 from public.rf_domino_tables t left join public.rf_domino_012o_table_modes m on m.table_id=t.id where t.config_id=p_config_id and coalesce(m.is_visible,true) and not exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=t.id and z.retired_at is not null)) then
     if exists(select 1 from public.rf_domino_tables t join public.rf_domino_seats s on s.table_id=t.id where t.config_id=p_config_id)
       or exists(select 1 from public.rf_domino_tables t join public.rf_domino_hands h on h.table_id=t.id where t.config_id=p_config_id and h.status in ('playing','shuffling'))
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_012n_matches m on m.table_id=t.id where t.config_id=p_config_id and m.status='active')
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_012r_escrow e on e.table_id=t.id where t.config_id=p_config_id and e.status in ('reserved','committed'))
     then raise exception 'Otra mesa de esta configuración tiene jugadores, partidas o fondos pendientes.';end if;
     update public.rf_domino_configs set active=false,updated_at=now() where id=p_config_id;
   end if;
 end if;
 return jsonb_build_object('ok',true,'table_id',selected_id,'enabled',p_action='enable');
end $function$;

CREATE OR REPLACE FUNCTION public.rf_domino_get_lobby_v11()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  outj jsonb;
begin
  if auth.uid() is null then raise exception 'Sesión requerida'; end if;

  select jsonb_build_object(
    'configs',coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',c.id,'name',c.name,'mode',c.mode,'min_entry',c.min_entry,
          'hand_stake',c.hand_stake,'commission_pct',c.commission_pct,
          'pass_fee',c.pass_fee,'min_continue_balance',c.min_continue_balance,
          'turn_seconds',c.turn_seconds,'shuffle_seconds',c.shuffle_seconds,'active',c.active
        ) order by c.id
      )
      from public.rf_domino_configs c where c.active
    ),'[]'::jsonb),
    'tables',coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',t.id,'config_id',t.config_id,'table_no',t.table_no,'is_visible',coalesce(z20_visibility.is_visible,true),
          'players',(select count(*) from public.rf_domino_seats s where s.table_id=t.id and s.state='active'),
          'hand_status',(
            select h.status from public.rf_domino_hands h
            where h.table_id=t.id and h.status in ('shuffling','playing')
            order by h.id desc limit 1
          ),
          'playing',exists(
            select 1 from public.rf_domino_hands h
            where h.table_id=t.id and h.status in ('shuffling','playing')
          )
        ) order by t.config_id,t.table_no
      )
      from public.rf_domino_tables t
      left join public.rf_domino_012o_table_modes z20_visibility on z20_visibility.table_id=t.id
      where (coalesce(z20_visibility.is_visible,true) and not exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=t.id and z.retired_at is not null)) or exists(
        select 1 from public.rf_domino_seats zs where zs.table_id=t.id
        and zs.user_id=auth.uid() and zs.state in ('active','leave_after_hand')
      )
    ),'[]'::jsonb),
    'my_table',(
      select ds.table_id from public.rf_domino_seats ds
      where ds.user_id=auth.uid() and ds.state in ('active','leave_after_hand') limit 1
    ),
    'my_state',(
      select ds.state from public.rf_domino_seats ds
      where ds.user_id=auth.uid() and ds.state in ('active','leave_after_hand') limit 1
    )
  ) into outj;
  return outj;
end
$function$;

CREATE OR REPLACE FUNCTION public.rf_domino_012o_table_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_tables jsonb;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'No autenticado'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'table_id',t.id,'config_id',t.config_id,
  'game_mode',CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END,
  'points_target',coalesce(m.points_target,100),
  'points_seats_target',coalesce(m.points_seats_target,4),
  'capicua_bonus',coalesce(m.capicua_bonus,30),
  'pass_round_bonus',coalesce(m.pass_round_bonus,20),
  'theme',CASE WHEN c.mode='paid_pass' THEN 'gold'
    WHEN coalesce(m.game_mode,'normal')='points' THEN 'diamond' ELSE 'classic' END,
  'is_visible',(coalesce(m.is_visible,true) and not exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=t.id and z.retired_at is not null)),
  'entry_stake',greatest(c.min_entry,coalesce(m.entry_stake,c.hand_stake)),
  'commission_pct',coalesce(m.commission_pct,c.commission_pct),
  'config_min_entry',c.min_entry,'config_hand_stake',c.hand_stake,
  'config_name',c.name,'paid_pass',c.mode='paid_pass') ORDER BY t.config_id,t.id),'[]'::jsonb)
 INTO v_tables FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id;
 RETURN v_tables;
END $function$;

CREATE OR REPLACE FUNCTION public.rf_domino_012x_retire_empty()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_n integer;
BEGIN
 IF auth.uid() IS NULL AND current_user NOT IN('postgres','service_role') THEN
  RAISE EXCEPTION 'No autorizado'; END IF;
 UPDATE public.rf_domino_012r_created_tables z
 SET retired_at=now()
 WHERE z.retired_at IS NULL AND z.empty_since<=now()-interval '40 seconds'
   AND NOT EXISTS(SELECT 1 FROM dfc_private.z406_pinned_domino_tables p WHERE p.table_id=z.table_id)
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=z.table_id
     AND s.state IN ('active','leave_after_hand'))
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=z.table_id
     AND h.status IN ('playing','shuffling'))
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m WHERE m.table_id=z.table_id AND m.status='active')
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012r_escrow e WHERE e.table_id=z.table_id
    AND e.status IN ('reserved','committed'));
 GET DIAGNOSTICS v_n=ROW_COUNT;
 UPDATE public.rf_domino_012o_table_modes m SET is_visible=false
 FROM public.rf_domino_012r_created_tables z
 WHERE z.table_id=m.table_id AND z.retired_at IS NOT NULL AND m.is_visible IS DISTINCT FROM false;
 RETURN v_n;
END $function$;
