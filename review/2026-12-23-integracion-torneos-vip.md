# Integración pendiente — torneos, bots y Copa VIP (23/12/2026)
Estado: rama de revisión; no publicar ni aplicar SQL en producción hasta probar el paquete integrado.

## A. Cupos
- Mínimo y máximo independientes, Configuración administrativa con rótulos claros.
- Usuarios y bots cuentan para el mínimo; se puede iniciar solo con bots.
- Cada inscripción ocupa una plaza; retiro antes de cierre libera la plaza.
- Bloqueo transaccional al inscribir, sin cambios retroactivos de cupo en torneos activos.
- Candidato inicial: `review/2026-12-23-torneo-cupos.sql` y `z37-admin.js`.

## B. Inscripciones y edición
- Cancelación antes del cierre de inscripción configurado; al cerrar, no se cancela voluntariamente y si no entra, autojuego.
- Reembolso íntegro en la moneda de origen (FC/diamantes/ambos), tarjeta reclamable sin vencimiento.
- Sin inscritos: edición libre. Con inscritos, cambios de condiciones requieren consentimiento explícito de cada usuario; notificación con Confirmar o Cancelar.
- Sin confirmación al cierre: cancelar y devolver lo aportado. Si aumenta el precio, cobrar solo la diferencia al confirmar con saldo suficiente; si disminuye, devolver diferencia en tarjeta.
- Versionar condiciones; deduplicar aceptación, cobro, devolución y liquidación. Impedir cambios silenciosos.
- Hallazgo: cancelación existe en UI y RPC; diamantes se devuelven directamente, no en tarjeta. Edición general bloqueada al salir de draft.

## C. Copa VIP
- Metas y recompensas administrativas por nivel/mesa según reglas de la modalidad; conservar saldo acumulado al cambiar de mesa.
- Puntos de las fichas (doble tres 6 + doble cuatro 8 + doble uno 2 = 16), conforme a la lógica de Pintintín.
- Total firmado (puede ser negativo), líquido azul vacío si hay deuda; ganancias amortizan deuda sin borrar saldo.
- El líquido muestra el avance del nivel actual, sobrantes al siguiente nivel; animación de cada ascenso en orden.
- Bajar de VIP por pérdida de puntos, no por edición administrativa de metas; nunca repetir premio de nivel ya alcanzado. Cofres de diamantes reclamables sin vencimiento.
- Mostrar nivel VIP junto al perfil. Se permite jugar en mesas de niveles inferiores.
- Transferir el cambio neto de puntos del torneo a la copa principal una sola vez al cierre completo, incluso eliminados.
- Hallazgo: RPC actual usa ciclos fijos de 10.000, crédito positivo solamente y premio general, no el nuevo modelo.

## D. Bots
- Catálogo administrativo por nombre/foto, crear muchos, identificados como bots para usuarios.
- Inscribir inmediatamente desde cada torneo, retirar individualmente antes del cierre, respetar cupos.
- Mismo perfil puede participar en torneos simultáneos, cada inscripción con identidad interna, fichas, turnos, puntos, diamantes, recompras y resultados independientes.
- Recompra habilitada y limitada individualmente por torneo; sin saldo o autorización, aplicar eliminación normal. Gastos desde cartera administrativa y premios a ella con historial de inversión/recuperación.
- Estrategia en todas las modalidades usando fichas propias, movimientos y pases públicos; sin manipular reparto, acceder a fichas ocultas ni otorgar ventajas administrativas; mismos procesos que usuarios reales.
- Hallazgo: existen tablas de plan de bots y de instancias para mesas, pero no está comprobado el flujo administrativo completo de inscripción de bots al torneo.

## E. Distribución
- Preferir nivel VIP igual, saldo de diamantes del torneo similar y puntos del torneo; si VIP diferente, priorizar diamantes restantes.
- No usar saldos personales para balancear; redistribuir solo después de liquidar la mano.
- Hallazgo: asignación inicial actual ordena por confirmación/hora de registro; falta el nuevo criterio.

## Pruebas de aceptación antes de publicar
1. Cupo al máximo: rechazar la siguiente inscripción sin cargo; dos solicitudes concurrentes para una plaza; cancelación libera la plaza.
2. Inscripciones FC, diamantes, ambas, gratis; cancelar antes/cerca/después del cierre; reclamar devolución dos veces desde distintas sesiones, debe acreditarse una vez.
3. Edición con/sin inscritos; subida/bajada de precio, saldo insuficiente, rechazo, ausencia de respuesta y cambios consecutivos.
4. Copa: 300 - 400 = -100; 5.001 para meta 5.000, sobrante 1; salto múltiple, descenso y reascenso, premio único y sin caducidad; cambio de mesa; liquidación de torneo repetida.
5. Mismo bot en varios torneos; no cruzar identidades ni balances; recompra individual, cartera insuficiente, retiros y premios.
6. Emparejamiento, desconexión, retorno, pase, cierre de mano, liquidación y desempates sin duplicación.
7. Validación de migraciones en base aislada, revisiones de permisos y RLS, pruebas integrales web/Android y publicación únicamente tras aprobación del resultado.

## F. Clasificación definitiva (regla más reciente)
- Mientras exista más de un jugador vigente, una mano sin liquidar o una ventana de recompra habilitada pendiente, no cerrar.
- Último jugador vigente con diamantes suficientes: campeón; un eliminado no puede desplazarlo por puntos.
- Excepción: todos los últimos jugadores quedan eliminados en el mismo cierre y nadie puede recomprar: entre ese último grupo, comparar puntos netos y después diamantes restantes. Empate exacto requiere mano sin apuesta de diamantes, con transferencia de puntos y bonos aplicables.
- Puestos restantes: puntos netos descendentes; diamantes como desempate; empate exacto exige jugar el desempate para los puestos con premio. No decidir por ID.
- Recomprar únicamente por saldo inferior al mínimo de la siguiente mano, cuando exista permiso, intentos y tiempo, antes del bloqueo de la mesa definitiva; no durante una mano ni para aumentar saldo suficiente.
- Candidatos nuevos: `review/2026-12-23-ranking-final.sql`, `review/tournament-final-ranking.js`, `review/tournament-final-ranking.test.js`.
- El campo active representa elegibilidad vigente verificada por el motor, no solamente diamantes > 0; last_group requiere registro persistente de la última eliminación conjunta. Ambos datos deben proceder del servidor, no del cliente.

## Estado comprobado de esta revisión
- SQL de cupos: corregido el bloque duplicado y la validación; protección de inscripción y reactivación. Al abrir un nuevo borrador exige máximo. La edición de cupos de torneos publicados necesita todavía flujo de consentimiento.
- 18 pruebas unitarias de referencia de clasificación y recompra pasaron; 25 comprobaciones de contrato de importes, 6 de cierre/tiempos, 14 de espectadores, 5 de modalidades por puntos pasaron localmente. No equivalen a pruebas con jugadores reales ni PostgreSQL.
- La interfaz de administración tiene aún el texto de ponderación antigua; no publicar hasta sustituir la clasificación real, sus textos y configuración.
- Ni el SQL de cupos ni el de ranking final han sido ejecutados en PostgreSQL en esta revisión. No se aplicó ninguna migración ni se cambió la plataforma oficial.
