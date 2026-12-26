-- DFC rendimiento: acelerar comprobaciones de visibilidad y premios de mesa por table_id.
-- No modifica reglas, saldos, datos históricos, ni la frecuencia de los trabajadores.
SET LOCAL lock_timeout = '2s';
CREATE INDEX IF NOT EXISTS dfc_perf_points_final_players_table_match
 ON dfc_private.points_final_players (table_id, match_id);
