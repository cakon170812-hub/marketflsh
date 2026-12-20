
DO $guard$ BEGIN IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'Review database required'; END IF;END $guard$;
CREATE FUNCTION public.rf_is_leader(p_uid uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog
AS $role$ SELECT p_uid='00000000-0100-0000-0000-000000000001'::uuid $role$;
CREATE ROLE regular_fixture_untrusted NOLOGIN;
SET LOCAL ROLE regular_fixture_untrusted;
DO $acl$
BEGIN
 BEGIN
  PERFORM dfc_regular_money_v1.authorize_start(1,1,'both');
  RAISE EXCEPTION 'private API escaped role boundary';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $acl$;
RESET ROLE;
DO $smoke$
DECLARE u uuid:='00000000-0100-0000-0000-000000000001'; v uuid:='00000000-0100-0000-0000-000000000002'; n bigint;
BEGIN
 IF EXISTS(SELECT FROM dfc_regular_money_v1.binding) OR EXISTS(SELECT FROM dfc_regular_money_v1.reserve)
 OR EXISTS(SELECT FROM dfc_regular_money_v1.event) THEN RAISE EXCEPTION 'candidate is not inert'; END IF;
 BEGIN
  UPDATE dfc_regular_money_v1.rollout SET enabled=true;
  RAISE EXCEPTION 'rollout can activate without release change';
 EXCEPTION WHEN check_violation THEN NULL; END;
 INSERT INTO public.rf_domino_configs(id,name,mode,min_entry,min_continue_balance,hand_stake,pass_fee,commission_pct,active)
 VALUES(991,'Hidden candidate smoke only','normal',0.3,0,0,0,0,false);
 INSERT INTO public.rf_domino_tables(id,config_id,table_no) VALUES(99001,991,1);
 INSERT INTO public.rf_domino_012o_table_modes(table_id,is_visible) VALUES(99001,false);
 INSERT INTO dfc_regular_money_v1.binding(table_id,config_id,created_by) VALUES(99001,991,u);
 INSERT INTO dfc_regular_money_v1.policy(table_id,revision,mode,min_fc,stake_fc,pass_fc,min_dia,stake_dia,pass_dia,commission_dia_pct,authored_by)
 VALUES(99001,1,'diamonds',0,0,0,6,1,3,12.5,u);
 PERFORM set_config('fixture.synthetic_actor',v::text,true);
 BEGIN
  PERFORM dfc_regular_money_v1.revise_hidden(99001,1,'both',2,.2,.45,6,1,3,12.5);
  RAISE EXCEPTION 'non-leader edited a bound policy';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'REGULAR_MONEY_LEADER_ONLY' THEN RAISE; END IF; END;
 PERFORM set_config('fixture.synthetic_actor',u::text,true);
 BEGIN
  PERFORM dfc_regular_money_v1.revise_hidden(1,1,'both',2,.2,.45,6,1,3,12.5);
  RAISE EXCEPTION 'legacy table converted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'REGULAR_MONEY_NO_BINDING' THEN RAISE; END IF; END;
 n:=dfc_regular_money_v1.revise_hidden(99001,1,'both',2,.2,.45,6,1,3,12.5);
 IF n<>2 OR NOT EXISTS(SELECT FROM dfc_regular_money_v1.policy WHERE table_id=99001 AND revision=1 AND mode='diamonds')
 OR NOT EXISTS(SELECT FROM dfc_regular_money_v1.policy WHERE table_id=99001 AND revision=2 AND mode='both')
 THEN RAISE EXCEPTION 'policy revision audit not preserved';END IF;
 BEGIN
  PERFORM dfc_regular_money_v1.revise_hidden(99001,1,'both',2,.2,.45,6,1,3,12.5);
  RAISE EXCEPTION 'stale configuration edit accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'REGULAR_MONEY_STALE_REVISION' THEN RAISE; END IF; END;
 BEGIN
  UPDATE dfc_regular_money_v1.policy SET stake_dia=2 WHERE table_id=99001 AND revision=2;
  RAISE EXCEPTION 'immutable policy overwritten';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'REGULAR_MONEY_IMMUTABLE' THEN RAISE; END IF; END;
 BEGIN
  PERFORM dfc_regular_money_v1.authorize_start(99001,2,'both');
  RAISE EXCEPTION 'bound terms enabled actual start';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'REGULAR_MONEY_ROLLOUT_DISABLED' THEN RAISE; END IF; END;
 IF EXISTS(SELECT FROM public.rf_domino_hands WHERE table_id=99001)
 OR EXISTS(SELECT FROM public.rf_domino_seats WHERE table_id=99001)
 OR EXISTS(SELECT FROM dfc_regular_money_v1.event)
 OR EXISTS(SELECT FROM dfc_regular_money_v1.hand_policy)
 THEN RAISE EXCEPTION 'inactive candidate moved funds/started hand';END IF;
END $smoke$;
