-- Z40.7: Unificar catálogo administrativo. No modifica saldos ni partidas.
CREATE OR REPLACE FUNCTION dfc_private.z407_regular_table(p_table_id bigint)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.id=p_table_id
 AND dfc_private.z405_regular_config(c.id)
 AND NOT EXISTS(SELECT 1 FROM dfc_private.z405_archived_domino_configs a WHERE a.config_id=c.id)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012r_created_tables z WHERE z.table_id=t.id AND z.retired_at IS NOT NULL)
 AND (c.mode='paid_pass' OR COALESCE(m.game_mode,'normal')='normal'));
$$;
REVOKE ALL ON FUNCTION dfc_private.z407_regular_table(bigint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.z407_table_busy(p_table_id bigint)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=p_table_id)
 OR EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=p_table_id AND h.status IN ('playing','shuffling'))
 OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m WHERE m.table_id=p_table_id AND m.status='active')
 OR EXISTS(SELECT 1 FROM public.rf_domino_012r_escrow e WHERE e.table_id=p_table_id AND e.status IN ('reserved','committed'))
 OR EXISTS(SELECT 1 FROM public.rf_domino_012r_waitlist w WHERE w.table_id=p_table_id AND w.status='waiting');
$$;
REVOKE ALL ON FUNCTION dfc_private.z407_table_busy(bigint) FROM PUBLIC,anon,authenticated;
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
 'visible',coalesce(m.is_visible,true),'pinned',exists(select 1 from dfc_private.z406_pinned_domino_tables p where p.table_id=t.id),'legacy_points',false,
 'occupied',(select count(*) from public.rf_domino_seats s where s.table_id=t.id),
 'playing',dfc_private.z407_table_busy(t.id)) order by t.table_no,t.id)
 from public.rf_domino_tables t left join public.rf_domino_012o_table_modes m on m.table_id=t.id where t.config_id=c.id and dfc_private.z407_regular_table(t.id)),'[]'::jsonb))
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
 select count(*) into tcount from public.rf_domino_tables t where config_id=p_config_id and dfc_private.z407_regular_table(t.id);
 if p_action='archive' then
   if p_table_id is not null then raise exception 'La eliminación corresponde a la configuración guardada'; end if;
   if exists(select 1 from public.rf_domino_tables t join public.rf_domino_seats s on s.table_id=t.id where t.config_id=p_config_id)
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_hands h on h.table_id=t.id where t.config_id=p_config_id and h.status in ('playing','shuffling'))
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_012n_matches m on m.table_id=t.id where t.config_id=p_config_id and m.status='active')
      or exists(select 1 from public.rf_domino_tables t where t.config_id=p_config_id and dfc_private.z407_table_busy(t.id))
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
   select t.id into selected_id from public.rf_domino_tables t where config_id=p_config_id and dfc_private.z407_regular_table(t.id);
   if selected_id is null and p_action='enable' then
     select coalesce(max(table_no),0)+1 into no from public.rf_domino_tables where config_id=p_config_id;
     insert into public.rf_domino_tables(config_id,table_no) values(p_config_id,no) returning id into selected_id;
   end if;
 end if;
 if selected_id is not null and not exists(select 1 from public.rf_domino_tables t where t.id=selected_id and t.config_id=p_config_id) then raise exception 'La mesa no pertenece a esta configuración';end if;
 if selected_id is not null and not dfc_private.z407_regular_table(selected_id) then raise exception 'Mesa antigua o retirada'; end if;
 if selected_id is not null then perform 1 from public.rf_domino_012r_created_tables where table_id=selected_id for update; end if;
 if selected_id is not null and exists(select 1 from public.rf_domino_012r_created_tables z where z.table_id=selected_id and z.retired_at is not null) then raise exception 'Mesa retirada. Crea o selecciona una mesa vigente.'; end if;
 if p_action='enable' then
   if not dfc_private.z407_regular_table(selected_id) then raise exception 'Mesa antigua o retirada; selecciona una mesa vigente'; end if;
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
       or dfc_private.z407_table_busy(selected_id)
     then raise exception 'Hay jugadores, partidas o fondos pendientes. Espera a que se desocupe.';end if;
     delete from dfc_private.z406_pinned_domino_tables where table_id=selected_id;
     insert into public.rf_domino_012o_table_modes(table_id,is_visible) values(selected_id,false)
     on conflict(table_id) do update set is_visible=false,updated_at=now();
   end if;
   if not exists(select 1 from public.rf_domino_tables t left join public.rf_domino_012o_table_modes m on m.table_id=t.id where t.config_id=p_config_id and coalesce(m.is_visible,true) and dfc_private.z407_regular_table(t.id)) then
     if exists(select 1 from public.rf_domino_tables t join public.rf_domino_seats s on s.table_id=t.id where t.config_id=p_config_id)
       or exists(select 1 from public.rf_domino_tables t join public.rf_domino_hands h on h.table_id=t.id where t.config_id=p_config_id and h.status in ('playing','shuffling'))
      or exists(select 1 from public.rf_domino_tables t join public.rf_domino_012n_matches m on m.table_id=t.id where t.config_id=p_config_id and m.status='active')
      or exists(select 1 from public.rf_domino_tables t where t.config_id=p_config_id and dfc_private.z407_table_busy(t.id))
     then raise exception 'Otra mesa de esta configuración tiene jugadores, partidas o fondos pendientes.';end if;
     update public.rf_domino_configs set active=false,updated_at=now() where id=p_config_id;
   end if;
 end if;
 return jsonb_build_object('ok',true,'table_id',selected_id,'enabled',p_action='enable');
