-- Fixture only. Do not deploy. Synthetic integer milli-diamonds.
-- Live z16_close immediately credits main + high_water before dropping seat wallet.
-- Live return_seat_v11 deletes seat after FC handling; keep those paths unchanged.
-- Adapter still needs coordinated live lock ordering and a custody/dedicated
-- close branch rather than crediting twice. This schema uses no live objects.
create schema custody_fixture;
revoke all on schema custody_fixture from public;
set search_path=custody_fixture,pg_temp;
create table flag(on_now bool not null);
insert into flag values(false);
create table hand(id bigint primary key, state text not null check(state in ('playing','settled','cancelled')));
create table wallet(actor int primary key, balance bigint not null check(balance>=0));
create table seat(id bigint primary key, actor int not null references wallet, generation int not null, balance bigint not null check(balance>=0), unique(id,generation,actor));
create table member(h bigint references hand, actor int references wallet, seat_id bigint not null, generation int not null,
 primary key(h,actor),unique(h,seat_id));
create table hold(h bigint,actor int,seat_id bigint not null,generation int not null,
  balance bigint not null check(balance>=0), frozen bigint not null check(frozen>=0),
  paid bigint, primary key(h,actor), foreign key(h,actor) references member(h,actor));
create table credit(h bigint,actor int, amount bigint not null check(amount>=0), action text not null,
  primary key(h,actor),foreign key(h,actor) references hold(h,actor));
create function custody_fixture.exit_or_finish(p_hand bigint,p_actor int default null,p_terminal text default null)
returns void language plpgsql set search_path=custody_fixture,pg_temp as $$
declare st text; m member; s seat; d hold;
begin
 if not (select on_now from flag) then raise exception 'CUSTODY_DISABLED'; end if;
 if (p_actor is null) = (p_terminal is null) then raise exception 'INVALID_OPERATION'; end if;
 if p_terminal is not null and p_terminal not in ('settled','cancelled') then raise exception 'INVALID_TERMINAL'; end if;
 -- All custody/terminal mutations take this hand row before members or balances.
 select state into strict st from hand where id=p_hand for update;
 if p_terminal is not null then
   if st <> 'playing' and st <> p_terminal then raise exception 'TERMINAL_CONFLICT'; end if;
   if p_terminal='cancelled' and exists(select 1 from hold where h=p_hand and paid is null and balance<>frozen) then
      raise exception 'CANCEL_REQUIRES_REVERSAL';
   end if;
   update hand set state=p_terminal where id=p_hand;
   st:=p_terminal;
 else
   select * into strict m from member where h=p_hand and actor=p_actor;
   if not exists(select 1 from hold where h=p_hand and actor=p_actor) then
     select * into strict s from seat where id=m.seat_id and generation=m.generation and actor=m.actor for update;
     insert into hold values(p_hand,p_actor,s.id,s.generation,s.balance,s.balance,null);
     delete from seat where id=s.id and generation=s.generation;
   end if;
 end if;
 if st='playing' then return; end if;
 -- Sorted wallet acquisition and first-write credit key, in the same transaction.
 for d in select * from hold where h=p_hand and paid is null and (p_actor is null or actor=p_actor) order by actor for update loop
   insert into credit values(d.h,d.actor,d.balance,st);
   update wallet set balance=balance+d.balance where actor=d.actor;
   update hold set paid=d.balance,balance=0 where h=d.h and actor=d.actor;
 end loop;
end $$;
revoke all on all functions in schema custody_fixture from public;
revoke all on all tables in schema custody_fixture from public;

insert into hand values (1,'playing'),(2,'playing'),(3,'playing'),(4,'playing'),(5,'playing');
insert into wallet values (1,10000),(2,10000),(3,10000),(4,10000),(5,10000);
insert into seat values (11,1,1,2000),(22,2,3,4000),(33,3,1,500),(44,4,2,900),(55,5,1,1700);
insert into member values (1,1,11,1),(2,2,22,3),(3,3,33,1),(4,4,44,2),(5,5,55,1);
do $$begin
 begin
  perform custody_fixture.exit_or_finish(1,1);
  raise exception 'expected refusal';
 exception when raise_exception then
  if sqlerrm<>'CUSTODY_DISABLED' then raise; end if;
 end;
end$$;
update flag set on_now=true;
do $$begin
 perform custody_fixture.exit_or_finish(1,1);
 perform custody_fixture.exit_or_finish(1,1);
 if (select balance from wallet where actor=1)<>10000 or exists(select from seat where id=11)
    or (select balance from hold where h=1 and actor=1)<>2000 then raise exception 'detach or pending'; end if;
 perform custody_fixture.exit_or_finish(1,null,'settled');
 perform custody_fixture.exit_or_finish(1,null,'settled');
 perform custody_fixture.exit_or_finish(1,1);
 if (select balance from wallet where actor=1)<>12000 or (select count(*) from credit where h=1)<>1 then raise exception 'replayed'; end if;
 begin
  perform custody_fixture.exit_or_finish(1,null,'cancelled'); raise exception 'expected conflict';
 exception when raise_exception then if sqlerrm<>'TERMINAL_CONFLICT' then raise; end if; end;
 perform custody_fixture.exit_or_finish(2,null,'cancelled');
 perform custody_fixture.exit_or_finish(2,2);
 if (select balance from wallet where actor=2)<>14000 or (select action from credit where h=2)<>'cancelled' then raise exception 'finish before exit'; end if;
 -- An exception after custody + main credit must roll back every row.
 begin
   perform custody_fixture.exit_or_finish(3,3);
   perform custody_fixture.exit_or_finish(3,null,'settled');
   raise sqlstate 'P4455';
 exception when sqlstate 'P4455' then null; end;
 if (select balance from wallet where actor=3)<>10000 or (select state from hand where id=3)<>'playing'
    or exists(select from hold where h=3) or exists(select from credit where h=3) or not exists(select from seat where id=33) then
    raise exception 'rollback escaped';
 end if;
 perform custody_fixture.exit_or_finish(3,3);
 perform custody_fixture.exit_or_finish(3,null,'cancelled');
 perform custody_fixture.exit_or_finish(3,null,'cancelled');
 if (select balance from wallet where actor=3)<>10500 then raise exception 'retry after rollback'; end if;
 update seat set generation=3 where id=44;
 begin
   perform custody_fixture.exit_or_finish(4,4); raise exception 'expected stale seat';
 exception when no_data_found then null; end;
 if not exists(select from seat where id=44 and generation=3) then raise exception 'replacement seat touched'; end if;
end$$;
-- Hand 5 is reserved for the two-session contention test.
