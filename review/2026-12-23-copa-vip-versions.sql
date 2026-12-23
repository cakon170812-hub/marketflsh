-- REVIEW ONLY. Versioned admin rules for each existing table configuration and tournament.
-- The active hand must snapshot the version at start; existing player cups retain
-- their original target and reward. Not yet connected to the administration forms.
BEGIN;
CREATE TABLE dfc_private.copa_vip_config_candidate (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 normal_config_id smallint REFERENCES public.rf_domino_configs(id),
 points_config_id uuid REFERENCES public.dfc_z37_points_configs(id),
 tournament_id uuid REFERENCES public.dfc_z37_tournaments(id),
 points_per_pass bigint NOT NULL CHECK(points_per_pass>=0),
 level_count integer NOT NULL CHECK(level_count>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 created_by uuid NOT NULL,
 CHECK(num_nonnulls(normal_config_id,points_config_id,tournament_id)=1)
);
CREATE INDEX copa_vip_config_normal_candidate ON dfc_private.copa_vip_config_candidate(normal_config_id,id DESC) WHERE normal_config_id IS NOT NULL;
CREATE INDEX copa_vip_config_points_candidate ON dfc_private.copa_vip_config_candidate(points_config_id,id DESC) WHERE points_config_id IS NOT NULL;
CREATE INDEX copa_vip_config_tournament_candidate ON dfc_private.copa_vip_config_candidate(tournament_id,id DESC) WHERE tournament_id IS NOT NULL;
CREATE TABLE dfc_private.copa_vip_level_candidate (
 config_id bigint NOT NULL REFERENCES dfc_private.copa_vip_config_candidate(id),
 vip_level integer NOT NULL CHECK(vip_level>0),
 target_points bigint NOT NULL CHECK(target_points>0),
 reward_amount numeric(18,3) NOT NULL CHECK(reward_amount>=0),
 reward_currency text NOT NULL CHECK(reward_currency IN ('none','fc','diamonds')),
 PRIMARY KEY(config_id,vip_level),
 CHECK(reward_currency<>'none' OR reward_amount=0)
);
CREATE TABLE dfc_private.copa_vip_scope_candidate (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 user_id uuid NOT NULL,
 tournament_id uuid REFERENCES public.dfc_z37_tournaments(id)
);
CREATE UNIQUE INDEX copa_vip_personal_scope_candidate ON dfc_private.copa_vip_scope_candidate(user_id) WHERE tournament_id IS NULL;
CREATE UNIQUE INDEX copa_vip_tournament_scope_candidate ON dfc_private.copa_vip_scope_candidate(tournament_id,user_id) WHERE tournament_id IS NOT NULL;
CREATE TABLE dfc_private.copa_vip_path_candidate (
 scope_id bigint NOT NULL REFERENCES dfc_private.copa_vip_scope_candidate(id),
 vip_level integer NOT NULL,
 config_id bigint NOT NULL,
 reward_earned_at timestamptz,
 reward_claimed_at timestamptz,
 PRIMARY KEY(scope_id,vip_level),
 FOREIGN KEY(config_id,vip_level) REFERENCES dfc_private.copa_vip_level_candidate(config_id,vip_level),
 CHECK(reward_claimed_at IS NULL OR reward_earned_at IS NOT NULL)
);
ALTER TABLE dfc_private.copa_vip_config_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.copa_vip_level_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.copa_vip_scope_candidate ENABLE ROW LEVEL SECURITY;
ALTER TABLE dfc_private.copa_vip_path_candidate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE dfc_private.copa_vip_config_candidate,dfc_private.copa_vip_level_candidate,
 dfc_private.copa_vip_scope_candidate,dfc_private.copa_vip_path_candidate FROM PUBLIC,anon,authenticated;

-- Internal admin endpoint: call only via the future authenticated admin wrapper.
-- Each edit creates a version instead of editing previous goals or rewards.
CREATE OR REPLACE FUNCTION dfc_private.publish_copa_vip_config_candidate(
 p_normal smallint,p_points uuid,p_tournament uuid,p_pass bigint,p_levels jsonb
) RETURNS bigint LANGUAGE plpgsql SET search_path='' AS $function$
DECLARE uid uuid:=auth.uid(); config_id bigint; cfg_state text; n integer;
BEGIN
 IF uid IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN RAISE EXCEPTION 'Solo Administración' USING ERRCODE='42501'; END IF;
 IF num_nonnulls(p_normal,p_points,p_tournament)<>1 OR p_pass IS NULL OR p_pass<0
 OR jsonb_typeof(p_levels) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Configuración incompleta'; END IF;
 n:=jsonb_array_length(p_levels);
 IF n=0 THEN RAISE EXCEPTION 'Configura al menos un nivel VIP'; END IF;
 IF p_tournament IS NOT NULL THEN
  SELECT state INTO STRICT cfg_state FROM public.dfc_z37_tournaments WHERE id=p_tournament FOR UPDATE;
  IF cfg_state<>'draft' THEN RAISE EXCEPTION 'Los torneos publicados requieren el flujo de confirmación de condiciones'; END IF;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('dfc-vip-config:'||coalesce(p_normal::text,p_points::text,p_tournament::text),0));
 IF EXISTS(
  SELECT 1 FROM jsonb_array_elements(p_levels) WITH ORDINALITY x(item,n)
  WHERE jsonb_typeof(item) IS DISTINCT FROM 'object'
  OR NOT coalesce((item->>'target_points')~'^[1-9][0-9]{0,17}$',false)
  OR NOT coalesce((item->>'reward_amount')~'^[0-9]{1,15}([.][0-9]{1,3})?$',false)
  OR coalesce(item->>'reward_currency','') NOT IN ('none','fc','diamonds')
 ) THEN RAISE EXCEPTION 'Revisa metas y recompensas VIP'; END IF;
 INSERT INTO dfc_private.copa_vip_config_candidate(normal_config_id,points_config_id,tournament_id,points_per_pass,level_count,created_by)
 VALUES(p_normal,p_points,p_tournament,p_pass,n,uid) RETURNING id INTO config_id;
 INSERT INTO dfc_private.copa_vip_level_candidate(config_id,vip_level,target_points,reward_amount,reward_currency)
 SELECT config_id,x.n::integer,(item->>'target_points')::bigint,(item->>'reward_amount')::numeric,item->>'reward_currency'
 FROM jsonb_array_elements(p_levels) WITH ORDINALITY x(item,n);
 RETURN config_id;