end $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_admin_save_config_v012(p_id smallint, p_name text, p_mode text, p_min_entry numeric, p_hand_stake numeric, p_commission_pct numeric, p_pass_fee numeric, p_min_continue numeric, p_turn_seconds integer, p_shuffle_seconds numeric, p_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_mode text:=lower(trim(coalesce(p_mode,'')));
  v_name text:=left(trim(coalesce(p_name,'')),80);
  v_result jsonb;
begin
  if not public.rf_is_leader(auth.uid()) then
    raise exception 'Solo Administrador Líder';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1242990000::bigint+p_id::bigint);
  select mode into v_mode from public.rf_domino_configs where id=p_id for update;
  if not found or not dfc_private.z405_regular_config(p_id) or exists(select 1 from dfc_private.z405_archived_domino_configs a where a.config_id=p_id) then raise exception 'Configuración no disponible';end if;
  if v_name='' then
    raise exception 'Escribe un nombre para la mesa';
  end if;

  if v_mode not in ('normal','paid_pass') then
    raise exception 'Tipo de mesa inválido';
  end if;

  update public.rf_domino_configs
  set name=v_name,
      mode=v_mode,
      min_entry=round(greatest(coalesce(p_min_entry,0.001),0.001),3),
      hand_stake=round(greatest(coalesce(p_hand_stake,0),0),3),
      commission_pct=greatest(0,least(100,coalesce(p_commission_pct,0))),
      pass_fee=case
        when v_mode='paid_pass' then round(greatest(coalesce(p_pass_fee,0),0),3)
        else 0
      end,
      min_continue_balance=round(greatest(coalesce(p_min_continue,0),0),3),
      turn_seconds=greatest(5,least(120,coalesce(p_turn_seconds,20))),
      shuffle_seconds=greatest(1,least(15,coalesce(p_shuffle_seconds,4))),
      -- El estado solo cambia mediante el control unificado.
      updated_at=now()
  where id=p_id;

  if not found then
    raise exception 'Mesa no encontrada';
  end if;

  select to_jsonb(c) into v_result
  from public.rf_domino_configs c
  where c.id=p_id;

  return v_result;
