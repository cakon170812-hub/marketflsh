-- Z40.18 / 09: support four independently provisioned automatic players.
ALTER TABLE public.rf_domino_bot_agents_v17 DROP CONSTRAINT rf_domino_bot_agents_v17_slot_check, ADD CONSTRAINT rf_domino_bot_agents_v17_slot_check CHECK(slot BETWEEN 1 AND 4);
ALTER TABLE public.rf_domino_bot_instances_v18 DROP CONSTRAINT rf_domino_bot_instances_v18_slot_check, ADD CONSTRAINT rf_domino_bot_instances_v18_slot_check CHECK(slot BETWEEN 1 AND 4);
ALTER TABLE public.rf_domino_bot_targets_v19 DROP CONSTRAINT rf_domino_bot_targets_v19_target_count_check, ADD CONSTRAINT rf_domino_bot_targets_v19_target_count_check CHECK(target_count BETWEEN 0 AND 4);
INSERT INTO public.rf_domino_bot_agents_v17(slot,display_name,difficulty,enabled,play_delay_seconds) VALUES(4,'Robot 4',50,false,3) ON CONFLICT(slot) DO NOTHING;
ALTER POLICY mf184_leader_bot_avatars_insert ON storage.objects WITH CHECK (bucket_id='mf-bot-avatars' AND public.rf_is_leader(auth.uid()) AND name ~ '^robot-[1234]/[a-f0-9-]{36}\.jpg$');
CREATE OR REPLACE FUNCTION public.rf_domino_bot_avatar_v17(p_slot integer, p_url text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE u uuid; avatar text:=trim(coalesce(p_url,'')); BEGIN
 IF NOT public.rf_is_leader() THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_slot NOT BETWEEN 1 AND 4 THEN RAISE EXCEPTION 'Robot inválido'; END IF;
 IF length(avatar)>500 OR (avatar<>'' AND avatar !~* '^https://[^[:space:]]+$') THEN
  RAISE EXCEPTION 'Usa una URL HTTPS válida de imagen (máximo 500 caracteres)'; END IF;
 SELECT user_id INTO u FROM public.rf_domino_bot_agents_v17 WHERE slot=p_slot;
 IF u IS NULL THEN RAISE EXCEPTION 'Vincula primero la cuenta del robot'; END IF;
 UPDATE public.rf_domino_bot_agents_v17 SET avatar_url=nullif(avatar,''),updated_at=clock_timestamp() WHERE slot=p_slot;
 UPDATE public.rf_profiles SET avatar_url=nullif(avatar,''),updated_at=clock_timestamp() WHERE id=u;
 RETURN true;
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_config_v17(p_slot integer, p_public_id text, p_name text, p_difficulty integer, p_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE u uuid:=auth.uid(); bot_id uuid; nm text:=left(trim(coalesce(p_name,'')),36); BEGIN
 IF NOT public.rf_is_leader(u) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_slot NOT BETWEEN 1 AND 4 OR p_difficulty NOT BETWEEN 0 AND 100 THEN
  RAISE EXCEPTION 'Robot o nivel fuera del rango permitido'; END IF;
 IF nm='' THEN RAISE EXCEPTION 'Escribe un nombre'; END IF;
 IF trim(coalesce(p_public_id,''))<>'' THEN
  SELECT p.id INTO bot_id FROM public.rf_profiles p
  WHERE p.public_id=trim(p_public_id) AND p.role='user'
    AND EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 c WHERE c.user_id=p.id);
  IF bot_id IS NULL THEN RAISE EXCEPTION 'Registra la cuenta robot y autorízala desde su sesión antes de vincularla'; END IF;
  IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=bot_id
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 WHERE user_id=bot_id)) THEN
   RAISE EXCEPTION 'La cuenta está sentada como jugador real. Debe salir primero'; END IF;
  IF EXISTS(SELECT 1 FROM public.rf_domino_bot_agents_v17 WHERE user_id=bot_id AND slot<>p_slot) THEN
   RAISE EXCEPTION 'Este ID ya pertenece a otro robot'; END IF;
 ELSE
  SELECT user_id INTO bot_id FROM public.rf_domino_bot_agents_v17 WHERE slot=p_slot;
 END IF;
 IF p_enabled AND bot_id IS NULL THEN RAISE EXCEPTION 'Primero vincula el ID de una cuenta dedicada'; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_agents_v17 a ON a.user_id=s.user_id WHERE a.slot=p_slot) THEN
  -- Se puede editar dificultad/nombre activo, pero no cambiar el ID sentado.
  IF (SELECT user_id FROM public.rf_domino_bot_agents_v17 WHERE slot=p_slot) IS DISTINCT FROM bot_id THEN
   RAISE EXCEPTION 'No cambies el ID de un robot mientras juega'; END IF;
 END IF;
 UPDATE public.rf_domino_bot_agents_v17 SET user_id=bot_id,display_name=nm,
 difficulty=p_difficulty,enabled=coalesce(p_enabled,false),updated_at=clock_timestamp()
 WHERE slot=p_slot;
 IF bot_id IS NOT NULL THEN
  UPDATE public.rf_profiles SET first_name=nm,last_name='',updated_at=clock_timestamp() WHERE id=bot_id;
  PERFORM public.rf_domino_bot_sweep_v17();
 END IF;
 RETURN jsonb_build_object('ok',true,'slot',p_slot,'name',nm,'enabled',p_enabled);
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_instance_v18(p_table_id bigint, p_slot integer, p_public_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE uid uuid; old uuid; code text:=trim(coalesce(p_public_id,'')); tname text; tav text; BEGIN
 IF NOT public.rf_is_leader() THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_slot NOT BETWEEN 1 AND 4 OR NOT EXISTS(SELECT 1 FROM public.rf_domino_tables WHERE id=p_table_id) THEN
  RAISE EXCEPTION 'Mesa o robot inválido'; END IF;
 SELECT user_id INTO old FROM public.rf_domino_bot_instances_v18
 WHERE table_id=p_table_id AND slot=p_slot FOR UPDATE;
 IF code<>'' THEN
  SELECT p.id INTO uid FROM public.rf_profiles p WHERE p.public_id=code AND p.role='user'
  AND EXISTS(SELECT 1 FROM public.rf_domino_bot_claims_v17 c WHERE c.user_id=p.id);
  IF uid IS NULL THEN RAISE EXCEPTION 'Primero registra y autoriza la cuenta robot'; END IF;
  IF uid=(SELECT receiver_user_id FROM public.rf_domino_bot_fund_v17 WHERE id=1)
  OR EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18
    WHERE user_id=uid AND (table_id<>p_table_id OR slot<>p_slot)) THEN
   RAISE EXCEPTION 'Una cuenta robot no puede ocupar varias mesas'; END IF;
 ELSE uid:=NULL; END IF;
 IF old IS DISTINCT FROM uid AND old IS NOT NULL
  AND EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=old) THEN
  RAISE EXCEPTION 'El robot debe levantarse antes de cambiar su ID'; END IF;
 IF uid IS NOT NULL AND uid IS DISTINCT FROM old
  AND EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=uid) THEN
  RAISE EXCEPTION 'Esta cuenta ya está sentada'; END IF;
 INSERT INTO public.rf_domino_bot_instances_v18(table_id,slot,user_id)
 VALUES(p_table_id,p_slot,uid)
 ON CONFLICT(table_id,slot) DO UPDATE SET user_id=excluded.user_id;
 SELECT display_name,avatar_url INTO tname,tav FROM public.rf_domino_bot_agents_v17 WHERE slot=p_slot;
 IF uid IS NOT NULL THEN
  UPDATE public.rf_profiles SET first_name=tname,last_name='',avatar_url=tav,updated_at=clock_timestamp() WHERE id=uid;
  PERFORM public.rf_domino_bot_sweep_v18();
 END IF;
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'slot',p_slot,'public_id',code);
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_save_template_v195(p_slot integer, p_name text, p_difficulty integer, p_avatar text, p_seconds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 IF NOT public.rf_is_leader(auth.uid()) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_slot NOT BETWEEN 1 AND 4 OR p_seconds IS NULL OR p_seconds NOT BETWEEN 1 AND 10 THEN
   RAISE EXCEPTION 'Robot o tiempo inválido (1 a 10 segundos)';
 END IF;
 PERFORM public.rf_domino_bot_template_v18(p_slot,p_name,p_difficulty,p_avatar);
 UPDATE public.rf_domino_bot_agents_v17
  SET play_delay_seconds=p_seconds,updated_at=clock_timestamp() WHERE slot=p_slot;
 IF NOT FOUND THEN RAISE EXCEPTION 'No existe la plantilla del robot %',p_slot; END IF;
 RETURN jsonb_build_object('ok',true,'slot',p_slot,'play_delay_seconds',p_seconds);
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_template_v18(p_slot integer, p_name text, p_difficulty integer, p_avatar text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE nm text:=left(trim(coalesce(p_name,'')),36); av text:=nullif(trim(coalesce(p_avatar,'')),''); BEGIN
 IF NOT public.rf_is_leader() THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_slot NOT BETWEEN 1 AND 4 OR p_difficulty NOT BETWEEN 0 AND 100 OR nm='' THEN
  RAISE EXCEPTION 'Nombre, robot o dificultad inválidos'; END IF;
 IF av IS NOT NULL AND (length(av)>500 OR av !~* '^https://[^[:space:]]+$') THEN
  RAISE EXCEPTION 'La fotografía debe ser una URL HTTPS válida'; END IF;
 UPDATE public.rf_domino_bot_agents_v17 SET display_name=nm,difficulty=p_difficulty,
  avatar_url=av,updated_at=clock_timestamp() WHERE slot=p_slot;
 UPDATE public.rf_profiles p SET first_name=nm,last_name='',avatar_url=av,updated_at=clock_timestamp()
  WHERE EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 i
    WHERE i.slot=p_slot AND i.user_id=p.id);
 RETURN true;
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_bind_auto_v19(p_table_id bigint, p_slot integer, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE profile public.rf_profiles; claimed uuid; tname text; tav text; bonus numeric(18,3); bot_flag boolean;
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
   RAISE EXCEPTION 'Solo el servicio de Supabase puede registrar robots'; END IF;
 IF p_slot NOT BETWEEN 1 AND 4 OR p_user_id IS NULL OR
    NOT EXISTS(SELECT 1 FROM public.rf_domino_tables WHERE id=p_table_id) THEN
   RAISE EXCEPTION 'Mesa, robot o usuario inválido'; END IF;
 PERFORM pg_advisory_xact_lock(1919000000::bigint+p_table_id);
 SELECT coalesce((u.raw_app_meta_data->>'mf_bot')::boolean,false) INTO bot_flag
 FROM auth.users u WHERE u.id=p_user_id;
 IF NOT coalesce(bot_flag,false) THEN RAISE EXCEPTION 'La cuenta no pertenece al sistema automático'; END IF;
 SELECT * INTO profile FROM public.rf_profiles WHERE id=p_user_id FOR UPDATE;
 IF profile.id IS NULL OR profile.role<>'user' THEN
   RAISE EXCEPTION 'La cuenta automática no tiene perfil válido; vuelve a intentar'; END IF;
 SELECT user_id INTO claimed FROM public.rf_domino_bot_instances_v18
 WHERE table_id=p_table_id AND slot=p_slot FOR UPDATE;
 IF claimed IS NOT NULL AND claimed<>p_user_id THEN
   RAISE EXCEPTION 'El asiento ya tiene una cuenta: desasocia la anterior de forma segura antes de cambiarla'; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18
   WHERE user_id=p_user_id AND (table_id<>p_table_id OR slot<>p_slot)) THEN
   RAISE EXCEPTION 'Este robot ya pertenece a otra mesa'; END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_seats
   WHERE user_id=p_user_id AND table_id<>p_table_id) THEN
   RAISE EXCEPTION 'La cuenta ya está jugando en otra mesa'; END IF;
 -- Solo durante primera vinculación de un usuario bot dedicado y no sentado.
 IF claimed IS NULL THEN
   IF EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE user_id=p_user_id) THEN
     RAISE EXCEPTION 'La cuenta debe estar libre antes de asignarla'; END IF;
   bonus:=round(coalesce(profile.balance,0),3);
   IF bonus>0 THEN
     UPDATE public.rf_profiles SET balance=balance-bonus,updated_at=clock_timestamp()
     WHERE id=p_user_id AND balance>=bonus;
     IF NOT FOUND THEN RAISE EXCEPTION 'Saldo robot concurrente; intenta de nuevo'; END IF;
     PERFORM public.rf_add_ledger(p_user_id,-bonus,'BOT_BONO_ANULADO',
       'Retiro de saldo de alta no aplicable a cuenta automática',NULL);
   END IF;
 END IF;
 INSERT INTO public.rf_domino_bot_instances_v18(table_id,slot,user_id)
 VALUES(p_table_id,p_slot,p_user_id)
 ON CONFLICT(table_id,slot) DO UPDATE SET user_id=excluded.user_id;
 INSERT INTO public.rf_domino_bot_claims_v17(user_id)
 VALUES(p_user_id) ON CONFLICT(user_id) DO NOTHING;
 -- Enable slot four exclusively after a verified automatic account is bound.
 IF p_slot=4 THEN
   UPDATE public.rf_domino_bot_agents_v17 SET user_id=p_user_id,enabled=true,updated_at=clock_timestamp()
   WHERE slot=4 AND user_id IS NULL;
 END IF;
 SELECT display_name,avatar_url INTO tname,tav FROM public.rf_domino_bot_agents_v17 WHERE slot=p_slot;
 UPDATE public.rf_profiles SET first_name=tname,last_name='',avatar_url=tav,updated_at=clock_timestamp()
 WHERE id=p_user_id;
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'slot',p_slot,
   'public_id',profile.public_id);
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_set_count_v19(p_table_id bigint, p_count integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE present integer; live boolean; r record; state jsonb;
BEGIN
 IF NOT public.rf_is_leader(auth.uid()) THEN RAISE EXCEPTION 'Solo Administrador Líder'; END IF;
 IF p_count IS NULL OR p_count<0 OR p_count>4 THEN RAISE EXCEPTION 'Elige entre 0 y 4 robots'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_tables WHERE id=p_table_id) THEN RAISE EXCEPTION 'La mesa no existe'; END IF;
 PERFORM pg_advisory_xact_lock(1919000000::bigint+p_table_id);
 SELECT count(*) INTO present FROM public.rf_domino_bot_instances_v18
 WHERE table_id=p_table_id AND user_id IS NOT NULL;
 IF present<p_count THEN
   RAISE EXCEPTION 'Faltan cuentas automáticas: asignadas %, solicitadas %',present,p_count;
 END IF;
 INSERT INTO public.rf_domino_bot_targets_v19(table_id,target_count,updated_at)
 VALUES(p_table_id,p_count,clock_timestamp())
 ON CONFLICT(table_id) DO UPDATE SET target_count=excluded.target_count,updated_at=clock_timestamp();
 INSERT INTO public.rf_domino_bot_tables_v18(table_id,enabled,updated_at)
 VALUES(p_table_id,p_count>0,clock_timestamp())
 ON CONFLICT(table_id) DO UPDATE SET enabled=excluded.enabled,updated_at=clock_timestamp();
 IF p_count>0 THEN
   PERFORM public.rf_domino_bot_manage_v18(p_table_id);
 ELSE
   SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands
    WHERE table_id=p_table_id AND status IN ('playing','shuffling')) INTO live;
   FOR r IN SELECT s.id FROM public.rf_domino_seats s
     JOIN public.rf_domino_bot_instances_v18 i ON i.user_id=s.user_id
     WHERE s.table_id=p_table_id FOR UPDATE OF s LOOP
     -- Desactivar es diferido: NO quitar al bot de su mano ni desactivar readiness.
     -- El ciclo servidor lo retirará tras liquidar la mano (cuando live=false).
     IF NOT live THEN
       PERFORM public.rf_domino_return_seat_v11(r.id,'Bots desactivados por administrador');
     END IF;
   END LOOP;
   PERFORM public.rf_domino_bot_sweep_v18();
 END IF;
 RETURN jsonb_build_object('ok',true,'table_id',p_table_id,'target_count',p_count,
   'enabled',p_count>0,'accounts_ready',present);
