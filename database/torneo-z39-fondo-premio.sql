begin;

do $migration$
declare
  v_patch record;
  v_sql text;
begin
  for v_patch in select * from (values
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  v_id uuid := (p_input->>'id')::uuid;$$,
      $$  v_id uuid := (p_input->>'id')::uuid;
  v_draft_id uuid := (p_input->>'draft_id')::uuid;$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  if v_id is not null then
    select t.funded_fc,t.prize_sponsor_id,coalesce(v_diamonds,t.entry_diamonds)
      into v_held,v_sponsor,v_diamonds$$,
      $$  if v_id is null and v_draft_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('dfc-tournament-draft:'||v_draft_id,0));
    select id into v_id from public.dfc_z37_tournaments where id=v_draft_id;
  end if;
  if v_id is not null then
    select t.funded_fc,t.prize_sponsor_id,coalesce(v_diamonds,t.entry_diamonds),coalesce(v_visible,t.visible)
      into v_held,v_sponsor,v_diamonds,v_visible$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  v_diamonds := coalesce(v_diamonds, 0);$$,
      $$  v_diamonds := coalesce(v_diamonds, 0);
  if v_diamonds <> 0 then
    raise exception 'Elige inscripción en Flash Coin o gratis con premio de Administración';
  end if;
  if v_entry>0 and v_guarantee>0 then
    raise exception 'En un torneo de pago el fondo sale de las inscripciones';
  end if;$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$trunc(v_entry,3)$$,$$trunc(v_entry,2)$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$trunc(v_guarantee,3)$$,$$trunc(v_guarantee,2)$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  if v_reserve is null and v_held>0 and v_guarantee<>v_held then$$,
      $$  if coalesce(v_visible,false) and v_entry=0 and v_target_hold<v_guarantee then
    raise exception 'Usa Reservar premio para activar la inscripción gratis';
  end if;
  if v_reserve is null and v_held>0 and v_guarantee<>v_held then$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$      name,description,artwork_key,starts_at,registration_closes_at,min_players,$$,
      $$      id,name,description,artwork_key,starts_at,registration_closes_at,min_players,$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$      v_name,coalesce(p_input->>'description',''),p_input->>'artwork_key',v_start,v_closes,$$,
      $$      coalesce(v_draft_id,gen_random_uuid()),v_name,coalesce(p_input->>'description',''),p_input->>'artwork_key',v_start,v_closes,$$),
    ('public.dfc_z39_register_tournament(uuid,text,numeric)',
      $$  v_currency := case when v_t.entry_fc>0 then 'fc' when v_t.entry_diamonds>0 then 'diamonds' else 'free' end;$$,
      $$  if v_t.entry_diamonds>0 then
    raise exception 'Las inscripciones están disponibles en Flash Coin o gratis';
  end if;
  v_currency := case when v_t.entry_fc>0 then 'fc' else 'free' end;$$),
    ('public.dfc_z39_public_tournament_signups()',
      $$and (t.entry_fc>0 or t.entry_diamonds>0 or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))$$,
      $$and t.entry_diamonds=0 and (t.entry_fc>0 or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))$$)
  ) as patches(signature,anchor,replacement)
  loop
    v_sql := pg_get_functiondef(to_regprocedure(v_patch.signature));
    if v_sql is null or (length(v_sql) - length(replace(v_sql,v_patch.anchor,''))) <> length(v_patch.anchor) then
      raise exception 'Cambió el punto de integración: %', v_patch.signature;
    end if;
    execute replace(v_sql,v_patch.anchor,v_patch.replacement);
  end loop;
end;
$migration$;

create or replace function public.dfc_z39_admin_open_tournament(p_tournament uuid)
returns uuid
language plpgsql security definer set search_path = ''
as $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
begin
  if auth.uid() is null or not public.dfc_z37_is_admin() then
    raise exception 'Acceso no autorizado' using errcode = '42501';
  end if;

  select * into v_t from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;
  if v_t.state='open' then return v_t.id; end if;
  if v_t.state<>'draft' or least(v_t.registration_closes_at,v_t.starts_at)<=clock_timestamp() then
    raise exception 'El torneo debe estar en borrador y con fechas futuras';
  end if;
  if v_t.entry_diamonds>0 then raise exception 'Configura una inscripción en Flash Coin o gratis'; end if;
  if v_t.entry_fc=0 and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc or v_t.prize_sponsor_id is null) then
    raise exception 'Reserva el premio de Administración antes de abrir las inscripciones';
  end if;
  if v_t.entry_fc>0 and (v_t.funded_fc>0 or v_t.guaranteed_fc>0) then
    raise exception 'Guarda el torneo con el fondo de inscripciones antes de abrirlo';
  end if;
  if not exists(select 1 from public.dfc_z37_tournament_funds where tournament_id=v_t.id) then
    raise exception 'El torneo no tiene fondo configurado';
  end if;
  update public.dfc_z37_tournaments set state='open',visible=true,updated_at=now() where id=v_t.id;
  return v_t.id;
end;
$function$;

revoke all on function public.dfc_z39_admin_open_tournament(uuid) from public, anon, authenticated;
grant execute on function public.dfc_z39_admin_open_tournament(uuid) to authenticated;

commit;