end
$function$;
CREATE OR REPLACE FUNCTION public.rf_domino_admin_save_config_v11(p_id smallint, p_name text, p_min_entry numeric, p_hand_stake numeric, p_commission_pct numeric, p_pass_fee numeric, p_min_continue numeric, p_turn_seconds integer, p_shuffle_seconds numeric, p_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 RETURN public.rf_domino_admin_save_config_v012(p_id,p_name,(select mode from public.rf_domino_configs where id=p_id),p_min_entry,p_hand_stake,p_commission_pct,p_pass_fee,p_min_continue,p_turn_seconds,p_shuffle_seconds,p_active);
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z20_admin_table_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.rf_profiles p WHERE p.id=auth.uid() AND p.role='leader'
 ) THEN RAISE EXCEPTION 'Solo administrador líder'; END IF;
 RETURN jsonb_build_object('ok',true,'tables',coalesce((
   SELECT jsonb_agg(jsonb_build_object(
     'id',t.id,'table_no',t.table_no,'config_id',t.config_id,
     'category',c.name,'game_mode',CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END,'config_active',c.active,
     'is_visible',coalesce(m.is_visible,true),'entry_stake',m.entry_stake,
     'commission_pct',m.commission_pct,'points_target',coalesce(m.points_target,100),
     'capicua_bonus',coalesce(m.capicua_bonus,30),
     'pass_round_bonus',coalesce(m.pass_round_bonus,20),
     'points_seats_target',coalesce(m.points_seats_target,4),
     'occupied',(SELECT count(*) FROM public.rf_domino_seats s WHERE s.table_id=t.id),
     'playing',EXISTS(SELECT 1 FROM public.rf_domino_hands h
        WHERE h.table_id=t.id AND h.status IN ('playing','shuffling')),
     'min_entry',c.min_entry,'hand_stake',c.hand_stake
   ) ORDER BY t.config_id,t.table_no)
   FROM public.rf_domino_tables t
   JOIN public.rf_domino_configs c ON c.id=t.config_id
   LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
   WHERE dfc_private.z407_regular_table(t.id)
 ),'[]'::jsonb));
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z20_admin_table_visibility(p_table_id bigint, p_visible boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE cfg smallint;
BEGIN
 IF p_visible IS NULL THEN RAISE EXCEPTION 'Estado inválido'; END IF;
 SELECT config_id INTO STRICT cfg FROM public.rf_domino_tables WHERE id=p_table_id;
 RETURN public.dfc_z405_admin_domino_control(cfg,p_table_id,CASE WHEN p_visible THEN 'enable' ELSE 'disable' END);
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_012v_save_table(p_table_id bigint, p_mode text, p_target integer, p_capicua integer, p_round integer, p_entry numeric, p_pct numeric, p_seats integer, p_visible boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_cfg public.rf_domino_configs%rowtype;v_old public.rf_domino_012o_table_modes%rowtype;
 v_mode text;v_has_hand boolean;v_has_seat boolean;v_escrow boolean;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.rf_profiles
 WHERE id=auth.uid() AND role='leader') THEN RAISE EXCEPTION 'Solo el administrador líder puede configurar mesas';END IF;
 IF p_table_id IS NULL OR p_table_id<=0 OR p_target NOT BETWEEN 10 AND 50000
 OR p_capicua NOT BETWEEN 0 AND 10000 OR p_round NOT BETWEEN 0 AND 10000
 OR p_seats NOT BETWEEN 2 AND 4 OR p_visible IS NULL
 OR p_entry IS NULL OR p_entry<0.001 OR p_entry>5000
 OR p_entry<>round(p_entry,3) OR p_pct IS NULL
 OR p_pct<0 OR p_pct>=100 OR p_pct<>round(p_pct,3)
 THEN RAISE EXCEPTION 'Datos inválidos. Revisa montos, decimales y cupos';END IF;
 SELECT c.* INTO v_cfg FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=p_table_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mesa no encontrada';END IF;
 PERFORM pg_advisory_xact_lock(1242990000::bigint+v_cfg.id::bigint);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 SELECT * INTO v_old FROM public.rf_domino_012o_table_modes WHERE table_id=p_table_id FOR UPDATE;
 IF NOT FOUND OR NOT dfc_private.z407_regular_table(p_table_id) THEN RAISE EXCEPTION 'Mesa no disponible';END IF;
 v_mode:=v_old.game_mode;
 IF v_cfg.mode<>'paid_pass' AND p_mode NOT IN ('normal','points') THEN
  RAISE EXCEPTION 'Modalidad inválida';END IF;
 IF v_cfg.mode='paid_pass' AND p_mode<>'paid_pass' THEN
  RAISE EXCEPTION 'Pintintines debe conservar su modalidad';END IF;
 IF p_entry<v_cfg.min_entry THEN RAISE EXCEPTION 'Aporte inferior a mínimo de categoría (%)',v_cfg.min_entry;END IF;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=p_table_id
 AND h.status IN ('playing','shuffling')) OR EXISTS(SELECT 1 FROM public.rf_domino_012n_matches m
 WHERE m.table_id=p_table_id AND m.status='active') INTO v_has_hand;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.table_id=p_table_id
 AND s.state IN ('active','leave_after_hand')) INTO v_has_seat;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_012r_waitlist w WHERE w.table_id=p_table_id
 AND w.status='waiting') INTO v_escrow;
 IF (v_has_hand OR v_has_seat OR v_escrow) AND (
   v_old.game_mode IS DISTINCT FROM v_mode
   OR v_old.points_target IS DISTINCT FROM p_target
   OR v_old.capicua_bonus IS DISTINCT FROM p_capicua
   OR v_old.pass_round_bonus IS DISTINCT FROM p_round
   OR v_old.entry_stake IS DISTINCT FROM p_entry
   OR v_old.commission_pct IS DISTINCT FROM p_pct
   OR v_old.points_seats_target IS DISTINCT FROM p_seats
 ) THEN RAISE EXCEPTION 'La mesa tiene jugadores, partida o reservas. Espera a que esté vacía para cambiar las reglas';END IF;
 UPDATE public.rf_domino_012o_table_modes SET
 game_mode=v_mode,points_target=p_target,capicua_bonus=p_capicua,
 pass_round_bonus=p_round,entry_stake=round(p_entry,3),commission_pct=round(p_pct,3),
 points_seats_target=p_seats,
 theme=CASE WHEN v_cfg.mode='paid_pass' THEN 'gold' WHEN v_mode='points' THEN 'diamond' ELSE 'classic' END,
 updated_at=now()
 WHERE table_id=p_table_id;
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'mode',
 CASE WHEN v_cfg.mode='paid_pass' THEN 'paid_pass' ELSE v_mode END,
 'visible',v_old.is_visible,'entry_stake',p_entry,'commission_pct',p_pct,
 'points_target',p_target,'points_seats_target',p_seats);
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z20_admin_table_number(p_table_id bigint, p_number integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE cfg smallint; old_no integer;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(
   SELECT 1 FROM public.rf_profiles WHERE id=auth.uid() AND role='leader') THEN
   RAISE EXCEPTION 'Solo administrador líder';END IF;
 IF p_table_id IS NULL OR p_table_id<1 OR p_number IS NULL OR p_number<1 THEN
   RAISE EXCEPTION 'El número público debe ser entero positivo';END IF;
 SELECT config_id INTO cfg FROM public.rf_domino_tables WHERE id=p_table_id;
 IF cfg IS NULL THEN RAISE EXCEPTION 'Mesa no encontrada';END IF;
 -- Misma secuencia de locks que guardado y entrada; no cambiar PK.
 PERFORM pg_advisory_xact_lock(1242990000::bigint+cfg::bigint);
 PERFORM pg_advisory_xact_lock(1242900000::bigint+p_table_id);
 IF NOT dfc_private.z407_regular_table(p_table_id) THEN RAISE EXCEPTION 'Mesa no disponible';END IF;
 SELECT table_no INTO old_no FROM public.rf_domino_tables WHERE id=p_table_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM public.rf_domino_tables
   WHERE config_id=cfg AND table_no=p_number AND id<>p_table_id) THEN
   RAISE EXCEPTION 'Número ocupado en esta modalidad';END IF;
 UPDATE public.rf_domino_tables SET table_no=p_number WHERE id=p_table_id;
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,
  'old_number',old_no,'new_number',p_number);
