\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE a uuid:='99000000-0000-0000-0000-000000000001';b uuid:='99000000-0000-0000-0000-000000000002';
ca bigint;cb bigint;sc bigint;j jsonb;denied boolean:=false;
BEGIN
 INSERT INTO auth.users VALUES(a),(b);
 INSERT INTO public.rf_profiles(id,public_id) VALUES(a,'990001'),(b,'990002');
 INSERT INTO public.dfc_z15_admin_diamond_vault(id,balance) VALUES(1,100);
 INSERT INTO public.rf_domino_configs(id,name,mode) VALUES(110,'Table A','normal'),(111,'Table B','paid_pass');
 PERFORM set_config('fixture.uid',a::text,true);PERFORM set_config('fixture.admin','true',true);
 ca:=public.dfc_web_admin_vip_save_candidate('normal','110',5,'[{"target_points":"5000","reward_amount":"5","reward_currency":"diamonds"},{"target_points":"10000","reward_amount":"10","reward_currency":"diamonds"}]');
 cb:=public.dfc_web_admin_vip_save_candidate('normal','111',10,'[{"target_points":"1000","reward_amount":"10","reward_currency":"diamonds"},{"target_points":"2000","reward_amount":"20","reward_currency":"diamonds"},{"target_points":"3000","reward_amount":"30","reward_currency":"diamonds"}]');
 j:=dfc_private.advance_copa_vip_path_candidate(a,NULL,ca,400);sc:=(j->>'scope_id')::bigint;
 j:=dfc_private.advance_copa_vip_path_candidate(a,NULL,cb,400);
 IF (j->>'scope_id')::bigint<>sc OR (j->>'target')::bigint<>5000 OR (j->>'progress')::bigint<>400 THEN RAISE EXCEPTION 'Existing cup did not persist across mesas';END IF;
 j:=dfc_private.advance_copa_vip_path_candidate(a,NULL,cb,5100);
 IF (j->>'vip')::int<>1 OR (j->>'target')::bigint<>2000 OR (j->>'progress')::bigint<>100 THEN RAISE EXCEPTION 'Wrong next target or excess points';END IF;
 IF (SELECT config_id FROM dfc_private.copa_vip_path_candidate WHERE scope_id=sc AND vip_level=1)<>ca OR (SELECT config_id FROM dfc_private.copa_vip_path_candidate WHERE scope_id=sc AND vip_level=2)<>cb THEN RAISE EXCEPTION 'Stage version changed retroactively';END IF;
 PERFORM dfc_private.claim_copa_vip_path_reward_candidate(sc,1);
 j:=dfc_private.advance_copa_vip_path_candidate(a,NULL,cb,-100);
 IF (j->>'vip')::int<>0 OR (j->>'progress')::bigint<>-100 OR (j->>'target')::bigint<>5000 THEN RAISE EXCEPTION 'VIP failed to descend or preserve debt';END IF;
 PERFORM dfc_private.advance_copa_vip_path_candidate(a,NULL,cb,5100);
 PERFORM dfc_private.claim_copa_vip_path_reward_candidate(sc,1);
 IF (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=a)<>5 THEN RAISE EXCEPTION 'VIP reward duplicated after recovery';END IF;
 j:=dfc_private.advance_copa_vip_path_candidate(a,NULL,cb,10100);
 IF (j->>'vip')::int<>3 OR (j->>'target') IS NOT NULL OR (j->>'progress')::bigint<>100 THEN RAISE EXCEPTION 'Max level did not preserve excess';END IF;
 PERFORM dfc_private.claim_copa_vip_path_reward_candidate(sc,2);PERFORM dfc_private.claim_copa_vip_path_reward_candidate(sc,3);
 IF (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=a)<>55 OR (SELECT balance FROM public.dfc_z15_admin_diamond_vault WHERE id=1)<>45 THEN RAISE EXCEPTION 'Versioned reward payouts failed';END IF;
 PERFORM set_config('fixture.uid',b::text,true);
 BEGIN PERFORM dfc_private.claim_copa_vip_path_reward_candidate(sc,1);EXCEPTION WHEN no_data_found THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Different user could claim another VIP reward';END IF;
 RAISE NOTICE 'PASS persistent VIP version, carryover, configurable target, excess, unlimited signed debt, no duplicate reward, actual vault debit and claim isolation';
END $$;
ROLLBACK;