END $function$;
CREATE OR REPLACE FUNCTION dfc_private.seat_points_bot(t bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare g public.dfc_z37_points_matches%rowtype; bot record; seat smallint; seated int; target int; inserted int:=0; bots int; humans int; pass_reserve numeric;
begin
 select * into g from public.dfc_z37_points_matches where engine_table_id=t;
 if not found or g.state<>'waiting' or not pg_try_advisory_xact_lock(hashtextextended(g.config_id::text,37)) then return 0; end if;
 select * into strict g from public.dfc_z37_points_matches where id=g.id for update;
 if g.state<>'waiting' or not exists(select 1 from public.dfc_z37_points_configs where id=g.config_id and enabled and bots_allowed)
 then return 0; end if;
 select greatest(coalesce(c.min_pass_balance_fc,0),0) into strict pass_reserve
 from public.dfc_z37_points_configs c where c.id=g.config_id;
 select count(*) into humans from public.rf_domino_seats s
 where s.table_id=t and s.state='active'
 and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id);
 -- Bots may fill a board without humans when the administrator has explicitly selected a count.
 -- A board-specific setting wins. Reuse the last explicit setting when the
 -- lobby replaces its board, with the same cap used by the shared engine.
 select coalesce(
   (select target_count from public.rf_domino_bot_targets_v19 where table_id=t),
   (select tg.target_count from public.rf_domino_bot_targets_v19 tg
    join public.dfc_z37_points_matches m on m.engine_table_id=tg.table_id
    where m.config_id=g.config_id order by tg.updated_at desc,tg.table_id desc limit 1),
   CASE WHEN humans=0 THEN 0 ELSE 3 END) into target;
 select count(*) into bots from public.rf_domino_seats s
 join public.rf_domino_bot_instances_v18 i on i.table_id=s.table_id and i.user_id=s.user_id
 where s.table_id=t;
 while bots<least(greatest(target,0),4,greatest(g.players-humans,0)) loop
 exit when not exists(select 1 from public.rf_domino_bot_fund_v17 where id=1 and enabled and balance>=g.entry_fc+pass_reserve)
 or (g.entry_diamonds>0 and not exists(select 1 from public.dfc_z15_admin_diamond_vault where id=1 and balance>=g.entry_diamonds));
 select i.table_id,i.slot,i.user_id into bot from public.rf_domino_bot_instances_v18 i
 join public.rf_domino_bot_agents_v17 a on a.slot=i.slot and a.enabled

 where i.user_id is not null and (
   exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=i.table_id and m.config_id=g.config_id)
   or exists(select 1 from dfc_private.points_bot_catalog x where x.user_id=i.user_id and x.config_id=g.config_id)
 ) and not exists(select 1 from public.rf_domino_seats s where s.user_id=i.user_id)
 and (i.table_id=t or not exists(select 1 from public.rf_domino_bot_instances_v18 x where x.table_id=t and x.slot=i.slot))
 order by (i.table_id=t) desc,i.slot limit 1 for update of i skip locked;
 exit when not found;
 select n into seat from generate_series(1,g.players) n where not exists(select 1 from public.rf_domino_seats s where s.table_id=t and s.seat_no=n) order by n limit 1;
 exit when seat is null;
 if bot.table_id<>t then update public.rf_domino_bot_instances_v18 set table_id=t where table_id=bot.table_id and slot=bot.slot; end if;
 -- The existing participant triggers reserve the prize contribution separately.
 if pass_reserve>0 then
   perform public.rf_domino_bot_book_v17(-pass_reserve,'DOMINO_PUNTOS_BOT_SALDO_PASES',bot.user_id,t);
 end if;
 insert into public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
 values(t,bot.user_id,seat,pass_reserve,'active',true,now());
 insert into public.dfc_z37_points_participants(match_id,user_id,seat_number,team,charged) values(g.id,bot.user_id,seat,1,true);
 bots:=bots+1;
 inserted:=inserted+1;
 end loop;
 if inserted>0 then
   select count(*) into seated from public.dfc_z37_points_participants p
   join public.rf_domino_seats s on s.table_id=t and s.user_id=p.user_id and s.state='active'
   where p.match_id=g.id and p.charged;
   update public.dfc_z37_points_matches
   set starts_at=dfc_private.points_start_time(t,g.players,seated,starts_at)
   where id=g.id;
 end if;
 perform dfc_private.start_waiting_points_match(g.config_id,t);
 return inserted;
