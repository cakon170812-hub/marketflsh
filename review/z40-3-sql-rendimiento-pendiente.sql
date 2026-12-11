-- Z40.3 — CANDIDATO de rendimiento. NO EJECUTADO.
-- El proyecto destino mvwpbhhhspcaurjgsegz estaba INACTIVE; reactivación
-- bloqueada por facturas pendientes. Verificar esquema y EXPLAIN después de
-- reactivar Supabase. Ejecutar las sentencias CONCURRENTLY individualmente,
-- fuera de una transacción; no aplicar como migración transaccional.
-- No borra movimientos, saldos, premios ni historial.

-- La consulta dfc_z40_fc_visual_events filtra los últimos 20 segundos.
-- Estos índices permiten localizar movimientos y tranques recientes sin
-- recorrer primero todas las manos históricas de la mesa.
CREATE INDEX CONCURRENTLY IF NOT EXISTS dfc_z40_recent_money_moves_idx
 ON public.rf_domino_moves (created_at DESC, hand_id)
 WHERE amount > 0 AND action IN ('PASS','AUTO_PASS','WIN');

CREATE INDEX CONCURRENTLY IF NOT EXISTS dfc_z40_recent_tranque_awards_idx
 ON public.rf_domino_tranque_awards_v16 (created_at DESC, hand_id)
 WHERE amount > 0;

CREATE INDEX CONCURRENTLY IF NOT EXISTS dfc_z40_points_final_table_idx
 ON dfc_private.points_final_players (table_id, match_id, user_id);

-- Historial personal: preservar RLS y todos los movimientos.
CREATE INDEX CONCURRENTLY IF NOT EXISTS dfc_z40_wallet_user_date_idx
 ON public.rf_wallet_ledger (user_id, created_at DESC);

-- Inspección no destructiva tras crear índices: confirmar que estén válidos.
SELECT n.nspname, c.relname, i.indisvalid, i.indisready
FROM pg_index i JOIN pg_class c ON c.oid=i.indexrelid JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE c.relname IN ('dfc_z40_recent_money_moves_idx','dfc_z40_recent_tranque_awards_idx',
'dfc_z40_points_final_table_idx','dfc_z40_wallet_user_date_idx');

-- Ajustes candidatos de autovacuum: revisar métricas y ventanas de actividad.
-- No ejecutar todavía. Las tablas de eventos y movimientos tenían ~488840
-- y ~60378 tuplas muertas respectivamente en el diagnóstico del 10/12.
-- ALTER TABLE public.rf_domino_events SET (autovacuum_vacuum_scale_factor=0.05, autovacuum_analyze_scale_factor=0.02);
-- ALTER TABLE public.rf_domino_moves SET (autovacuum_vacuum_scale_factor=0.05, autovacuum_analyze_scale_factor=0.02);
-- VACUUM (ANALYZE) public.rf_domino_events;
-- VACUUM (ANALYZE) public.rf_domino_moves;

-- No modificar el ciclo de bots, los turnos ni la acreditación hasta disponer
-- de mediciones comparables y pruebas de las cuatro modalidades.
-- No eliminar índices duplicados sin verificar dependencias/constraints.