END;
$function$;
REVOKE ALL ON FUNCTION dfc_private.publish_copa_vip_config_candidate(smallint,uuid,uuid,bigint,jsonb) FROM PUBLIC,anon,authenticated;

-- Read only derived status, using saved goal versions. Does not award automatically.
CREATE OR REPLACE FUNCTION dfc_private.copa_vip_path_status_candidate(p_scope bigint,p_net bigint)
 RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $function$
 WITH levels AS (
  SELECT p.vip_level,l.target_points,
   sum(l.target_points) OVER(ORDER BY p.vip_level) AS cumulative
  FROM dfc_private.copa_vip_path_candidate p JOIN dfc_private.copa_vip_level_candidate l
   ON l.config_id=p.config_id AND l.vip_level=p.vip_level WHERE p.scope_id=p_scope
 ), current_status AS (
  SELECT coalesce(max(vip_level) FILTER(WHERE cumulative<=p_net),0) AS vip,
   coalesce(max(cumulative) FILTER(WHERE cumulative<=p_net),0) AS completed
  FROM levels
 )
 SELECT jsonb_build_object('vip',s.vip,'progress',p_net-s.completed,
  'target',(SELECT target_points FROM levels WHERE vip_level=s.vip+1))
 FROM current_status s;
$function$;
REVOKE ALL ON FUNCTION dfc_private.copa_vip_path_status_candidate(bigint,bigint) FROM PUBLIC,anon,authenticated;
COMMIT;
