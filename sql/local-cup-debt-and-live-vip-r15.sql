CREATE OR REPLACE FUNCTION dfc_private.local_cup_table_scope(p_table bigint)
RETURNS TABLE(kind text,scope_key text) LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT 'points'::text,m.config_id::text FROM public.dfc_z37_points_matches m
 WHERE m.engine_table_id=p_table
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables z WHERE z.engine_table_id=p_table)
 UNION ALL
 SELECT 'normal',t.config_id::text FROM public.rf_domino_tables t JOIN public.rf_domino_configs c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 WHERE t.id=p_table AND c.id<>30000 AND coalesce(m.game_mode,c.mode) IN('normal','paid_pass')
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches p WHERE p.engine_table_id=p_table)
 AND NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables z WHERE z.engine_table_id=p_table)
 AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012n_matches p WHERE p.table_id=p_table AND p.status='active')
$$;
CREATE TABLE IF NOT EXISTS dfc_private.local_cup_debt_settlements(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,user_id uuid NOT NULL,kind text NOT NULL CHECK(kind IN('normal','points')),scope_key text NOT NULL,
 amount bigint NOT NULL CHECK(amount>0),main_before bigint NOT NULL,main_after bigint NOT NULL,created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE dfc_private.local_cup_debt_settlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.local_cup_debt_settlements FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.local_cup_settle_departed_debt(p_user uuid)
RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE a dfc_private.local_cup_accounts%rowtype; debt bigint; prev bigint; next_points bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.local_cup_accounts x WHERE x.user_id=p_user AND x.net_points<x.withdrawn) THEN RETURN; END IF;
 PERFORM dfc_private.cup_user_lock_candidate(p_user);
 FOR a IN SELECT * FROM dfc_private.local_cup_accounts x WHERE x.user_id=p_user AND x.net_points<x.withdrawn ORDER BY x.kind,x.scope_key FOR UPDATE LOOP
  -- A pending departure is still a seat. A hand in progress may still generate points.
  IF EXISTS(SELECT 1 FROM public.rf_domino_seats s CROSS JOIN LATERAL dfc_private.local_cup_table_scope(s.table_id) z
    WHERE s.user_id=p_user AND s.state IN('active','leave_after_hand') AND z.kind=a.kind AND z.scope_key=a.scope_key)
   OR EXISTS(SELECT 1 FROM dfc_private.local_cup_hands l JOIN public.rf_domino_hands h ON h.id=l.hand_id
    JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id AND hp.user_id=p_user
    WHERE l.kind=a.kind AND l.scope_key=a.scope_key AND h.status IN('shuffling','playing')) THEN CONTINUE; END IF;
  debt:=a.withdrawn-a.net_points;
  prev:=dfc_private.cup_effective_points_candidate(p_user);
  -- Main is derived from the delta ledger minus the local net plus withdrawals.
  -- Raising the local net by the debt clears it and reduces main once, without duplicating a delta.
  UPDATE dfc_private.local_cup_accounts SET net_points=withdrawn WHERE user_id=p_user AND kind=a.kind AND scope_key=a.scope_key;
  next_points:=dfc_private.cup_effective_points_candidate(p_user);
  IF next_points IS DISTINCT FROM prev-debt THEN RAISE EXCEPTION 'Liquidación de Copa no conciliada'; END IF;
  INSERT INTO dfc_private.local_cup_debt_settlements(user_id,kind,scope_key,amount,main_before,main_after)
  VALUES(p_user,a.kind,a.scope_key,debt,prev,next_points);
 END LOOP;
END $$;
CREATE OR REPLACE FUNCTION dfc_private.local_cup_seat_debt_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_OP='DELETE' THEN
   PERFORM dfc_private.local_cup_settle_departed_debt(OLD.user_id);
 ELSIF OLD.table_id IS DISTINCT FROM NEW.table_id OR OLD.user_id IS DISTINCT FROM NEW.user_id
    OR (OLD.state IN('active','leave_after_hand') AND NEW.state NOT IN('active','leave_after_hand')) THEN
   PERFORM dfc_private.local_cup_settle_departed_debt(OLD.user_id);
 END IF;
 RETURN NULL;
