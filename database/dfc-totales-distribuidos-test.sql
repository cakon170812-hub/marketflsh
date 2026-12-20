\set ON_ERROR_STOP on
-- Disposable fixture, never run against production.
CREATE SCHEMA dfc_private;
CREATE SCHEMA auth;
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('test.uid', true),'')::uuid
$$;
CREATE FUNCTION public.rf_is_leader(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT CASE $1 WHEN '00000000-0000-0000-0000-000000000001'::uuid THEN true
 WHEN '00000000-0000-0000-0000-000000000002'::uuid THEN false ELSE null END
$$;
CREATE FUNCTION test_id(i int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
 SELECT ('00000000-0000-0000-0000-'||lpad(i::text,12,'0'))::uuid
$$;
CREATE FUNCTION test_day() RETURNS date LANGUAGE sql STABLE AS $$
 SELECT (now() AT TIME ZONE 'America/Santo_Domingo')::date
$$;
CREATE FUNCTION test_check(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %',label; END IF; END $$;
CREATE TABLE public.rf_profiles(id uuid PRIMARY KEY,created_at timestamptz NOT NULL,balance numeric NOT NULL);
CREATE TABLE public.rf_domino_bot_claims_v17(user_id uuid PRIMARY KEY);
CREATE TABLE public.rf_domino_bot_instances_v18(user_id uuid PRIMARY KEY);
CREATE TABLE public.dfc_diamond_wallet_z9(user_id uuid PRIMARY KEY,balance numeric);
CREATE TABLE public.dfc_z31_gift_cards(id int PRIMARY KEY,recipient_id uuid,amount numeric,redeemed_at timestamptz,refund_at timestamptz,expires_at timestamptz,expired_at timestamptz,expired_acknowledged_at timestamptz);
CREATE TABLE public.dfc_z37_points_diamond_cards(id int PRIMARY KEY,user_id uuid,amount numeric,claimed_at timestamptz);
CREATE TABLE dfc_private.cup_exchanges(id int PRIMARY KEY,user_id uuid,diamonds numeric,claimed_at timestamptz);
CREATE TABLE dfc_private.z40_wallet_config(id int PRIMARY KEY,cutoff date);
CREATE TABLE public.dfc_diamond_cards_z9(user_id uuid,claim_day date,PRIMARY KEY(user_id,claim_day));
CREATE TABLE dfc_private.z40_daily_diamond(user_id uuid,day date,PRIMARY KEY(user_id,day));
CREATE TABLE public.rf_domino_seats(id uuid PRIMARY KEY,user_id uuid,table_id bigint, table_balance numeric);
CREATE TABLE public.dfc_z39_tournament_tables(engine_table_id bigint PRIMARY KEY);
CREATE TABLE public.dfc_z16_table_diamond_wallet(seat_id uuid PRIMARY KEY,user_id uuid,table_id bigint,balance numeric);
INSERT INTO public.rf_profiles VALUES
 (test_id(1),(test_day()+1)::timestamp AT TIME ZONE 'America/Santo_Domingo',0),
 (test_id(2),(test_day()-4)::timestamp AT TIME ZONE 'America/Santo_Domingo',100),
 (test_id(3),(test_day()-2)::timestamp AT TIME ZONE 'America/Santo_Domingo',20),
 (test_id(4),now(),1000),(test_id(5),now(),1000);
INSERT INTO public.rf_domino_bot_claims_v17 VALUES (test_id(4));
INSERT INTO public.rf_domino_bot_instances_v18 VALUES (test_id(5));
INSERT INTO public.dfc_diamond_wallet_z9 VALUES (test_id(2),40),(test_id(3),10),(test_id(4),1000),(test_id(5),1000),(test_id(6),1000);
INSERT INTO public.dfc_z31_gift_cards VALUES
 (1,test_id(2),11,NULL,NULL,now()+interval '1 day',NULL,NULL),
 (2,test_id(3),4,NULL,NULL,NULL,NULL,NULL),
 (3,test_id(2),1000,now(),NULL,NULL,NULL,NULL),
 (4,test_id(2),1000,NULL,now(),NULL,NULL,NULL),
 (5,test_id(2),1000,NULL,NULL,now()-interval '1 minute',NULL,NULL),
 (6,test_id(2),1000,NULL,NULL,NULL,now(),NULL),
 (7,test_id(2),1000,NULL,NULL,NULL,NULL,now()),
 (8,test_id(4),1000,NULL,NULL,NULL,NULL,NULL),
 (9,test_id(5),1000,NULL,NULL,NULL,NULL,NULL),
 (10,test_id(6),1000,NULL,NULL,NULL,NULL,NULL);
INSERT INTO public.dfc_z37_points_diamond_cards VALUES (1,test_id(2),2,NULL),(2,test_id(2),1000,now()),(3,test_id(4),1000,NULL),(4,test_id(6),1000,NULL);
INSERT INTO dfc_private.cup_exchanges VALUES (1,test_id(2),5,NULL),(2,test_id(2),1000,now()),(3,test_id(5),1000,NULL),(4,test_id(6),1000,NULL);
INSERT INTO dfc_private.z40_wallet_config VALUES (1,test_day()-2);
INSERT INTO public.dfc_diamond_cards_z9 VALUES (test_id(2),test_day()-4),(test_id(2),test_day()-2);
INSERT INTO dfc_private.z40_daily_diamond VALUES
 (test_id(2),test_day()-3), -- legacy overlap: must count only once
 (test_id(2),test_day()-2), -- claimed modern row
 (test_id(2),test_day()-1),
 (test_id(3),test_day()),(test_id(3),test_day()+1),
 (test_id(4),test_day()),(test_id(6),test_day());
INSERT INTO public.dfc_z39_tournament_tables VALUES (900);
INSERT INTO public.rf_domino_seats VALUES (test_id(20),test_id(2),100,12),(test_id(30),test_id(3),900,60),(test_id(40),test_id(4),100,80);
INSERT INTO public.dfc_z16_table_diamond_wallet VALUES
 (test_id(20),test_id(2),100,9),(test_id(30),test_id(3),900,60),(test_id(40),test_id(4),100,80),(test_id(50),test_id(2),100,90);
\ir dfc-totales-distribuidos.sql
SELECT test_check(NOT has_function_privilege('anon','public.dfc_admin_distributed_totals()','EXECUTE'),'anonymous grant missing');
SELECT test_check(has_function_privilege('authenticated','public.dfc_admin_distributed_totals()','EXECUTE'),'authenticated grant present');
SET ROLE authenticated;
SELECT set_config('test.uid',test_id(2)::text,false);
DO $$BEGIN
 BEGIN PERFORM public.dfc_admin_distributed_totals(); RAISE EXCEPTION 'ordinary user must be denied';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END$$;
SELECT set_config('test.uid',test_id(3)::text,false);
DO $$BEGIN
 BEGIN PERFORM public.dfc_admin_distributed_totals(); RAISE EXCEPTION 'null role must be denied';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END$$;
SELECT set_config('test.uid',test_id(1)::text,false);
WITH t AS (SELECT public.dfc_admin_distributed_totals() j)
SELECT test_check((j->>'profile_count')::int=3 AND (j#>>'{flashcoin,wallet}')::numeric=120
 AND (j#>>'{flashcoin,claimable}')::numeric=15 AND (j#>>'{flashcoin,in_tables}')::numeric=12
 AND (j#>>'{flashcoin,total_with_tables}')::numeric=147,'FC wallet, claimability, valid regular seats')
FROM t;
WITH t AS (SELECT public.dfc_admin_distributed_totals() j)
SELECT test_check((j#>>'{diamonds,wallet}')::numeric=50 AND (j#>>'{diamonds,claimable}')::numeric=37
 AND (j#>>'{diamonds,daily_claimable}')::numeric=30 AND (j#>>'{diamonds,daily_legacy_claimable}')::numeric=10
 AND (j#>>'{diamonds,cup_claimable}')::numeric=5 AND (j#>>'{diamonds,prize_claimable}')::numeric=2
 AND (j#>>'{diamonds,in_tables}')::numeric=9 AND (j#>>'{diamonds,total_with_tables}')::numeric=96,'all canonical diamond sources, no overlaps')
FROM t;
RESET ROLE;
-- Simulate atomic existing claim routines; no financial function is called.
BEGIN;
UPDATE public.dfc_z31_gift_cards SET redeemed_at=now() WHERE id=1;
UPDATE public.rf_profiles SET balance=balance+11 WHERE id=test_id(2);
INSERT INTO public.dfc_diamond_cards_z9 VALUES (test_id(2),test_day()-1);
UPDATE public.dfc_z37_points_diamond_cards SET claimed_at=now() WHERE id=1;
UPDATE dfc_private.cup_exchanges SET claimed_at=now() WHERE id=1;
UPDATE public.dfc_diamond_wallet_z9 SET balance=balance+17 WHERE user_id=test_id(2);
COMMIT;
SET ROLE authenticated;
WITH t AS (SELECT public.dfc_admin_distributed_totals() j)
SELECT test_check((j#>>'{flashcoin,wallet}')::numeric=131 AND (j#>>'{flashcoin,claimable}')::numeric=4
 AND (j#>>'{flashcoin,total_with_tables}')::numeric=147 AND (j#>>'{diamonds,wallet}')::numeric=67
 AND (j#>>'{diamonds,claimable}')::numeric=20 AND (j#>>'{diamonds,total_with_tables}')::numeric=96,
 'claim moves amounts from pending to wallet, does not change per-currency total') FROM t;
RESET ROLE;
BEGIN;
UPDATE public.rf_profiles SET balance=balance+12 WHERE id=test_id(2);
UPDATE public.dfc_diamond_wallet_z9 SET balance=balance+9 WHERE user_id=test_id(2);
DELETE FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=test_id(20);
DELETE FROM public.rf_domino_seats WHERE id=test_id(20);
COMMIT;
WITH t AS (SELECT public.dfc_admin_distributed_totals() j)
SELECT test_check((j#>>'{flashcoin,in_tables}')::numeric=0 AND (j#>>'{flashcoin,total_with_tables}')::numeric=147
 AND (j#>>'{diamonds,in_tables}')::numeric=0 AND (j#>>'{diamonds,total_with_tables}')::numeric=96,
 'seat return moves custody to wallet, leaves total unchanged') FROM t;
SELECT 'PASS: monedas separadas, cofres válidos, permisos, cobro y salida sin duplicados' AS result;
