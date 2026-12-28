
create table if not exists dfc_private.tournament_templates_r23 (
 source_id uuid primary key, enabled boolean not null default true, saved_by uuid not null, saved_at timestamptz not null default clock_timestamp(), snapshot jsonb not null
);
create table if not exists dfc_private.tournament_template_clones_r23 (
 target_id uuid primary key, source_id uuid not null, fingerprint text not null, payload_hash text not null, created_at timestamptz not null default clock_timestamp()
);
create table if not exists dfc_private.tournament_template_extra_r23 (
 tournament_id uuid primary key, fixed numeric not null, cap numeric not null, pending boolean not null default true
);
alter table dfc_private.tournament_templates_r23 enable row level security;
alter table dfc_private.tournament_template_clones_r23 enable row level security;
alter table dfc_private.tournament_template_extra_r23 enable row level security;
revoke all on dfc_private.tournament_templates_r23,dfc_private.tournament_template_clones_r23,dfc_private.tournament_template_extra_r23 from public,anon,authenticated;
create or replace function dfc_private.tournament_template_snapshot_r23(p_source uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare t public.dfc_z37_tournaments%rowtype; cfg bigint; core jsonb; snap jsonb;
begin
 select * into t from public.dfc_z37_tournaments where id=p_source;
 if not found then
   select snapshot into snap from dfc_private.tournament_templates_r23 where source_id=p_source and enabled;
   if snap is null then raise exception 'Torneo de origen no disponible';end if;
   return snap;
 end if;
 core:=jsonb_build_object('name',t.name,'description',t.description,'artwork_key',t.artwork_key,'min_players',t.min_players,'max_players',t.max_players,
  'entry_fc',t.entry_fc,'entry_diamonds',t.entry_diamonds,'signup_mode',t.signup_mode,'guaranteed_fc',t.guaranteed_fc,'signup_admin_pct',t.signup_admin_pct,
  'diamond_initial',t.diamond_initial,'diamond_pass_cost',t.diamond_pass_cost,'diamond_minimum',t.diamond_minimum,
  'rebuy_fc',t.rebuy_fc,'rebuy_diamonds',t.rebuy_diamonds,'rebuy_max',t.rebuy_max,'rebuy_prize_pct',t.rebuy_prize_pct,
  'paid_places',t.paid_places,'prize_pct',t.prize_pct,'card_expiry_days',t.card_expiry_days,'entry_minutes',t.entry_minutes,
  'max_negative_diamonds',t.max_negative_diamonds,'hand_fee_start',t.hand_fee_start,'hand_fee_cap',t.hand_fee_cap,'hand_fee_step',t.hand_fee_step,'hand_fee_every',t.hand_fee_every);
 core:=core||coalesce((select jsonb_build_object('copa_points_per_pass',points_per_pass,'copa_goal_points',cup_goal,'copa_goal_diamonds',diamond_goal) from dfc_private.tournament_copa_rule_review where tournament_id=p_source),'{}'::jsonb);
 select id into cfg from dfc_private.copa_vip_config_candidate where tournament_id=p_source order by id desc limit 1;
 return jsonb_build_object('core',core,'close_offset_seconds',greatest(0,extract(epoch from t.starts_at-t.registration_closes_at)),
 'orbit',(select jsonb_build_object('enabled',enabled,'minutes',minutes,'design',design,'note',note,'reminders',reminders) from public.dfc_orbita_config where tournament_id=p_source),
 'vip',(select jsonb_build_object('pass',c.points_per_pass::text,'levels',(select coalesce(jsonb_agg(jsonb_build_object('target_points',l.target_points::text,'reward_amount',l.reward_amount::text,'reward_currency',l.reward_currency) order by vip_level),'[]'::jsonb) from dfc_private.copa_vip_level_candidate l where config_id=c.id)) from dfc_private.copa_vip_config_candidate c where id=cfg),
 'payouts',(select coalesce(jsonb_agg(jsonb_build_object('currency',currency,'mode',mode,'tiers',tiers) order by currency),'[]'::jsonb) from dfc_private.tournament_payout_rules_z40 where tournament_id=p_source),
 'bots',(select jsonb_build_object('max_bots',max_bots,'currency',currency,'general',general) from public.dfc_bot_plan where tournament_id=p_source),
 'diamond_pass',(select enabled from dfc_private.diamond_pass_policy_candidate where tournament_id=p_source),
 'extra',coalesce((select jsonb_build_object('fixed',fixed,'cap',cap) from dfc_private.tournament_template_extra_r23 where tournament_id=p_source and pending),
 (select jsonb_build_object('fixed',extra_fixed,'cap',extra_cap) from dfc_private.tournament_diamond_close_config_review where tournament_id=p_source)));
end $$;
revoke all on function dfc_private.tournament_template_snapshot_r23(uuid) from public,anon,authenticated;
create or replace function public.dfc_web_admin_tournament_template_r23(p_action text,p_source uuid default null,p_enabled boolean default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare snap jsonb; uid uuid:=auth.uid();
begin
 if uid is null or not public.dfc_z37_is_admin() then raise exception 'Solo Administración' using errcode='42501';end if;
 if p_action='list' then
  return (select coalesce(jsonb_agg(jsonb_build_object('id',s.source_id,'name',coalesce(t.name,s.snapshot#>>'{core,name}'),'saved_at',s.saved_at) order by s.saved_at desc),'[]'::jsonb) from dfc_private.tournament_templates_r23 s left join public.dfc_z37_tournaments t on t.id=s.source_id where s.enabled);
 end if;
 if p_source is null then raise exception 'Selecciona un torneo';end if;
 if p_action='read' then
  snap:=dfc_private.tournament_template_snapshot_r23(p_source);
  return snap||jsonb_build_object('id',p_source,'fingerprint',md5(snap::text));
 elsif p_action='toggle' and p_enabled is not null then
  if p_enabled then
   snap:=dfc_private.tournament_template_snapshot_r23(p_source);
   insert into dfc_private.tournament_templates_r23(source_id,enabled,saved_by,snapshot) values(p_source,true,uid,snap)
   on conflict(source_id) do update set enabled=true,saved_by=uid,saved_at=clock_timestamp(),snapshot=excluded.snapshot;
  else
   update dfc_private.tournament_templates_r23 set enabled=false,saved_by=uid,saved_at=clock_timestamp() where source_id=p_source;
  end if;
  return jsonb_build_object('ok',true,'enabled',p_enabled);
 end if;
 raise exception 'Acción inválida';
end $$;
revoke all on function public.dfc_web_admin_tournament_template_r23(text,uuid,boolean) from public,anon,authenticated;
grant execute on function public.dfc_web_admin_tournament_template_r23(text,uuid,boolean) to authenticated;
create or replace function public.dfc_web_admin_save_tournament_template_r23(p_input jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare src uuid:=(p_input->>'template_source_id')::uuid; draft uuid:=(p_input->>'draft_id')::uuid; result uuid; snap jsonb; cfg jsonb; r jsonb; pass bigint; prior dfc_private.tournament_template_clones_r23%rowtype; f numeric; c numeric; ph text:=md5(p_input::text);
begin
 if auth.uid() is null or not public.dfc_z37_is_admin() then raise exception 'Solo Administración' using errcode='42501';end if;
 if src is not null then
  if draft is null or p_input ? 'id' or src=draft then raise exception 'La plantilla debe crear un torneo nuevo';end if;
  perform pg_advisory_xact_lock(hashtextextended('dfc-tournament-draft:'||draft,0));
  select * into prior from dfc_private.tournament_template_clones_r23 where target_id=draft;
  if found then
   if prior.source_id<>src or prior.payload_hash<>ph then raise exception 'Referencia de creación ya utilizada';end if;
   return draft;
  end if;
  if exists(select 1 from public.dfc_z37_tournaments where id=draft) then raise exception 'Identificador de borrador ya utilizado';end if;
  snap:=dfc_private.tournament_template_snapshot_r23(src);
  if md5(snap::text) is distinct from p_input->>'template_fingerprint' then raise exception 'La configuración de origen cambió. Vuelve a cargar la plantilla.';end if;
  if coalesce((p_input->>'visible')::boolean,false) then raise exception 'Los nuevos torneos deben quedar ocultos hasta revisión';end if;
 end if;
 result:=public.dfc_web_admin_save_tournament_copa(p_input - array['template_source_id','template_fingerprint','save_template','template_copy_payout','template_copy_bots']);
 if src is not null then
  cfg:=snap->'vip';
  if jsonb_typeof(cfg)='object' and jsonb_array_length(cfg->'levels')>0 then
   pass:=case when (cfg->>'pass')::bigint>0 then (p_input->>'copa_points_per_pass')::bigint else 0 end;
   perform public.dfc_web_admin_vip_save_candidate('tournament',result::text,pass,cfg->'levels');
  end if;
  if coalesce((p_input->>'template_copy_payout')::boolean,true) then
   for r in select value from jsonb_array_elements(snap->'payouts') loop
    perform public.dfc_z40_admin_set_payout_rules(result,r->>'currency',r->>'mode',r->'tiers');
   end loop;
  end if;
  cfg:=snap->'bots';
  if jsonb_typeof(cfg)='object' and coalesce((p_input->>'template_copy_bots')::boolean,true) then
   perform public.dfc_web_admin_tournament_bot_plan_candidate(result,(cfg->>'max_bots')::int,cfg->>'currency');
   update public.dfc_bot_plan set general=coalesce((cfg->>'general')::int,0) where tournament_id=result;
  end if;
  if jsonb_typeof(snap->'diamond_pass')='boolean' then
   perform public.dfc_web_admin_diamond_pass_set_candidate('tournament',result::text,(snap->>'diamond_pass')::boolean);
  end if;
  cfg:=snap->'extra';
  if jsonb_typeof(cfg)='object' then
   f:=coalesce((cfg->>'fixed')::numeric,0);c:=coalesce((cfg->>'cap')::numeric,0);
   if f>0 then
    insert into dfc_private.tournament_template_extra_r23(tournament_id,fixed,cap) values(result,f,c);
   else
    perform public.dfc_web_diamond_fund_admin_review('save',result,0,c,null);
   end if;
  end if;
  insert into dfc_private.tournament_template_clones_r23(target_id,source_id,fingerprint,payload_hash) values(result,src,md5(snap::text),ph);
 end if;
 if coalesce((p_input->>'save_template')::boolean,false) then
  perform public.dfc_web_admin_tournament_template_r23('toggle',result,true);
 end if;
 return result;
end $$;
revoke all on function public.dfc_web_admin_save_tournament_template_r23(jsonb) from public,anon,authenticated;
grant execute on function public.dfc_web_admin_save_tournament_template_r23(jsonb) to authenticated;
create or replace function public.dfc_web_admin_template_extra_r23(p_tournament uuid,p_action text default 'status')
returns jsonb language plpgsql security definer set search_path='' as $$
declare x dfc_private.tournament_template_extra_r23%rowtype; s text;
begin
 if auth.uid() is null or not public.dfc_z37_is_admin() then raise exception 'Solo Administración' using errcode='42501';end if;
 select * into x from dfc_private.tournament_template_extra_r23 where tournament_id=p_tournament;
 if not found then return jsonb_build_object('pending',false);end if;
 if p_action='status' then return to_jsonb(x);end if;
 select state into s from public.dfc_z37_tournaments where id=p_tournament for update;
 if s is distinct from 'draft' then raise exception 'El torneo no está en borrador';end if;
 select * into strict x from dfc_private.tournament_template_extra_r23 where tournament_id=p_tournament for update;
 if not x.pending then return to_jsonb(x);end if;
 if p_action='reserve' then
  perform public.dfc_web_diamond_fund_admin_review('save',p_tournament,x.fixed,x.cap,null);
 elsif p_action='omit' then
  perform public.dfc_web_diamond_fund_admin_review('save',p_tournament,0,0,null);
 else raise exception 'Acción inválida';end if;
 update dfc_private.tournament_template_extra_r23 set pending=false where tournament_id=p_tournament returning * into x;
 return to_jsonb(x);
end $$;
revoke all on function public.dfc_web_admin_template_extra_r23(uuid,text) from public,anon,authenticated;
grant execute on function public.dfc_web_admin_template_extra_r23(uuid,text) to authenticated;
CREATE OR REPLACE FUNCTION public.dfc_web_admin_open_tournament_copa(p_tournament uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_state text; v_config bigint;
begin
 if auth.uid() is null or not coalesce(public.dfc_z37_is_admin(),false) then
  raise exception 'Solo Administración' using errcode='42501';
 end if;
 select state into v_state from public.dfc_z37_tournaments where id=p_tournament for update;
 if exists(select 1 from dfc_private.tournament_template_extra_r23 where tournament_id=p_tournament and pending) then raise exception 'Confirma o elimina el premio adicional de la plantilla antes de abrir';end if;
 if not found or not exists(select 1 from dfc_private.tournament_copa_rule_review where tournament_id=p_tournament) then
  raise exception 'Configura la Copa antes de abrir las inscripciones' using errcode='22023';
 end if;
 select id into v_config from dfc_private.copa_vip_config_candidate where tournament_id=p_tournament order by id desc limit 1;
 if not dfc_private.copa_config_complete_candidate(v_config) then
  raise exception 'Guarda las metas VIP completas antes de abrir el torneo; si está abierto, usa la revisión de condiciones.' using errcode='22023';
 end if;
 if v_state='open' and not exists(select 1 from dfc_private.tournament_copa_cutover_candidate where tournament_id=p_tournament) then
  raise exception 'Activa la configuración VIP mediante la revisión de condiciones.' using errcode='22023';
 end if;
 return public.dfc_z39_admin_open_tournament(p_tournament);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.dfc_z39_admin_open_tournament(p_tournament uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode = '42501';
  end if;

  select * into v_t from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;
  if exists(select 1 from dfc_private.tournament_template_extra_r23 where tournament_id=p_tournament and pending) then raise exception 'Confirma o elimina el premio adicional de la plantilla antes de abrir';end if;
  if v_t.state='open' then return v_t.id; end if;
  if v_t.state<>'draft' or least(v_t.registration_closes_at,v_t.starts_at)<=clock_timestamp() then
    raise exception 'El torneo debe estar en borrador y con fechas futuras';
  end if;
  if v_t.min_players<v_t.paid_places then
    raise exception 'El mínimo de jugadores debe cubrir todos los puestos premiados';
  end if;
  if v_t.signup_mode='free' and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc or v_t.prize_sponsor_id is null) then
    raise exception 'Reserva el premio de Administración antes de abrir las inscripciones';
  end if;
  if v_t.signup_mode<>'free' and (v_t.funded_fc>0 or v_t.guaranteed_fc>0) then
    raise exception 'Guarda el torneo con el fondo de inscripciones antes de abrirlo';
  end if;
  if not exists(select 1 from public.dfc_z37_tournament_funds where tournament_id=v_t.id) then
    raise exception 'El torneo no tiene fondo configurado';
  end if;
  update public.dfc_z37_tournaments set state='open',visible=true,updated_at=now() where id=v_t.id;
  return v_t.id;
end;
$function$
;
