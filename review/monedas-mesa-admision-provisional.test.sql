\set ON_ERROR_STOP on
-- All accounts and ledger data in this file are synthetic.
create schema dfc_private;
create schema auth;
do $$begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
end$$;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('test.uid',true),'')::uuid
$$;
create function public.rf_is_leader(p uuid) returns boolean language sql stable as $$
 select p='10000000-0000-0000-0000-000000000001'::uuid
$$;
create table public.rf_domino_tables(id bigint primary key);
create table public.rf_domino_seats(
 id uuid primary key default gen_random_uuid(),table_id bigint,user_id uuid unique,seat_no smallint,table_balance numeric,
 state text,joined_at timestamptz,last_seen_at timestamptz,is_ready boolean,unique(table_id,seat_no)
);
create table public.rf_domino_hands(id bigint primary key,table_id bigint,status text,pot numeric);
create table public.rf_domino_hand_players(hand_id bigint,user_id uuid,detached_balance numeric);
create table public.rf_domino_012n_matches(table_id bigint,status text);
create table public.rf_domino_012r_waitlist(table_id bigint,status text);
create table public.dfc_z39_tournament_tables(id int primary key,tournament_id uuid,engine_table_id bigint);
create table public.dfc_z37_tournaments(id uuid primary key,state text);
create table public.dfc_z37_tournament_players(
 tournament_id uuid,user_id uuid,seat_table_id int,entry_confirmed_at timestamptz,
 signup_cancelled_at timestamptz,status text);
create table public.dfc_z37_points_matches(id int primary key,engine_table_id bigint,state text,config_id uuid);
create table public.dfc_z37_points_fc_reserves(match_id int,status text);
create table public.dfc_z37_points_diamond_reserves(match_id int,state text);
create table public.dfc_z16_table_diamond_wallet(
 seat_id uuid primary key,user_id uuid,table_id bigint,generation int default 0,balance numeric default 0,updated_at timestamptz
);
create table public.dfc_z16_table_diamond_requests(
 request_id uuid primary key,user_id uuid,seat_id uuid,action text,amount numeric,result jsonb
);
create table public.dfc_z16_table_diamond_ledger(
 event_key text primary key,seat_id uuid,user_id uuid,table_id bigint,delta numeric,balance_after numeric,category text
);
create table public.dfc_diamond_wallet_z9(user_id uuid primary key,balance numeric default 0,high_water numeric default 0,updated_at timestamptz);
create table public.rf_profiles(id uuid primary key,balance numeric,updated_at timestamptz);
create table public.rf_wallet_ledger(
 user_id uuid,delta numeric,balance_after numeric,movement_type text,reference text,created_by uuid
);
create table dfc_private.flashcoin_pass_debit_context(transaction_id bigint primary key);
create function dfc_private.z4014_public_regular_table(p_table bigint) returns boolean language sql stable as $$
 select exists(select 1 from public.rf_domino_tables where id=p_table and id<>4)
$$;
-- Progress is outside this test. Returning the original deposit never makes a new high-water mark.
create function public.dfc_z9_level_progress(uuid,numeric) returns void language plpgsql as $$
begin raise exception 'Unexpected VIP progress in original-funds-only fixture'; end $$;

-- Wallet and ledger procedures snapshot, without production dependencies/data:
create function public.rf_add_ledger(p_user uuid, p_delta numeric, p_type text, p_reference text, p_created_by uuid) returns void language plpgsql as $code$
declare
    b numeric(18,3);
begin
    select balance into b from public.rf_profiles where id = p_user;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
    values(p_user,p_delta,b,p_type,p_reference,p_created_by);
end;
$code$;
create function dfc_private.settle_pass_wallet(p_user uuid, p_delta numeric) returns void language plpgsql as $code$
begin
 insert into dfc_private.flashcoin_pass_debit_context values(txid_current());
 update public.rf_profiles set balance=balance+p_delta,updated_at=now() where id=p_user;
 delete from dfc_private.flashcoin_pass_debit_context where transaction_id=txid_current();
