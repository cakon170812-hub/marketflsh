-- PRUEBA AISLADA: finaliza con ROLLBACK. No ejecutar como migración.
BEGIN;
CREATE TEMP TABLE z4016_admin_test(modality text,result text);
DO $$
DECLARE leader uuid; mode text; cfg smallint; req uuid; tid bigint; p uuid; rules jsonb; tr uuid; tournament jsonb;
BEGIN
 SELECT id INTO STRICT leader FROM public.rf_profiles WHERE role='leader' LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',leader::text,true);
 FOREACH mode IN ARRAY ARRAY['normal','paid_pass'] LOOP
  req:=gen_random_uuid();
  cfg:=public.dfc_z407_admin_create_domino_config('Prueba aislada Z4016 '||mode,mode,1,req);
  IF cfg<>public.dfc_z407_admin_create_domino_config('Prueba aislada Z4016 '||mode,mode,1,req) THEN RAISE EXCEPTION 'Duplicó creación'; END IF;
  IF EXISTS(SELECT 1 FROM public.rf_domino_configs WHERE id=cfg AND active) THEN RAISE EXCEPTION 'Nació habilitada'; END IF;
  tid:=(public.dfc_z405_admin_domino_control(cfg,NULL,'enable')->>'table_id')::bigint;
  IF NOT dfc_private.z4014_public_regular_table(tid) THEN RAISE EXCEPTION 'No habilitó'; END IF;
  PERFORM public.rf_domino_admin_save_config_v012(cfg,'Prueba editada Z4016 '||mode,mode,1,1,0,0,1,20,8,false);
  IF NOT dfc_private.z4014_public_regular_table(tid) THEN RAISE EXCEPTION 'Guardar apagó mesa'; END IF;
  PERFORM public.dfc_z405_admin_domino_control(cfg,tid,'disable');
  IF dfc_private.z4014_public_regular_table(tid) THEN RAISE EXCEPTION 'No deshabilitó'; END IF;
  PERFORM public.dfc_z405_admin_domino_control(cfg,NULL,'archive');
  IF NOT EXISTS(SELECT 1 FROM dfc_private.z405_archived_domino_configs WHERE config_id=cfg) THEN RAISE EXCEPTION 'No archivó'; END IF;
  INSERT INTO z4016_admin_test VALUES(mode,'crear, editar, habilitar, deshabilitar, archivar');
 END LOOP;
 rules:='{"name":"Prueba aislada Z4016 puntos","players":4,"target_points":200,"entry_fc":0,"entry_diamonds":0,"admin_pct":0,"diamond_admin_pct":0,"pass_fee_fc":0,"min_pass_balance_fc":0,"bots_allowed":false,"allow_short_start":true}'::jsonb;
 p:=public.dfc_z37_admin_save_points(rules);
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_catalog_terms() WHERE id=p) THEN RAISE EXCEPTION 'Puntos nació visible'; END IF;
 PERFORM public.dfc_z405_admin_points_control(p,'enable');
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_catalog_terms() WHERE id=p) THEN RAISE EXCEPTION 'Puntos no habilitó'; END IF;
 PERFORM public.dfc_z37_admin_save_points(rules||jsonb_build_object('id',p,'target_points',250,'enabled',false));
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_catalog_terms() c WHERE id=p AND (terms->>'target_points')::int=250) THEN RAISE EXCEPTION 'Puntos guardado incorrecto'; END IF;
 PERFORM public.dfc_z405_admin_points_control(p,'disable');
 IF EXISTS(SELECT 1 FROM public.dfc_z37_points_catalog_terms() WHERE id=p) THEN RAISE EXCEPTION 'Puntos no deshabilitó'; END IF;
 PERFORM public.dfc_z405_admin_points_control(p,'archive');
 INSERT INTO z4016_admin_test VALUES('points','crear, editar, habilitar, deshabilitar, archivar');
 tournament:=jsonb_build_object('name','Prueba aislada Z4016 torneo','description','Prueba temporal','artwork_key','gold_blue','starts_at',now()+interval '2 days','registration_closes_at',now()+interval '1 day','entry_fc',1,'entry_diamonds',0,'guaranteed_fc',0,'signup_admin_pct',0,'paid_places',1,'prize_pct',jsonb_build_array(100),'entry_minutes',3,'min_players',2,'diamond_initial',100,'diamond_pass_cost',1,'diamond_minimum',10,'rebuy_fc',0,'rebuy_diamonds',100,'rebuy_max',2,'rebuy_prize_pct',50,'card_expiry_days',30,'max_negative_diamonds',0,'hand_fee_start',0,'hand_fee_cap',0,'hand_fee_step',1,'hand_fee_every',5,'visible',false);
 tr:=public.dfc_z37_admin_save_tournament(tournament);
 IF EXISTS(SELECT 1 FROM public.dfc_z39_public_tournament_signups() WHERE id=tr) THEN RAISE EXCEPTION 'Torneo nació visible'; END IF;
 PERFORM public.dfc_z405_admin_tournament_visibility(tr,true);
 IF NOT EXISTS(SELECT 1 FROM public.dfc_z39_public_tournament_signups() WHERE id=tr) THEN RAISE EXCEPTION 'Torneo no habilitó'; END IF;
 PERFORM public.dfc_z37_admin_save_tournament(tournament||jsonb_build_object('id',tr,'visible',true,'description','Editada'));
 PERFORM public.dfc_z405_admin_tournament_visibility(tr,false);
 IF EXISTS(SELECT 1 FROM public.dfc_z39_public_tournament_signups() WHERE id=tr) THEN RAISE EXCEPTION 'Torneo no ocultó'; END IF;
 PERFORM public.dfc_z39_admin_remove_tournament(tr);
 INSERT INTO z4016_admin_test VALUES('tournament','crear, editar, habilitar, deshabilitar, archivar');
END $$;
SELECT * FROM z4016_admin_test;
ROLLBACK;