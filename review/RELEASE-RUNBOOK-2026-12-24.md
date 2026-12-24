# Dominó Flash Coin — revisión de instalación segura
Estado: candidato en rama de revisión; **no instalado**, no se ha cambiado versión pública, no se han creado bots reales.

## Evidencia de revisión
- Base pública consultada únicamente en modo lectura: 470 columnas de referencia de 60 tablas presentes; 99 dependencias directas existentes; la única referencia restante es el nombre de una función que se renombra en el propio paquete.
- Consulta previa: 16 asientos activos, 4 manos jugando/barajando, 1 torneo abierto con 3 inscritos, 0 torneos bloqueados/en curso/liquidación y 40 robots ordinarios reclamados.
- Auth/REST/Edge reales probados en Supabase local desechable: ejecución 51583328369.
- SQL, JavaScript y Chromium con RPC simulado: ejecución 51588395579; repetir después de cualquier cambio.

## Construcción y protección
`node review/build-release-candidate.mjs /tmp/dfc-release-candidate.sql`
Genera SQL sin acceso remoto. Combina las 33 migraciones revisadas en una sola transacción, mantiene su orden y añade identificadores SHA-256. No aplica fixtures a producción.
El SQL exige que no haya manos activas, asientos activos/en salida pendiente ni torneos bloqueados, jugando o pendientes de liquidación. Si cualquier tabla protegida está siendo escrita, NOWAIT cancela en lugar de interrumpir la operación. Antes y después compara saldos y fondos, inscripciones, bots ordinarios y condiciones esenciales existentes. Si algo cambia, o una función de servicio queda accesible públicamente, se cancela la transacción.

## Secuencia de instalación (aún no autorizada para ejecución)
1. Confirmar copia de seguridad recuperable de base y revisión exacta de GitHub; proteger credenciales y comprobar procedimiento de restauración en una copia separada. No restaurar una copia completa sobre movimientos posteriores a la publicación.
2. Revalidar el catálogo, estados, fondos y actividad de mesas. Acordar ventana de mantenimiento; no expulsar usuarios ni detener partidas a la fuerza. Si los bots mantienen asientos activos, planificar una pausa de nuevas manos con salida al terminar y probarla antes de habilitarla.
3. Ejecutar la transacción del paquete revisado únicamente en la base pública correcta cuando todos los guardas permitan el paso. El fallo debe dejar el esquema original intacto; confirmar versión de migración y permisos.
4. Desplegar la función Edge `dfc-tournament-bot-provision` únicamente en servidor, sin exponer la clave de servicio. Verificar autorización y que no existen nuevas identidades ni cobros involuntarios.
5. Publicar la versión de interfaz coordinada, incluyendo index.html, script.js, z37-ui.js, z37-admin.js, z39-visual.js, cup-vip.js y table-pots.js. No forzar la recarga durante una mano. Confirmar versión web y WebView; APK nativa requiere firma y proceso independiente.
6. Abrir Administración, comprobar los interruptores y cargar solo una configuración de prueba autorizada. Mantener el torneo abierto anterior bajo sus condiciones vigentes hasta que administración elija cupo/montos/metas y los inscritos confirmen, declinen o expire su plazo (devolución según recibo). Nunca cambiar sus condiciones de manera silenciosa.
7. Verificar en pruebas controladas inscripción, recompra, ranking, Copa, negativos, devoluciones, espectadores, barajado, salida automática y no duplicación de importes. Monitorizar errores y saldos sin registrar datos sensibles.
8. Si falla una comprobación antes del commit, rollback completo. Si falla después de empezar operaciones reales, bloquear solo la nueva funcionalidad afectada y preparar una corrección o reversión compatible con los movimientos ya registrados; no sobrescribir carteras con una copia antigua.

## Pendientes
- Confirmación de ejecución y backup recuperable.
- Ventana sin actividad; los asientos vivos observados bloquean la instalación.
- Ensayo de la transacción completa en CI; verificar resultado final antes de aprobar.
- Prueba integral de los movimientos del motor sobre una copia de la estructura de producción; la suite de Postgres es sintética, no una copia completa de producción.