end $code$;
create function public.dfc_z16_table_diamond_close(p_seat_id uuid) returns void language plpgsql as $code$
DECLARE w public.dfc_z16_table_diamond_wallet%ROWTYPE;
  v_main numeric(18,3);v_peak numeric(18,3);v_final numeric(18,3);
  v_increase numeric(18,3);v_key text;
BEGIN
 IF p_seat_id IS NULL THEN RETURN;END IF;
 SELECT * INTO w FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id FOR UPDATE;
 IF NOT FOUND THEN RETURN;END IF;
 v_key:='z16:seat-close:'||p_seat_id::text||':'||w.generation::text;
 IF EXISTS(SELECT 1 FROM public.dfc_z16_table_diamond_ledger WHERE event_key=v_key) THEN
   DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id;
   RETURN;
 END IF;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(w.user_id) ON CONFLICT DO NOTHING;
 SELECT balance,high_water INTO v_main,v_peak FROM public.dfc_diamond_wallet_z9
 WHERE user_id=w.user_id FOR UPDATE;
 v_final:=v_main+w.balance;
 UPDATE public.dfc_diamond_wallet_z9
 SET balance=v_final,high_water=greatest(high_water,v_final),updated_at=now()
 WHERE user_id=w.user_id;
 INSERT INTO public.dfc_z16_table_diamond_ledger
   (event_key,seat_id,user_id,table_id,delta,balance_after,category)
 VALUES(v_key,w.seat_id,w.user_id,w.table_id,-w.balance,0,'LIQUIDACION_AL_SALIR');
 -- El nivel VIP progresa solo si al cerrar hay un máximo realmente nuevo.
 v_increase:=greatest(v_final-v_peak,0);
 IF v_increase>0 THEN
  PERFORM public.dfc_z9_level_progress(w.user_id,v_increase);
 END IF;
 DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=p_seat_id;
END $code$;
create function public.dfc_z16_table_diamond_move(p_amount numeric, p_request_id uuid, p_action text) returns jsonb language plpgsql as $code$
DECLARE v_me uuid:=auth.uid();s public.rf_domino_seats%ROWTYPE;
 w public.dfc_z16_table_diamond_wallet%ROWTYPE;
 m numeric(18,3);new_main numeric(18,3);new_table numeric(18,3);
 peak numeric(18,3);v_gain numeric(18,3);old_req public.dfc_z16_table_diamond_requests%ROWTYPE;
 v_event text;v_answer jsonb;v_ok boolean;
