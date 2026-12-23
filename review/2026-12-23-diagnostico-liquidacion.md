# Revisión de liquidación y Copa — 23-dic
Consultas SELECT de diagnóstico en billalonarosme, sin DDL, sin modificar datos ni activar versiones.
- Estado de torneos en la consulta: 2 abiertos, 5 liquidados, 11 cancelados, ninguno en ejecución.
- 30 eventos históricos de crédito personal por manos de torneo: 621 puntos. No volver a acreditarlos ni descontarlos automáticamente.
- Sin filas en los registros nuevos de pases de Copa y manos gratuitas en el momento de la consulta.
- El motor final actual fija campeón por último grupo de eliminación y diamantes, no por puntos en el caso excepcional de eliminación conjunta.
- La clasificación de los demás puestos multiplica por 60/40 y trunca el saldo neto negativo a cero.
- La mano gratis solo registra el beneficio del receptor; no resta al jugador que pasa. Su score tiene CHECK cup>=0, y mantiene ponderación 60/40 también en la agrupación de más de cuatro jugadores.
- El motor de premios llama apply_tournament_copa_ranking_review antes de repartir. Hay que sustituir el flujo completo, no solo el texto del panel o una función aislada.
- cup_credit_standard_hand acredita directamente puntos de torneo en Copa personal; cup_credit_score descarta negativos; no activar liquidación final hasta excluir el crédito directo para torneos con el nuevo motor.
- El motor actual de cuota de diamantes entrega todo al ganador individual de la mano. No inferir equipo en torneo a partir de cuatro jugadores; preservar regla de modalidad y distinguir clasificación individual de premios por pareja si se habilitan.

## Archivos preparados
- 2026-12-23-copa-net-ledger.sql: agrega candidato privado para premios de mano/bonos con fuentes únicas y conserva pases netos; ranking compatible por puntos/diamantes.
- 2026-12-23-free-hand-signed.sql: candidato de cálculo signed de pases gratuitos desde el movimiento real y registro de cohorte fija.
- Sin activar: el registro de bonos debe provenir del motor de mano autoritativo. El neto final requiere agregar movimientos gratis una vez y conservar la clasificación de grupos antes de esos movimientos. El cálculo de la mano gratis solo lee partidas registradas y liquidadas. La mano gratis de campeón necesita quedar registrada también. No hay reemplazo completo de advance_tournament_final / advance_copa_free_hand_review / advance_parallel_tie_review ni de la acreditación personal.
- Validación SELECT de prueba ejecutada en PostgreSQL: 7 participantes posteriores al campeón (puntos 500 > 499 aunque el segundo posea 999 diamantes; empate real comparte puesto; deuda -10 > -20). Dos pases de 10 y premio de 30 producen -10, +50, -10; suma 30, solo el premio genera puntos.
- La consulta no instala ni prueba transaccionalmente ninguna función nueva. Validar DDL, concurrencia, RLS, integridad, liquidación idempotente, rebuy y compatibilidad de los dos torneos abiertos antes de publicar.
