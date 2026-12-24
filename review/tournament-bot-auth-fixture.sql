-- TEMPORARY AUTH INTEGRATION FIXTURE; apply only to an empty local Supabase instance.
CREATE SCHEMA dfc_private;
CREATE TABLE public.rf_profiles(id uuid PRIMARY KEY REFERENCES auth.users(id),public_id text UNIQUE NOT NULL,role text NOT NULL DEFAULT 'user',balance numeric NOT NULL DEFAULT 0,registration_bonus_paid boolean NOT NULL DEFAULT true);
CREATE TABLE public.rf_wallet_ledger(user_id uuid,movement_type text);
CREATE TABLE public.dfc_z31_gift_campaigns(id uuid DEFAULT gen_random_uuid() PRIMARY KEY,request_id uuid UNIQUE,administrator_id uuid,amount numeric,audience_all boolean,audience_ids text[],recipient_count integer);
CREATE TABLE public.dfc_z31_gift_cards(id uuid DEFAULT gen_random_uuid() PRIMARY KEY,campaign_id uuid REFERENCES public.dfc_z31_gift_campaigns(id),recipient_id uuid,amount numeric);
CREATE TABLE public.dfc_diamond_wallet_z9(user_id uuid PRIMARY KEY,balance numeric DEFAULT 0);
CREATE TABLE public.rf_domino_bot_claims_v17(user_id uuid PRIMARY KEY REFERENCES auth.users(id));
CREATE TABLE public.rf_domino_bot_agents_v17(user_id uuid PRIMARY KEY);
CREATE TABLE public.rf_domino_bot_instances_v18(user_id uuid PRIMARY KEY);
CREATE TABLE public.rf_domino_seats(user_id uuid PRIMARY KEY);
CREATE TABLE public.dfc_z37_tournament_players(user_id uuid PRIMARY KEY);
CREATE TABLE public.rf_domino_bot_fund_v17(receiver_user_id uuid PRIMARY KEY);
CREATE TABLE dfc_private.tournament_bot_account_pool_candidate(user_id uuid PRIMARY KEY REFERENCES public.rf_domino_bot_claims_v17(user_id),provisioned_at timestamptz DEFAULT now());
ALTER TABLE dfc_private.tournament_bot_account_pool_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON SCHEMA dfc_private FROM PUBLIC,anon,authenticated;
-- Minimal reproduction of production profile initialization; use real GoTrue auth.users.
CREATE FUNCTION public.rf_handle_new_auth_user() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 INSERT INTO public.rf_profiles(id,public_id,role,registration_bonus_paid)
 VALUES(NEW.id,NEW.id::text,'user',true);
 RETURN NEW;
END $$;
CREATE TRIGGER rf_on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.rf_handle_new_auth_user();
CREATE FUNCTION public.rf_012n_credit_new_profile() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$BEGIN RETURN NEW;END$$;
CREATE TRIGGER rf_012n_credit_new_profile_trg AFTER INSERT ON public.rf_profiles FOR EACH ROW EXECUTE FUNCTION public.rf_012n_credit_new_profile();
DO $$DECLARE name text; BEGIN FOR name IN SELECT tablename FROM pg_tables WHERE schemaname='public' AND tablename IN ('rf_profiles','rf_wallet_ledger','dfc_z31_gift_campaigns','dfc_z31_gift_cards','dfc_diamond_wallet_z9','rf_domino_bot_claims_v17','rf_domino_bot_agents_v17','rf_domino_bot_instances_v18','rf_domino_seats','dfc_z37_tournament_players','rf_domino_bot_fund_v17') LOOP EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',name); EXECUTE format('REVOKE ALL ON public.%I FROM anon,authenticated',name); EXECUTE format('GRANT ALL ON public.%I TO service_role',name); END LOOP; END $$;
