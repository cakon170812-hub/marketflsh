-- Disposable PostgreSQL only. No live schemas, functions, triggers or operations.
create schema pass_fixture;
revoke all on schema pass_fixture from public;
set search_path=pass_fixture,pg_temp;
create table gate(enabled boolean not null);
insert into gate values(false);
create table hand(id int primary key, status text not null check (status in ('playing','settled','cancelled')),
 fc_fee bigint not null check(fc_fee>=0),dia_fee bigint not null check(dia_fee>=0),
 round_move bigint not null, turn_actor int not null,last_actor int);
create table money(h int references hand, actor int, fc bigint not null check(fc>=0),
 dia bigint not null check(dia>=0), state text not null check(state in ('seat','retained','released')), primary key(h,actor));
create table pot(h int primary key references hand, fc bigint not null,dia bigint not null);
create table journal(h int references hand, move bigint, actor int not null,recipient int,fc bigint not null,dia bigint not null,primary key(h,move));
create function pass_fixture.immutable_terms() returns trigger language plpgsql as $$
begin
 if (old.fc_fee,old.dia_fee) is distinct from (new.fc_fee,new.dia_fee) then raise exception 'TERMS_FROZEN'; end if;
 return new;
end $$;
create trigger immutable_terms before update on hand for each row execute function pass_fixture.immutable_terms();
-- Trusted simulated engine entry point: amounts, turn and recipient never supplied separately.
-- Caller must prove the move is legal before this primitive (not a game engine).
create function pass_fixture.apply_pass(p_h int,p_move bigint,p_actor int)
returns journal language plpgsql set search_path=pass_fixture,pg_temp as $$
declare g hand; old_event journal; src pass_fixture.money%rowtype; dst pass_fixture.money%rowtype; f bigint:=0; d bigint:=0; receiver int;
begin
 if not (select enabled from gate) then raise exception 'PASS_DISABLED'; end if;
 if p_move is null or p_actor is null then raise exception 'PASS_INVALID'; end if;
 select * into strict g from hand where id=p_h for update;
 select * into old_event from journal where h=p_h and move=p_move;
 if found then
   if old_event.actor<>p_actor then raise exception 'PASS_REFERENCE_CONFLICT'; end if;
   return old_event;
 end if;
 if g.status<>'playing' or g.round_move<>p_move or g.turn_actor<>p_actor then raise exception 'PASS_STALE'; end if;
 receiver:=g.last_actor;
 if receiver is not null and receiver<>p_actor and (g.fc_fee>0 or g.dia_fee>0) then
   -- A trusted exit/settlement must lock the same hand first. Only held
   -- in-hand funds (seated or retained) may be debited or credited.
   perform 1 from money where h=p_h and actor in (p_actor,receiver) order by actor for update;
   select * into src from money where h=p_h and actor=p_actor;
   select * into dst from money where h=p_h and actor=receiver;
   if src.actor is null or dst.actor is null or src.state='released' or dst.state='released' then
     raise exception 'PASS_CUSTODY_UNAVAILABLE';
   end if;
   if src.fc<g.fc_fee or src.dia<g.dia_fee then raise exception 'PASS_INSUFFICIENT'; end if;
   f:=g.fc_fee; d:=g.dia_fee;
   update money set fc=fc-f,dia=dia-d where h=p_h and actor=p_actor;
   update money set fc=fc+f,dia=dia+d where h=p_h and actor=receiver;
 else
   receiver:=null;
 end if;
 insert into journal values(p_h,p_move,p_actor,receiver,f,d) returning * into old_event;
 return old_event;
end $$;
revoke all on all functions in schema pass_fixture from public;
revoke all on all tables in schema pass_fixture from public;

insert into hand values
 (1,'playing',500,2000,201,10,13),(2,'playing',500,2000,202,10,13),
 (3,'playing',500,2000,203,10,10),(4,'playing',500,2000,204,10,13),
 (5,'playing',0,2000,205,10,13),(6,'playing',500,0,206,10,13),
 (7,'playing',500,2000,207,10,13),(8,'playing',500,2000,208,10,13),
 (9,'playing',0,0,209,10,null);
