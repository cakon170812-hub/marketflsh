
-- Test-only view over the already-gated, exact synthetic fixture board.
DO $safe$ BEGIN
 IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'FIXTURE_ONLY';END IF;
END $safe$;
CREATE FUNCTION public.fixture_app_points_view(p_table bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE
 a uuid:=auth.uid();
 p dfc_private.fixture_api_policy;
 m public.dfc_z37_points_matches;
 q public.dfc_z37_points_configs;
 owned public.rf_domino_seats;
 h public.rf_domino_hands;
 players jsonb;
 seats jsonb;
 pots jsonb;
BEGIN
 IF a IS NULL OR p_table<>51 OR NOT EXISTS(SELECT FROM dfc_private.fixture_api_gate WHERE enabled) THEN
  RETURN jsonb_build_object('state','not_available');
 END IF;
 SELECT * INTO p FROM dfc_private.fixture_api_policy WHERE table_id=p_table;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','not_available');END IF;
 SELECT * INTO m FROM public.dfc_z37_points_matches WHERE id=p.match_id AND config_id=p.config_id AND engine_table_id=p_table;
 IF NOT FOUND OR m.state NOT IN ('waiting','playing','settled') THEN
  RETURN jsonb_build_object('state','not_available','reason','missing_policy_match_or_status','match_state',m.state);
 END IF;
 SELECT * INTO q FROM public.dfc_z37_points_configs WHERE id=p.config_id;
 SELECT s.* INTO owned FROM public.rf_domino_seats s
 JOIN public.dfc_z37_points_participants part ON part.match_id=m.id AND part.user_id=s.user_id AND part.charged
 WHERE s.table_id=p_table AND s.user_id=a AND s.state='active';
 SELECT * INTO h FROM public.rf_domino_hands WHERE table_id=p_table AND status IN('shuffling','playing') ORDER BY id DESC LIMIT 1;
 -- Public seat markers only; read the caller's own float for their seat.
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',s.id,'seat_no',s.seat_no,'user_id',s.user_id,'state',s.state,
   'display_name','Jugador de prueba','table_balance',case when s.user_id=a then s.table_balance else null end) ORDER BY s.seat_no),'[]'::jsonb),
  coalesce(jsonb_agg(jsonb_build_object('seat',s.seat_no,'user_id',s.user_id,'points',0) ORDER BY s.seat_no),'[]'::jsonb)
 INTO seats,players FROM public.rf_domino_seats s WHERE s.table_id=p_table AND s.is_ready;
 SELECT jsonb_build_object('fc',coalesce((SELECT sum(amount) FROM public.dfc_z37_points_fc_reserves WHERE match_id=m.id AND status='reserved'),0),
                           'diamonds',coalesce((SELECT sum(amount) FROM public.dfc_z37_points_diamond_reserves WHERE match_id=m.id AND state='reserved'),0))
 INTO pots;
 RETURN jsonb_build_object('state',m.state,'exact_table_id',p_table,'match_id',m.id,'owned_seat_id',owned.id,'owned_by',owned.user_id,
  'last_move_id',coalesce((SELECT max(id) FROM public.rf_domino_moves WHERE hand_id=h.id),0),
  'own_custody',CASE WHEN owned.id IS NULL THEN NULL ELSE jsonb_build_object('fc',owned.table_balance,
    'diamonds',(SELECT balance FROM public.dfc_z16_table_diamond_wallet WHERE seat_id=owned.id AND table_id=p_table AND user_id=a)) END,
  'own_principal',(SELECT jsonb_build_object('fc',prof.balance,'diamonds',wallet.balance) FROM public.rf_profiles prof JOIN public.dfc_diamond_wallet_z9 wallet ON wallet.user_id=prof.id WHERE prof.id=a),
  'snapshot',jsonb_build_object('me',a,'seats',seats,'config',jsonb_build_object('id',51,'name',q.name,'mode','normal'),
    'hand',CASE WHEN h.id IS NULL THEN NULL ELSE jsonb_build_object('id',h.id,'table_id',p_table,'status',h.status,'board',coalesce(h.board,'[]'),
    'my_tiles',coalesce((SELECT tiles FROM public.rf_domino_hand_players WHERE hand_id=h.id AND user_id=a AND NOT left_table),'[]'::jsonb),'pot',pots->'fc','pot_diamonds',pots->'diamonds','turn_user_id',h.turn_user_id,'play_starts_at',h.play_starts_at) END),
  'scoreboard',jsonb_build_object('config_id',q.id,'table_name',q.name,'match_id',m.id,'state',m.state,'capacity',q.players,'target',m.target_points,
    'victory_manual',true,'victory_auto',false,'server_time',clock_timestamp(),
    'replay_deadline',CASE WHEN m.state='settled' THEN clock_timestamp()+interval '30 seconds' END,
    'replay_opens',CASE WHEN m.state='settled' THEN clock_timestamp()-interval '1 second' END,
    'players',players,'can_join',m.state='waiting' AND owned.id IS NULL,'live_pot_fc',pots->'fc','live_pot_diamonds',pots->'diamonds',
    'entry_terms',jsonb_build_object('scoring_mode',m.scoring_mode,'players',q.players,'target_points',m.target_points,'entry_fc',m.entry_fc,'entry_diamonds',m.entry_diamonds)));
END $f$;
REVOKE ALL ON FUNCTION public.fixture_app_points_view(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fixture_app_points_view(bigint) TO dfc_fixture_points_client;
