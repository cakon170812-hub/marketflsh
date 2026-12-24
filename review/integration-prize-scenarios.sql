\set ON_ERROR_STOP on
BEGIN;
-- Actual prize settlement/allocation/commission/reserve SQL; wallet rows and
-- low-level external transfer functions are synthetic, with no real balances.
DO $$
DECLARE a uuid:='60000000-0000-0000-0000-000000000001'; b uuid:='60000000-0000-0000-0000-000000000002';
 c uuid:='60000000-0000-0000-0000-000000000003'; bot uuid:='60000000-0000-0000-0000-000000000004';
 t1 uuid:='70000000-0000-0000-0000-000000000001';t2 uuid:='70000000-0000-0000-0000-000000000002';tb bigint;h bigint;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c),(bot);
 INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(a,'600001',0),(b,'600002',0),(c,'600003',0),(bot,'600004',0);
 INSERT INTO public.rf_domino_bot_claims_v17(user_id) VALUES(bot);
 INSERT INTO public.dfc_z15_admin_diamond_vault(id,balance) VALUES(1,100);
 INSERT INTO public.dfc_bot_diamond_vault_z9(id,balance) VALUES(1,20);
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(103,'Prize fixture','normal');
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,max_players,
 signup_mode,guaranteed_fc,funded_fc,prize_sponsor_id,prize_pct)
 VALUES(t1,'Zero available','gold_blue',now()+interval '1 day',now(),100,1,10,2,3,'free',100,100,a,'[60,40]');
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id,diamond_elimination_reserve) VALUES(t1,-60);
 INSERT INTO dfc_private.tournament_diamond_close_config_review(tournament_id,extra_fixed,extra_cap,reserved) VALUES(t1,2,2,2);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t1);
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) VALUES(t1,5,1,a);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,elimination_order,signup_currency,signup_amount)
 VALUES(t1,a,now(),'eliminated',-10,1,'free',0),(t1,b,now(),'eliminated',-20,2,'free',0),(t1,c,now(),'eliminated',-30,3,'free',0);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t1;
 INSERT INTO public.rf_domino_tables(config_id,table_no) VALUES(103,1) RETURNING id INTO tb;
 INSERT INTO public.dfc_z39_tournament_tables(tournament_id,engine_table_id,table_no) VALUES(t1,tb,1);
 INSERT INTO public.rf_domino_hands(table_id,status,settled_at) VALUES(tb,'settled',now()-interval '40 seconds') RETURNING id INTO h;
 INSERT INTO dfc_private.tournament_copa_awards_candidate VALUES(t1,h,a,'hand',h,50),(t1,h,b,'hand',h,20),(t1,h,c,'hand',h,10);
 UPDATE public.dfc_z39_tournament_tables SET last_balance_hand_id=h WHERE tournament_id=t1;
 INSERT INTO public.dfc_z37_financial_events(tournament_id,user_id,external_request_id,event_type,metadata)
 SELECT t1,x,gen_random_uuid(),'diamond_elimination',jsonb_build_object('hand_id',h) FROM unnest(ARRAY[a,b,c]) x;
 PERFORM dfc_private.advance_tournament_final(t1);
 IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=t1) IS DISTINCT FROM 'settled'
 OR (SELECT final_position FROM public.dfc_z37_tournament_players WHERE tournament_id=t1 AND user_id=a) IS DISTINCT FROM 1
 OR (SELECT gross FROM dfc_private.tournament_diamond_close_receipts_review WHERE tournament_id=t1) IS DISTINCT FROM 0
 OR (SELECT net FROM dfc_private.dfc_reserve_close_044 WHERE tournament_id=t1) IS DISTINCT FROM -60
 OR (SELECT sum(amount) FROM public.dfc_z31_gift_cards WHERE tournament_id=t1) IS DISTINCT FROM 100
 OR (SELECT sum(amount) FROM dfc_private.tournament_diamond_chests_review WHERE tournament_id=t1 AND source='extra') IS DISTINCT FROM 2
 OR (SELECT count(*) FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t1)<>3
 THEN RAISE EXCEPTION 'Real prize or zero-available reserve failed'; END IF;
 RAISE NOTICE 'PASS actual human payout: negative diamond debt stays reserved, zero available, funded prizes and Copa receipts reconcile';

 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,max_players,
 signup_mode,entry_fc,entry_diamonds,signup_admin_pct,prize_pct)
 VALUES(t2,'Bot prize','gold_blue',now()+interval '1 day',now(),100,1,10,2,2,'both',10,5,10,'[60,40]');
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id,fc_signup_gross,diamond_signup_gross,diamond_elimination_reserve) VALUES(t2,20,10,5);
 INSERT INTO dfc_private.tournament_diamond_close_config_review(tournament_id,extra_fixed,extra_cap,reserved) VALUES(t2,2,2,2);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t2);
 INSERT INTO dfc_private.copa_vip_config_candidate(tournament_id,points_per_pass,level_count,created_by) VALUES(t2,5,1,a);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,elimination_order,signup_currency,signup_amount,signup_both_diamonds)
 VALUES(t2,a,now(),'eliminated',5,1,'both',10,5),(t2,bot,now(),'playing',8,NULL,'both',10,5);
 UPDATE public.dfc_z37_tournaments SET state='running' WHERE id=t2;
 -- Bot FC vault intentionally absent. Failure must not create partial prizes or receipts.
 PERFORM dfc_private.advance_tournament_final(t2);
 IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=t2) IS DISTINCT FROM 'settlement_pending'
 OR EXISTS(SELECT 1 FROM public.dfc_z37_tournament_prizes WHERE tournament_id=t2)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_bot_prize_receipt_candidate WHERE tournament_id=t2)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t2)
 THEN RAISE EXCEPTION 'Bot payout failure was not atomic'; END IF;
 INSERT INTO public.rf_domino_bot_fund_v17(id,balance) VALUES(1,20);
 PERFORM dfc_private.advance_tournament_final(t2);PERFORM dfc_private.advance_tournament_final(t2);
 IF (SELECT state FROM public.dfc_z37_tournaments WHERE id=t2) IS DISTINCT FROM 'settled'
 OR (SELECT fc_amount FROM dfc_private.tournament_bot_prize_receipt_candidate WHERE tournament_id=t2 AND user_id=bot) IS DISTINCT FROM 10.8
 OR (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1) IS DISTINCT FROM 30.8
 OR (SELECT balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1) IS DISTINCT FROM 26.6
 OR (SELECT fc_amount FROM public.dfc_z37_tournament_prizes WHERE tournament_id=t2 AND user_id=a) IS DISTINCT FROM 7.2
 OR (SELECT sum(amount) FROM dfc_private.tournament_diamond_chests_review WHERE tournament_id=t2 AND user_id=a) IS DISTINCT FROM 4.4
 OR EXISTS(SELECT 1 FROM public.dfc_z31_gift_cards WHERE tournament_id=t2 AND recipient_id=bot)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_diamond_chests_review WHERE tournament_id=t2 AND user_id=bot)
 OR EXISTS(SELECT 1 FROM dfc_private.tournament_copa_personal_receipt_candidate WHERE tournament_id=t2 AND user_id=bot)
 OR (SELECT count(*) FROM public.dfc_z37_tournament_prizes WHERE tournament_id=t2)<>2
 THEN RAISE EXCEPTION 'Actual bot payout or human prize reconciliation failed'; END IF;
 RAISE NOTICE 'PASS actual mixed-currency payout: failure rollback/retry, bot central wallets, human prizes and no duplicate claims';
END $$;
ROLLBACK;
