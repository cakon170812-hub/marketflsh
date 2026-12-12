-- Corrección 02/38: la acción automática solamente puede ejecutarla el motor autorizado.
-- rf_domino_tick_v11 verifica el reloj, ausencia, consentimiento de autojuego y bots.
-- Los RPC de jugadas manuales y el motor conservan sus permisos y reglas existentes.
REVOKE EXECUTE ON FUNCTION public.rf_domino_auto_action_v11(bigint,uuid) FROM PUBLIC,anon,authenticated;
NOTIFY pgrst, 'reload schema';