end $function$;
CREATE OR REPLACE FUNCTION public.dfc_z37_admin_points_bot_shortages()
 RETURNS TABLE(table_id bigint, table_name text, diamonds_required numeric, diamonds_available numeric, diamonds_missing numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if (select auth.uid()) is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode = '42501';
  end if;

  return query
  select g.engine_table_id, c.name, g.entry_diamonds::numeric,
         coalesce(v.balance, 0)::numeric, g.entry_diamonds - coalesce(v.balance, 0)
  from public.dfc_z37_points_matches g
  join public.dfc_z37_points_configs c on c.id = g.config_id
  join public.rf_domino_bot_fund_v17 f on f.id = 1 and f.enabled and f.balance >= g.entry_fc
  left join public.dfc_z15_admin_diamond_vault v on v.id = 1
  where g.state = 'waiting' and c.enabled and c.bots_allowed
    and g.engine_table_id is not null
    and g.entry_diamonds > coalesce(v.balance, 0)
    and (select count(*) from public.rf_domino_seats s where s.table_id = g.engine_table_id) < g.players
    and (select count(*) from public.rf_domino_seats s
         join public.rf_domino_bot_instances_v18 i on i.table_id = s.table_id and i.user_id = s.user_id
         where s.table_id = g.engine_table_id)
        < least(4, coalesce(
          (select t.target_count from public.rf_domino_bot_targets_v19 t where t.table_id = g.engine_table_id),
          (select t.target_count from public.rf_domino_bot_targets_v19 t
           join public.dfc_z37_points_matches previous on previous.engine_table_id = t.table_id
           where previous.config_id = g.config_id
           order by t.updated_at desc, t.table_id desc limit 1),
          3))
    and exists (
      select 1 from public.rf_domino_bot_instances_v18 i
      join public.rf_domino_bot_agents_v17 a on a.slot = i.slot and a.enabled
      where (
        exists (select 1 from public.dfc_z37_points_matches m
                where m.engine_table_id = i.table_id and m.config_id = g.config_id)
        or exists (select 1 from dfc_private.points_bot_catalog x
                   where x.user_id = i.user_id and x.config_id = g.config_id)
      )
      and not exists (select 1 from public.rf_domino_seats s where s.user_id = i.user_id)
      and (i.table_id = g.engine_table_id or not exists (
        select 1 from public.rf_domino_bot_instances_v18 here
        where here.table_id = g.engine_table_id and here.slot = i.slot
      ))
    )
  order by g.engine_table_id;
end;
$function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_manage_v18(p_table_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 v_cfg public.rf_domino_configs%ROWTYPE;
 v_enabled boolean; v_fund_enabled boolean; v_target integer:=0;
 v_humans integer:=0; v_bots integer:=0; v_need numeric(18,3);
 v_last smallint; v_seat integer; r record; v_live boolean;
BEGIN
 IF p_table_id IS NULL THEN RETURN 0; END IF;
 IF dfc_private.cleanup_waiting_points_bots(p_table_id) THEN RETURN 0; END IF;
 IF EXISTS (SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table_id AND config_id='b3abde40-ea42-4a52-ab24-0ce93c090200') THEN
  IF EXISTS (SELECT 1 FROM public.dfc_z37_points_matches m JOIN public.dfc_z37_points_configs c ON c.id=m.config_id
    WHERE m.engine_table_id=p_table_id AND c.bots_allowed) THEN
   RETURN public.dfc_z37_seat_trial_bot(p_table_id);
  END IF;
  RETURN 0;
 END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table_id) THEN
  RETURN dfc_private.seat_points_bot(p_table_id);
 END IF;
 PERFORM pg_advisory_xact_lock(1251800000::bigint+p_table_id);
 SELECT enabled INTO v_enabled FROM public.rf_domino_bot_tables_v18 WHERE table_id=p_table_id;
 IF NOT COALESCE(v_enabled,false) THEN RETURN 0; END IF;
 SELECT c.* INTO v_cfg FROM public.rf_domino_tables t
 JOIN public.rf_domino_configs c ON c.id=t.config_id WHERE t.id=p_table_id;
 IF NOT FOUND OR NOT COALESCE(v_cfg.active,false) THEN RETURN 0; END IF;
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_hands h WHERE h.table_id=p_table_id
    AND h.status IN ('playing','shuffling')) INTO v_live;
 IF v_live THEN
  RETURN (SELECT count(*)::int FROM public.rf_domino_seats s
   JOIN public.rf_domino_bot_instances_v18 i ON i.table_id=s.table_id AND i.user_id=s.user_id
   WHERE s.table_id=p_table_id);
 END IF;
 SELECT count(*)::int INTO v_humans FROM public.rf_domino_seats s WHERE s.table_id=p_table_id
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 i
                 WHERE i.table_id=s.table_id AND i.user_id=s.user_id);
 SELECT COALESCE(target_count,0) INTO v_target FROM public.rf_domino_bot_targets_v19
 WHERE table_id=p_table_id;
 v_target:=LEAST(GREATEST(COALESCE(v_target,0),0),GREATEST((CASE WHEN v_cfg.mode='paid_pass' OR v_target=4 THEN 4 ELSE 3 END)-v_humans,0));
 v_need:=ROUND(GREATEST(v_cfg.hand_stake,v_cfg.min_continue_balance),3);
 -- Sacar entre manos bots que no pueden continuar, que esperan salir,
 -- se deshabilitaron individualmente, o exceden el cupo.
 FOR r IN SELECT s.id,s.state,s.table_balance,i.slot,COALESCE(a.enabled,false) AS agent_enabled
 FROM public.rf_domino_seats s JOIN public.rf_domino_bot_instances_v18 i
   ON i.user_id=s.user_id AND i.table_id=s.table_id
 LEFT JOIN public.rf_domino_bot_agents_v17 a ON a.slot=i.slot
 WHERE s.table_id=p_table_id ORDER BY i.slot DESC FOR UPDATE OF s LOOP
  SELECT count(*)::int INTO v_bots FROM public.rf_domino_seats s
   JOIN public.rf_domino_bot_instances_v18 i ON i.table_id=s.table_id AND i.user_id=s.user_id
   WHERE s.table_id=p_table_id;
  IF r.state<>'active' OR r.table_balance<v_need OR NOT r.agent_enabled OR v_bots>v_target THEN
   PERFORM public.rf_domino_return_seat_v11(r.id,'Rotación bot Z29 entre manos');
  END IF;
 END LOOP;
 -- Usar funciones contables anteriores para no inventar otro saldo.
 PERFORM public.rf_domino_bot_sweep_v18();
 SELECT count(*)::int INTO v_bots FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 i ON i.table_id=s.table_id AND i.user_id=s.user_id
  WHERE s.table_id=p_table_id;
 SELECT COALESCE(enabled,false) INTO v_fund_enabled FROM public.rf_domino_bot_fund_v17 WHERE id=1;
 IF NOT COALESCE(v_fund_enabled,false) OR v_bots>=v_target THEN RETURN v_bots; END IF;
 INSERT INTO public.dfc_z29_bot_rotation(table_id) VALUES(p_table_id)
 ON CONFLICT(table_id) DO NOTHING;
 SELECT last_slot INTO v_last FROM public.dfc_z29_bot_rotation WHERE table_id=p_table_id FOR UPDATE;
 FOR r IN SELECT i.slot,i.user_id FROM public.rf_domino_bot_instances_v18 i
 JOIN public.rf_domino_bot_agents_v17 a ON a.slot=i.slot AND a.enabled=true
 WHERE i.table_id=p_table_id AND i.user_id IS NOT NULL
   AND NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s WHERE s.user_id=i.user_id)
 ORDER BY CASE WHEN v_last IS NULL OR i.slot>v_last THEN 0 ELSE 1 END,i.slot LOOP
  EXIT WHEN v_bots>=v_target;
  SELECT x.n INTO v_seat FROM generate_series(1,4) x(n)
    WHERE NOT EXISTS(SELECT 1 FROM public.rf_domino_seats s
       WHERE s.table_id=p_table_id AND s.seat_no=x.n)
    ORDER BY x.n LIMIT 1;
  EXIT WHEN v_seat IS NULL;
  -- El fondo nunca puede tener saldo negativo; book realiza el débito atómico.
  IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1) <
     ROUND(GREATEST(v_cfg.min_entry,v_cfg.min_continue_balance+v_cfg.hand_stake),3)
  THEN EXIT; END IF;
  PERFORM public.rf_domino_bot_book_v17(
   -ROUND(GREATEST(v_cfg.min_entry,v_cfg.min_continue_balance+v_cfg.hand_stake),3),
   'ENTRADA_MESA_Z29',r.user_id,p_table_id);
  INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no,table_balance,state,is_ready,last_seen_at)
  VALUES(p_table_id,r.user_id,v_seat,
   ROUND(GREATEST(v_cfg.min_entry,v_cfg.min_continue_balance+v_cfg.hand_stake),3),
   'active',true,clock_timestamp());
  UPDATE public.dfc_z29_bot_rotation SET last_slot=r.slot,updated_at=clock_timestamp()
   WHERE table_id=p_table_id;
  v_last:=r.slot; v_bots:=v_bots+1;
 END LOOP;
 IF v_bots+v_humans>=2 THEN PERFORM public.rf_domino_maybe_start_hand_v11(p_table_id); END IF;
 RETURN v_bots;
