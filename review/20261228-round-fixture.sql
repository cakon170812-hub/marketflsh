-- Isolated synthetic database. Never run this file in production.
\set ON_ERROR_STOP on
CREATE SCHEMA dfc_private;
CREATE TABLE public.dfc_z39_tournament_tables(id bigint primary key,engine_table_id bigint,tournament_id uuid,last_balance_hand_id bigint);
CREATE TABLE public.dfc_z37_tournaments(id uuid primary key,state text,diamond_minimum bigint,rebuy_max int,rebuy_diamonds bigint,hand_fee_start bigint,hand_fee_cap bigint,hand_fee_step bigint,hand_fee_every bigint);
CREATE TABLE dfc_private.tournament_finals(tournament_id uuid);
CREATE TABLE public.rf_domino_hands(id bigint primary key,table_id bigint,status text,settled_at timestamptz);
CREATE TABLE public.dfc_z37_tournament_players(tournament_id uuid,user_id uuid,diamonds_remaining bigint,status text,rebuys_used int,rebuy_deadline timestamptz,seat_table_id bigint,signup_cancelled_at timestamptz,registered_at timestamptz,entry_confirmed_at timestamptz,elimination_order bigint,eliminated_at timestamptz,primary key(tournament_id,user_id));
CREATE TABLE public.rf_domino_hand_players(hand_id bigint,user_id uuid,seat_no int);
CREATE TABLE public.rf_domino_seats(id bigint primary key,table_id bigint,user_id uuid,state text);
CREATE TABLE dfc_private.tournament_bot_instances_candidate(tournament_id uuid,user_id uuid,withdrawn_at timestamptz,rebuy_enabled bool,rebuy_limit int);
CREATE TABLE public.dfc_z37_financial_events(tournament_id uuid,user_id uuid,external_request_id uuid unique,event_type text,metadata jsonb);
CREATE TABLE public.dfc_z37_tournament_funds(tournament_id uuid,diamond_elimination_reserve bigint,updated_at timestamptz);
CREATE TABLE public.rf_domino_events(table_id bigint);
CREATE TABLE dfc_private.tournament_round_visual_transition(table_id bigint,hand_id bigint,visible_until timestamptz,primary key(table_id,hand_id));
CREATE FUNCTION dfc_private.domino_result_waiting_candidate(bigint,timestamptz) RETURNS bool LANGUAGE sql AS 'SELECT false';
CREATE FUNCTION dfc_private.tournament_effective_minimum_candidate(bigint,bigint) RETURNS bigint LANGUAGE sql AS 'SELECT $2';
CREATE FUNCTION dfc_private.tournament_next_hand_fee(bigint) RETURNS bigint LANGUAGE sql AS 'SELECT 15::bigint';
CREATE FUNCTION dfc_private.tournament_balance_too_low(bigint,bigint) RETURNS bool LANGUAGE sql AS 'SELECT $1 < $2';
CREATE FUNCTION dfc_private.tournament_bot_rebuy_candidate(uuid,uuid,bigint) RETURNS bool LANGUAGE sql AS 'SELECT false';
CREATE FUNCTION dfc_private.tournament_merge_pending(bigint) RETURNS bool LANGUAGE sql AS 'SELECT false';
CREATE FUNCTION public.rf_domino_return_seat_v11(bigint,text) RETURNS void LANGUAGE sql AS 'DELETE FROM public.rf_domino_seats WHERE id=$1';
\i /tmp/dfc-finish-round.sql
INSERT INTO public.dfc_z37_tournaments VALUES('00000000-0000-0000-0000-000000000001','running',10,1,50,10,100,5,2);
INSERT INTO public.dfc_z39_tournament_tables VALUES(1,11,'00000000-0000-0000-0000-000000000001',null);
INSERT INTO public.dfc_z37_tournament_funds VALUES('00000000-0000-0000-0000-000000000001',0,now());
INSERT INTO public.rf_domino_hands VALUES(101,11,'settled',now());
INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,diamonds_remaining,status,rebuys_used,seat_table_id,registered_at,entry_confirmed_at)
SELECT '00000000-0000-0000-0000-000000000001', ('00000000-0000-0000-0000-00000000000'||i)::uuid, case when i=2 then 5 else 50 end,'playing',0,1,now(),now() FROM generate_series(2,4) i;
INSERT INTO public.rf_domino_seats SELECT i,11,('00000000-0000-0000-0000-00000000000'||i)::uuid,'active' FROM generate_series(2,4) i;
INSERT INTO public.rf_domino_hand_players SELECT 101,user_id,id::int FROM public.rf_domino_seats;
DO $test$ BEGIN
 IF NOT dfc_private.finish_tournament_table_round(11) THEN RAISE EXCEPTION 'Must wait for rebuy'; END IF;
 IF (SELECT status FROM public.dfc_z37_tournament_players WHERE diamonds_remaining=5)<>'rebuy_window' THEN RAISE EXCEPTION 'Rebuy not opened'; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z37_financial_events) THEN RAISE EXCEPTION 'Premature elimination'; END IF;
 IF NOT dfc_private.finish_tournament_table_round(11) THEN RAISE EXCEPTION 'Must continue waiting'; END IF;
 UPDATE public.dfc_z37_tournament_players SET rebuy_deadline=clock_timestamp()-interval '1 second' WHERE diamonds_remaining=5;
 IF NOT dfc_private.finish_tournament_table_round(11) THEN RAISE EXCEPTION 'Must show ranking'; END IF;
 IF (SELECT status FROM public.dfc_z37_tournament_players WHERE diamonds_remaining=5)<>'eliminated' THEN RAISE EXCEPTION 'Player not eliminated'; END IF;
 IF (SELECT count(*) FROM public.rf_domino_seats)<>2 OR (SELECT count(*) FROM public.dfc_z37_financial_events)<>1 OR (SELECT diamond_elimination_reserve FROM public.dfc_z37_tournament_funds)<>5 THEN RAISE EXCEPTION 'Seat or financial reserve incorrect'; END IF;
 IF NOT EXISTS(SELECT 1 FROM dfc_private.tournament_round_visual_transition WHERE visible_until>clock_timestamp()+interval '3 seconds' AND visible_until<=clock_timestamp()+interval '4 seconds') THEN RAISE EXCEPTION 'Ranking duration wrong'; END IF;
 IF NOT dfc_private.finish_tournament_table_round(11) THEN RAISE EXCEPTION 'Ranking ended prematurely'; END IF;
 UPDATE dfc_private.tournament_round_visual_transition SET visible_until=clock_timestamp()-interval '1 second';
 IF dfc_private.finish_tournament_table_round(11) THEN RAISE EXCEPTION 'Next hand blocked after countdown'; END IF;
 IF (SELECT count(*) FROM public.dfc_z37_financial_events)<>1 OR (SELECT diamond_elimination_reserve FROM public.dfc_z37_tournament_funds)<>5 THEN RAISE EXCEPTION 'Duplicated side effect'; END IF;
 RAISE NOTICE 'PASS: espera, vencimiento, eliminación, asiento, reserva, ranking cuatro segundos, reintento idempotente y siguiente mano';
END $test$;
