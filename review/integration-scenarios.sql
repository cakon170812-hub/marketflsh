\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
 admin uuid:='00000000-0000-0000-0000-000000000001'; a uuid:='00000000-0000-0000-0000-000000000002'; b uuid:='00000000-0000-0000-0000-000000000003';
 bot1 uuid:='00000000-0000-0000-0000-000000000004';bot2 uuid:='00000000-0000-0000-0000-000000000005';t1 uuid:='10000000-0000-0000-0000-000000000001';
 t2 uuid:='10000000-0000-0000-0000-000000000002';t3 uuid:='10000000-0000-0000-0000-000000000003';t4 uuid:='10000000-0000-0000-0000-000000000004';
 t5 uuid:='10000000-0000-0000-0000-000000000005';
 profile uuid; instance1 uuid;instance2 uuid;q uuid;request uuid:=gen_random_uuid();v bigint;scope bigint;revision uuid;item uuid;result jsonb;rejected boolean:=false;
BEGIN
 INSERT INTO auth.users VALUES(admin),(a),(b),(bot1),(bot2);
 INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(admin,'000001',100),(a,'000002',100),(b,'000003',100),(bot1,'000004',0),(bot2,'000005',0);
 INSERT INTO public.fixture_diamond_wallet VALUES(a,100),(b,100);
 PERFORM set_config('fixture.uid',admin::text,true);PERFORM set_config('fixture.admin','true',true);
 -- Capacity wrapper, real trigger and a rejected third signup.
 PERFORM public.dfc_web_admin_save_tournament_copa(jsonb_build_object('draft_id',t1,'min_players',2,'max_players',2,'copa_points_per_pass',5,'copa_goal_points',5000,'copa_goal_diamonds',100));
 UPDATE public.dfc_z37_tournaments SET state='open' WHERE id=t1;
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount) VALUES(t1,a,'free',0),(t1,b,'free',0);
 BEGIN
  INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount) VALUES(t1,admin,'free',0);
 EXCEPTION WHEN check_violation THEN rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'Capacity failed'; END IF;
 UPDATE public.dfc_z37_tournament_players SET signup_cancelled_at=now() WHERE tournament_id=t1 AND user_id=b;
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount) VALUES(t1,admin,'free',0);
 RAISE NOTICE 'PASS capacity and released seat';
 result:=dfc_private.tournament_final_ranking_review(jsonb_build_array(jsonb_build_object('id',a,'points',900,'diamonds',0,'active',false,'last_group',false),jsonb_build_object('id',b,'points',400,'diamonds',20,'active',true,'last_group',true)),false,false);
 IF result->'places'->0->>'id'<>b::text THEN RAISE EXCEPTION 'Champion failed'; END IF;
 IF (SELECT provisional_place FROM dfc_private.rank_tournament_runner_ups_review(admin,jsonb_build_array(jsonb_build_object('id',admin,'cup',0,'diamonds',5),jsonb_build_object('id',a,'cup',-10,'diamonds',0),jsonb_build_object('id',b,'cup',-20,'diamonds',100)),5000,100) WHERE user_id=a)<>2 THEN RAISE EXCEPTION 'Signed ranking failed'; END IF;
 RAISE NOTICE 'PASS champion and signed ranking';
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(100,'Fixture normal','normal');
 v:=public.dfc_web_admin_vip_save_candidate('normal','100',5,'[{"target_points":"5000","reward_amount":"5","reward_currency":"diamonds"},{"target_points":"2000","reward_amount":"10","reward_currency":"diamonds"}]');
 INSERT INTO dfc_private.copa_vip_scope_candidate(user_id) VALUES(a) RETURNING id INTO scope;
 INSERT INTO dfc_private.copa_vip_path_candidate(scope_id,vip_level,config_id) VALUES(scope,1,v),(scope,2,v);
 result:=dfc_private.copa_vip_path_status_candidate(scope,5001);
 IF (result->>'vip')::integer<>1 OR (result->>'progress')::numeric<>1 OR (result->>'target')::bigint<>2000 THEN RAISE EXCEPTION 'VIP path failed'; END IF;
 result:=public.dfc_web_admin_vip_catalog_candidate();
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result) x WHERE x->>'id'='100' AND x->>'kind'='normal') THEN RAISE EXCEPTION 'VIP catalog missing'; END IF;
 RAISE NOTICE 'PASS VIP config and progression';
 -- Three separate tournament fixtures, purposefully not associated with a real account.
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,min_players,max_players,signup_mode,entry_fc,entry_diamonds)
 SELECT z,'Fixture','gold_blue',now()+interval '2 days',now()+interval '1 day',100,1,10,1,2,4,'both',10,5 FROM unnest(ARRAY[t2,t3,t4,t5]) z;
 UPDATE public.dfc_z37_tournaments SET state='open' WHERE id IN(t2,t3,t4,t5);
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id) VALUES(t2),(t3),(t4),(t5);
 INSERT INTO public.dfc_bot_plan(tournament_id,max_bots,general,currency) VALUES(t2,2,1,'both'),(t3,2,1,'both');
 INSERT INTO public.rf_domino_bot_fund_v17(id,balance) VALUES(1,100);
 INSERT INTO public.dfc_bot_diamond_vault_z9(id,balance) VALUES(1,100);
 INSERT INTO public.rf_domino_bot_claims_v17(user_id) VALUES(bot1),(bot2);
 INSERT INTO dfc_private.tournament_bot_account_pool_candidate(user_id) VALUES(bot1),(bot2);
 INSERT INTO dfc_private.tournament_bot_profiles_candidate(display_name,difficulty,created_by) VALUES('Carlos',75,admin) RETURNING id INTO profile;
 instance1:=dfc_private.enroll_tournament_bot_candidate(t2,profile,true,1,'both',10,5,request);
 instance2:=dfc_private.enroll_tournament_bot_candidate(t3,profile,false,0,'both',10,5,gen_random_uuid());
 IF instance1=instance2 OR dfc_private.enroll_tournament_bot_candidate(t2,profile,true,1,'both',10,5,request)<>instance1 THEN RAISE EXCEPTION 'Bot isolation or replay failed'; END IF;
 IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1)<>80 THEN RAISE EXCEPTION 'Bot FC twice charged'; END IF;
 q:=gen_random_uuid();PERFORM dfc_private.withdraw_tournament_bot_candidate(t2,profile,q);PERFORM dfc_private.withdraw_tournament_bot_candidate(t2,profile,q);
 IF (SELECT balance FROM public.rf_domino_bot_fund_v17 WHERE id=1)<>90 OR (SELECT balance FROM public.dfc_bot_diamond_vault_z9 WHERE id=1)<>95 THEN RAISE EXCEPTION 'Bot refund failed'; END IF;
 RAISE NOTICE 'PASS bot identity and funds';
 -- Terms and no response at cutoff. Only A accepts price change.
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds) VALUES(t4,a,'both',10,5),(t4,b,'both',10,5);
 UPDATE public.dfc_z37_tournament_funds SET fc_signup_gross=20,diamond_signup_gross=10 WHERE tournament_id=t4;
 revision:=public.dfc_web_stage_tournament_terms_candidate(t4,'New terms','Fixture',now()+interval '2 days',now()+interval '1 day',12,3,now()+interval '12 hours');
 PERFORM set_config('fixture.uid',a::text,true);PERFORM set_config('fixture.admin','false',true);
 PERFORM public.dfc_web_confirm_tournament_terms_candidate(revision,'both',12,3);PERFORM public.dfc_web_confirm_tournament_terms_candidate(revision,'both',12,3);
 IF (SELECT balance FROM public.rf_profiles WHERE id=a)<>98 THEN RAISE EXCEPTION 'Confirmation replay charged FC twice'; END IF;
 UPDATE dfc_private.tournament_terms_revision_candidate SET confirm_until=now()-interval '1 second' WHERE id=revision;
 PERFORM dfc_private.close_due_tournament_registrations();
 IF (SELECT state FROM dfc_private.tournament_terms_revision_candidate WHERE id=revision)<>'applied' OR (SELECT signup_cancelled_at IS NULL FROM public.dfc_z37_tournament_players WHERE tournament_id=t4 AND user_id=b) THEN RAISE EXCEPTION 'Terms expiration failed'; END IF;
 IF (SELECT fc_signup_gross FROM public.dfc_z37_tournament_funds WHERE tournament_id=t4)<>12 OR (SELECT diamond_signup_gross FROM public.dfc_z37_tournament_funds WHERE tournament_id=t4)<>3 THEN RAISE EXCEPTION 'Terms fund mismatch'; END IF;
 SELECT id INTO item FROM dfc_private.tournament_refund_receipt_candidate WHERE tournament_id=t4 AND user_id=a;
 PERFORM public.dfc_web_claim_tournament_refund_candidate(item);PERFORM public.dfc_web_claim_tournament_refund_candidate(item);
 IF (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=a)<>102 THEN RAISE EXCEPTION 'Diamond refund claim failed'; END IF;
 PERFORM set_config('fixture.uid',b::text,true);
 FOR item IN SELECT id FROM dfc_private.tournament_refund_receipt_candidate WHERE tournament_id=t4 AND user_id=b LOOP PERFORM public.dfc_web_claim_tournament_refund_candidate(item);PERFORM public.dfc_web_claim_tournament_refund_candidate(item);END LOOP;
 IF (SELECT balance FROM public.rf_profiles WHERE id=b)<>110 OR (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=b)<>105 THEN RAISE EXCEPTION 'Expired user refund failed'; END IF;
 RAISE NOTICE 'PASS consent deadline and dual-currency receipts';
 -- Personal signed Copa receipts, protected independently of visual ACK.
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds,entry_confirmed_at,final_position)
 VALUES(t5,a,'both',10,5,now(),2),(t5,b,'both',10,5,now(),1);
 UPDATE public.dfc_z37_tournaments SET state='settlement_pending' WHERE id=t5;
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t5);
 INSERT INTO dfc_private.tournament_copa_final_snapshot_candidate(tournament_id,user_id,net_points,is_bot) VALUES(t5,a,-30,false),(t5,b,50,false);
 INSERT INTO dfc_private.cup_score_totals(user_id,total_points) VALUES(a,10);
 PERFORM dfc_private.prepare_tournament_copa_receipts_candidate(t5);PERFORM dfc_private.prepare_tournament_copa_receipts_candidate(t5);
 IF dfc_private.cup_effective_points_candidate(a)<>-20 OR dfc_private.cup_effective_points_candidate(b)<>0 THEN RAISE EXCEPTION 'Initial receipt status failed'; END IF;
 PERFORM public.dfc_web_copa_notice_open_candidate(t5);PERFORM public.dfc_web_copa_notice_open_candidate(t5);
 IF dfc_private.cup_effective_points_candidate(b)<>50 THEN RAISE EXCEPTION 'Copa claim replay failed'; END IF;
 PERFORM public.dfc_web_copa_visual_seen_candidate(t5);PERFORM public.dfc_web_copa_visual_seen_candidate(t5);
 IF dfc_private.cup_effective_points_candidate(b)<>50 THEN RAISE EXCEPTION 'Visual altered balance'; END IF;
 RAISE NOTICE 'PASS Copa receipts and visual acknowledgement';
END $$;
ROLLBACK;
