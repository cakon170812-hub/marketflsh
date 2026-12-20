-- REVIEW ONLY. Isolated regular-table funding tranche; NOT a play endpoint.
-- Apply after monedas-mesa-control-plane.sql only to a synthetic fixture.
-- No ready seats, hand creation, pass/pot processing, or public grants.
begin;
alter table dfc_private.table_currency_release_v1
  add column provisional_admission_ready boolean not null default false;

create table dfc_private.table_currency_admission_v1 (
  request_id uuid primary key,
  actor uuid not null,
  table_id bigint not null,
  revision bigint not null,
  fc numeric(18,3) not null,
  diamond numeric(18,3) not null,
  seat_id uuid not null,
  receipt jsonb not null,
  created_at timestamptz not null default clock_timestamp()
);
alter table dfc_private.table_currency_admission_v1 enable row level security;
revoke all on dfc_private.table_currency_admission_v1 from public,anon,authenticated;

create function dfc_private.table_currency_admit_provisional_regular_v1(
  p_table bigint,p_revision bigint,p_request uuid,p_fc numeric,p_diamond numeric
) returns jsonb language plpgsql volatile set search_path='' as $$
declare
  v_actor uuid:=auth.uid();
  v_mode dfc_private.table_currency_terms_v1%rowtype;
  v_prior dfc_private.table_currency_admission_v1%rowtype;
  v_fc numeric;
  v_diamond numeric;
  v_slot smallint;
  v_seat uuid;
  v_moved jsonb;
  v_result jsonb;
  v_w uuid;
