-- Corrección 03/38: mínimo privilegio de RPC de Dominó.
-- Se mantienen catálogos públicos y rutas de clientes autenticados.
REVOKE EXECUTE ON FUNCTION public.rf_domino_cleanup_stale_v184(integer) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.rf_domino_maybe_start_hand_v11(bigint) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.rf_domino_next_user_v11(bigint,integer) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.rf_domino_012x_track_empty() FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_on_join_v17() FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.rf_domino_emit_event_v12() FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.rf_domino_012n_match_state(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_012n_mode_data() FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_012n_set_mode(smallint,text,integer,integer,integer) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_avatar_v17(integer,text) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_claim_v17() FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_config_v17(integer,text,text,integer,boolean) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_instance_v18(bigint,integer,text) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_template_v18(integer,text,integer,text) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_tick_v17(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_tick_v18(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_bot_transfer_v18(text,numeric,text,uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_finish_shuffle_v012d(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_finish_shuffle_v012h(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_last_win_scene_v012f(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_progress_v012g(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.rf_domino_progress_v012h(bigint) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.dfc_z29_mark_exit_after_hand() FROM PUBLIC,anon,authenticated;
NOTIFY pgrst,'reload schema';
