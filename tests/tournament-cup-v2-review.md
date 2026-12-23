# Candidato de reglas del 23-dic
- Archivos de borrador: ranking por puntos netos y luego diamantes; ausencia humana al cierre de mano o partida.
- Sin migración aplicada, sin cambios de interfaz publicados. La función de ranking no se conecta todavía a los fondos, premios ni liquidación.
- Pruebas: 22 casos de modelo Node; 11 filas de clasificación SQL ejecutadas como SELECT sin modificar datos.
- Verificación HTML: heartbeat cuando mesa visible cada 4,2 s; la función llamada al abrir Inicio actualizaba el asiento activo aun fuera de la mesa. El borrador evita esa renovación. El umbral de ausencia 30 s es provisional, alineado con Por puntos, no detecta cierres instantáneos si el navegador no envía la señal.
- Pendientes críticos: confirmar recuperación de asiento/Inicio y reconexión en todas las modalidades; no desconectar torneos por inactividad; cubrir legado de partidas por puntos y carrera entre confirmación y salida; integrar puntuación real, bonos, pases de suma y resta, saldo VIP con signo, recompra final, todos los desempates, liquidación única y notificaciones.
- Decisión de premios: si un eliminado gana por puntos, definir origen de la bolsa de diamantes cuando el torneo no tiene inscripciones en diamantes. La función actual usa saldo del campeón para ese caso.