insert into money select id,10,2000,3000,'seat' from hand;
insert into money select id,11,0,0,'seat' from hand;
insert into money select id,13,100,100,'retained' from hand;
insert into pot select id,9900,10000 from hand;
do $$begin
 begin perform pass_fixture.apply_pass(1,201,10); raise exception 'expected disabled';
 exception when raise_exception then if sqlerrm<>'PASS_DISABLED' then raise; end if; end;
end$$;
update gate set enabled=true;
update money set dia=1999 where h=2 and actor=10;
update money set state='released' where h=4 and actor=13;
-- Fail the destination posting after the source account has been debited.
create function pass_fixture.fixture_reject_destination() returns trigger language plpgsql as $fixture$
begin
 if new.h=7 and new.actor=13 then raise sqlstate 'P4455'; end if;
 return new;
end $fixture$;
create trigger fixture_fault before update on money for each row execute function pass_fixture.fixture_reject_destination();
do $$
declare j journal;
begin
 select * into j from pass_fixture.apply_pass(1,201,10);
 if (j.recipient,j.fc,j.dia) is distinct from (13,500::bigint,2000::bigint) then raise exception 'wrong recipient or amount'; end if;
 perform pass_fixture.apply_pass(1,201,10);
 if (select sum(fc) from money where h=1)<>2100 or (select sum(dia) from money where h=1)<>3100
 or (select dia from money where h=1 and actor=13)<>2100 or (select dia from money where h=1 and actor=11)<>0
 or (select dia from pot where h=1)<>10000 or (select count(*) from journal where h=1)<>1 then
   raise exception 'conservation, recipient, pot or replay';
 end if;
 begin perform pass_fixture.apply_pass(1,201,11); raise exception 'expected actor mismatch';
 exception when raise_exception then if sqlerrm<>'PASS_REFERENCE_CONFLICT' then raise; end if; end;
 begin perform pass_fixture.apply_pass(2,202,10); raise exception 'expected insufficient';
 exception when raise_exception then if sqlerrm<>'PASS_INSUFFICIENT' then raise; end if; end;
 if (select fc from money where h=2 and actor=10)<>2000 or exists(select from journal where h=2) then raise exception 'partial debit'; end if;
 select * into j from pass_fixture.apply_pass(3,203,10);
 if j.recipient is not null or j.fc<>0 or j.dia<>0 then raise exception 'self charge';end if;
 begin perform pass_fixture.apply_pass(4,204,10); raise exception 'expected withdrawal block';
 exception when raise_exception then if sqlerrm<>'PASS_CUSTODY_UNAVAILABLE' then raise; end if; end;
 select * into j from pass_fixture.apply_pass(5,205,10);
 if j.fc<>0 or j.dia<>2000 then raise exception 'diamond-only'; end if;
 select * into j from pass_fixture.apply_pass(6,206,10);
 if j.fc<>500 or j.dia<>0 then raise exception 'FC-only'; end if;
 begin update hand set dia_fee=100 where id=7; raise exception 'expected frozen';
 exception when raise_exception then if sqlerrm<>'TERMS_FROZEN' then raise; end if; end;
 begin perform pass_fixture.apply_pass(7,207,10); raise exception 'expected injected destination fault';
 exception when sqlstate 'P4455' then null; end;
 if exists(select from journal where h=7) or (select fc from money where h=7 and actor=10)<>2000
 or (select dia from money where h=7 and actor=13)<>100 then raise exception 'rollback escaped'; end if;
 update hand set status='settled' where id=7;
 begin perform pass_fixture.apply_pass(7,207,10); raise exception 'expected terminal block';
 exception when raise_exception then if sqlerrm<>'PASS_STALE' then raise; end if; end;
 select * into j from pass_fixture.apply_pass(9,209,10);
 if j.recipient is not null or j.fc<>0 or j.dia<>0 then raise exception 'free'; end if;
end$$;
-- Hand 8 reserved for competing live PostgreSQL fixture sessions.
