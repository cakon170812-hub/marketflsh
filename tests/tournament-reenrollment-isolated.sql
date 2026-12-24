BEGIN; SET LOCAL statement_timeout='20s';
CREATE TEMP TABLE rf_profiles(id uuid primary key,balance numeric,updated_at timestamptz);
CREATE TEMP TABLE rf_wallet_ledger(user_id uuid,delta numeric,balance_after numeric,movement_type text,reference text);
CREATE TEMP TABLE dfc_z37_tournaments(id uuid primary key,name text,visible boolean,state text,registration_closes_at timestamptz,starts_at timestamptz,entry_closed_at timestamptz,max_players integer,signup_mode text,entry_fc numeric,entry_diamonds numeric,guaranteed_fc numeric,funded_fc numeric);
CREATE TEMP TABLE dfc_z37_tournament_players(tournament_id uuid,user_id uuid,signup_currency text,signup_amount numeric,signup_both_diamonds numeric default 0,registered_at timestamptz default now(),signup_cancelled_at timestamptz,signup_voluntary_cancelled boolean default false,signup_cycle integer default 1,status text default 'registered',entry_confirmed_at timestamptz,seat_table_id uuid,primary key(tournament_id,user_id));
CREATE TEMP TABLE dfc_z37_tournament_funds(tournament_id uuid primary key,fc_signup_gross numeric default 0,diamond_signup_gross numeric default 0,updated_at timestamptz);
CREATE TEMP TABLE tournament_bot_instances_candidate(tournament_id uuid,user_id uuid);
CREATE TEMP TABLE tournament_terms_revision_candidate(tournament_id uuid,state text);
CREATE TEMP TABLE tournament_terms_consent_candidate(tournament_id uuid,user_id uuid,decision text,decided_at timestamptz);
CREATE TEMP TABLE dfc_z31_gift_cards(id uuid,refund_tournament_id uuid,recipient_id uuid,amount numeric,origin_name text,origin_detail text,refund_signup_cycle integer,unique(refund_tournament_id,recipient_id,refund_signup_cycle));
CREATE TEMP TABLE diamond_wallet(user_id uuid primary key,balance numeric);
CREATE TEMP TABLE diamond_event(event_key text primary key);
CREATE FUNCTION pg_temp.dfc_z9_diamond_transfer(p_sender uuid,p_recipient uuid,p_amount numeric,p_event text,p_category text,p_require_funds boolean,p_details jsonb) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$begin
insert into pg_temp.diamond_event values(p_event) on conflict do nothing;if not found then return false;end if;
if p_sender is not null then update pg_temp.diamond_wallet set balance=balance-p_amount where user_id=p_sender and balance>=p_amount;if not found then raise exception 'Insufficient';end if;end if;
if p_recipient is not null then update pg_temp.diamond_wallet set balance=balance+p_amount where user_id=p_recipient;if not found then raise exception 'Absent';end if;end if; return true;end$$;
CREATE OR REPLACE FUNCTION pg_temp.refund_tournament_signup_pre_bot_candidate(p_tournament uuid, p_user uuid, p_currency text, p_amount numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_balance numeric;
  v_cycle integer;
  v_reference text;

begin
  select signup_cycle into strict v_cycle from pg_temp.dfc_z37_tournament_players where tournament_id=p_tournament and user_id=p_user;
  v_reference:='DFC_TOURNAMENT_SIGNUP:'||p_tournament||':'||p_user||case when v_cycle>1 then ':cycle:'||v_cycle::text else '' end||':refund';
  if p_currency = 'both' then
    perform pg_temp.refund_tournament_signup(p_tournament,p_user,'fc',p_amount);
    perform pg_temp.refund_tournament_signup(p_tournament,p_user,'diamonds',(select signup_both_diamonds from pg_temp.dfc_z37_tournament_players where tournament_id=p_tournament and user_id=p_user));
  elsif p_currency = 'fc' then
    if exists(select 1 from pg_temp.rf_wallet_ledger where user_id=p_user and reference=v_reference) then raise exception 'Devolución ya acreditada'; end if;
    insert into pg_temp.dfc_z31_gift_cards(id,refund_tournament_id,recipient_id,amount,origin_name,origin_detail,refund_signup_cycle)
    values(gen_random_uuid(),p_tournament,p_user,p_amount,'Devolución de torneo',
    'Inscripción devuelta · '||coalesce((select name from pg_temp.dfc_z37_tournaments where id=p_tournament),'Torneo')||' · Sin vencimiento. Reclama para acreditar tus Flash Coin.',v_cycle);
  elsif p_currency = 'diamonds' then
    if not pg_temp.dfc_z9_diamond_transfer(null, p_user, p_amount, v_reference,
        'TORNEO_INSCRIPCION_DEVUELTA', false, jsonb_build_object('tournament_id', p_tournament)) then
      raise exception 'Ya existe un movimiento para la devolución %', v_reference;
    end if;
  elsif p_currency is distinct from 'free' or p_amount is distinct from 0::numeric then
    raise exception 'Falta un recibo válido para la inscripción %', v_reference;
  end if;
end
$function$;
CREATE FUNCTION pg_temp.refund_tournament_signup(p_tournament uuid,p_user uuid,p_currency text,p_amount numeric) RETURNS void LANGUAGE plpgsql SET search_path='' AS $$begin perform pg_temp.refund_tournament_signup_pre_bot_candidate(p_tournament,p_user,p_currency,p_amount);end$$;
CREATE OR REPLACE FUNCTION pg_temp.dfc_web_register_tournament_signup_v2(p_tournament uuid, p_currency text, p_fc numeric, p_diamonds numeric, p_expected_cycle integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := current_setting('dfc.test_user')::uuid;
  v_t pg_temp.dfc_z37_tournaments%rowtype;
  v_signup pg_temp.dfc_z37_tournament_players%rowtype;
  v_currency text;
  v_amount numeric;
  v_fc numeric;
  v_diamonds numeric;
  v_balance numeric;
  v_ref text;
  v_cycle integer:=1;
  v_rejoin boolean:=false;
begin
  if v_user is null or not exists(select 1 from pg_temp.rf_profiles where id=v_user) then
    raise exception 'Inicia sesión para inscribirte' using errcode = '42501';
  end if;
  select * into v_t from pg_temp.dfc_z37_tournaments where id=p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;

  select * into v_signup from pg_temp.dfc_z37_tournament_players
    where tournament_id=p_tournament and user_id=v_user for update;
  if found then
    if v_signup.signup_cancelled_at is null then
      if p_expected_cycle is not null and p_expected_cycle not in (v_signup.signup_cycle-1,v_signup.signup_cycle) then raise exception 'La inscripción cambió; recarga el torneo';end if;
      return jsonb_build_object('status','already_registered','currency',v_signup.signup_currency,'amount',v_signup.signup_amount,'signup_both_diamonds',v_signup.signup_both_diamonds,'signup_cycle',v_signup.signup_cycle);
    end if;
    if not v_signup.signup_voluntary_cancelled or p_expected_cycle is distinct from v_signup.signup_cycle
       or v_signup.status<>'registered' or v_signup.entry_confirmed_at is not null or v_signup.seat_table_id is not null
       or exists(select 1 from pg_temp.tournament_bot_instances_candidate i where i.tournament_id=p_tournament and i.user_id=v_user)
       then raise exception 'La inscripción no está disponible; recarga el torneo';end if;
    v_rejoin:=true;v_cycle:=v_signup.signup_cycle+1;
  elsif p_expected_cycle is not null and p_expected_cycle<>0 then
    raise exception 'La inscripción cambió; recarga el torneo';
  end if;
  if not v_t.visible or v_t.state <> 'open'
     or clock_timestamp() >= least(v_t.registration_closes_at,v_t.starts_at) then
    raise exception 'La inscripción está cerrada';
  end if;

  if v_t.entry_closed_at is not null or exists(select 1 from pg_temp.tournament_terms_revision_candidate where tournament_id=p_tournament and state='pending') then raise exception 'Las inscripciones están en pausa o cerradas';end if;
  if v_t.max_players is not null and (select count(*) from pg_temp.dfc_z37_tournament_players where tournament_id=p_tournament and signup_cancelled_at is null)>=v_t.max_players then raise exception 'Torneo lleno: no quedan cupos';end if;
  v_currency := p_currency;
  if p_currency IS NULL OR NOT (p_currency=v_t.signup_mode OR (v_t.signup_mode='either' AND p_currency IN ('fc','diamonds'))) OR p_currency='either' THEN raise exception 'Elige una modalidad de inscripción autorizada'; END IF;
  v_fc:=case when v_currency in ('fc','both') then v_t.entry_fc else 0 end;
  v_diamonds:=case when v_currency in ('diamonds','both') then v_t.entry_diamonds else 0 end;
  if p_fc is distinct from v_fc or p_diamonds is distinct from v_diamonds then raise exception 'Cambió el importe. Vuelve a abrir Torneos'; end if;
  v_amount:=case when v_currency='diamonds' then v_diamonds else v_fc end;
  if v_currency='free' and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc) then
    raise exception 'El premio de Administración aún no está reservado';
  end if;

  v_ref := 'DFC_TOURNAMENT_SIGNUP:'||p_tournament::text||':'||v_user::text||case when v_cycle>1 then ':cycle:'||v_cycle::text else '' end;
  if v_fc>0 then
    update pg_temp.rf_profiles set balance=balance-v_fc,updated_at=now()
      where id=v_user and balance>=v_fc returning balance into v_balance;
    if not found then raise exception 'Saldo Flash Coin insuficiente'; end if;
    insert into pg_temp.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
      values(v_user,-v_fc,v_balance,'TORNEO_INSCRIPCION',v_ref);
  end if;
  if v_diamonds>0 then
    if not pg_temp.dfc_z9_diamond_transfer(v_user,null,v_diamonds,v_ref,'TORNEO_INSCRIPCION',true,
      jsonb_build_object('tournament_id',p_tournament)) then
      raise exception 'No se pudo confirmar el cargo de diamantes';
    end if;
  end if;

  if v_rejoin then
    update pg_temp.dfc_z37_tournament_players set signup_currency=v_currency,signup_amount=v_amount,
      signup_both_diamonds=case when v_currency='both' then v_diamonds else 0 end,
      registered_at=clock_timestamp(),signup_cancelled_at=null,signup_voluntary_cancelled=false,signup_cycle=v_cycle
    where tournament_id=p_tournament and user_id=v_user and signup_cancelled_at is not null;
    if not found then raise exception 'La inscripción cambió; recarga el torneo';end if;
  else
    insert into pg_temp.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds)
    values(p_tournament,v_user,v_currency,v_amount,case when v_currency='both' then v_diamonds else 0 end);
  end if;
  update pg_temp.dfc_z37_tournament_funds set
    fc_signup_gross=fc_signup_gross+v_fc,
    diamond_signup_gross=diamond_signup_gross+v_diamonds,
    updated_at=now()
    where tournament_id=p_tournament;
  if not found then raise exception 'Los fondos del torneo aún no están configurados'; end if;
  return jsonb_build_object('status','registered','currency',v_currency,'amount',v_amount,'signup_both_diamonds',case when v_currency='both' then v_diamonds else 0 end,'signup_cycle',v_cycle);
