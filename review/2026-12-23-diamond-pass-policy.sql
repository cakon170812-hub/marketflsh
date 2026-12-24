-- REVIEW ONLY: per-table, per-mode or per-event diamond pass switch.
-- Defaults to current behavior. No modification of FC, point scoring, hand entry or capicua rewards.
BEGIN;
CREATE TABLE dfc_private.diamond_pass_policy_candidate(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 engine_table_id bigint REFERENCES public.rf_domino_tables(id) ON DELETE CASCADE,
 normal_config_id smallint REFERENCES public.rf_domino_configs(id) ON DELETE CASCADE,
 points_config_id uuid REFERENCES public.dfc_z37_points_configs(id) ON DELETE CASCADE,
 tournament_id uuid REFERENCES public.dfc_z37_tournaments(id) ON DELETE CASCADE,
 enabled boolean NOT NULL, updated_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(num_nonnulls(engine_table_id,normal_config_id,points_config_id,tournament_id)=1)
);
CREATE UNIQUE INDEX diamond_pass_engine_candidate ON dfc_private.diamond_pass_policy_candidate(engine_table_id) WHERE engine_table_id IS NOT NULL;
CREATE UNIQUE INDEX diamond_pass_normal_candidate ON dfc_private.diamond_pass_policy_candidate(normal_config_id) WHERE normal_config_id IS NOT NULL;
CREATE UNIQUE INDEX diamond_pass_points_candidate ON dfc_private.diamond_pass_policy_candidate(points_config_id) WHERE points_config_id IS NOT NULL;
CREATE UNIQUE INDEX diamond_pass_tournament_candidate ON dfc_private.diamond_pass_policy_candidate(tournament_id) WHERE tournament_id IS NOT NULL;
CREATE TABLE dfc_private.diamond_pass_hand_candidate(
 hand_id bigint PRIMARY KEY REFERENCES public.rf_domino_hands(id),
 enabled boolean NOT NULL
);
ALTER TABLE dfc_private.diamond_pass_policy_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.diamond_pass_hand_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.diamond_pass_policy_candidate,dfc_private.diamond_pass_hand_candidate FROM PUBLIC,anon,authenticated;
CREATE FUNCTION dfc_private.diamond_pass_for_table_candidate(tb bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce(override.enabled,CASE WHEN tt.tournament_id IS NOT NULL THEN tour.enabled
 WHEN pm.config_id IS NOT NULL THEN pts.enabled ELSE normal.enabled END,true)
 FROM public.rf_domino_tables t
 LEFT JOIN public.dfc_z39_tournament_tables tt ON tt.engine_table_id=t.id
 LEFT JOIN LATERAL(SELECT config_id FROM public.dfc_z37_points_matches WHERE engine_table_id=t.id AND state IN('waiting','playing') ORDER BY created_at DESC LIMIT 1) pm ON true
 LEFT JOIN dfc_private.diamond_pass_policy_candidate override ON override.engine_table_id=t.id
 LEFT JOIN dfc_private.diamond_pass_policy_candidate tour ON tour.tournament_id=tt.tournament_id
 LEFT JOIN dfc_private.diamond_pass_policy_candidate pts ON pts.points_config_id=pm.config_id
 LEFT JOIN dfc_private.diamond_pass_policy_candidate normal ON normal.normal_config_id=t.config_id
 WHERE t.id=tb;
$$;
CREATE FUNCTION dfc_private.snapshot_diamond_pass_candidate() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 INSERT INTO dfc_private.diamond_pass_hand_candidate VALUES(NEW.id,coalesce(dfc_private.diamond_pass_for_table_candidate(NEW.table_id),true));
 RETURN NEW;
END $$;
CREATE TRIGGER aaa_diamond_pass_snapshot_candidate AFTER INSERT ON public.rf_domino_hands FOR EACH ROW EXECUTE FUNCTION dfc_private.snapshot_diamond_pass_candidate();
CREATE FUNCTION dfc_private.diamond_pass_enabled_for_hand_candidate(h bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce((SELECT enabled FROM dfc_private.diamond_pass_hand_candidate WHERE hand_id=h),true);
$$;
CREATE FUNCTION public.dfc_web_admin_diamond_pass_set_candidate(p_kind text,p_id text,p_enabled boolean)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid();
BEGIN
 IF uid IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 IF p_id IS NULL OR p_enabled IS NULL THEN RAISE EXCEPTION 'Configuración incompleta';END IF;
 IF p_kind='engine' THEN
  INSERT INTO dfc_private.diamond_pass_policy_candidate(engine_table_id,enabled,updated_by) VALUES(p_id::bigint,p_enabled,uid)
  ON CONFLICT(engine_table_id) WHERE engine_table_id IS NOT NULL DO UPDATE SET enabled=excluded.enabled,updated_by=uid,updated_at=clock_timestamp();
 ELSIF p_kind='normal' THEN
  INSERT INTO dfc_private.diamond_pass_policy_candidate(normal_config_id,enabled,updated_by) VALUES(p_id::smallint,p_enabled,uid)
  ON CONFLICT(normal_config_id) WHERE normal_config_id IS NOT NULL DO UPDATE SET enabled=excluded.enabled,updated_by=uid,updated_at=clock_timestamp();
 ELSIF p_kind='points' THEN
  INSERT INTO dfc_private.diamond_pass_policy_candidate(points_config_id,enabled,updated_by) VALUES(p_id::uuid,p_enabled,uid)
  ON CONFLICT(points_config_id) WHERE points_config_id IS NOT NULL DO UPDATE SET enabled=excluded.enabled,updated_by=uid,updated_at=clock_timestamp();
 ELSIF p_kind='tournament' THEN
  INSERT INTO dfc_private.diamond_pass_policy_candidate(tournament_id,enabled,updated_by) VALUES(p_id::uuid,p_enabled,uid)
  ON CONFLICT(tournament_id) WHERE tournament_id IS NOT NULL DO UPDATE SET enabled=excluded.enabled,updated_by=uid,updated_at=clock_timestamp();
 ELSE RAISE EXCEPTION 'Modalidad inválida';END IF;
 RETURN p_enabled;
END $$;
CREATE FUNCTION public.dfc_web_admin_diamond_pass_catalog_candidate() RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); result jsonb;
BEGIN
 IF uid IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 WITH scopes AS(
 SELECT 'normal' kind,c.id::text id,c.name,coalesce(p.enabled,true) enabled,p.enabled IS NOT NULL explicit
 FROM public.rf_domino_configs c LEFT JOIN dfc_private.diamond_pass_policy_candidate p ON p.normal_config_id=c.id WHERE c.id<>30000
 UNION ALL SELECT 'points',c.id::text,c.name,coalesce(p.enabled,true),p.enabled IS NOT NULL
 FROM public.dfc_z37_points_configs c LEFT JOIN dfc_private.diamond_pass_policy_candidate p ON p.points_config_id=c.id
 UNION ALL SELECT 'tournament',t.id::text,t.name,coalesce(p.enabled,true),p.enabled IS NOT NULL
 FROM public.dfc_z37_tournaments t LEFT JOIN dfc_private.diamond_pass_policy_candidate p ON p.tournament_id=t.id WHERE t.state NOT IN('settled','cancelled')
 UNION ALL SELECT 'engine',t.id::text,coalesce(ev.name,pc.name,c.name)||' · Mesa '||t.table_no,coalesce(dfc_private.diamond_pass_for_table_candidate(t.id),true),p.enabled IS NOT NULL
 FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.dfc_z39_tournament_tables tt ON tt.engine_table_id=t.id
 LEFT JOIN public.dfc_z37_tournaments ev ON ev.id=tt.tournament_id
 LEFT JOIN LATERAL(SELECT config_id FROM public.dfc_z37_points_matches WHERE engine_table_id=t.id AND state IN('waiting','playing') ORDER BY created_at DESC LIMIT 1) pm ON true
 LEFT JOIN public.dfc_z37_points_configs pc ON pc.id=pm.config_id
 LEFT JOIN dfc_private.diamond_pass_policy_candidate p ON p.engine_table_id=t.id
 WHERE (tt.tournament_id IS NULL AND (c.active OR p.id IS NOT NULL)) OR ev.state IN('open','locked','running','settlement_pending')
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('kind',kind,'id',id,'name',name,'enabled',enabled,'explicit',explicit) ORDER BY kind,name,id),'[]'::jsonb) INTO result FROM scopes;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION dfc_private.diamond_pass_for_table_candidate(bigint),dfc_private.snapshot_diamond_pass_candidate(),dfc_private.diamond_pass_enabled_for_hand_candidate(bigint) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.dfc_web_admin_diamond_pass_set_candidate(text,text,boolean),public.dfc_web_admin_diamond_pass_catalog_candidate() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_web_admin_diamond_pass_set_candidate(text,text,boolean),public.dfc_web_admin_diamond_pass_catalog_candidate() TO authenticated;
-- Read actual committed public game transfers; no wallet balance, private tiles,
-- guessed amount, or client-side financial operation is exposed.
CREATE FUNCTION dfc_private.diamond_hand_imports_candidate(h bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path='' AS $$
 WITH ordinary AS(
  SELECT 'diamond-pass:'||m.id id,'pass' kind,d.sender payer,d.recipient,d.amount points,d.amount+coalesce(f.amount,0) debited,m.id move_id
  FROM public.rf_domino_moves m JOIN public.dfc_diamond_moves_z9 d ON d.event_key='z15-pass:'||m.id||':player' AND d.category='PASS_TRANSFER'
  LEFT JOIN public.dfc_diamond_moves_z9 f ON f.event_key='z15-pass:'||m.id||':admin' AND f.category='PASS_ADMIN_FEE'
  WHERE m.hand_id=h
 UNION ALL
  SELECT 'diamond-last:'||m.id,'last_tile',NULL::uuid,d.recipient,d.amount,0::numeric,m.id
  FROM public.rf_domino_moves m JOIN public.dfc_diamond_moves_z9 d ON d.event_key='last-tile:'||m.id AND d.category='ULTIMA_FICHA' WHERE m.hand_id=h
 ), tour AS(
 SELECT 'tournament-diamond-pass:'||m.id id,'pass' kind,p.user_id payer,r.user_id recipient,r.diamond_delta::numeric points,-p.diamond_delta::numeric debited,m.id move_id
 FROM public.rf_domino_moves m JOIN public.dfc_z37_financial_events p ON p.external_request_id=md5('DFC-Z39-TOURNAMENT-PASS:'||m.id||':payer')::uuid
 JOIN public.dfc_z37_financial_events r ON r.external_request_id=md5('DFC-Z39-TOURNAMENT-PASS:'||m.id||':receiver')::uuid
 WHERE m.hand_id=h AND p.event_type='diamond_pass' AND r.event_type='diamond_pass' AND p.diamond_delta<0 AND r.diamond_delta=-p.diamond_delta
 ), unioned AS(SELECT * FROM ordinary UNION ALL SELECT * FROM tour)
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'kind',kind,'payer',payer,'recipient',recipient,'points',points,'debited',debited,'currency','diamonds','move_id',move_id) ORDER BY move_id,id),'[]'::jsonb) FROM unioned;
$$;
REVOKE ALL ON FUNCTION dfc_private.diamond_hand_imports_candidate(bigint) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.rf_domino_012x_vip_moves()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_receiver uuid;v_table bigint;v_sender_seat uuid;v_receiver_seat uuid;
 v_event text;v_credit boolean;v_admin boolean;v_after numeric(18,3);
 v_earned boolean;v_locked int;v_row record;