END $$;
CREATE OR REPLACE FUNCTION dfc_private.local_cup_hand_debt_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.local_cup_hands l WHERE l.hand_id=NEW.id) THEN RETURN NULL; END IF;
 FOR uid IN SELECT user_id FROM public.rf_domino_hand_players WHERE hand_id=NEW.id ORDER BY user_id LOOP
  PERFORM dfc_private.local_cup_settle_departed_debt(uid);
 END LOOP;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION dfc_private.local_cup_table_scope(bigint),dfc_private.local_cup_settle_departed_debt(uuid),dfc_private.local_cup_seat_debt_trigger(),dfc_private.local_cup_hand_debt_trigger() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS dfc_local_cup_debt_on_departure ON public.rf_domino_seats;
CREATE CONSTRAINT TRIGGER dfc_local_cup_debt_on_departure AFTER DELETE OR UPDATE OF state,table_id,user_id ON public.rf_domino_seats
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION dfc_private.local_cup_seat_debt_trigger();
DROP TRIGGER IF EXISTS dfc_local_cup_debt_on_hand_end ON public.rf_domino_hands;
CREATE CONSTRAINT TRIGGER dfc_local_cup_debt_on_hand_end AFTER UPDATE OF status ON public.rf_domino_hands
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.status IN('shuffling','playing') AND NEW.status NOT IN('shuffling','playing')) EXECUTE FUNCTION dfc_private.local_cup_hand_debt_trigger();
CREATE OR REPLACE FUNCTION dfc_private.local_cup_record(p_hand bigint, p_user uuid, p_delta bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare h dfc_private.local_cup_hands%rowtype; a dfc_private.local_cup_accounts%rowtype;
begin
 select * into h from dfc_private.local_cup_hands where hand_id=p_hand;
 if not found then return false; end if;
 insert into dfc_private.local_cup_accounts(user_id,kind,scope_key,config_id,net_points,high_points)
 values(p_user,h.kind,h.scope_key,h.config_id,p_delta,greatest(p_delta,0))
 on conflict(user_id,kind,scope_key) do update set
 net_points=dfc_private.local_cup_accounts.net_points+excluded.net_points,
 high_points=greatest(dfc_private.local_cup_accounts.high_points,dfc_private.local_cup_accounts.net_points+excluded.net_points-dfc_private.local_cup_accounts.withdrawn)
 returning * into a;
 if not dfc_private.copa_is_bot_candidate(p_user) then
 insert into dfc_private.local_cup_rewards(user_id,kind,scope_key,level,amount,currency,sponsor)
 select p_user,h.kind,h.scope_key,l.vip_level,l.reward_amount,l.reward_currency,c.created_by
 from (select *,sum(target_points::numeric) over(order by vip_level) threshold
 from dfc_private.copa_vip_level_candidate where config_id=a.config_id) l
 join dfc_private.copa_vip_config_candidate c on c.id=l.config_id
 where l.threshold<=a.high_points and l.reward_amount>0 and l.reward_currency in ('fc','diamonds') on conflict do nothing;
 end if;
 return true;
end $function$
;

CREATE OR REPLACE FUNCTION dfc_private.local_cup_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); out jsonb;
begin
 if u is null or dfc_private.copa_is_bot_candidate(u) then raise exception 'Sesión no válida' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('kind',s.kind,'key',s.scope_key,'name',coalesce(dfc_private.local_cup_name(s.kind,s.scope_key),'Mesa retirada'),
 'points',(coalesce(a.net_points,0)-coalesce(a.withdrawn,0))::text,'available',(coalesce(a.net_points,0)::numeric-coalesce(a.withdrawn,0))::text,'withdraw_unlocked',coalesce((dfc_private.local_cup_progress(coalesce(a.config_id,(cfg.info->>'config_id')::bigint),coalesce(a.high_points,0),coalesce(a.high_points,0))->>'vip')::numeric,0)>=1,'minimum',s.minimum_points::text,'custom',s.custom_enabled,'packages',to_jsonb(s.packages),
 'rewards',coalesce((select jsonb_agg(jsonb_build_object('level',r.level,'amount',r.amount,'currency',r.currency) order by r.level) from dfc_private.local_cup_rewards r where r.user_id=u and r.kind=s.kind and r.scope_key=s.scope_key and r.issued_at is null),'[]'::jsonb))
 ||dfc_private.local_cup_progress(coalesce(a.config_id,(cfg.info->>'config_id')::bigint),greatest((coalesce(a.net_points,0)-coalesce(a.withdrawn,0)),0),(coalesce(a.net_points,0)-coalesce(a.withdrawn,0))) order by s.kind,s.scope_key),'[]'::jsonb) into out
 from dfc_private.local_cup_settings s left join dfc_private.local_cup_accounts a on a.kind=s.kind and a.scope_key=s.scope_key and a.user_id=u
 left join lateral (select dfc_private.ordinary_seat_cup_config_candidate(s.kind,s.scope_key) info where a.config_id is null) cfg on true
 where a.user_id is not null or (s.enabled and coalesce((cfg.info->>'ready')::boolean,false));
 return out;
