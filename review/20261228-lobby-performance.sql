-- Candidate only: deploy following integration tests. No balance writes.
-- Visibility equivalence checked against 157 existing tables (0 differences).
BEGIN;
CREATE OR REPLACE FUNCTION public.rf_domino_get_lobby_v11()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  outj jsonb;
begin
  if auth.uid() is null then raise exception 'Sesión requerida'; end if;

  WITH cfg AS MATERIALIZED (
  SELECT c.*, dfc_private.z405_regular_config(c.id) AND NOT EXISTS(SELECT 1 FROM dfc_private.z405_archived_domino_configs a WHERE a.config_id=c.id) AS regular
  FROM public.rf_domino_configs c
 ), flags AS MATERIALIZED (
 SELECT t.id,t.config_id,t.table_no,coalesce(c.active AND c.regular AND coalesce(m.is_visible,true) AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012r_created_tables z WHERE z.table_id=t.id AND z.retired_at IS NOT NULL) AND (c.mode='paid_pass' OR coalesce(m.game_mode,'normal')='normal'),false) AS public_visible
 FROM public.rf_domino_tables t JOIN cfg c ON c.id=t.config_id LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id
 )
  select jsonb_build_object(
    'configs',coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',c.id,'name',c.name,'mode',c.mode,'min_entry',c.min_entry,
          'hand_stake',c.hand_stake,'commission_pct',c.commission_pct,
          'pass_fee',c.pass_fee,'min_continue_balance',c.min_continue_balance,
          'turn_seconds',c.turn_seconds,'shuffle_seconds',c.shuffle_seconds,'active',c.active
        ) order by c.id
      )
      from cfg c where c.active and c.regular
    ),'[]'::jsonb),
    'tables',coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id',t.id,'config_id',t.config_id,'table_no',t.table_no,'is_visible',t.public_visible,
          'players',(select count(*) from public.rf_domino_seats s where s.table_id=t.id and s.state='active'),
          'hand_status',(
            select h.status from public.rf_domino_hands h
            where h.table_id=t.id and h.status in ('shuffling','playing')
            order by h.id desc limit 1
          ),
          'playing',exists(
            select 1 from public.rf_domino_hands h
            where h.table_id=t.id and h.status in ('shuffling','playing')
          )
        ) order by t.config_id,t.table_no
      )
      from flags t
      where t.public_visible or exists(
        select 1 from public.rf_domino_seats zs where zs.table_id=t.id
        and zs.user_id=auth.uid() and zs.state in ('active','leave_after_hand')
      )
    ),'[]'::jsonb),
    'my_table',(
      select ds.table_id from public.rf_domino_seats ds
      where ds.user_id=auth.uid() and ds.state in ('active','leave_after_hand') limit 1
    ),
    'my_state',(
      select ds.state from public.rf_domino_seats ds
      where ds.user_id=auth.uid() and ds.state in ('active','leave_after_hand') limit 1
    )
  ) into outj;
  return outj;
end
$function$
;

CREATE OR REPLACE FUNCTION public.rf_domino_012o_table_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_tables jsonb;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'No autenticado'; END IF;
 WITH cfg AS MATERIALIZED (
  SELECT c.*, dfc_private.z405_regular_config(c.id) AND NOT EXISTS(SELECT 1 FROM dfc_private.z405_archived_domino_configs a WHERE a.config_id=c.id) AS regular
  FROM public.rf_domino_configs c
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'table_id',t.id,'config_id',t.config_id,
  'game_mode',CASE WHEN c.mode='paid_pass' THEN 'paid_pass' ELSE coalesce(m.game_mode,'normal') END,
  'points_target',coalesce(m.points_target,100),
  'points_seats_target',coalesce(m.points_seats_target,4),
  'capicua_bonus',coalesce(m.capicua_bonus,30),
  'pass_round_bonus',coalesce(m.pass_round_bonus,20),
  'theme',CASE WHEN c.mode='paid_pass' THEN 'gold'
    WHEN coalesce(m.game_mode,'normal')='points' THEN 'diamond' ELSE 'classic' END,
  'is_visible',coalesce(c.active AND c.regular AND coalesce(m.is_visible,true) AND NOT EXISTS(SELECT 1 FROM public.rf_domino_012r_created_tables z WHERE z.table_id=t.id AND z.retired_at IS NOT NULL) AND (c.mode='paid_pass' OR coalesce(m.game_mode,'normal')='normal'),false),
  'entry_stake',greatest(c.min_entry,coalesce(m.entry_stake,c.hand_stake)),
  'commission_pct',coalesce(m.commission_pct,c.commission_pct),
  'config_min_entry',c.min_entry,'config_hand_stake',c.hand_stake,
  'config_name',c.name,'paid_pass',c.mode='paid_pass') ORDER BY t.config_id,t.id),'[]'::jsonb)
 INTO v_tables FROM public.rf_domino_tables t
 JOIN cfg c ON c.id=t.config_id
 LEFT JOIN public.rf_domino_012o_table_modes m ON m.table_id=t.id;
 RETURN v_tables;
END $function$
;
COMMIT;