END $function$;
CREATE OR REPLACE FUNCTION public.dfc_z37_admin_create_domino_config(p_name text, p_mode text, p_min_entry numeric)
 RETURNS smallint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_name text:=pg_catalog.btrim(p_name);v_id smallint;
begin
 if not coalesce(public.rf_is_leader(auth.uid()),false) then raise exception 'Solo Administrador Líder'; end if;
 if v_name is null or pg_catalog.length(v_name) not between 1 and 80 or p_mode is null or p_mode not in ('normal','paid_pass')
 or p_min_entry is null or p_min_entry not between 0.001 and 999999999.999 or p_min_entry<>pg_catalog.round(p_min_entry,3)
 then raise exception 'Nombre, modalidad o entrada mínima inválidos'; end if;
 perform pg_catalog.pg_advisory_xact_lock(1242999999::bigint);
 select i::smallint into v_id from pg_catalog.generate_series(8,32767) i where i<>30000 and not exists(select 1 from public.rf_domino_configs c where c.id=i) order by i limit 1;
 if v_id is null then raise exception 'Se alcanzó el límite del catálogo de mesas';end if;
 insert into public.rf_domino_configs(id,name,mode,min_entry,active) values(v_id,v_name,p_mode,p_min_entry,false);
 return v_id;
end $function$;
CREATE TABLE IF NOT EXISTS dfc_private.z407_create_requests(request_id uuid PRIMARY KEY,created_by uuid NOT NULL,config_id smallint NOT NULL REFERENCES public.rf_domino_configs(id));
ALTER TABLE dfc_private.z407_create_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.z407_create_requests FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.dfc_z407_admin_create_domino_config(p_name text,p_mode text,p_min_entry numeric,p_request_id uuid)
RETURNS smallint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_id smallint;
BEGIN
 IF NOT coalesce(public.rf_is_leader(auth.uid()),false) OR p_request_id IS NULL THEN RAISE EXCEPTION 'Acceso no autorizado';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(1242999999::bigint);
 SELECT config_id INTO v_id FROM dfc_private.z407_create_requests WHERE request_id=p_request_id AND created_by=auth.uid();
 IF FOUND THEN RETURN v_id;END IF;
 v_id:=public.dfc_z37_admin_create_domino_config(p_name,p_mode,p_min_entry);
 INSERT INTO dfc_private.z407_create_requests VALUES(p_request_id,auth.uid(),v_id);
 RETURN v_id;
