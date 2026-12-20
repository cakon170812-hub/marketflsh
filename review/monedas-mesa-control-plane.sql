-- REVIEW ONLY. Do not apply to production. No live table hooks or public RPC.
-- The feature gate must stay false until all admission, pass and settlement paths
-- take the same table lock, understand the snapshot and have passed isolated tests.
begin;

create table dfc_private.table_currency_release_v1 (
  singleton boolean primary key default true check (singleton),
  ready boolean not null default false
);
insert into dfc_private.table_currency_release_v1(singleton,ready) values(true,false);

create table dfc_private.table_currency_terms_v1 (
  table_id bigint primary key references public.rf_domino_tables(id) on delete restrict,
  revision bigint not null check (revision > 0),
  mode text not null check (mode in ('free','fc','diamond','both')),
  terms jsonb not null,
  updated_by uuid not null,
  updated_at timestamptz not null default clock_timestamp()
);

alter table dfc_private.table_currency_release_v1 enable row level security;
alter table dfc_private.table_currency_terms_v1 enable row level security;
revoke all on dfc_private.table_currency_release_v1, dfc_private.table_currency_terms_v1
  from public,anon,authenticated;

create function dfc_private.table_currency_lock_v1(p_table bigint)
returns void language plpgsql volatile set search_path='' as $$
begin
  if p_table is null or p_table < 1 then
    raise exception 'Identificador de mesa inválido';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('dfc:table-currency:v1:'||p_table::text, 0)
  );
end;
$$;

create function dfc_private.table_currency_blockers_v1(p_table bigint)
returns text[] language sql stable set search_path='' as $$
  select pg_catalog.array_remove(array[
    case when not exists(select 1 from public.rf_domino_tables t where t.id=p_table)
      then 'missing_table' end,
    case when exists(select 1 from public.dfc_z39_tournament_tables t where t.engine_table_id=p_table)
      then 'tournament' end,
    case when exists(select 1 from public.rf_domino_seats s where s.table_id=p_table)
      then 'occupied' end,
    case when exists(select 1 from public.rf_domino_hands h where h.table_id=p_table
      and h.status in ('shuffling','playing')) then 'active_hand' end,
    case when exists(select 1 from public.rf_domino_012n_matches m where m.table_id=p_table
      and m.status='active') or exists(select 1 from public.dfc_z37_points_matches m
      where m.engine_table_id=p_table and m.state in ('waiting','playing','settlement_pending'))
      then 'open_match' end,
    case when exists(select 1 from public.rf_domino_012r_waitlist w where w.table_id=p_table and w.status='waiting')
      then 'pending_admission' end,
    case when exists(select 1 from public.dfc_z37_points_matches m
      join public.dfc_z37_points_fc_reserves r on r.match_id=m.id
      where m.engine_table_id=p_table and r.status='reserved')
      or exists(select 1 from public.dfc_z37_points_matches m
      join public.dfc_z37_points_diamond_reserves r on r.match_id=m.id
      where m.engine_table_id=p_table and r.state='reserved')
      then 'pending_reserve' end,
    case when exists(select 1 from public.rf_domino_hands h
      join public.rf_domino_hand_players p on p.hand_id=h.id
      where h.table_id=p_table and p.detached_balance<>0)
      or exists(select 1 from public.dfc_z16_table_diamond_wallet w where w.table_id=p_table and w.balance<>0)
      then 'unreturned_wallet' end
  ]::text[],null);
$$;

create function dfc_private.table_currency_validate_terms_v1(p_mode text,p_terms jsonb)
returns void language plpgsql immutable set search_path='' as $$
declare
  v_currency text;
  v_field text;
  v_section jsonb;
  v_raw text;
  v_enabled boolean;
begin
  if p_mode is null or p_mode not in ('free','fc','diamond','both')
    or pg_catalog.jsonb_typeof(p_terms) is distinct from 'object'
    or (p_terms - 'fc' - 'diamond') <> '{}'::jsonb then
    raise exception 'Configuración de moneda inválida';
  end if;
  foreach v_currency in array array['fc','diamond'] loop
    v_section := p_terms->v_currency;
    if pg_catalog.jsonb_typeof(v_section) is distinct from 'object'
      or (v_section - array['min_carry','hand_stake','pass_fee','match_contribution','min_continue']::text[]) <> '{}'::jsonb then
      raise exception 'Importes de la mesa inválidos';
    end if;
    v_enabled := p_mode in ('both',v_currency);
    foreach v_field in array array['min_carry','hand_stake','pass_fee','match_contribution','min_continue'] loop
      v_raw := v_section->>v_field;
      if pg_catalog.jsonb_typeof(v_section->v_field) is distinct from 'string'
        or v_raw is null or char_length(v_raw)>19 or v_raw !~ '^(0|[1-9][0-9]{0,14})([.][0-9]{1,3})?$' then
        raise exception 'Importe inválido: % %',v_currency,v_field;
      end if;
      if not v_enabled and v_raw::numeric<>0 then
        raise exception 'No se puede cobrar en la moneda desactivada: %',v_currency;
      end if;
    end loop;
  end loop;
end;
$$;

-- No SECURITY DEFINER, no API role grants. This private primitive is never wired
-- to an exposed RPC in this review. The gate models a future controlled rollout.
create function dfc_private.table_currency_write_v1(
  p_table bigint,p_expected_revision bigint,p_mode text,p_terms jsonb
)
returns bigint language plpgsql volatile set search_path='' as $$
declare
  v_actor uuid := auth.uid();
  v_block text[];
  v_revision bigint := 0;
begin
  if v_actor is null or not coalesce(public.rf_is_leader(v_actor),false) then
    raise exception 'Solo Administrador Líder' using errcode='42501';
  end if;
  if not coalesce((select r.ready from dfc_private.table_currency_release_v1 r where r.singleton),false) then
    raise exception 'El selector de moneda no está habilitado';
  end if;
  if pg_catalog.current_setting('transaction_isolation') is distinct from 'read committed' then
    raise exception 'El cambio de moneda requiere una transacción READ COMMITTED';
  end if;
  perform dfc_private.table_currency_validate_terms_v1(p_mode,p_terms);
  perform dfc_private.table_currency_lock_v1(p_table);
  v_block := dfc_private.table_currency_blockers_v1(p_table);
  if pg_catalog.cardinality(v_block)<>0 then
    raise exception 'No se puede cambiar la moneda de esta mesa'
      using detail=pg_catalog.array_to_string(v_block,',');
  end if;
  select t.revision into v_revision
  from dfc_private.table_currency_terms_v1 t where t.table_id=p_table;
  if coalesce(v_revision,0) is distinct from p_expected_revision then
    raise exception 'Cambiaron las condiciones de la mesa';
  end if;
  insert into dfc_private.table_currency_terms_v1 as t(table_id,revision,mode,terms,updated_by)
  values(p_table,1,p_mode,p_terms,v_actor)
  on conflict(table_id) do update set revision=t.revision+1,mode=excluded.mode,
     terms=excluded.terms,updated_by=excluded.updated_by,updated_at=clock_timestamp()
  returning revision into v_revision;
  return v_revision;
end;
$$;

revoke all on function dfc_private.table_currency_lock_v1(bigint),
  dfc_private.table_currency_blockers_v1(bigint),
  dfc_private.table_currency_validate_terms_v1(text,jsonb),
  dfc_private.table_currency_write_v1(bigint,bigint,text,jsonb)
  from public,anon,authenticated;

commit;
