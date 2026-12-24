\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE admin uuid:='b1000000-0000-0000-0000-000000000001';a uuid:='b1000000-0000-0000-0000-000000000002';b uuid:='b1000000-0000-0000-0000-000000000003';t uuid:='b2000000-0000-0000-0000-000000000001';rev uuid;cv bigint;item uuid;denied boolean:=false;
BEGIN
 INSERT INTO auth.users VALUES(admin),(a),(b);
 INSERT INTO public.rf_profiles(id,public_id,balance) VALUES(admin,'920001',100),(a,'920002',100),(b,'920003',100);
 INSERT INTO public.fixture_diamond_wallet VALUES(a,100),(b,100);
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,min_players,max_players,signup_mode,entry_fc,entry_diamonds)
 VALUES(t,'Current tournament','gold_blue',now()+interval '2 days',now()+interval '1 day',100,1,10,1,2,4,'both',10,5);
 UPDATE public.dfc_z37_tournaments SET state='open' WHERE id=t;
 INSERT INTO public.dfc_z37_tournament_funds(tournament_id,fc_signup_gross,diamond_signup_gross) VALUES(t,20,10);
 INSERT INTO public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds) VALUES(t,a,'both',10,5),(t,b,'both',10,5);
 PERFORM set_config('fixture.uid',admin::text,true);PERFORM set_config('fixture.admin','true',true);
 BEGIN UPDATE public.dfc_z37_tournaments SET max_players=7 WHERE id=t;EXCEPTION WHEN check_violation THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'Published capacity changed without consent';END IF;
 rev:=public.dfc_web_stage_tournament_vip_candidate(t,5,'[{"target_points":"5000","reward_amount":"5","reward_currency":"diamonds"}]',now()+interval '12 hours',7);
 IF EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=t) OR EXISTS(SELECT 1 FROM dfc_private.copa_vip_config_candidate WHERE tournament_id=t) OR (SELECT max_players FROM public.dfc_z37_tournaments WHERE id=t)<>4 THEN RAISE EXCEPTION 'VIP terms or cupos activated before confirmation';END IF;
 PERFORM set_config('fixture.uid',a::text,true);PERFORM set_config('fixture.admin','false',true);
 PERFORM public.dfc_web_confirm_tournament_terms_candidate(rev,'both',10,5);PERFORM public.dfc_web_confirm_tournament_terms_candidate(rev,'both',10,5);
 IF (SELECT balance FROM public.rf_profiles WHERE id=a)<>100 OR (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=a)<>100 THEN RAISE EXCEPTION 'Unchanged entry charged on consent';END IF;
 UPDATE dfc_private.tournament_terms_revision_candidate SET confirm_until=now()-interval '1 second' WHERE id=rev;
 PERFORM dfc_private.advance_tournament_terms_candidate(t);
 IF (SELECT state FROM dfc_private.tournament_terms_revision_candidate WHERE id=rev)<>'applied' OR NOT EXISTS(SELECT 1 FROM dfc_private.tournament_copa_cutover_candidate WHERE tournament_id=t) OR (SELECT signup_cancelled_at FROM public.dfc_z37_tournament_players WHERE tournament_id=t AND user_id=b) IS NULL THEN RAISE EXCEPTION 'VIP consent deadline or activation incorrect';END IF;
 IF (SELECT max_players FROM public.dfc_z37_tournaments WHERE id=t)<>7 THEN RAISE EXCEPTION 'Approved capacity not applied';END IF;
 SELECT id INTO STRICT cv FROM dfc_private.copa_vip_config_candidate WHERE tournament_id=t;
 IF (SELECT points_per_pass FROM dfc_private.copa_vip_config_candidate WHERE id=cv)<>5 OR (SELECT target_points FROM dfc_private.copa_vip_level_candidate WHERE config_id=cv AND vip_level=1)<>5000 THEN RAISE EXCEPTION 'VIP version differs from agreed terms';END IF;
 PERFORM set_config('fixture.uid',b::text,true);
 FOR item IN SELECT id FROM dfc_private.tournament_refund_receipt_candidate WHERE tournament_id=t AND user_id=b LOOP PERFORM public.dfc_web_claim_tournament_refund_candidate(item);PERFORM public.dfc_web_claim_tournament_refund_candidate(item);END LOOP;
 IF (SELECT balance FROM public.rf_profiles WHERE id=b)<>110 OR (SELECT balance FROM public.fixture_diamond_wallet WHERE user_id=b)<>105 THEN RAISE EXCEPTION 'No-response refund incorrect';END IF;
 RAISE NOTICE 'PASS existing tournament VIP terms pending, immutable acceptance, no second charge, expiry refund, new Copa activation';
END $$;
ROLLBACK;
