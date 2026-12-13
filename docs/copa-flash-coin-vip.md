# Copa Flash Coin VIP — especificación de desarrollo
Estado: diseño, sin despliegue ni cambios de saldos. 2026-12-12.

## Reglas confirmadas por Julio
- Copa personal acumulativa de 10,000 puntos, con llenado de líquido y celebración al rebosar.
- Por gane y Pintintín: exclusivamente el ganador de la mano obtiene la puntuación real de las fichas del resultado. Ejemplo: 5 puntos -> +5, no importe fijo. El resultado actual de la web suma los puntos restantes de las fichas de la mano; usar el mismo valor confirmado por servidor.
- Por puntos: exclusivamente el ganador definitivo de la partida recibe su puntuación final completa, incluso si supera la meta (200 -> 220 acredita 220). No acreditar manos intermedias ni puntos de perdedores.
- Cada copa completada habilita reclamar diamantes (ejemplo 5, editable). Conservar sobrantes, sin perder puntos.
- VIP de copa independiente del VIP de diamantes existente; un nivel por copa completa, hasta VIP 10. Beneficio periódico VIP 10 configurable y habilitable/deshabilitable por administrador: diario, semanal, mensual o intervalo personalizado.
- Administración elige independientemente para cada copa y el VIP 10: diamantes, Flash Coin directo o Cofre Flash Coin, con importe editable. Se usa la cartera administrativa correspondiente, con transacción única, auditada; sin acuñar saldo adicional. Los cofres se reservan al emitir, se reclaman en el sistema existente y devuelven la reserva a Administración si vencen. Cada copa ya obtenida conserva su importe y tipo de premio.

- Parejas de cuatro jugadores: cada miembro ganador recibe íntegra la misma puntuación (por ejemplo, 220 para cada uno), nunca se divide y los perdedores reciben cero.

## Diseño técnico preliminar
- Recibos de puntos inmutables por usuario y origen (mano o partida); deduplicar por ID de origen y usuario.
- Por puntos: usar transición de partida playing -> settled y ganador definitivo, conservando total real. Nunca contabilizar eventos de mano por separado en esta modalidad.
- Por gane/Pintintín: usar resultado settled válido del motor y suma de pips del resultado; no usar monto FC ni diamantes como puntos.
- Excluir manos canceladas, bots y eventos sin ganador. Las pantallas solo leen resultados validados; cliente nunca envía puntajes propios.
- Recompensa por ciclo reclamada una sola vez, con ID estable, bloqueo por usuario y validación de fondos. Si la cartera no alcanza, conservar derecho pendiente.
- Separar puntos de copa de saldo, historial de juego, VIP antiguo y premios de torneo.
- Usar el puntaje íntegro del equipo ganador para cada miembro de la pareja; incluir los torneos por ganador individual.
- Visual dorado con vaso transparente y líquido azul, indicador x/10,000, nivel, celebración y botón de reclamar.

## Torneos confirmados
- Los torneos también aportan puntos: acreditar el total real de fichas de cada mano ganada al vencedor individual, no saldos de diamantes ni posiciones. La modalidad de torneo clasifica por jugador, no por pareja.

## Contadores personales
- Inicio: copa de cristal transparente con líquido proporcional al progreso, VIP, puntos históricos y avance hacia la próxima copa.
- Mesa: indicador compacto personal con puntos históricos confirmados, separado del marcador de la partida. Actualización aproximada cada 3 segundos en juego, 12 en Inicio, al cambiar de pantalla y al volver a la aplicación. Oculto en modo espectador y cuando la Copa está desactivada.
- No mostrar puntos de otra cuenta: borrar el estado al cambiar la sesión. No enviar puntuación desde el cliente.

## Rediseño superior e inferior (solicitado por Julio)
- Franja superior: logotipo moderno DOMINÓ FLASH COIN, marcador de diamantes con réplica del tarro y su líquido, moneda Flash Coin con saldo, y marcador de puntos con copa de cristal y VIP. Los tres marcadores flotan directamente sobre el arte del portal, sin rectángulos, bordes ni fondos propios. Usa los saldos ya consultados por la app, sin crear otras carteras. Cada marcador abre su acción original.
- Cartera, notificaciones y acceso administrativo agrupados al lado de la franja; mantener los accesos laterales y el carrusel.
- Barra inferior de cuatro botones a todo el ancho, pegada al borde inferior y lateral respetando las áreas seguras del teléfono. Conservar colores y navegación. Ajustar al modo vertical/horizontal.

## Z40.32 — solicitud 13 de diciembre
- Misma copa de cristal en Inicio y mesa; líquido proporcional al progreso histórico. El importe de puntos disponibles es independiente de los históricos y del nivel VIP. Al detectar un aumento confirmado durante el juego, mostrar bola y explosión hacia la copa antes de actualizar el marcador. La animación no concede puntos.
- Panel compacto de espera y carga compartido entre las modalidades, sin superponer resultados; conserva los estados y reglas del motor.
- Tienda virtual: precio por diamante editable, mínimo, paquetes editables y canje personalizado. El servidor valida el precio, bloquea el saldo, reserva diamantes de Administración y crea una única tarjeta en el sistema existente; el usuario reclama desde Inicio o Notificaciones. Historial administrativo y transacciones idempotentes. La compra no reinicia la copa ni el VIP.
- SQL incremental en sql/cup_shop_staged_disabled.sql, pendiente de comprobar el esquema vivo y ejecutar pruebas de permisos, canje simultáneo, cofres y notificaciones. La tienda permanece desactivada hasta que se configure y verifique.

- Acceso compacto Jugar sin internet alineado a la izquierda inmediatamente sobre el carrusel de modalidades, en vertical y horizontal. Mantener la protección de asiento en línea.