begin
  if v_actor is null then raise exception 'Inicia sesión' using errcode='42501'; end if;
  if not coalesce((select ready and provisional_admission_ready
      from dfc_private.table_currency_release_v1 where singleton),false) then
    raise exception 'Entrada de moneda no habilitada';
  end if;
  if pg_catalog.current_setting('transaction_isolation') is distinct from 'read committed' then
    raise exception 'La entrada requiere una transacción READ COMMITTED';
  end if;
  if p_request is null or p_revision is null or p_revision<1
    or p_fc is null or p_fc not between 0 and 1000000 or p_fc<>round(p_fc,3)
    or p_diamond is null or p_diamond not between 0 and 1000000 or p_diamond<>round(p_diamond,3) then
    raise exception 'Solicitud de entrada inválida';
  end if;

  -- This disabled adapter's lock order: request, exact table, user, seat,
  -- main FC wallet, main diamond wallet. Do not mix with old admission paths
  -- on a configured table: those do not share this orchestration yet.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dfc:currency-admit:'||p_request::text,0));
  select * into v_prior from dfc_private.table_currency_admission_v1 where request_id=p_request;
  if found then
    if v_prior.actor<>v_actor or v_prior.table_id is distinct from p_table or v_prior.revision<>p_revision
      or v_prior.fc<>p_fc or v_prior.diamond<>p_diamond then
      raise exception 'Referencia ya usada';
    end if;
    return v_prior.receipt||jsonb_build_object('replayed',true,'seat_current',exists(
      select 1 from public.rf_domino_seats s where s.id=v_prior.seat_id and s.table_id=p_table and s.user_id=v_actor
    ));
  end if;
  perform dfc_private.table_currency_lock_v1(p_table);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dfc:currency-admit-user:'||v_actor::text,0));
  if not coalesce(dfc_private.z4014_public_regular_table(p_table),false)
    or exists(select 1 from public.dfc_z39_tournament_tables t where t.engine_table_id=p_table)
    or exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=p_table)
    or exists(select 1 from public.rf_domino_012n_matches m where m.table_id=p_table) then
    raise exception 'La entrada provisional solo admite mesas normales';
  end if;
  select * into v_mode from dfc_private.table_currency_terms_v1 where table_id=p_table;
  if not found or v_mode.revision<>p_revision then
    raise exception 'Cambiaron las condiciones; confirma de nuevo' using errcode='DF001';
  end if;
  if (v_mode.terms#>>'{fc,match_contribution}')::numeric<>0
    or (v_mode.terms#>>'{diamond,match_contribution}')::numeric<>0 then
    raise exception 'El aporte por encuentro todavía no está conectado';
  end if;
  if (v_mode.mode not in ('fc','both') and p_fc<>0)
    or (v_mode.mode not in ('diamond','both') and p_diamond<>0)
    or (v_mode.mode='both' and (p_fc<=0 or p_diamond<=0))
    or p_fc<greatest((v_mode.terms#>>'{fc,min_carry}')::numeric,(v_mode.terms#>>'{fc,hand_stake}')::numeric)
    or p_diamond<greatest((v_mode.terms#>>'{diamond,min_carry}')::numeric,(v_mode.terms#>>'{diamond,hand_stake}')::numeric) then
    raise exception 'Importes no coinciden con las condiciones de la mesa';
  end if;
  -- No hand interaction in this tranche, including the post-admission start path.
  if exists(select 1 from public.rf_domino_hands h where h.table_id=p_table and h.status in ('playing','shuffling')) then
    raise exception 'La mesa tiene una mano activa';
  end if;
  perform 1 from public.rf_domino_seats s where s.user_id=v_actor for update;
  if found then raise exception 'Ya tienes un asiento'; end if;
  select n into v_slot from generate_series(1,4) n
   where not exists(select 1 from public.rf_domino_seats s where s.table_id=p_table and s.seat_no=n)
   order by n limit 1;
  if v_slot is null then raise exception 'La mesa está llena'; end if;

  select p.balance into v_fc from public.rf_profiles p where p.id=v_actor for update;
  if v_fc is null then raise exception 'No se encontró el perfil'; end if;
  if v_fc<p_fc then raise exception 'Saldo Flash Coin insuficiente' using errcode='DF004'; end if;
  if p_diamond>0 then
    select d.balance into v_diamond from public.dfc_diamond_wallet_z9 d where d.user_id=v_actor for update;
    if coalesce(v_diamond,0)<p_diamond then
      raise exception 'Saldo de diamantes insuficiente' using errcode='DF004';
    end if;
  end if;
  if p_fc>0 then
    update public.rf_profiles set balance=balance-p_fc,updated_at=clock_timestamp() where id=v_actor;
    perform public.rf_add_ledger(v_actor,-p_fc,'DOMINO_ENTRADA_MESA',
      'Entrada provisional · Fondo de mesa · '||p_request::text,v_actor);
  end if;
  v_seat:=gen_random_uuid();
  -- Guard applies only to this exact seat created in this transaction. It is
  -- not a client-settable GUC, and never disables the wallet seat triggers.
  insert into dfc_private.table_currency_provisional_context_v1(seat_id,engine_table_id,actor,transaction_id)
  values(v_seat,p_table,v_actor,pg_catalog.txid_current());
  insert into public.rf_domino_seats(id,table_id,user_id,seat_no,table_balance,state,is_ready,joined_at,last_seen_at)
  values(v_seat,p_table,v_actor,v_slot,p_fc,'active',false,clock_timestamp(),clock_timestamp());
  delete from dfc_private.table_currency_provisional_context_v1 where seat_id=v_seat;
  if p_diamond>0 then
    -- The API request reference is not reused in the manually callable z16
    -- deposit namespace; do not accept a previously applied deposit as funding.
    v_w:=gen_random_uuid();
    v_moved:=public.dfc_z16_table_diamond_move(p_diamond,v_w,'deposit');
    if v_moved is null or not coalesce((v_moved->>'ok')::boolean,false)
      or (v_moved->>'replayed')::boolean is distinct from false
      or (v_moved->>'table_id')::bigint is distinct from p_table
      or not exists(select 1 from public.dfc_z16_table_diamond_wallet w
          where w.user_id=v_actor and w.table_id=p_table and w.seat_id=v_seat and w.balance=p_diamond)
    then raise exception 'No se confirmó el traslado de diamantes al asiento'; end if;
  end if;
  v_result:=jsonb_build_object('table_id',p_table,'seat_id',v_seat,'revision',p_revision,
   'fc',p_fc,'diamond',p_diamond,'state','provisional','replayed',false,'seat_current',true);
  insert into dfc_private.table_currency_admission_v1(request_id,actor,table_id,revision,fc,diamond,seat_id,receipt)
  values(p_request,v_actor,p_table,p_revision,p_fc,p_diamond,v_seat,v_result);
  return v_result;
end;
$$;

create function dfc_private.table_currency_return_provisional_v1(p_table bigint,p_request uuid)
returns boolean language plpgsql volatile set search_path='' as $$
declare
  v_actor uuid:=auth.uid();
  v_prior dfc_private.table_currency_admission_v1%rowtype;
  v_seat public.rf_domino_seats%rowtype;
begin
  if v_actor is null then raise exception 'Inicia sesión' using errcode='42501'; end if;
  if pg_catalog.current_setting('transaction_isolation') is distinct from 'read committed' then
    raise exception 'La salida requiere una transacción READ COMMITTED';
  end if;
  perform dfc_private.table_currency_lock_v1(p_table);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dfc:currency-admit-user:'||v_actor::text,0));
  select * into v_prior from dfc_private.table_currency_admission_v1
   where request_id=p_request and table_id=p_table and actor=v_actor;
  if not found then raise exception 'No hay una entrada provisional propia'; end if;
  select * into v_seat from public.rf_domino_seats where id=v_prior.seat_id and user_id=v_actor and table_id=p_table for update;
  if not found then return false; end if;
  if v_seat.is_ready or exists(
    select 1 from public.rf_domino_hands h join public.rf_domino_hand_players hp on hp.hand_id=h.id
      where h.table_id=p_table and hp.user_id=v_actor and h.status in ('shuffling','playing')
  ) then raise exception 'La mano requiere la liquidación del motor'; end if;
  -- Reuse legacy FC return and the seat delete hook that closes the diamond wallet.
  perform public.rf_domino_return_seat_v11(v_seat.id,'Retorno de asiento provisional sin partida');
  if exists(select 1 from public.rf_domino_seats s where s.id=v_seat.id)
    or exists(select 1 from public.dfc_z16_table_diamond_wallet w where w.seat_id=v_seat.id)
    then raise exception 'No se confirmó el retorno completo del asiento'; end if;
  return true;
end;
$$;
revoke all on function dfc_private.table_currency_admit_provisional_regular_v1(bigint,bigint,uuid,numeric,numeric),
  dfc_private.table_currency_return_provisional_v1(bigint,uuid) from public,anon,authenticated;
commit;