end
$function$;
CREATE OR REPLACE FUNCTION pg_temp.dfc_web_cancel_tournament_signup_v2(p_tournament uuid,p_expected_cycle integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=current_setting('dfc.test_user')::uuid; t pg_temp.dfc_z37_tournaments%rowtype; p pg_temp.dfc_z37_tournament_players%rowtype;
begin
 if uid is null then raise exception 'Inicia sesión' using errcode='42501'; end if;
 select * into t from pg_temp.dfc_z37_tournaments where id=p_tournament for update;
 if not found then raise exception 'Torneo no disponible'; end if;
 select * into p from pg_temp.dfc_z37_tournament_players where tournament_id=t.id and user_id=uid for update;
 if not found then raise exception 'No estás inscrito'; end if;
 if p_expected_cycle is distinct from p.signup_cycle then raise exception 'La inscripción cambió; recarga el torneo';end if;
 if p.signup_cancelled_at is not null then return jsonb_build_object('status','cancelled','signup_cycle',p.signup_cycle); end if;
 if t.state <> 'open' or t.entry_closed_at is not null or p.status<>'registered' or p.entry_confirmed_at is not null
 or t.registration_closes_at is null or clock_timestamp()>=least(t.registration_closes_at,t.starts_at) then
   raise exception 'Las inscripciones ya cerraron';
 end if;
 if exists(select 1 from pg_temp.tournament_bot_instances_candidate i where i.tournament_id=t.id and i.user_id=uid) then raise exception 'Solo Administración puede retirar un bot' using errcode='42501'; end if;
 perform pg_temp.refund_tournament_signup(t.id,uid,p.signup_currency,p.signup_amount);
 update pg_temp.dfc_z37_tournament_funds set
   fc_signup_gross=fc_signup_gross-case when p.signup_currency IN ('fc','both') then p.signup_amount else 0 end,
   diamond_signup_gross=diamond_signup_gross-case when p.signup_currency='diamonds' then p.signup_amount when p.signup_currency='both' then p.signup_both_diamonds else 0 end,
   updated_at=now()
 where tournament_id=t.id and fc_signup_gross>=case when p.signup_currency IN ('fc','both') then p.signup_amount else 0 end
 and diamond_signup_gross>=case when p.signup_currency='diamonds' then p.signup_amount when p.signup_currency='both' then p.signup_both_diamonds else 0 end;
 if not found then raise exception 'No se pudo conciliar el fondo de inscripción'; end if;
 update pg_temp.dfc_z37_tournament_players set signup_cancelled_at=clock_timestamp(),signup_voluntary_cancelled=true
 where tournament_id=t.id and user_id=uid;
 update pg_temp.tournament_terms_consent_candidate set decision='cancelled',decided_at=clock_timestamp()
 where tournament_id=t.id and user_id=uid and decision='pending';
 return jsonb_build_object('status','cancelled','signup_cycle',p.signup_cycle);
end $function$;
DO $$ declare u uuid:=gen_random_uuid(); t uuid; cur text; f numeric; d numeric; r jsonb; begin
perform set_config('dfc.test_user',u::text,true);
insert into pg_temp.rf_profiles values(u,1000,now());
insert into pg_temp.diamond_wallet values(u,1000);
foreach cur in array array['free','fc','diamonds','both'] loop
 t:=gen_random_uuid(); f:=case when cur in('fc','both') then 5 else 0 end;d:=case when cur in('diamonds','both') then 7 else 0 end;
 insert into pg_temp.dfc_z37_tournaments values(t,'Fixture',true,'open',now()+interval '1 day',now()+interval '1 day',null,1,cur,f,d,20,20);
 insert into pg_temp.dfc_z37_tournament_funds(tournament_id) values(t);
 r:=pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,0);if r->>'status'<>'registered' then raise exception 'initial %',cur;end if;
 r:=pg_temp.dfc_web_cancel_tournament_signup_v2(t,1);if r->>'status'<>'cancelled' then raise exception 'cancel %',cur;end if;
 perform pg_temp.dfc_web_cancel_tournament_signup_v2(t,1);
 begin perform pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,0);raise exception 'STALE_REG_ACCEPTED';exception when others then if sqlerrm='STALE_REG_ACCEPTED' then raise;end if;end;
 insert into pg_temp.dfc_z37_tournament_players(tournament_id,user_id) values(t,gen_random_uuid());
 begin perform pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,1);raise exception 'FULL_ACCEPTED';exception when others then if sqlerrm='FULL_ACCEPTED' then raise;end if;end;
 delete from pg_temp.dfc_z37_tournament_players where tournament_id=t and user_id<>u;
 insert into pg_temp.tournament_terms_revision_candidate values(t,'pending');
 begin perform pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,1);raise exception 'PENDING_ACCEPTED';exception when others then if sqlerrm='PENDING_ACCEPTED' then raise;end if;end;
 delete from pg_temp.tournament_terms_revision_candidate where tournament_id=t;
 r:=pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,1);if r->>'signup_cycle'<>'2' then raise exception 'cycle %',cur;end if;
 r:=pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,1);if r->>'status'<>'already_registered' then raise exception 'repeat %',cur;end if;
 begin perform pg_temp.dfc_web_cancel_tournament_signup_v2(t,1);raise exception 'STALE_CANCEL_ACCEPTED';exception when others then if sqlerrm='STALE_CANCEL_ACCEPTED' then raise;end if;end;
 if (select fc_signup_gross from pg_temp.dfc_z37_tournament_funds where tournament_id=t)<>f then raise exception 'FC gross %',cur;end if;
 perform pg_temp.dfc_web_cancel_tournament_signup_v2(t,2);
 perform pg_temp.dfc_web_cancel_tournament_signup_v2(t,2);
 if (select fc_signup_gross+diamond_signup_gross from pg_temp.dfc_z37_tournament_funds where tournament_id=t)<>0 then raise exception 'Gross mismatch %',cur;end if;
 if (select count(*) from pg_temp.dfc_z31_gift_cards where refund_tournament_id=t)<>(case when f>0 then 2 else 0 end) then raise exception 'Refund count %',cur;end if;
 if (select count(*) from pg_temp.rf_wallet_ledger where reference like '%'||t::text||'%')<>(case when f>0 then 2 else 0 end) then raise exception 'Debit count %',cur;end if;
 update pg_temp.dfc_z37_tournaments set registration_closes_at=now()-interval '1 second' where id=t;
 begin perform pg_temp.dfc_web_register_tournament_signup_v2(t,cur,f,d,2);raise exception 'CLOSED_ACCEPTED';exception when others then if sqlerrm='CLOSED_ACCEPTED' then raise;end if;end;
end loop;
if (select balance from pg_temp.diamond_wallet where user_id=u)<>1000 then raise exception 'Diamond mismatch';end if;
if (select balance from pg_temp.rf_profiles where id=u)<>980 then raise exception 'FC mismatch';end if;
END $$;
ROLLBACK;