BEGIN
 IF NEW.user_id IS NULL OR NEW.hand_id IS NULL THEN RETURN NEW;END IF;
 IF EXISTS (
   SELECT 1 FROM public.rf_domino_hands h JOIN public.dfc_z39_tournament_tables t ON t.engine_table_id=h.table_id
   WHERE h.id=NEW.hand_id
 ) THEN RETURN NEW; END IF;
 SELECT h.table_id INTO v_table FROM public.rf_domino_hands h WHERE h.id=NEW.hand_id;
 IF upper(trim(NEW.action::text)) IN('PASS','AUTO_PASS','BOT_PASS') THEN
  IF NOT dfc_private.diamond_pass_enabled_for_hand_candidate(NEW.hand_id) THEN RETURN NEW; END IF;
  SELECT m.user_id INTO v_receiver FROM public.rf_domino_moves m
   WHERE m.hand_id=NEW.hand_id AND m.id<NEW.id
     AND upper(trim(m.action::text)) IN ('PLAY','AUTO_PLAY','BOT_PLAY')
     AND m.user_id<>NEW.user_id ORDER BY m.id DESC LIMIT 1;
  IF v_receiver IS NULL THEN RETURN NEW; END IF;
  v_event:='z15-pass:'||NEW.id::text;
  SELECT s.id INTO v_sender_seat FROM public.rf_domino_seats s
   JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
   WHERE s.user_id=NEW.user_id AND s.table_id=v_table
     AND s.state IN ('active','leave_after_hand');
  SELECT s.id INTO v_receiver_seat FROM public.rf_domino_seats s
   JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
   WHERE s.user_id=v_receiver AND s.table_id=v_table
     AND s.state IN ('active','leave_after_hand');
  IF v_sender_seat IS NOT NULL AND v_receiver_seat IS NOT NULL THEN
   -- Bloquear primero ambos asientos, siempre en orden estable; una salida
   -- concurrente esperará a que termine la jugada y no quitará su cartera.
   v_locked:=0;
   FOR v_row IN SELECT s.id FROM public.rf_domino_seats s
      JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
      WHERE s.id IN(v_sender_seat,v_receiver_seat) AND s.table_id=v_table
      ORDER BY s.id FOR UPDATE OF s LOOP
     v_locked:=v_locked+1;
   END LOOP;
   IF v_locked<>2 THEN v_sender_seat:=NULL;END IF;
  END IF;
  IF v_sender_seat IS NOT NULL AND v_receiver_seat IS NOT NULL THEN
   -- El sender y recipient comparten la misma mesa; la función toma los
   -- bloqueos en orden estable y el registro de la jugada impide duplicados.
   PERFORM 1 FROM public.dfc_z16_table_diamond_wallet w
     WHERE w.seat_id IN(v_sender_seat,v_receiver_seat)
     ORDER BY w.seat_id FOR UPDATE;
   INSERT INTO public.dfc_diamond_moves_z9
    (event_key,sender,recipient,amount,category,details)
   VALUES(v_event||':player',NEW.user_id,v_receiver,0.990,'PASS_TRANSFER',
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id,'wallet','table'))
   ON CONFLICT(event_key) DO NOTHING;
   v_credit:=FOUND;
   IF v_credit THEN
    PERFORM public.dfc_z16_table_delta(v_sender_seat,-0.990,
     v_event||':table:sender','PASS_TRANSFER');
    PERFORM public.dfc_z16_table_delta(v_receiver_seat,0.990,
     v_event||':table:recipient','PASS_TRANSFER');
   END IF;
   INSERT INTO public.dfc_diamond_moves_z9
    (event_key,sender,recipient,amount,category,details)
   VALUES(v_event||':admin',NEW.user_id,NULL,0.010,'PASS_ADMIN_FEE',
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id,'wallet','table'))
   ON CONFLICT(event_key) DO NOTHING;
   v_admin:=FOUND;
   IF v_admin THEN
    PERFORM public.dfc_z16_table_delta(v_sender_seat,-0.010,
     v_event||':table:admin','PASS_ADMIN_FEE');
   END IF;
  ELSE
   -- Fallback para manos con salidas a mitad de jugada y jugadores sin asiento.
   v_credit:=public.dfc_z9_diamond_transfer(NEW.user_id,v_receiver,0.990,
     v_event||':player','PASS_TRANSFER',false,
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id));
   v_admin:=public.dfc_z9_diamond_transfer(NEW.user_id,NULL,0.010,
     v_event||':admin','PASS_ADMIN_FEE',false,
     jsonb_build_object('hand_id',NEW.hand_id,'move_id',NEW.id));
  END IF;
  IF v_credit IS DISTINCT FROM v_admin THEN
   RAISE EXCEPTION 'La comisión de pase y el premio no coinciden; reversión total';END IF;
  IF v_admin THEN
   UPDATE public.dfc_z15_admin_diamond_vault
    SET balance=balance+0.010,updated_at=clock_timestamp()
    WHERE id=1 RETURNING balance INTO v_after;
   IF v_after IS NULL THEN RAISE EXCEPTION 'La cartera del Líder no está disponible';END IF;
   INSERT INTO public.dfc_z15_admin_diamond_ledger
    (event_key,delta,balance_after,movement_type,actor_id,target_id)
   VALUES(v_event||':admin',0.010,v_after,'COMISION_PASE',NEW.user_id,v_receiver);
  END IF;
 ELSIF upper(trim(NEW.action::text)) IN('PLAY','AUTO_PLAY','BOT_PLAY') THEN
  IF EXISTS(SELECT 1 FROM public.rf_domino_hand_players hp
    WHERE hp.hand_id=NEW.hand_id AND hp.user_id=NEW.user_id
     AND jsonb_typeof(hp.tiles)='array' AND jsonb_array_length(hp.tiles)=0) THEN
   SELECT s.id INTO v_sender_seat FROM public.rf_domino_seats s
    JOIN public.dfc_z16_table_diamond_wallet w ON w.seat_id=s.id
    WHERE s.user_id=NEW.user_id AND s.table_id=v_table
      AND s.state IN ('active','leave_after_hand');
   IF v_sender_seat IS NOT NULL THEN
    INSERT INTO public.dfc_diamond_moves_z9
     (event_key,sender,recipient,amount,category,details)
    VALUES('last-tile:'||NEW.id::text,NULL,NEW.user_id,0.020,
      'ULTIMA_FICHA',jsonb_build_object('hand_id',NEW.hand_id,'wallet','table'))
    ON CONFLICT(event_key) DO NOTHING;
    v_earned:=FOUND;
    IF v_earned THEN
     PERFORM public.dfc_z16_table_delta(v_sender_seat,0.020,
        'last-tile:'||NEW.id::text||':table','ULTIMA_FICHA');
    END IF;
   ELSE
    PERFORM public.dfc_z9_diamond_transfer(NULL,NEW.user_id,0.020,
      'last-tile:'||NEW.id::text,'ULTIMA_FICHA',false,
      jsonb_build_object('hand_id',NEW.hand_id));
   END IF;
  END IF;
 END IF;
 RETURN NEW;
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.charge_tournament_diamond_pass()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_event record;
  v_sender_balance bigint;
  v_paid bigint;
  v_payer_key uuid := md5('DFC-Z39-TOURNAMENT-PASS:' || new.id || ':payer')::uuid;
  v_receiver_key uuid := md5('DFC-Z39-TOURNAMENT-PASS:' || new.id || ':receiver')::uuid;