BEGIN
 IF v_me IS NULL THEN RAISE EXCEPTION 'Inicia sesión';END IF;
 IF p_request_id IS NULL THEN RAISE EXCEPTION 'Falta referencia UUID';END IF;
 IF p_action NOT IN ('deposit','withdraw') THEN RAISE EXCEPTION 'Acción inválida';END IF;
 IF p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR p_amount<>round(p_amount,3)
 THEN RAISE EXCEPTION 'Cantidad no válida de diamantes';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('dfc-z16-request:'||p_request_id::text,0));
 SELECT * INTO old_req FROM public.dfc_z16_table_diamond_requests WHERE request_id=p_request_id;
 IF FOUND THEN
  IF old_req.user_id IS DISTINCT FROM v_me OR old_req.action<>p_action OR old_req.amount<>p_amount
  THEN RAISE EXCEPTION 'Referencia reutilizada con otros datos'; END IF;
  RETURN old_req.result||jsonb_build_object('replayed',true);
 END IF;
 SELECT * INTO s FROM public.rf_domino_seats WHERE user_id=v_me AND state='active' FOR UPDATE;
 IF s.id IS NULL THEN RAISE EXCEPTION 'Debes estar sentado en una mesa activa';END IF;
 IF p_action = 'deposit' AND EXISTS (
   SELECT 1 FROM public.dfc_z39_tournament_tables WHERE engine_table_id = s.table_id
 ) THEN RAISE EXCEPTION 'El torneo usa sus propios diamantes'; END IF;
 -- Orden de bloqueo: asiento, cartera de mesa, cartera principal.
 INSERT INTO public.dfc_z16_table_diamond_wallet(seat_id,user_id,table_id)
 VALUES(s.id,v_me,s.table_id) ON CONFLICT(seat_id) DO NOTHING;
 SELECT * INTO w FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=s.id FOR UPDATE;
 IF w.user_id<>v_me OR w.table_id<>s.table_id THEN RAISE EXCEPTION 'Asiento cambió; vuelve a consultar';END IF;
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(v_me) ON CONFLICT DO NOTHING;
 SELECT balance,high_water INTO m,peak FROM public.dfc_diamond_wallet_z9
 WHERE user_id=v_me FOR UPDATE;
 IF p_action='deposit' THEN
  IF m<p_amount THEN RAISE EXCEPTION 'Diamantes principales insuficientes';END IF;
  new_main:=m-p_amount;new_table:=w.balance+p_amount;
 ELSE
  IF w.balance<p_amount THEN RAISE EXCEPTION 'Diamantes de mesa insuficientes para retirar';END IF;
  new_main:=m+p_amount;new_table:=w.balance-p_amount;
 END IF;
 v_event:='z16:'||p_action||':'||p_request_id::text;
 UPDATE public.dfc_diamond_wallet_z9 SET balance=new_main,
   high_water=greatest(high_water,new_main),updated_at=now() WHERE user_id=v_me;
 UPDATE public.dfc_z16_table_diamond_wallet
 SET balance=new_table,updated_at=now() WHERE seat_id=s.id;
 -- Un nuevo máximo al retirar representa ganancia real recibida en mesa;
 -- devolver un depósito original no puede superar el máximo previo.
 v_gain:=CASE WHEN p_action='withdraw' THEN greatest(new_main-peak,0) ELSE 0 END;
 IF v_gain>0 THEN PERFORM public.dfc_z9_level_progress(v_me,v_gain); END IF;
 INSERT INTO public.dfc_z16_table_diamond_ledger
 (event_key,seat_id,user_id,table_id,delta,balance_after,category)
 VALUES(v_event,s.id,v_me,s.table_id,
   CASE WHEN p_action='deposit' THEN p_amount ELSE -p_amount END,
   new_table,upper(p_action));
 -- Devuelve diamantes sin premiar dos veces puntos VIP por movimientos de cartera.
 -- Solo el nuevo máximo global tras ganancia real podrá solicitar progreso
 -- en la liquidación del asiento, no en traspasos manuales.
 v_answer:=jsonb_build_object('ok',true,'table_id',s.table_id,
   'main_balance',new_main,'table_balance',new_table,'amount',p_amount,
   'action',p_action,'reference',v_event,'replayed',false);
 INSERT INTO public.dfc_z16_table_diamond_requests(request_id,user_id,seat_id,action,amount,result)
 VALUES(p_request_id,v_me,s.id,p_action,p_amount,v_answer);
 RETURN v_answer;
END $code$;
create function public.dfc_z16_table_diamond_seat_trigger() returns trigger language plpgsql as $code$
declare v_generation integer := 0;
begin
  if tg_op = 'INSERT' then
    insert into public.dfc_z16_table_diamond_wallet(seat_id, user_id, table_id)
    values (new.id, new.user_id, new.table_id) on conflict (seat_id) do nothing;
    return new;
  elsif tg_op = 'DELETE' then
    perform public.dfc_z16_table_diamond_close(old.id);
    return old;
  elsif new.table_id is distinct from old.table_id then
    if exists (
      select 1 from public.dfc_z39_tournament_tables a
      join public.dfc_z39_tournament_tables b using (tournament_id)
      where a.engine_table_id = old.table_id and b.engine_table_id = new.table_id
    ) then
      update public.dfc_z16_table_diamond_wallet set table_id = new.table_id, updated_at = now()
       where seat_id = old.id;
      return new;
    end if;
    select generation into v_generation from public.dfc_z16_table_diamond_wallet where seat_id = old.id;
    perform public.dfc_z16_table_diamond_close(old.id);
    insert into public.dfc_z16_table_diamond_wallet(seat_id, user_id, table_id, generation)
    values (new.id, new.user_id, new.table_id, coalesce(v_generation, -1) + 1)
    on conflict (seat_id) do update set user_id = excluded.user_id, table_id = excluded.table_id,
      generation = excluded.generation, balance = 0, updated_at = now();
  end if;
  return new;
