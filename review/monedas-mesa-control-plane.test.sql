\set ON_ERROR_STOP on
create schema dfc_private;
create schema auth;
create role anon;
create role authenticated;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('test.uid',true),'')::uuid
$$;
create function public.rf_is_leader(p uuid) returns boolean language sql stable as $$
 select p='11111111-0000-0000-0000-000000000001'::uuid
$$;
create table public.rf_domino_tables(id bigint primary key);
create table public.rf_domino_seats(id bigint primary key,table_id bigint);
create table public.rf_domino_hands(id bigint primary key,table_id bigint,status text,pot numeric);
create table public.rf_domino_hand_players(hand_id bigint,detached_balance numeric);
create table public.rf_domino_012n_matches(table_id bigint,status text);
create table public.rf_domino_012r_waitlist(table_id bigint,status text);
create table public.dfc_z39_tournament_tables(engine_table_id bigint);
create table public.dfc_z37_points_matches(id int primary key,engine_table_id bigint,state text);
create table public.dfc_z37_points_fc_reserves(match_id int,status text);
create table public.dfc_z37_points_diamond_reserves(match_id int,state text);
create table public.dfc_z16_table_diamond_wallet(table_id bigint,balance numeric);
insert into public.rf_domino_tables values (1),(2),(3),(4),(5),(6),(7),(8),(9),(10);
insert into public.dfc_z39_tournament_tables values(2);
insert into public.rf_domino_seats values(1,3);
insert into public.rf_domino_hands values(1,4,'shuffling',0),(2,8,'settled',15.001),(3,10,'settled',0);
insert into public.dfc_z37_points_matches values(1,5,'settlement_pending'),(2,6,'settled'),(3,10,'settled');
insert into public.dfc_z37_points_diamond_reserves values(2,'reserved');
insert into public.dfc_z37_points_fc_reserves values(3,'reserved');
insert into public.rf_domino_012r_waitlist values(7,'waiting');
insert into public.dfc_z16_table_diamond_wallet values(9,2);
insert into public.rf_domino_hand_players values(3,-1);
\ir monedas-mesa-control-plane.sql

create schema test;
create function test.terms(p_mode text) returns jsonb language sql immutable as $$
 select jsonb_object_agg(k,jsonb_build_object('min_carry',
   case when p_mode in('both',k) then '10' else '0' end,'hand_stake','0','pass_fee','0',
   'match_contribution','0','min_continue','0')) from unnest(array['fc','diamond']) k
$$;
create function test.must_fail(sql text,message text, details text default null) returns void language plpgsql as $$
declare reason text;
begin
 begin
  execute sql;
 exception when others then
  get stacked diagnostics reason=PG_EXCEPTION_DETAIL;
  if position(message in SQLERRM)>0 and (details is null or position(details in reason)>0) then return; end if;
  raise;
 end;
 raise exception 'La operación de prueba debía fallar: %',message;
end $$;

do $$
begin
 if has_function_privilege('anon','dfc_private.table_currency_write_v1(bigint,bigint,text,jsonb)','EXECUTE')
 or has_function_privilege('authenticated','dfc_private.table_currency_write_v1(bigint,bigint,text,jsonb)','EXECUTE')
 or has_table_privilege('authenticated','dfc_private.table_currency_terms_v1','UPDATE')
 then raise exception 'Permisos de API inesperados'; end if;
 if exists(select 1 from dfc_private.table_currency_terms_v1) then raise exception 'Se tocó una mesa preexistente'; end if;
 if dfc_private.table_currency_blockers_v1(1) <> '{}'::text[]
 or dfc_private.table_currency_blockers_v1(2) <> array['tournament']
 or dfc_private.table_currency_blockers_v1(3) <> array['occupied']
 or dfc_private.table_currency_blockers_v1(4) <> array['active_hand']
 or dfc_private.table_currency_blockers_v1(5) <> array['open_match']
 or dfc_private.table_currency_blockers_v1(6) <> array['pending_reserve']
 or dfc_private.table_currency_blockers_v1(7) <> array['pending_admission']
 or dfc_private.table_currency_blockers_v1(8) <> '{}'::text[]
 or dfc_private.table_currency_blockers_v1(9) <> array['unreturned_wallet']
 or dfc_private.table_currency_blockers_v1(10) <> array['pending_reserve','unreturned_wallet']
 or dfc_private.table_currency_blockers_v1(11) <> array['missing_table']
 then raise exception 'Motivos de bloqueo inesperados'; end if;

 perform test.must_fail(
   $q$select dfc_private.table_currency_write_v1(1,0,'free',test.terms('free'))$q$,
   'Solo Administrador Líder');
 perform set_config('test.uid','11111111-0000-0000-0000-000000000001',false);
 perform test.must_fail(
   $q$select dfc_private.table_currency_write_v1(1,0,'free',test.terms('free'))$q$,
   'no está habilitado');
 -- Switch toggled only in this synthetic database.
 update dfc_private.table_currency_release_v1 set ready=true where singleton;

 perform test.must_fail(
   $q$select dfc_private.table_currency_write_v1(2,0,'both',test.terms('both'))$q$,
   'No se puede cambiar','tournament');
 perform test.must_fail(
   $q$select dfc_private.table_currency_write_v1(3,0,'both',test.terms('both'))$q$,
   'No se puede cambiar','occupied');
 perform test.must_fail(
   $q$select dfc_private.table_currency_write_v1(1,0,'diamond',test.terms('both'))$q$,
   'moneda desactivada');
 perform test.must_fail(
   $q$select dfc_private.table_currency_validate_terms_v1('fc',jsonb_set(test.terms('fc'),'{fc,pass_fee}','"NaN"'))$q$,
   'Importe inválido');
 perform test.must_fail(
   $q$select dfc_private.table_currency_validate_terms_v1('both',jsonb_set(test.terms('both'),'{diamond,pass_fee}','"0.0001"'))$q$,
   'Importe inválido');
 if dfc_private.table_currency_write_v1(1,0,'free',test.terms('free')) <> 1
 then raise exception 'Revisión Gratis incorrecta'; end if;
 if dfc_private.table_currency_write_v1(1,1,'fc',test.terms('fc')) <> 2
 then raise exception 'Revisión FC incorrecta'; end if;
 if dfc_private.table_currency_write_v1(1,2,'diamond',test.terms('diamond')) <> 3
 then raise exception 'Revisión Diamantes incorrecta'; end if;
 if dfc_private.table_currency_write_v1(1,3,'both',test.terms('both')) <> 4
 then raise exception 'Revisión Ambas incorrecta'; end if;
 perform test.must_fail(
   $q$select dfc_private.table_currency_write_v1(1,3,'free',test.terms('free'))$q$,
   'Cambiaron las condiciones');
 if exists(select 1 from dfc_private.table_currency_terms_v1 where table_id<>1)
 or (select mode from dfc_private.table_currency_terms_v1 where table_id=1) <> 'both'
 then raise exception 'Configuración inesperada'; end if;
 if not exists(select 1 from public.rf_domino_hands where id=2 and pot=15.001)
 or (select count(*) from public.rf_domino_seats)<>1
 then raise exception 'El módulo tocó el historial o los asientos'; end if;
end;
$$;
select 'PASS: gates, roles, legacy records, modes, decimal validation, liabilities, stale revision';

begin isolation level repeatable read;
set local test.uid='11111111-0000-0000-0000-000000000001';
select test.must_fail(
 $q$select dfc_private.table_currency_write_v1(1,4,'free',test.terms('free'))$q$,
 'requiere una transacción READ COMMITTED');
rollback;
