\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE a uuid:='96000000-0000-0000-0000-000000000001';b uuid:='96000000-0000-0000-0000-000000000002';c uuid:='96000000-0000-0000-0000-000000000003';
t uuid:='97000000-0000-0000-0000-000000000001'; request_id uuid:='98000000-0000-0000-0000-000000000001';vip_request uuid:='98000000-0000-0000-0000-000000000002';payload jsonb;denied boolean;
BEGIN
 INSERT INTO auth.users VALUES(a),(b),(c);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'960001'),(b,'960002'),(c,'960003');
 INSERT INTO public.dfc_z15_admin_diamond_vault(id,balance) VALUES(1,100);
 UPDATE dfc_private.cup_reward_config SET vip_bonus_enabled=true WHERE id=1;
 PERFORM dfc_private.cup_credit_score(a,'hand','personal-a-1','normal',19900);
 PERFORM dfc_private.cup_credit_score(c,'hand','personal-c-1','normal',100000);
 PERFORM set_config('fixture.uid',c::text,true);
 PERFORM public.dfc_cup_claim_vip(vip_request);
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places)
 VALUES(t,'Personal signed','gold_blue',now()+interval '1 day',now(),100,2,10,1);
 INSERT INTO dfc_private.tournament_copa_cutover_candidate(tournament_id) VALUES(t);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,entry_confirmed_at,status,diamonds_remaining,final_position) VALUES(t,a,now(),'eliminated',0,3),(t,b,now(),'eliminated',0,2),(t,c,now(),'playing',10,1);
 INSERT INTO dfc_private.tournament_copa_final_snapshot_candidate(tournament_id,user_id,net_points,is_bot) VALUES(t,a,-20000,false),(t,b,20500,false),(t,c,-1,false);
 INSERT INTO dfc_private.tournament_copa_personal_receipt_candidate(tournament_id,user_id,net_points,applied_at) VALUES(t,a,-20000,now()),(t,b,20500,NULL),(t,c,-1,now());
 PERFORM set_config('fixture.uid',a::text,true);
 payload:=public.dfc_cup_score_status();
 IF (payload->>'total_points')::bigint<>-100 OR (payload->>'progress')::bigint<>-100 OR (payload->>'vip')::int<>0 OR (public.dfc_cup_shop_status()->>'available_points')::bigint<>-100
 THEN RAISE EXCEPTION 'Personal display and shop do not agree on negative balance: %',payload;END IF;
 denied:=false;
 BEGIN PERFORM public.dfc_cup_shop_exchange(request_id,100,NULL,1);EXCEPTION WHEN others THEN denied:=SQLERRM='Revisa mínimo y saldo de puntos';END;
 IF NOT denied THEN RAISE EXCEPTION 'Shop allowed negative balance';END IF;
 PERFORM dfc_private.cup_credit_score(a,'hand','personal-a-2','normal',10100);
 IF (SELECT count(*) FROM dfc_private.cup_cycle_rewards WHERE user_id=a)<>1 OR (public.dfc_cup_score_status()->>'total_points')::bigint<>10000 THEN RAISE EXCEPTION 'Repeated VIP cycle or incorrect restored balance';END IF;
 PERFORM dfc_private.cup_credit_score(a,'hand','personal-a-3','normal',10000);
 IF (SELECT count(*) FROM dfc_private.cup_cycle_rewards WHERE user_id=a)<>2 THEN RAISE EXCEPTION 'Next cycle was not awarded exactly once';END IF;
 PERFORM public.dfc_cup_claim_cycle(1);PERFORM public.dfc_cup_claim_cycle(1);
 IF (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=a)<>5 THEN RAISE EXCEPTION 'Cycle payment was not idempotent';END IF;
 PERFORM set_config('fixture.uid',b::text,true);
 IF (public.dfc_cup_score_status()->>'total_points')::bigint<>0 THEN RAISE EXCEPTION 'Unclaimed positive receipt was credited early';END IF;
 PERFORM public.dfc_web_copa_notice_open_candidate(t);PERFORM public.dfc_web_copa_notice_open_candidate(t);
 IF (public.dfc_cup_score_status()->>'total_points')::bigint<>20500 OR (SELECT count(*) FROM dfc_private.cup_cycle_rewards WHERE user_id=b)<>2 THEN RAISE EXCEPTION 'Positive receipt did not fund points and cycles exactly once';END IF;
 payload:=public.dfc_cup_shop_exchange(request_id,100,NULL,1);
 PERFORM public.dfc_cup_shop_exchange(request_id,100,NULL,1);
 IF (payload->>'available_points')::bigint<>20400 OR (public.dfc_cup_shop_status()->>'available_points')::bigint<>20400 OR (SELECT count(*) FROM dfc_private.cup_exchanges WHERE user_id=b)<>1 THEN RAISE EXCEPTION 'Shop replay or available points incorrect';END IF;
 PERFORM set_config('fixture.uid',c::text,true);
 payload:=public.dfc_cup_score_status();
 IF (payload->>'vip')::int<>9 OR (payload->>'vip_bonus_claimable')::boolean THEN RAISE EXCEPTION 'VIP did not descend after debt';END IF;
 denied:=false;
 BEGIN PERFORM public.dfc_cup_claim_vip(gen_random_uuid());EXCEPTION WHEN others THEN denied:=SQLERRM='Debes alcanzar VIP 10';END;
 IF NOT denied THEN RAISE EXCEPTION 'VIP bonus allowed after downgrade';END IF;
 PERFORM public.dfc_cup_claim_vip(vip_request);
 IF (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=c)<>5 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>89
 THEN RAISE EXCEPTION 'Duplicate reward or vault debit'; END IF;
 RAISE NOTICE 'PASS signed personal balance, complete debt, shop rejection/replay, recovery without repeated cycle, positive notification claim, VIP descent, actual admin reserve debit';
END $$;
ROLLBACK;