end;
$code$;
create function public.rf_domino_return_seat_v11(p_seat_id uuid, p_reason text) returns void language plpgsql as $code$
declare s public.rf_domino_seats;
begin
  select * into s from public.rf_domino_seats where id=p_seat_id for update;
  if not found then return; end if;
  if exists(select 1 from public.dfc_z37_points_matches where engine_table_id=s.table_id and state='playing') then
    return;
  end if;
  -- Confirmed entrants keep their seats until the tournament engine changes their status.
  if exists (select 1 from public.dfc_z39_tournament_tables t
    join public.dfc_z37_tournaments e on e.id=t.tournament_id
    join public.dfc_z37_tournament_players p on p.tournament_id=e.id and p.user_id=s.user_id
    where t.engine_table_id=s.table_id and e.state='running' and p.seat_table_id=t.id
      and p.entry_confirmed_at is not null and p.signup_cancelled_at is null
      and p.status in ('playing','rebuy_window')) then return; end if;
  if s.table_balance<>0 then
    perform dfc_private.settle_pass_wallet(s.user_id,s.table_balance);
    perform public.rf_add_ledger(s.user_id,s.table_balance,case when s.table_balance<0 then 'DOMINO_DEUDA_PASE' else 'DOMINO_RETIRO_MESA' end,p_reason,auth.uid());
  end if;
  delete from public.rf_domino_seats where id=s.id;
end $code$;

create trigger dfc_z16_diamonds_seat_insert after insert on public.rf_domino_seats
  for each row execute function public.dfc_z16_table_diamond_seat_trigger();
create trigger dfc_z16_diamonds_seat_delete after delete on public.rf_domino_seats
  for each row execute function public.dfc_z16_table_diamond_seat_trigger();

-- Exact bodies of the two enabled legacy AFTER INSERT hooks plus synthetic
-- tables/effect record. Bot reconciliation itself is not invoked against real data.
create table public.rf_domino_bot_instances_v18(user_id uuid);
create table public.rf_domino_bot_tables_v18(table_id bigint,enabled boolean);
create table public.mock_bot_calls(table_id bigint);
create table public.rf_domino_012z_auto_consent(
 table_id bigint,user_id uuid,consent_at timestamptz,primary key(table_id,user_id)
);
create function public.rf_domino_bot_manage_v18(p_table bigint) returns void language sql as $$
 insert into public.mock_bot_calls values(p_table)
$$;
CREATE OR REPLACE FUNCTION public.rf_domino_012z_record_join()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 INSERT INTO public.rf_domino_012z_auto_consent(table_id,user_id,consent_at)
 VALUES(NEW.table_id,NEW.user_id,clock_timestamp())
 ON CONFLICT(table_id,user_id) DO UPDATE SET consent_at=excluded.consent_at;
 RETURN NEW;
END $function$;
CREATE TRIGGER rf_domino_012z_record_join_trigger AFTER INSERT ON public.rf_domino_seats FOR EACH ROW EXECUTE FUNCTION rf_domino_012z_record_join();
CREATE OR REPLACE FUNCTION public.rf_domino_bot_on_join_v18()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 WHERE user_id=NEW.user_id)
  AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.engine_table_id=NEW.table_id AND m.state='waiting' AND m.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200'::uuid)
  AND EXISTS(SELECT 1 FROM public.rf_domino_bot_tables_v18 WHERE table_id=NEW.table_id AND enabled) THEN
  PERFORM public.rf_domino_bot_manage_v18(NEW.table_id);
 END IF;
 RETURN NEW;