end $function$
;

CREATE OR REPLACE FUNCTION dfc_private.local_cup_seats(p_table bigint, p_state jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare h dfc_private.local_cup_hands%rowtype; v_hand bigint; rows jsonb; cfg jsonb;
begin
 v_hand:=coalesce((p_state#>>'{hand,id}')::bigint,(p_state#>>'{last_result,id}')::bigint);
 select * into h from dfc_private.local_cup_hands where hand_id=v_hand;
 if not found then
  -- No cambiar las reglas de una mano en curso. Cuando aún no hay mano, mostrar el saldo guardado de la mesa.
  if (p_state#>>'{hand,id}') is not null then return null; end if;
  select 'points',m.config_id::text into h.kind,h.scope_key from public.dfc_z37_points_matches m where m.engine_table_id=p_table;
  if not found then
   select 'normal',t.config_id::text into h.kind,h.scope_key from public.rf_domino_tables t where t.id=p_table;
  end if;
  if h.scope_key is null or not exists(select 1 from dfc_private.local_cup_settings s where s.kind=h.kind and s.scope_key=h.scope_key and s.enabled) then return null; end if;
  cfg:=dfc_private.ordinary_seat_cup_config_candidate(h.kind,h.scope_key);
  if not coalesce((cfg->>'ready')::boolean,false) then return null; end if;
  h.config_id:=(cfg->>'config_id')::bigint;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('user_id',s.user_id,'points',(coalesce(a.net_points,0)-coalesce(a.withdrawn,0))::text,'available',(coalesce(a.net_points,0)::numeric-coalesce(a.withdrawn,0))::text)
 ||dfc_private.local_cup_progress(coalesce(a.config_id,h.config_id),greatest((coalesce(a.net_points,0)-coalesce(a.withdrawn,0)),0),(coalesce(a.net_points,0)-coalesce(a.withdrawn,0))) order by s.seat_no),'[]'::jsonb) into rows
 from public.rf_domino_seats s left join dfc_private.local_cup_accounts a on a.user_id=s.user_id and a.kind=h.kind and a.scope_key=h.scope_key
 where s.table_id=p_table and s.state in('active','leave_after_hand')
 and exists(select 1 from jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v where v->>'user_id'=s.user_id::text);
 return rows;
end $function$
;

CREATE OR REPLACE FUNCTION dfc_private.local_cup_withdraw(p_kind text, p_key text, p_points bigint, p_custom boolean, p_request uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); a dfc_private.local_cup_accounts%rowtype; s dfc_private.local_cup_settings%rowtype; r dfc_private.local_cup_withdrawals%rowtype; prev bigint; after_points bigint;
begin
 if u is null or p_request is null or p_points is null or p_points<=0 or p_custom is null or dfc_private.copa_is_bot_candidate(u) then raise exception 'Solicitud inválida'; end if;
 perform dfc_private.cup_user_lock_candidate(u);
 select * into r from dfc_private.local_cup_withdrawals where user_id=u and request_id=p_request;
 if found then
  if (r.kind,r.scope_key,r.points,r.custom) is distinct from (p_kind,p_key,p_points,p_custom) then raise exception 'La solicitud ya corresponde a otro retiro'; end if;
  return jsonb_build_object('ok',true,'points',r.points::text,'request',r.request_id);
 end if;
 select * into strict a from dfc_private.local_cup_accounts where user_id=u and kind=p_kind and scope_key=p_key for update;
 select * into strict s from dfc_private.local_cup_settings where kind=p_kind and scope_key=p_key;
 if not exists(select 1 from dfc_private.cup_feature_control where id=1 and enabled) then raise exception 'Copa no disponible'; end if;
 if coalesce((dfc_private.local_cup_progress(a.config_id,a.high_points,a.high_points)->>'vip')::numeric,0)<1 then raise exception 'Completa primero VIP 1'; end if;
 if p_points<s.minimum_points or (p_custom and not s.custom_enabled) or (not p_custom and not p_points=any(s.packages)) then raise exception 'Paquete o importe inválido'; end if;
 if a.net_points::numeric-a.withdrawn<p_points then raise exception 'Puntos de mesa insuficientes'; end if;
 prev:=dfc_private.cup_effective_points_candidate(u);
 insert into dfc_private.local_cup_withdrawals values(u,p_request,p_kind,p_key,p_points,p_custom,clock_timestamp());
 update dfc_private.local_cup_accounts set withdrawn=withdrawn+p_points where user_id=u and kind=p_kind and scope_key=p_key;
 after_points:=dfc_private.cup_effective_points_candidate(u);
 if not dfc_private.refresh_personal_copa_path_candidate(u,NULL,prev,after_points) then perform dfc_private.cup_sync_legacy_cycles_candidate(u,after_points); end if;
 return jsonb_build_object('ok',true,'points',p_points::text,'request',p_request);
end $function$
;

CREATE OR REPLACE FUNCTION dfc_private.is_normal_vip_config_candidate(p_id smallint)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.rf_domino_configs c
  WHERE c.id=p_id AND c.id<>30000 AND c.mode IN ('normal','paid_pass')
  AND (NOT EXISTS(SELECT 1 FROM public.rf_domino_tables t WHERE t.config_id=c.id) OR EXISTS(SELECT 1 FROM public.rf_domino_tables t LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id WHERE t.config_id=c.id AND coalesce(m.game_mode,c.mode) IN ('normal','paid_pass') AND NOT EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables z WHERE z.engine_table_id=t.id) AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches p WHERE p.engine_table_id=t.id))));
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.ordinary_seat_cups_candidate(p_table bigint, p_state jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
 SET plan_cache_mode TO 'force_custom_plan'
AS $function$
DECLARE cfg jsonb; cv bigint; nk text; ck text; mid uuid; current_h bigint; first_join timestamptz; v_rows jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM dfc_private.cup_feature_control WHERE id=1 AND enabled)
 OR EXISTS(SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id=p_table)
 THEN RETURN '[]'::jsonb; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.local_cup_table_scope(p_table)) THEN RETURN '[]'::jsonb; END IF;
 v_rows:=dfc_private.local_cup_seats(p_table,p_state); IF v_rows IS NOT NULL THEN RETURN v_rows; END IF;
 SELECT id,config_id::text INTO mid,ck FROM public.dfc_z37_points_matches WHERE engine_table_id=p_table;
 IF mid IS NOT NULL THEN nk:='points';
 ELSE
  SELECT config_id::text INTO ck FROM public.rf_domino_tables WHERE id=p_table;
  nk:='normal';
 END IF;
 IF ck IS NULL THEN RETURN '[]'::jsonb; END IF;
 cfg:=dfc_private.ordinary_seat_cup_config_candidate(nk,ck);
 IF NOT coalesce((cfg->>'enabled')::boolean,false) OR NOT coalesce((cfg->>'ready')::boolean,false)
 THEN RETURN '[]'::jsonb; END IF;
 cv:=(cfg->>'config_id')::bigint;
 current_h:=(p_state#>>'{hand,id}')::bigint;
 IF current_h IS NOT NULL THEN
  -- Never show a fabricated cup for an in-progress hand which did not enable points.
  SELECT config_id INTO cv FROM dfc_private.personal_copa_hand_rule_candidate WHERE hand_id=current_h;
  IF cv IS NULL THEN RETURN '[]'::jsonb; END IF;
 ELSIF mid IS NOT NULL THEN
  -- A points match retains its server-snapshotted configuration.
  cv:=coalesce((SELECT config_id FROM dfc_private.personal_copa_match_rule_candidate WHERE match_id=mid),cv);
 END IF;
 SELECT min(s.joined_at) INTO first_join FROM public.rf_domino_seats s
 WHERE s.table_id=p_table AND s.state IN ('active','leave_after_hand')
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v WHERE v->>'user_id'=s.user_id::text);
 IF first_join IS NULL THEN RETURN '[]'::jsonb; END IF;
 -- Bound one hand scan to the earliest visible seating; indexed probes avoid scanning all historical players/deltas.
 WITH active_seats AS MATERIALIZED (
  SELECT s.id,s.user_id,s.seat_no,s.joined_at FROM public.rf_domino_seats s
  WHERE s.table_id=p_table AND s.state IN ('active','leave_after_hand')
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_state->'seats','[]'::jsonb)) v WHERE v->>'user_id'=s.user_id::text)
 ), recent_hands AS MATERIALIZED (
  SELECT h.id,h.created_at FROM public.rf_domino_hands h
  WHERE h.table_id=p_table AND h.created_at>=first_join
 ), eligible_hands AS MATERIALIZED (
  SELECT s.id seat_id,s.user_id,h.id hand_id FROM active_seats s
  JOIN recent_hands h ON h.created_at>=s.joined_at
  JOIN public.rf_domino_hand_players hp ON hp.hand_id=h.id AND hp.user_id=s.user_id
  JOIN dfc_private.personal_copa_hand_rule_candidate r ON r.hand_id=h.id
 ), totals AS (
  SELECT e.seat_id,min(e.hand_id) first_hand,coalesce(sum(d.delta),0) points
  FROM eligible_hands e
  LEFT JOIN dfc_private.personal_copa_delta_candidate d ON d.hand_id=e.hand_id AND d.user_id=e.user_id AND d.kind IN ('pass','hand','capicua','opening_pass','round_pass')
  GROUP BY e.seat_id
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',s.user_id,'points',coalesce(net.points,0)::text)||dfc_private.local_cup_progress(coalesce(first_rule.config_id,cv),greatest(coalesce(net.points,0),0)::bigint,coalesce(net.points,0)::bigint) ORDER BY s.seat_no),'[]'::jsonb)
 INTO v_rows FROM active_seats s
 LEFT JOIN totals net ON net.seat_id=s.id
 LEFT JOIN dfc_private.personal_copa_hand_rule_candidate first_rule ON first_rule.hand_id=net.first_hand
 WHERE coalesce(first_rule.config_id,cv) IS NOT NULL;
 RETURN v_rows;
END $function$
;
DO $seed$
DECLARE admin_id uuid; r record; cv bigint;
BEGIN
 SELECT id INTO STRICT admin_id FROM public.rf_profiles WHERE role='leader';
 FOR r IN
 SELECT 'normal'::text kind,c.id::text k FROM public.rf_domino_configs c WHERE c.active AND dfc_private.is_normal_vip_config_candidate(c.id)
 UNION ALL SELECT 'points',p.id::text FROM public.dfc_z37_points_configs p WHERE p.enabled AND p.archived_at IS NULL
 LOOP
  IF r.kind='normal' THEN SELECT id INTO cv FROM dfc_private.copa_vip_config_candidate WHERE normal_config_id=r.k::smallint ORDER BY id DESC LIMIT 1;
  ELSE SELECT id INTO cv FROM dfc_private.copa_vip_config_candidate WHERE points_config_id=r.k::uuid ORDER BY id DESC LIMIT 1; END IF;
  IF cv IS NULL THEN
   INSERT INTO dfc_private.copa_vip_config_candidate(normal_config_id,points_config_id,points_per_pass,level_count,created_by)
   VALUES(CASE WHEN r.kind='normal' THEN r.k::smallint END,CASE WHEN r.kind='points' THEN r.k::uuid END,10,1,admin_id) RETURNING id INTO cv;
   INSERT INTO dfc_private.copa_vip_level_candidate(config_id,vip_level,target_points,reward_amount,reward_currency) VALUES(cv,1,100,0,'none');
  END IF;
  IF dfc_private.copa_config_complete_candidate(cv) THEN
   INSERT INTO dfc_private.local_cup_settings(kind,scope_key,enabled,minimum_points,custom_enabled,packages)
   VALUES(r.kind,r.k,true,100,true,ARRAY[250,500,1000]::bigint[]) ON CONFLICT DO NOTHING;
  END IF;
 END LOOP;
END $seed$;