END $$;
REVOKE ALL ON FUNCTION public.dfc_z407_admin_create_domino_config(text,text,numeric,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z407_admin_create_domino_config(text,text,numeric,uuid) TO authenticated,service_role;

-- Proteger solo mesas actualmente publicadas y vigentes; no resucitar mesas ocultas.
INSERT INTO dfc_private.z406_pinned_domino_tables(table_id)
SELECT t.id FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
WHERE c.active AND coalesce(m.is_visible,true) AND dfc_private.z407_regular_table(t.id)
ON CONFLICT DO NOTHING;

-- Normal Premium: configuración activa, mesa antigua de puntos oculta. Crear una mesa nueva sin alterar historial.
DO $repair$
DECLARE cfg smallint; new_id bigint; next_no integer;
BEGIN
 SELECT c.id INTO cfg FROM public.rf_domino_configs c WHERE c.id=4 AND c.active AND c.mode='normal' AND dfc_private.z405_regular_config(c.id)
 AND NOT EXISTS(SELECT 1 FROM dfc_private.z405_archived_domino_configs a WHERE a.config_id=c.id);
 IF cfg IS NULL THEN RETURN; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(1242990000::bigint+cfg::bigint);
 PERFORM pg_catalog.pg_advisory_xact_lock(1242900000::bigint+t.id) FROM public.rf_domino_tables t WHERE t.config_id=cfg ORDER BY t.id;
 IF EXISTS(SELECT 1 FROM public.rf_domino_tables t WHERE t.config_id=cfg AND dfc_private.z407_table_busy(t.id)) THEN RAISE EXCEPTION 'Normal Premium tiene actividad; no se modifica'; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_tables t JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.config_id=cfg AND m.game_mode='points' AND NOT m.is_visible)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_tables t WHERE t.config_id=cfg AND dfc_private.z407_regular_table(t.id)) THEN
  SELECT COALESCE(max(table_no),0)+1 INTO next_no FROM public.rf_domino_tables WHERE config_id=cfg;
  INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(cfg,next_no) RETURNING id INTO new_id;
  INSERT INTO public.rf_domino_012o_table_modes(table_id,game_mode,is_visible) VALUES(new_id,'normal',true)
    ON CONFLICT(table_id) DO UPDATE SET game_mode='normal',is_visible=true,updated_at=now();
  INSERT INTO dfc_private.z406_pinned_domino_tables VALUES(new_id) ON CONFLICT DO NOTHING;
 END IF;
