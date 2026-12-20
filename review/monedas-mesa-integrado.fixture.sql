-- Disposable sandbox only, after standalone pass and pot fixtures.
-- No production engines, signed-in sessions or real currencies.
create schema pair_fixture;
revoke all on schema pair_fixture from public;
set search_path=pair_fixture,pg_temp;
create table gate(enabled boolean not null);
insert into gate values(false);
create table exact_table(table_id bigint primary key,h bigint unique not null,status text not null);
create table main(actor int primary key,fc bigint not null check(fc>=0),dia bigint not null check(dia>=0));
create table tickets(table_id bigint references exact_table,actor int references main,fc bigint not null,dia bigint not null,primary key(table_id,actor));
create table refund(h bigint,actor int references main,fc bigint not null,dia bigint not null,primary key(h,actor));

create function pair_fixture.admit(p_table bigint,p_actor int,p_fc bigint,p_dia bigint)
returns void language plpgsql set search_path=pair_fixture,pg_temp as $$
declare t exact_table; prior tickets;
begin
 if not(select enabled from gate) then raise exception 'PAIR_DISABLED';end if;
 select * into strict t from exact_table where table_id=p_table for update;
 select * into prior from tickets where table_id=p_table and actor=p_actor;
 if found then
  if (prior.fc,prior.dia) is distinct from (p_fc,p_dia) then raise exception 'JOIN_CONFLICT'; end if;
  return;
 end if;
 if t.status<>'waiting' or (select count(*) from tickets where table_id=p_table)>=2 then raise exception 'TABLE_CLOSED'; end if;
 if p_fc is null or p_dia is null or p_fc<4 or p_dia<6 then raise exception 'INVALID_DEPOSIT';end if;
 update main set fc=fc-p_fc,dia=dia-p_dia where actor=p_actor and fc>=p_fc and dia>=p_dia;
 if not found then raise exception 'INSUFFICIENT_DEPOSIT';end if;
 insert into tickets values(p_table,p_actor,p_fc,p_dia);
 -- This two-player fixture has fixed ante: 3 FC milliunits, 5 diamond milliunits.
 insert into pass_fixture.money values(t.h,p_actor,p_fc-3,p_dia-5,'seat');
 update pass_fixture.pot set fc=fc+3,dia=dia+5 where h=t.h;
end $$;
revoke all on all functions in schema pair_fixture from public;
revoke all on all tables in schema pair_fixture from public;

insert into exact_table values(9101,91,'waiting'),(9201,92,'waiting');
insert into main values(101,300,500),(102,300,500),(103,300,6);
insert into pass_fixture.hand values(91,'playing',2,4,901,102,101),(92,'playing',2,4,902,103,103);
insert into pass_fixture.pot values(91,0,0),(92,0,0);
insert into pot_fixture.balance values(101,0,0),(102,0,0);
do $$begin
 begin perform pair_fixture.admit(9101,101,30,50);raise exception 'expected disabled';
 exception when raise_exception then if sqlerrm<>'PAIR_DISABLED' then raise;end if;end;
end$$;
update gate set enabled=true;
do $$begin
 begin perform pair_fixture.admit(9201,103,30,50);raise exception 'expected insufficient';
 exception when raise_exception then if sqlerrm<>'INSUFFICIENT_DEPOSIT' then raise;end if;end;
 if (select fc from main where actor=103)<>300 or exists(select from tickets where actor=103) then raise exception 'partial admission';end if;
end$$;

create function pair_fixture.finish(p_table bigint)
returns void language plpgsql set search_path=pair_fixture,pg_temp as $$
declare t exact_table; a pass_fixture.pot%rowtype; b pass_fixture.money%rowtype;
begin
 if not(select enabled from gate) then raise exception 'PAIR_DISABLED';end if;
 select * into strict t from exact_table where table_id=p_table for update;
 if t.status='settled' then return;end if;
 if (select count(*) from tickets where table_id=p_table)<>2 then raise exception 'EXPECTED_TWO';end if;
 perform 1 from pass_fixture.hand where id=t.h and status='playing' for update;
 if not found then raise exception 'HAND_NOT_PLAYING';end if;
 perform pass_fixture.apply_pass(t.h::integer,901::bigint,102);
 select * into strict a from pass_fixture.pot where h=t.h for update;
 -- Synthetic winner 101; room stores two reserves and the per-unit commissions.
 insert into pot_fixture.room(h,winner,fc,dia,fee_fc,fee_dia) values(t.h,101,a.fc,a.dia,1,2);
 perform pot_fixture.pay(t.h);
 -- Import the awarded player credit to the synthetic principal, leaving
 -- commission in the house and clearing the test prize-routing balance.
 update main m set fc=m.fc+e.fc,dia=m.dia+e.dia from pot_fixture.event e
 where e.h=t.h and e.role='winner' and m.actor=e.actor;
 update pot_fixture.balance z set fc=z.fc-e.fc,dia=z.dia-e.dia from pot_fixture.event e
 where e.h=t.h and e.role='winner' and z.actor=e.actor;
 update pass_fixture.pot set fc=0,dia=0 where h=t.h;
 for b in select * from pass_fixture.money where h=t.h order by actor for update loop
   insert into refund values(t.h,b.actor,b.fc,b.dia);
   update main set fc=fc+b.fc,dia=dia+b.dia where actor=b.actor;
   update pass_fixture.money set fc=0,dia=0,state='released' where h=b.h and actor=b.actor;
 end loop;
 update pass_fixture.hand set status='settled' where id=t.h;
 update exact_table set status='settled' where table_id=p_table;
end $$;
revoke all on function pair_fixture.finish(bigint) from public;
