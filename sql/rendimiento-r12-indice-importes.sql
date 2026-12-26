-- Índice parcial para importes visuales recientes. Ejecutar de forma concurrente
-- fuera de una transacción explícita, para evitar bloquear las jugadas en curso.
CREATE INDEX CONCURRENTLY IF NOT EXISTS dfc_perf_moves_recent_visual
 ON public.rf_domino_moves (created_at DESC, hand_id)
 WHERE amount > 0 AND action IN ('PASS','AUTO_PASS','WIN');
