\set ON_ERROR_STOP on
BEGIN;
-- Entry-refund and seat-return collaborators are stubs; bot accounting is real candidate SQL.
CREATE FUNCTION dfc_private.refund_tournament_absent_entries(uuid) RETURNS text LANGUAGE sql AS $$SELECT 'refunded'::text$$;
CREATE FUNCTION public.rf_domino_return_seat_v11(s uuid,why text) RETURNS void LANGUAGE sql AS $$DELETE FROM public.rf_domino_seats WHERE id=s$$;
CREATE TEMP TABLE played(id bigint,uid uuid,choice int);
CREATE FUNCTION dfc_private.domino_bot_choose_turn(h bigint,uid uuid,tiles jsonb,l integer,r integer,difficulty integer) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN IF tiles<>'[[6,6]]'::jsonb OR difficulty<>80 THEN RAISE EXCEPTION 'Bot did not receive own tiles/difficulty';END IF;RETURN '[0,"left"]'::jsonb;END $$;
CREATE FUNCTION public.rf_domino_play_internal_v11(h bigint,uid uuid,choice integer,side text,automatic boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF NOT automatic THEN RAISE EXCEPTION 'Bot move not automatic';END IF;INSERT INTO played VALUES(h,uid,choice);UPDATE public.rf_domino_hands SET turn_user_id=NULL WHERE id=h;END $$;
CREATE FUNCTION public.rf_domino_pass_internal_v11(h bigint,uid uuid,automatic boolean) RETURNS void LANGUAGE plpgsql AS $$BEGIN RAISE EXCEPTION 'Unexpected pass';END $$;
DO $$
DECLARE admin uuid:='75100000-0000-0000-0000-000000000001';human uuid:='75100000-0000-0000-0000-000000000002';
 a uuid:='75100000-0000-0000-0000-000000000003';b uuid:='75100000-0000-0000-0000-000000000004';c uuid:='75100000-0000-0000-0000-000000000005';
 e1 uuid:='75200000-0000-0000-0000-000000000001';e2 uuid:='75200000-0000-0000-0000-000000000002';e3 uuid:='75200000-0000-0000-0000-000000000003';
 profile uuid;u1 uuid;u2 uuid;u3 uuid;catalog jsonb;denied boolean:=false;tb1 bigint;tb2 bigint; link1 uuid;link2 uuid;h bigint;
BEGIN
 INSERT INTO auth.users VALUES(admin),(human),(a),(b),(c);
 INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(admin,'751001',500),(human,'751002',500),(a,'751003',0),(b,'751004',0),(c,'751005',0);
 PERFORM set_config('fixture.uid',admin::text,true);PERFORM set_config('fixture.admin','true',true);
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,min_players,max_players,signup_mode,entry_fc,entry_diamonds,rebuy_max,rebuy_fc,rebuy_diamonds)
 SELECT id,'Bot fixture','gold_blue',now()+interval '2 days',now()+interval '1 day',100,1,10,1,2,4,'both',10,5,2,7,20 FROM unnest(ARRAY[e1,e2,e3]) id;
 UPDATE public.dfc_z37_tournaments SET state='open' WHERE id IN(e1,e2,e3);
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(e1),(e2),(e3);
 INSERT INTO public.dfc_bot_plan(tournament_id,max_bots,general,currency) VALUES(e1,1,1,'both'),(e2,1,1,'both'),(e3,1,1,'both');
 INSERT INTO public.rf_domino_bot_fund_v17(id,balance) VALUES(1,100);
 INSERT INTO public.dfc_bot_diamond_vault_z9(id,balance) VALUES(1,100);
 INSERT INTO public.rf_domino_bot_claims_v17(user_id) VALUES(a),(b),(c);
 INSERT INTO dfc_private.tournament_bot_account_pool_candidate(user_id) VALUES(a),(b),(c);
 profile:=public.dfc_web_admin_tournament_bot_profile_candidate(NULL,'Carlos','https://example.test/carlos.webp',80,true);
 PERFORM public.dfc_web_admin_tournament_bot_plan_candidate(e1,1,'both');
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(e3);
 u1:=dfc_private.enroll_tournament_bot_candidate(e1,profile,true,1,'both',10,5,gen_random_uuid());
 u2:=dfc_private.enroll_tournament_bot_candidate(e2,profile,false,0,'both',10,5,gen_random_uuid());
 u3:=public.dfc_web_admin_tournament_bot_enroll_candidate(e3,profile,true,2,'both',10,5,gen_random_uuid());
 catalog:=public.dfc_web_admin_tournament_bot_catalog_candidate();
 IF catalog->>'available_identities' IS DISTINCT FROM '0' OR jsonb_array_length(catalog->'tournaments')<>3 THEN RAISE EXCEPTION 'Catalog did not reconcile assignments';END IF;
 PERFORM set_config('fixture.admin','false',true);
 BEGIN PERFORM public.dfc_web_admin_tournament_bot_catalog_candidate();EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Unauthorized bot catalog';END IF;
 PERFORM set_config('fixture.admin','true',true);
 IF (SELECT count(*) FROM public.rf_profiles WHERE id IN(u1,u2,u3) AND first_name='Carlos (Bot)' AND avatar_url='https://example.test/carlos.webp')<>3 THEN RAISE EXCEPTION 'Profile alias or avatar did not propagate';END IF;
 IF u1=u2 OR u1=u3 OR u2=u3 THEN RAISE EXCEPTION 'One bot profile shared an account';END IF;
 IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1)<>70 OR (SELECT balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1)<>85 THEN RAISE EXCEPTION 'Enrollment funds not reconciled';END IF;
 -- Central cancellation routine must route to bot vault, never human account.
 PERFORM dfc_private.refund_tournament_signup(e3,u3,'both',10);
 PERFORM dfc_private.refund_tournament_signup(e3,u3,'both',10);
 UPDATE public.dfc_z37_tournament_players SET signup_cancelled_at=clock_timestamp() WHERE tournament_id=e3 AND user_id=u3;
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=0,diamond_signup_gross=0 WHERE tournament_id=e3;
 IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1)<>80 OR (SELECT balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1)<>90 THEN RAISE EXCEPTION 'Refund not exact';END IF;
 IF (SELECT count(*) FROM dfc_private.tournament_bot_funds_candidate WHERE tournament_id=e3 AND operation='refund')<>1 THEN RAISE EXCEPTION 'Duplicate refund';END IF;
 UPDATE public.dfc_z37_tournaments SET state='locked',starts_at=now()-interval '1 hour',registration_closes_at=now()-interval '2 hours' WHERE id IN(e1,e2);
 IF dfc_private.close_tournament_entry(e1)<>'closed' THEN RAISE EXCEPTION 'Entry closure failed';END IF;
 PERFORM dfc_private.close_tournament_entry(e2);
 IF EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id IN(e1,e2) AND entry_confirmed_at IS NULL) THEN RAISE EXCEPTION 'Bot automatic confirmation missing';END IF;
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(175,'Bot engine fixture','normal');
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(175,1) RETURNING id INTO tb1;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(175,2) RETURNING id INTO tb2;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(e1,tb1,1) RETURNING id INTO link1;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(e2,tb2,1) RETURNING id INTO link2;
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id IN(e1,e2);
 UPDATE public.dfc_z37_tournament_players SET status='playing',diamonds_remaining=0,seat_table_id=link1 WHERE tournament_id=e1 AND user_id=u1;
 UPDATE public.dfc_z37_tournament_players SET status='playing',diamonds_remaining=0,seat_table_id=link2 WHERE tournament_id=e2 AND user_id=u2;
 INSERT INTO public.rf_domino_seats(table_id,user_id,seat_no) VALUES(tb1,u1,1),(tb2,u2,1);
 INSERT INTO public.rf_domino_hands(table_id,status,turn_user_id,turn_deadline) VALUES(tb1,'playing',u1,clock_timestamp()+interval '15 seconds') RETURNING id INTO h;
 INSERT INTO public.rf_domino_hand_players(hand_id,user_id,seat_no,tiles) VALUES(h,u1,1,'[[6,6]]');
 IF NOT dfc_private.play_tournament_bot_turn_candidate(tb1) OR EXISTS(SELECT 1 FROM played) THEN RAISE EXCEPTION 'Bot moved before time';END IF;
 UPDATE public.rf_domino_hands SET turn_deadline=clock_timestamp()+interval '1 second' WHERE id=h;
 PERFORM dfc_private.play_tournament_bot_turn_candidate(tb1);
 IF (SELECT count(*) FROM played WHERE uid=u1 AND id=h)<>1 THEN RAISE EXCEPTION 'Bot move not dispatched';END IF;
 IF dfc_private.play_tournament_bot_turn_candidate(tb1) THEN RAISE EXCEPTION 'Bot played another turn';END IF;
 UPDATE public.rf_domino_hands SET status='settled',settled_at=now()-interval '40 seconds' WHERE id=h;
 PERFORM dfc_private.finish_tournament_table_round(tb1);
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=e1 AND user_id=u1 AND status='playing' AND rebuys_used=1 AND diamonds_remaining=20) THEN RAISE EXCEPTION 'Bot did not buy authorized package';END IF;
 IF (SELECT rebuys_used FROM public.dfc_z37_tournament_players WHERE tournament_id=e2 AND user_id=u2)<>0 THEN RAISE EXCEPTION 'Other event changed';END IF;
 PERFORM dfc_private.finish_tournament_table_round(tb2);
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_tournament_players WHERE tournament_id=e2 AND user_id=u2 AND status='eliminated' AND rebuys_used=0) THEN RAISE EXCEPTION 'Disabled bot got rebuy or stayed pending';END IF;
 UPDATE public.dfc_z37_tournament_players SET status='rebuy_window',rebuy_deadline=clock_timestamp()+interval '20 seconds',diamonds_remaining=0 WHERE tournament_id=e1 AND user_id=u1;
 IF dfc_private.tournament_bot_rebuy_candidate(e1,u1,tb1) THEN RAISE EXCEPTION 'Individual cap bypassed';END IF;
 IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1)<>73 OR (SELECT fc_rebuy_gross FROM public.dfc_z37_tournament_funds WHERE tournament_id=e1)<>7 OR (SELECT fc_rebuy_gross FROM public.dfc_z37_tournament_funds WHERE tournament_id=e2)<>0 THEN RAISE EXCEPTION 'Rebuy funds crossed';END IF;
 IF EXISTS(SELECT 1 FROM public.rf_wallet_ledger) OR EXISTS(SELECT 1 FROM public.rf_profiles WHERE (id IN(admin,human) AND balance<>500) OR (id IN(a,b,c) AND balance<>0)) THEN RAISE EXCEPTION 'Human wallet affected';END IF;
 RAISE NOTICE 'PASS three isolated tournament bots: signup, automatic confirmation, own-tile timed move, refund once, individual rebuy and no human-wallet movement';
END $$;
ROLLBACK;