END $repair$;
CREATE OR REPLACE FUNCTION public.dfc_z37_admin_save_points(p_input jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_enabled boolean;
 v_pass_fee numeric:=(p_input->>'pass_fee_fc')::numeric;
 v_id uuid; v_name text; v_players smallint; v_target int;
 v_fc numeric; v_diamonds bigint; v_limit bigint; v_pct numeric; v_min_pass numeric;
begin
 if (select auth.uid()) is null or not public.dfc_z37_is_admin() then raise exception 'Acceso no autorizado'; end if;
 v_enabled=false; -- Las nuevas configuraciones nacen deshabilitadas.
 v_name=trim(p_input->>'name');
 v_players=(p_input->>'players')::smallint;
 v_target=(p_input->>'target_points')::int;
 v_fc=(p_input->>'entry_fc')::numeric;
 v_diamonds=(p_input->>'entry_diamonds')::bigint;
 v_limit=0;
 v_pct=(p_input->>'admin_pct')::numeric; v_min_pass=(p_input->>'min_pass_balance_fc')::numeric;
 if v_name is null or v_players is null or v_target is null or v_fc is null or
    v_diamonds is null or v_limit is null or v_pct is null or
    length(v_name) not between 1 and 160 or v_players not between 2 and 4 or v_target<1 or
    (v_pass_fee is not null and (v_pass_fee<0 or v_pass_fee>999999 or round(v_pass_fee,3)<>v_pass_fee)) or
    v_fc<0 or v_diamonds<0 or v_limit<0 or v_pct not between 0 and 50 OR (v_min_pass IS NOT NULL AND (v_min_pass<0 OR v_min_pass>10000 OR round(v_min_pass,3)<>v_min_pass)) then
    raise exception 'Configuración inválida';
 end if;
 if p_input ? 'id' and p_input->>'id' is not null then
  v_id=(p_input->>'id')::uuid;
  -- Serialize visibility changes with seating, bot admission and rematch rotation.
  perform pg_advisory_xact_lock(hashtextextended(v_id::text,37));
  v_enabled:=NULL; -- Guardar reglas no cambia la visibilidad.
  IF v_enabled IS FALSE THEN
   perform pg_advisory_xact_lock(hashtextextended(v_id::text,37));
   if exists(
     select 1 from public.dfc_z37_points_matches m
     join public.dfc_z37_points_participants p on p.match_id=m.id
     join public.dfc_z37_points_configs c on c.id=m.config_id and c.enabled
     where m.config_id=v_id and m.state='waiting' and m.replay_from is null
   ) then
     raise exception 'Hay jugadores esperando. La mesa seguirá visible hasta que comience la partida o se desocupe.';
   end if;
  END IF;
  update public.dfc_z37_points_configs
  set allow_short_start=coalesce((p_input->>'allow_short_start')::boolean,allow_short_start),min_pass_balance_fc=coalesce(v_min_pass,min_pass_balance_fc),pass_fee_fc=coalesce(v_pass_fee,pass_fee_fc),bots_allowed=coalesce((p_input->>'bots_allowed')::boolean,bots_allowed),name=v_name,players=v_players,target_points=v_target,entry_fc=v_fc,
      entry_diamonds=v_diamonds,max_negative_diamonds=v_limit,admin_pct=v_pct,diamond_admin_pct=coalesce((p_input->>'diamond_admin_pct')::numeric,diamond_admin_pct),
      enabled=coalesce(v_enabled,enabled),updated_at=now()
  where id=v_id and archived_at is null;
  if not found then raise exception 'Mesa por puntos no encontrada'; end if;
 else
  insert into public.dfc_z37_points_configs(allow_short_start,min_pass_balance_fc,pass_fee_fc,bots_allowed,name,players,target_points,entry_fc,entry_diamonds,max_negative_diamonds,admin_pct,diamond_admin_pct,enabled)
  values(coalesce((p_input->>'allow_short_start')::boolean,false),coalesce(v_min_pass,0),coalesce(v_pass_fee,0),coalesce((p_input->>'bots_allowed')::boolean,false),v_name,v_players,v_target,v_fc,v_diamonds,v_limit,v_pct,coalesce((p_input->>'diamond_admin_pct')::numeric,v_pct),coalesce(v_enabled,false)) returning id into v_id;
 end if;
 return v_id;
end;
$function$;
