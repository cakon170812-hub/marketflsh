# Plan de migración de moneda por mesa (no conectado)
 
Este prototipo solo prueba la presentación. No modifica `index.html`, ni se añade a ningún cargador, paquete OTA o APK. Por gane, Pintintín, Individual y Unidos son cuatro casos independientes. No se llama a Supabase ni a APIs de producción.

## Flujo existente que debe conservarse

- **Por gane y Pintintín:** el editor de líder y la vista previa de su configuración están en `index.html` (renderizador de tarjetas `dominoConfigModeLabel` y editar parámetros de mesa). Su entrada usa `#dominoBuyinPanel` con un solo slider/campo FC, y existen manejadores posteriores para actualizar la mesa, incorporarse y recargar. El modo de juego `normal` o `paid_pass` no es la moneda.
- **Por puntos (Individual y Unidos):** `z37-admin.js` ya tiene selector de bote Gratis/FC/diamantes/ambas y un costo por pase únicamente en FC. `z37-ui.js` usa `promptPointsFunding` para mostrar aporte, recarga al saldo y disponibilidad, y `joinPoints` para elegir RPC. Hoy revela diamantes como línea, pero la recarga editable es FC. El modo de puntuación tampoco debe confundirse con la moneda.
- **Pantalla de bote:** `table-pots.js` ya separa FC y diamantes en un indicador compartido; en partidas normales lee `hand.pot` y `pot_diamonds` o `diamond_pot`; en puntos lee `live_pot_fc` y `live_pot_diamonds` o sus equivalentes cerrados. No sumar unidades entre sí ni sustituir un monto no recibido por cero. Mantener primera la delegación de Torneos.

## Contrato orientativo para próxima fase

Cotización contiene identidad de configuración/mesa, `mode` (free/fc/diamonds/both), `revision`, aportes, costo por pase, saldo personal y disponibilidad por moneda. El prototipo usa decimales de ejemplo; producción debe usar las unidades exactas y cotización autorizada del servidor. Editar la moneda solo con mesa vacía/no partida/no bote. Confirmar envía una sola solicitud con la misma revisión; servidor vuelve a verificar estado y saldos dentro de una transacción y no opera parcialmente si cambia la mesa o falta una moneda. Lógica de fondos y reglas actuales debe confirmarse por modalidad antes de conectar. Al no existir capacidad confirmada, ningún formulario debe permitir una operación nueva.