END $function$;
CREATE TRIGGER rf_domino_bot_join_v18 AFTER INSERT ON public.rf_domino_seats FOR EACH ROW EXECUTE FUNCTION rf_domino_bot_on_join_v18();

\ir monedas-mesa-control-plane.sql
\ir monedas-mesa-admision-provisional.sql
\ir monedas-mesa-admision-guard.sql

insert into public.rf_domino_tables values(1),(2),(3),(4);
insert into public.rf_domino_bot_tables_v18 values(1,true),(2,true),(3,true);
insert into public.dfc_z39_tournament_tables values(1,'50000000-0000-0000-0000-000000000001',3);
insert into public.rf_profiles values
 ('10000000-0000-0000-0000-000000000002',50,now()),
 ('10000000-0000-0000-0000-000000000003',60,now());
insert into public.dfc_diamond_wallet_z9 values
 ('10000000-0000-0000-0000-000000000002',90,90,now()),
 ('10000000-0000-0000-0000-000000000003',80,80,now());

create function public.mock_diamond_failure() returns trigger language plpgsql as $$
begin
 if coalesce(current_setting('test.fail_diamond_write',true),'')='on' then
   raise exception 'Injected mock diamond write failure';
 end if;
 return new;
end;
$$;
create trigger mock_diamond_failure before update on public.dfc_diamond_wallet_z9
 for each row execute function public.mock_diamond_failure();
create function public.mock_reject_statement(p_query text,p_error text) returns void language plpgsql as $$
begin
 begin execute p_query;
 exception when others then
   if position(p_error in SQLERRM)>0 then return; end if;
   raise;
 end;
 raise exception 'Expected rejection: %',p_error;
end;
$$;

do $$
declare
 a uuid:='10000000-0000-0000-0000-000000000002';
 b uuid:='10000000-0000-0000-0000-000000000003';
 leader uuid:='10000000-0000-0000-0000-000000000001';
 req uuid:='20000000-0000-0000-0000-000000000001';
 reserve jsonb:='{"fc":{"min_carry":"2","hand_stake":"1","pass_fee":"0.1","match_contribution":"0","min_continue":"0"},"diamond":{"min_carry":"10","hand_stake":"1","pass_fee":"1","match_contribution":"0","min_continue":"0"}}';
 receipt jsonb;
