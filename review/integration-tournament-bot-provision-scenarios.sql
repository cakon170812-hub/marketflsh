\set ON_ERROR_STOP on
BEGIN;
CREATE TABLE IF NOT EXISTS public.dfc_z31_gift_campaigns(id uuid DEFAULT gen_random_uuid() PRIMARY KEY,request_id uuid UNIQUE,administrator_id uuid,amount numeric,audience_all boolean,audience_ids text[],recipient_count integer);
CREATE TRIGGER fixture_welcome_cards AFTER INSERT ON public.rf_profiles FOR EACH ROW EXECUTE FUNCTION public.rf_012n_credit_new_profile();
-- Reproduce the real nested auth.users AFTER INSERT -> profile -> gift trigger.
CREATE FUNCTION pg_temp.fixture_auth_bot_profile() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO public.rf_profiles(id,public_id,registration_bonus_paid)
 VALUES(NEW.id,right(replace(NEW.id::text,'-',''),6),true);
 RETURN NEW;
END $$;
CREATE TRIGGER fixture_auth_bot_profile AFTER INSERT ON auth.users FOR EACH ROW
 WHEN (NEW.email LIKE 'tournament-bot-%@example.invalid')
 EXECUTE FUNCTION pg_temp.fixture_auth_bot_profile();
DO $$
DECLARE a uuid:='75210000-0000-0000-0000-000000000001'; human uuid:='75210000-0000-0000-0000-000000000002';
bot uuid:='75210000-0000-0000-0000-000000000003'; bot2 uuid:='75210000-0000-0000-0000-000000000004';
req uuid:='75220000-0000-0000-0000-000000000001'; result jsonb; denied boolean:=false;
BEGIN
 INSERT INTO auth.users(id) VALUES(a),(human);
 INSERT INTO public.rf_profiles(id,public_id,role,balance) VALUES(a,'752101','leader',10),(human,'752102','user',20);
 IF (SELECT count(*) FROM public.dfc_z31_gift_cards WHERE recipient_id=human)<>3 THEN RAISE EXCEPTION 'Human welcome cards lost';END IF;
 IF has_function_privilege('authenticated','public.dfc_service_tournament_bot_provision_begin_candidate(uuid,uuid,integer)','EXECUTE') OR has_function_privilege('anon','public.dfc_service_tournament_bot_provision_finalize_candidate(uuid,uuid,integer,uuid)','EXECUTE') THEN RAISE EXCEPTION 'Provision RPC exposed';END IF;
 BEGIN PERFORM public.dfc_service_tournament_bot_provision_begin_candidate(human,req,2);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Nonadmin accepted';END IF;
 IF public.dfc_service_tournament_bot_provision_begin_candidate(a,req,2)<>0 THEN RAISE EXCEPTION 'Initial count incorrect';END IF;
 INSERT INTO auth.users(id,email,raw_app_meta_data,banned_until) VALUES
 (bot,dfc_private.tournament_bot_email_candidate(req,1),jsonb_build_object('dfc_tournament_bot',true,'provision_request',req,'provision_ordinal',1),now()+interval '10 years'),
 (bot2,dfc_private.tournament_bot_email_candidate(req,2),'{}'::jsonb,NULL);
 IF EXISTS(SELECT 1 FROM public.dfc_z31_gift_cards WHERE recipient_id IN(bot,bot2)) THEN RAISE EXCEPTION 'Tournament bot received welcome cards';END IF;
 -- Reservation alone must not confer trusted identity.
 result:=public.dfc_service_tournament_bot_provision_lookup_candidate(a,req,2);
 IF result->>'user_id' IS NOT NULL THEN RAISE EXCEPTION 'Email-only identity trusted';END IF;
 UPDATE auth.users SET raw_app_meta_data=jsonb_build_object('dfc_tournament_bot',true,'provision_request',req,'provision_ordinal',2) WHERE id=bot2;
 result:=public.dfc_service_tournament_bot_provision_lookup_candidate(a,req,1);
 IF result->>'user_id'<>bot::text OR (result->>'complete')::boolean THEN RAISE EXCEPTION 'Recovery rejected';END IF;
 PERFORM public.dfc_service_tournament_bot_provision_finalize_candidate(a,req,1,bot);
 PERFORM public.dfc_service_tournament_bot_provision_finalize_candidate(a,req,1,bot);
 IF public.dfc_service_tournament_bot_provision_begin_candidate(a,req,2)<>1 THEN RAISE EXCEPTION 'Duplicate finalization';END IF;
 denied:=false;BEGIN PERFORM public.dfc_service_tournament_bot_provision_finalize_candidate(a,req,2,bot2);EXCEPTION WHEN raise_exception THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Unblocked account admitted';END IF;
 denied:=false;BEGIN PERFORM public.dfc_service_tournament_bot_provision_finalize_candidate(a,req,2,human);EXCEPTION WHEN raise_exception THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Human account admitted';END IF;
 denied:=false;BEGIN INSERT INTO public.rf_domino_bot_agents_v17(slot,user_id) VALUES(1,bot);EXCEPTION WHEN raise_exception THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Tournament bot linked to ordinary agent';END IF;
 UPDATE auth.users SET banned_until=now()+interval '10 years' WHERE id=bot2;
 UPDATE public.rf_profiles SET balance=1 WHERE id=bot2;
 denied:=false;BEGIN PERFORM public.dfc_service_tournament_bot_provision_finalize_candidate(a,req,2,bot2);EXCEPTION WHEN raise_exception THEN denied:=true;END;
 IF NOT denied OR (SELECT balance FROM public.rf_profiles WHERE id=bot2)<>1 THEN RAISE EXCEPTION 'Unclean account was modified';END IF;
 IF (SELECT count(*) FROM dfc_private.tournament_bot_account_pool_candidate WHERE user_id IN(bot,bot2,human))<>1 OR (SELECT balance FROM public.rf_profiles WHERE id=human)<>20 THEN RAISE EXCEPTION 'Identity pool or human wallet affected';END IF;
 RAISE NOTICE 'PASS provisioning: trusted marker only, human gifts, blocked login, idempotent recovery, ordinary-pool isolation, no wallet mutation';
END $$;
ROLLBACK;