begin
  if not dfc_private.diamond_pass_enabled_for_hand_candidate(new.hand_id) then return new; end if;
  if exists(select 1 from dfc_private.tournament_finals where hand_id=new.hand_id) then return new; end if;
  -- The dealer has already verified it was a legal pass and locked the hand.
  select event.id, event.diamond_pass_cost, event.max_negative_diamonds, h.last_play_user_id as receiver
    into v_event
  from public.rf_domino_hands h
  join public.dfc_z39_tournament_tables t on t.engine_table_id = h.table_id
  join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
  join public.rf_domino_hand_players hp on hp.hand_id = h.id and hp.user_id = h.last_play_user_id
  where h.id = new.hand_id and h.status = 'playing' and h.last_play_user_id <> new.user_id;
  if not found then return new; end if;

  -- Lock the two participants consistently, including an auto-passing player
  -- who has left their seat but is still part of this hand.
  perform 1 from public.dfc_z37_tournament_players
   where tournament_id = v_event.id and user_id in (new.user_id, v_event.receiver)
   order by user_id for update;
  select diamonds_remaining into strict v_sender_balance
  from public.dfc_z37_tournament_players
  where tournament_id = v_event.id and user_id = new.user_id;

  v_paid := greatest(0, least(v_event.diamond_pass_cost::numeric,
    v_sender_balance::numeric + v_event.max_negative_diamonds))::bigint;

  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata
  ) values (
    v_event.id, new.user_id, v_payer_key, 'diamond_pass', -v_paid,
    jsonb_build_object('hand_id',new.hand_id,'move_id',new.id,'recipient',v_event.receiver,
      'cost',v_event.diamond_pass_cost,'paid',v_paid)
  ) on conflict (external_request_id) do nothing;
  if not found or v_paid = 0 then return new; end if;

  update public.dfc_z37_tournament_players set diamonds_remaining = diamonds_remaining - v_paid
   where tournament_id = v_event.id and user_id = new.user_id;
  update public.dfc_z37_tournament_players set diamonds_remaining = diamonds_remaining + v_paid
   where tournament_id = v_event.id and user_id = v_event.receiver;
  if not found then raise exception 'Falta el destinatario del pase del torneo'; end if;

  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata
  ) values (
    v_event.id, v_event.receiver, v_receiver_key, 'diamond_pass', v_paid,
    jsonb_build_object('hand_id',new.hand_id,'move_id',new.id,'sender',new.user_id)
  );
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.table_gems_045(tid bigint, hid bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('id',t.tournament_id,'table',tid,'hand',hid,
 'field',(select jsonb_build_object('total',count(*),'remaining',
   count(*) filter(where p.status in ('registered','playing','rebuy_window','champion')),
   'champion',coalesce(bool_or(p.status='champion'),false))
   from public.dfc_z37_tournament_players p where p.tournament_id=t.tournament_id
   and p.entry_confirmed_at is not null and p.signup_cancelled_at is null),
 'design',coalesce((select design from public.dfc_orbita_config where tournament_id=t.tournament_id),'Órbita'),
 'balances',(select jsonb_object_agg(s.user_id,p.diamonds_remaining)
  from public.rf_domino_seats s join public.dfc_z37_tournament_players p
   on p.tournament_id=t.tournament_id and p.seat_table_id=t.id and p.user_id=s.user_id
  where s.table_id=tid and s.state='active' and p.signup_cancelled_at is null),
 'diamond_pass_enabled',dfc_private.diamond_pass_enabled_for_hand_candidate(hid),
 'passes',(select jsonb_agg(jsonb_build_object('key',m.id::text,'from',m.user_id,
  'to',e.metadata->>'recipient','paid',-e.diamond_delta) order by m.id)
  from public.rf_domino_moves m join public.dfc_z37_financial_events e
  on e.external_request_id=md5('DFC-Z39-TOURNAMENT-PASS:'||m.id||':payer')::uuid
  and e.tournament_id=t.tournament_id and e.user_id=m.user_id
  and e.event_type='diamond_pass' and e.diamond_delta<0
  where m.hand_id=hid and m.action in ('PASS','AUTO_PASS','BOT_PASS')
  and m.created_at>=statement_timestamp()-interval '20 seconds'
  and exists(select 1 from public.rf_domino_hands h where h.id=hid and h.table_id=tid)))
 from public.dfc_z39_tournament_tables t where t.engine_table_id=tid
$function$
;
CREATE OR REPLACE FUNCTION public.rf_domino_012z8_spectate_state(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cfg jsonb;
  v_seats jsonb;
  v_hand public.rf_domino_hands%ROWTYPE;
  v_handj jsonb;
  v_movej jsonb;
  v_resultj jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión para observar'; END IF;
  IF p_table_id IS NULL OR p_table_id < 1 THEN RAISE EXCEPTION 'Mesa inválida'; END IF;

  SELECT to_jsonb(c) INTO v_cfg
  FROM public.rf_domino_tables t
  JOIN public.rf_domino_configs c ON c.id=t.config_id
  WHERE t.id=p_table_id;
  IF v_cfg IS NULL THEN RAISE EXCEPTION 'Mesa no encontrada'; END IF;

  SELECT * INTO v_hand FROM public.rf_domino_hands
   WHERE table_id=p_table_id AND status IN ('playing','shuffling')
   ORDER BY id DESC LIMIT 1;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'user_id',s.user_id,'seat_no',s.seat_no,'state',s.state,
      'is_ready',s.is_ready,'table_balance',s.table_balance,
      'public_id',p.public_id,
      'name',CASE WHEN bi.user_id IS NOT NULL THEN COALESCE(ba.display_name,'Bot')
             ELSE COALESCE(NULLIF(TRIM(CONCAT_WS(' ',p.first_name,p.last_name)),''),'Jugador') END,
      'avatar_url',CASE WHEN bi.user_id IS NOT NULL THEN COALESCE(NULLIF(ba.avatar_url,''),p.avatar_url)
                     ELSE p.avatar_url END,
      'automated',(bi.user_id IS NOT NULL),
      'tile_count',COALESCE(jsonb_array_length(hp.tiles),0)
    ) ORDER BY s.seat_no),'[]'::jsonb)
  INTO v_seats
  FROM public.rf_domino_seats s
  LEFT JOIN public.rf_profiles p ON p.id=s.user_id
  LEFT JOIN public.rf_domino_bot_instances_v18 bi ON bi.table_id=s.table_id AND bi.user_id=s.user_id
  LEFT JOIN public.rf_domino_bot_agents_v17 ba ON ba.slot=bi.slot
  LEFT JOIN public.rf_domino_hand_players hp ON hp.hand_id=v_hand.id AND hp.user_id=s.user_id
  WHERE s.table_id=p_table_id AND s.state IN ('active','leave_after_hand');

  IF v_hand.id IS NOT NULL THEN
    v_handj := jsonb_build_object(
     'id',v_hand.id,'status',v_hand.status,'board',COALESCE(v_hand.board,'[]'::jsonb),
     'open_left',v_hand.open_left,'open_right',v_hand.open_right,
     'turn_user_id',v_hand.turn_user_id,'turn_deadline',v_hand.turn_deadline,
     'play_starts_at',v_hand.play_starts_at,'pot',v_hand.pot,'commission',v_hand.commission,
     'player_count',(SELECT COUNT(*) FROM public.rf_domino_hand_players WHERE hand_id=v_hand.id),
     'my_tiles','[]'::jsonb,'me_in_hand',false);

    SELECT jsonb_build_object('id',mv.id,'user_id',mv.user_id,
       'action',mv.action,'tile',mv.tile,'amount',mv.amount,'side',mv.side,
       'created_at',mv.created_at)
     INTO v_movej FROM public.rf_domino_moves mv
     WHERE mv.hand_id=v_hand.id ORDER BY mv.id DESC LIMIT 1;
  ELSE
    v_handj:=NULL;
    SELECT jsonb_build_object('id',mv.id,'user_id',mv.user_id,
       'action',mv.action,'tile',mv.tile,'amount',mv.amount,'side',mv.side,
       'created_at',mv.created_at)
      INTO v_movej FROM public.rf_domino_moves mv
      JOIN public.rf_domino_hands h ON h.id=mv.hand_id
      WHERE h.table_id=p_table_id ORDER BY mv.id DESC LIMIT 1;
  END IF;

  SELECT jsonb_build_object(
    'id',h.id,'winner_user_id',h.winner_user_id,'winner_reason',h.winner_reason,
    'pot',h.pot,'commission',h.commission,
    'player_count',(SELECT COUNT(*) FROM public.rf_domino_hand_players WHERE hand_id=h.id),
    'settled_at',h.settled_at)
   INTO v_resultj FROM public.rf_domino_hands h
   WHERE h.table_id=p_table_id AND h.status='settled'
     AND h.settled_at IS NOT NULL ORDER BY h.id DESC LIMIT 1;

  RETURN jsonb_build_object('ok',true,'me',v_uid,'config',v_cfg,'tournament_display',case when (v_cfg->>'id')::bigint=30000 then dfc_private.table_gems_045(p_table_id,coalesce(v_hand.id,(v_resultj->>'id')::bigint)) end,
    'seats',COALESCE(v_seats,'[]'::jsonb),
    'copa_imports',dfc_private.copa_hand_imports_candidate(coalesce(v_hand.id,(v_resultj->>'id')::bigint)),
    'diamond_imports',dfc_private.diamond_hand_imports_candidate(coalesce(v_hand.id,(v_resultj->>'id')::bigint)),
    'diamond_pass_enabled',dfc_private.diamond_pass_enabled_for_hand_candidate(coalesce(v_hand.id,(v_resultj->>'id')::bigint)),
    'hand',v_handj,'last_move',v_movej,'last_result',v_resultj);
END
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_domino_styled_state(p_table_id bigint, p_spectator boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  snapshot jsonb;
begin
  if (select auth.uid()) is null then
    raise exception 'Debes iniciar sesión' using errcode = '42501';
  end if;

  if p_spectator then
    snapshot := public.rf_domino_012z8_spectate_state(p_table_id);
  else
    snapshot := public.rf_domino_get_state_v160(p_table_id);
  end if;

  return snapshot || jsonb_build_object(
    'diamond_pass_enabled',dfc_private.diamond_pass_enabled_for_hand_candidate(coalesce((snapshot #>> '{hand,id}')::bigint,(snapshot #>> '{last_result,id}')::bigint)),
    'diamond_imports',dfc_private.diamond_hand_imports_candidate(coalesce((snapshot #>> '{hand,id}')::bigint,(snapshot #>> '{last_result,id}')::bigint)),
    'table_style', dfc_table_style.resolve(
    p_table_id, (snapshot #>> '{hand,id}')::bigint, (snapshot #>> '{last_result,id}')::bigint
  ));
end;
$function$
;
COMMIT;