begin
 if has_function_privilege('authenticated',
   'dfc_private.table_currency_admit_provisional_regular_v1(bigint,bigint,uuid,numeric,numeric)','EXECUTE') then
   raise exception 'Admision accesible por rol de API'; end if;
 perform set_config('test.uid',a::text,false);
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,1,%L,4,12)', req),'no habilitada');
 update dfc_private.table_currency_release_v1 set ready=true,provisional_admission_ready=true;
 perform set_config('test.uid',leader::text,false);
 perform dfc_private.table_currency_write_v1(1,0,'both',reserve);
 perform dfc_private.table_currency_write_v1(2,0,'both',reserve);
 perform set_config('test.uid',a::text,false);

 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,1,%L,4,91)',req),'diamantes insuficiente');
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,1,%L,51,12)',req),'Flash Coin insuficiente');
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,2,%L,4,12)',req),'Cambiaron las condiciones');
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(3,1,%L,4,12)',req),'solo admite mesas normales');
 perform set_config('test.fail_diamond_write','on',false);
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,1,%L,4,12)',req),'Injected mock diamond write failure');
 perform set_config('test.fail_diamond_write','off',false);
 if (select balance from public.rf_profiles where id=a)<>50
 or (select balance from public.dfc_diamond_wallet_z9 where user_id=a)<>90
 or exists(select 1 from public.rf_wallet_ledger)
 or exists(select 1 from public.dfc_z16_table_diamond_wallet)
 or exists(select 1 from public.rf_domino_seats)
 or exists(select 1 from dfc_private.table_currency_admission_v1) then
   raise exception 'La transacción fallida persistió débito, asiento o referencia'; end if;

 receipt:=dfc_private.table_currency_admit_provisional_regular_v1(1,1,req,4,12);
 if (receipt->>'table_id')::bigint<>1 or receipt->>'state'<>'provisional' or
 (dfc_private.table_currency_admit_provisional_regular_v1(1,1,req,4,12)->>'replayed')::boolean is distinct from true or
 (select balance from public.rf_profiles where id=a)<>46 or
 (select balance from public.dfc_diamond_wallet_z9 where user_id=a)<>78 or
 (select balance from public.dfc_z16_table_diamond_wallet where user_id=a)<>12 or
 not exists(select 1 from public.rf_domino_seats where user_id=a and table_id=1 and is_ready=false and table_balance=4)
 or exists(select 1 from public.rf_domino_seats where table_id=2) then
   raise exception 'Fondos o asiento no coinciden con confirmación exacta'; end if;
 if exists(select 1 from public.mock_bot_calls) or exists(select 1 from public.rf_domino_012z_auto_consent)
 or exists(select 1 from dfc_private.table_currency_provisional_context_v1)
 then raise exception 'El asiento provisional lanzó legados o dejó un marcador persistente'; end if;
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(2,1,%L,4,12)',req),'Referencia ya usada');
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,1,%L,5,12)',req),'Referencia ya usada');
 perform set_config('test.uid',b::text,false);
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_admit_provisional_regular_v1(1,1,%L,4,12)',req),'Referencia ya usada');
 perform public.mock_reject_statement(
   format('select dfc_private.table_currency_return_provisional_v1(1,%L)',req),'entrada provisional propia');
 perform set_config('test.uid',a::text,false);
 if dfc_private.table_currency_return_provisional_v1(1,req) is distinct from true
 or dfc_private.table_currency_return_provisional_v1(1,req) is distinct from false then
   raise exception 'Devolución sin partida debe ser idempotente'; end if;
 if (select balance from public.rf_profiles where id=a)<>50
 or (select balance from public.dfc_diamond_wallet_z9 where user_id=a)<>90
 or exists(select 1 from public.rf_domino_seats)
 or exists(select 1 from public.dfc_z16_table_diamond_wallet)
 or (select sum(delta) from public.rf_wallet_ledger where user_id=a)<>0
 or (select sum(delta) from public.dfc_z16_table_diamond_ledger where user_id=a)<>0 then
   raise exception 'Se perdió saldo, quedó asiento o se devolvió dos veces'; end if;
 receipt:=dfc_private.table_currency_admit_provisional_regular_v1(1,1,req,4,12);
 if (receipt->>'replayed')::boolean is distinct from true
 or (receipt->>'seat_current')::boolean is distinct from false
 or exists(select 1 from public.rf_domino_seats)
 then raise exception 'La referencia histórica volvió a sentar al jugador'; end if;
end;
$$;
select 'PASS: tabla exacta, ambas monedas, rollback con fallo tardío, referencia propia y retornos de saldo';

-- An unmarked legacy seat that is also NOT ready must still fire both hooks.
insert into public.rf_domino_seats(id,table_id,user_id,seat_no,table_balance,state,is_ready)
values('40000000-0000-0000-0000-000000000002',2,'10000000-0000-0000-0000-000000000003',1,0,'active',false);
-- A synthetic matching marker never intercepts the tournament route.
begin;
insert into dfc_private.table_currency_provisional_context_v1 values
 ('40000000-0000-0000-0000-000000000003',3,'10000000-0000-0000-0000-000000000002',txid_current());
insert into public.rf_domino_seats(id,table_id,user_id,seat_no,table_balance,state,is_ready)
values('40000000-0000-0000-0000-000000000003',3,'10000000-0000-0000-0000-000000000002',1,0,'active',false);
do $$
begin
 if (select count(*) from public.rf_domino_012z_auto_consent where table_id in (2,3))<>2
 or (select count(*) from public.mock_bot_calls where table_id in (2,3))<>2
 then raise exception 'Se interfirió con asiento normal o de torneo'; end if;
end;
$$;
rollback;
select 'PASS: solo se omiten bots y consentimiento en el asiento provisional marcado';
