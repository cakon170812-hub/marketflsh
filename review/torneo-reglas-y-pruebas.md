# DOMINÓ FLASH COIN — Torneos: diagnóstico y reglas de revisión
Fecha: 11 de diciembre de 2026. Base main: 874d5d7d23e0b1c2418d9b8f980cf812e9e9d382.
**Sin nueva versión oficial, sin publicación web u OTA, sin conexión ni escrituras en la base pausada.**
## Reglas que deben conservarse
1. Registro con fecha y cierre; ventana de entrada de 3 minutos editable. Si no alcanza el mínimo confirmado, cancelar y devolver las inscripciones efectivamente cobradas. Ausentes o quienes rechazan entrar: devolver una sola vez. Si ya juega otra mesa, verificar el flujo Sí/No y que no se ocupe silla en dos mesas simultáneamente.
2. Diamantes del torneo separados; saldo negativo solo hasta límite configurado. Cobro por pase y cuota por mano; aumentar según configuración, avisar antes de la nueva cuota. Usar lógica por puntos y cerrar cada mano antes de mover o eliminar jugadores.
3. Mesas balanceadas de 2–4 participantes; no separar parejas para llenar otras mesas mientras queden más de cuatro participantes; excepción: reunir a los últimos hasta cuatro en la mesa final. Rescatar mesas solitarias; mover después de finalizar mano. No redistribuir mientras exista una ventana de recompra.
4. Recompras: 0, 1 o 2 paquetes según configuración; admitir uno o dos dentro del cupo. Comprobar saldo de FC, precio y contenido vigentes; un identificador de solicitud, un débito y un abono. No reabrir plazo tras recuperación parcial. Solo permitir continuar si se cumple mínimo y próxima cuota no excede límite negativo.
5. Eliminación: liberar silla, mostrar aviso y registrar posición, saldo, orden y nivel en que quedó eliminado. Ranking por saldo; empates resueltos según reglas de mesa y orden de eliminación para los eliminados. Validar la fórmula de posición con bajas y devoluciones.
6. Premios: hasta 10 puestos configurables, premio garantizado reservado para torneo gratis, comisión de inscripción configurable; 50 % de recompra al bote como valor acordado (actual UI lo ofrece como valor inicial editable). Validar presupuesto, distribución y acreditación única del premio antes de liberar.
7. Mantener UI, modos ajenos al torneo y versión Android oficial sin cambios.
## Hallazgos estáticos
- `sql/z40_tournament_engine_continuity.sql`: asigna mesas equilibradas; planifica fusión final, rescate de jugador único y movimientos desde mesa de tres conservando pareja. Tras una recompra, restaura estado solo por saldo mínimo, mientras la función de fin de mano también exige financiar siguiente cuota sin rebasar límite negativo.
- `sql/z40_tournament_elimination_level.sql`: contiene otra definición de `finish_tournament_table_round` con nivel histórico en evento. En ambas, la selección de candidatos no incluye necesariamente jugadores ya en ventana de recompra si dejan de cumplir los criterios de selección. El borrador conserva registro del nivel e incorpora reevaluación de ambas condiciones; no cambia duración de 30 s.
- Dos definiciones de la misma función: confirmar qué está instalada y preservar todos los cambios antes de aplicar; verificar nivel cuando el jugador cambia de mesa, pues la fórmula visible usa manos por mesa.
- `sql/z40_tournament_entry_reconciliation.sql`: contiene cierre y devolución a ausentes; probar bajo concurrencia, en especial cancelación por mínimo y devolución repetida.
- `z37-admin.js`: permite FC y gratuito, máximo dos paquetes, 1–10 premios, 50 % de recompra por defecto editable. El formulario actual envía entry_diamonds=0. La antigua opción de inscripción con diamantes no se restablece sin confirmar la regla vigente.
- Ranking/premios: las funciones de finalización no están completas en los SQL revisados; no afirmar que el reparto esté validado ni reescribir funciones desconocidas.
## Archivos de revisión
- `torneo-recompras-borrador.sql`: candidato con dos funciones; lleva BEGIN/ROLLBACK para evitar persistencia accidental al ejecutar completo. No migración de producción. Comparar definiciones exactas de producción, dependencias y condiciones de bloqueo, y probar en entorno aislado.
- `torneo-contrato.test.cjs`: simulación offline independiente, 18 comprobaciones correctas, incluida asignación para 199 cantidades de jugadores (2 a 200). Ejecutar `node review/torneo-contrato.test.cjs`. No ejecuta SQL ni demuestra integridad financiera.
## Pruebas pendientes tras reactivación
- Obtener definiciones reales de helpers, permisos, restricciones, tablas, índices y versiones de funciones. Validar el significado exacto del mínimo, el cálculo de cuota y posibles NULL, y si deben preservarse otras funciones modificadas.
- Inscripción duplicada, cancelación, saldo insuficiente, entrada simultánea, rechazo y ausencia; igualdad entre importe debitado y devuelto, sin doble movimiento.
- 2, 3, 4, 5, 7, 9 y más participantes: ocupación, redistribución tras mano, jugador ausente y ningún doble asiento; ventanas de recompra concurrentes.
- Recompra parcial, exacta, insuficiente tras último paquete, vencida, repetida con igual solicitud y repetida con parámetros distintos; comprobar ambos límites, recibos y movimientos del ledger bajo concurrencia.
- Cuotas crecientes y avisos, límite exacto/por debajo, historial de nivel tras cambio de mesa, rango de puestos correcto.
- Final por saldo, empate real en mesa, orden de salida, cálculo de bote/50 %, comisión, reserva garantizada, premios de puestos 1–10 y acreditación una sola vez; comprobar que cierre no deja jugadores ni mesas bloqueadas.
- Pruebas reales con datos ficticios en entorno separado antes de cualquier cambio oficial. No usar balances reales para pruebas.