END $function$;
CREATE OR REPLACE FUNCTION public.rf_domino_bot_reconcile_idle_v199(p_table_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_config smallint;
  v_capacity integer;
  v_enabled boolean := false;
  v_target integer := 0;
  v_humans integer := 0;
  v_bots integer := 0;
  v_desired integer := 0;
  v_removed integer := 0;
  r record;
BEGIN
  IF p_table_id IS NULL THEN RETURN 0; END IF;
  SELECT config_id INTO v_config FROM public.rf_domino_tables WHERE id=p_table_id;
  IF v_config IS NULL THEN RETURN 0; END IF;
  -- Seguir el mismo orden de bloqueos que el motor de reparto.
  PERFORM pg_advisory_xact_lock(1242990000::bigint + v_config::bigint);
  PERFORM pg_advisory_xact_lock(1242900000::bigint + p_table_id);
  IF EXISTS (
     SELECT 1 FROM public.rf_domino_hands
     WHERE table_id=p_table_id AND status IN ('playing','shuffling')
  ) THEN RETURN 0; END IF;

  SELECT COALESCE(bt.enabled,false),
         COALESCE(tg.target_count,CASE WHEN COALESCE(bt.enabled,false) THEN 3 ELSE 0 END)
    INTO v_enabled,v_target
  FROM public.rf_domino_tables t
  LEFT JOIN public.rf_domino_bot_tables_v18 bt ON bt.table_id=t.id
  LEFT JOIN public.rf_domino_bot_targets_v19 tg ON tg.table_id=t.id
  WHERE t.id=p_table_id;

  SELECT count(*)::integer INTO v_humans
  FROM public.rf_domino_seats s
  WHERE s.table_id=p_table_id
    AND NOT EXISTS (
      SELECT 1 FROM public.rf_domino_bot_instances_v18 bi
      WHERE bi.user_id=s.user_id AND bi.table_id=s.table_id
    );
  SELECT CASE WHEN mode='paid_pass' OR v_target=4 THEN 4 ELSE 3 END INTO v_capacity
  FROM public.rf_domino_configs WHERE id=v_config;
  v_desired:=CASE WHEN v_enabled
      THEN LEAST(GREATEST(v_target,0),GREATEST(v_capacity-v_humans,0))
      ELSE 0 END;
  SELECT count(*)::integer INTO v_bots
  FROM public.rf_domino_seats s
  JOIN public.rf_domino_bot_instances_v18 bi
    ON bi.user_id=s.user_id AND bi.table_id=s.table_id
  WHERE s.table_id=p_table_id;

  FOR r IN
    SELECT s.id,bi.slot FROM public.rf_domino_seats s
    JOIN public.rf_domino_bot_instances_v18 bi
      ON bi.user_id=s.user_id AND bi.table_id=s.table_id
    WHERE s.table_id=p_table_id
    ORDER BY bi.slot DESC FOR UPDATE OF s
  LOOP
    EXIT WHEN v_bots<=v_desired;
    -- La funcion contable original devuelve el saldo de mesa del bot.
    PERFORM public.rf_domino_return_seat_v11(r.id,
      'Bot libera asiento entre manos para jugador real');
    v_bots:=v_bots-1;
    v_removed:=v_removed+1;
  END LOOP;

  -- Si la salida dejo saldo en cartera dedicada, reintegrarlo al fondo comun.
  -- Esta funcion es idempotente; NO duplica los movimientos ya barridos.
  IF v_removed>0 THEN PERFORM public.rf_domino_bot_sweep_v18(); END IF;

  -- Recuperar solo los asientos restantes que eran bots activos y estaban
  -- erroneamente marcados para salir. Nunca se revive una cuenta humana.
  IF v_enabled THEN
    UPDATE public.rf_domino_seats s
    SET state='active',is_ready=true,last_seen_at=clock_timestamp()
    FROM public.rf_domino_bot_instances_v18 bi
    WHERE bi.user_id=s.user_id AND bi.table_id=p_table_id
      AND s.table_id=p_table_id AND s.state='leave_after_hand';
  END IF;
  RETURN v_removed;
END $function$;
