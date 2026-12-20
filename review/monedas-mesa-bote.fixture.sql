-- Isolated PostgreSQL fixture, no game or production hooks. Integer milliunits.
create schema pot_fixture;
revoke all on schema pot_fixture from public;
set search_path=pot_fixture,pg_temp;
create table enabled(on_now bool not null);
insert into enabled values(false);
create table room(h bigint primary key, winner int not null, partner int,
 fc bigint not null check(fc>=0),dia bigint not null check(dia>=0),
 fee_fc bigint not null check(fee_fc between 0 and fc),fee_dia bigint not null check(fee_dia between 0 and dia),
 closed boolean not null default false, check(winner>0),check(partner>0 and partner<>winner));
create table balance(actor int primary key,fc bigint not null,dia bigint not null);
create table event(h bigint references room,role text,actor int references balance,fc bigint not null,dia bigint not null,primary key(h,role));
create function pot_fixture.pay(p_h bigint) returns void language plpgsql set search_path=pot_fixture,pg_temp as $$
declare v room; net_fc bigint; net_dia bigint; part_fc bigint:=0; part_dia bigint:=0;
begin
 if not(select on_now from enabled) then raise exception 'PAYOUT_DISABLED';end if;
 select * into strict v from room where h=p_h for update;
 if v.closed then return;end if;
 net_fc:=v.fc-v.fee_fc; net_dia:=v.dia-v.fee_dia;
 if v.partner is not null then part_fc:=net_fc/2; part_dia:=net_dia/2; end if;
 perform 1 from balance where actor in (0,v.winner,v.partner) order by actor for update;
 -- Actor 0 is the fixture house. Winner is an authoritative preloaded result.
 insert into event values(p_h,'winner',v.winner,net_fc-part_fc,net_dia-part_dia),
 (p_h,'house',0,v.fee_fc,v.fee_dia);
 if v.partner is not null then insert into event values(p_h,'partner',v.partner,part_fc,part_dia);end if;
 update balance b set fc=b.fc+e.fc,dia=b.dia+e.dia from event e where e.h=p_h and e.actor=b.actor;
 update room set fc=0,dia=0,fee_fc=0,fee_dia=0,closed=true where h=p_h;
end $$;
revoke all on all functions in schema pot_fixture from public;
revoke all on all tables in schema pot_fixture from public;
insert into balance values(0,0,0),(1,0,0),(2,0,0);
insert into room values(1,1,2,9,10,4,3,false),(2,1,null,0,7,0,2,false),(3,1,99,12,19,4,2,false);
do $$begin
 begin perform pot_fixture.pay(1); raise exception 'expected disabled payout';
 exception when raise_exception then if sqlerrm<>'PAYOUT_DISABLED' then raise;end if;end;
end$$;
update enabled set on_now=true;
do $$begin
 perform pot_fixture.pay(1);
 perform pot_fixture.pay(1);
 if (select fc from balance where actor=1)<>3 or (select dia from balance where actor=1)<>4
 or (select fc from balance where actor=2)<>2 or (select dia from balance where actor=2)<>3
 or (select fc from balance where actor=0)<>4 or (select dia from balance where actor=0)<>3
 or (select count(*) from event where h=1)<>3 or (select fc+dia from room where h=1)<>0 then
   raise exception 'paired dust, commission or replay incorrect';
 end if;
 perform pot_fixture.pay(2);
 if (select dia from balance where actor=1)<>9 or (select dia from balance where actor=0)<>5 then raise exception 'solo payout'; end if;
 begin perform pot_fixture.pay(3); raise exception 'expected failed recipient';
 exception when foreign_key_violation then null;end;
 if exists(select from event where h=3) or (select fc+dia from room where h=3)<>31
 or (select closed from room where h=3) or (select fc from balance where actor=1)<>3 then
   raise exception 'failed payout changed funds or state';
 end if;
end$$;
update enabled set on_now=false;
