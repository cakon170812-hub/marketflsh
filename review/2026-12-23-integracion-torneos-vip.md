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

Solo existe el candidato de cupos en esta rama al momento de redactar este documento. No se han ejecutado las pruebas de integración contra una base aislada ni se ha cambiado producción.
