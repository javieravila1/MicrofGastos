# Changelog

Todos los cambios relevantes de **MicrofGastos** se documentan en este archivo.

## [1.7.0] - 2026-12-31

### Agregado
- **Captura automática de SMS y correos bancarios (Bre-B, Nequi, Bancolombia, Daviplata, Nu y Lulo):** lee las notificaciones de Google Messages, Mensajes y Gmail **únicamente** cuando provienen de bancos colombianos o Bre-B (descartando en RAM todo chat o correo personal), sin pedir permisos invasivos de `READ_SMS` ni configurar atajos manuales.
- **Soporte exacto de alertas Bre-B / Nequi / Bancolombia / Daviplata:** reconoce `"Te contamos que el envío de plata por $X fue exitoso"`, compras/transferencias SMS de Bancolombia y pasos de plata Daviplata, con deduplicación cruzada Push + SMS en ventana de 2 minutos.
- **Aviso con toque directo para nombrar o revisar:** al capturar un movimiento bancario o Bre-B, muestra una notificación limpia (`✓ $8.000 · Envío Nequi`) que al tocarla abre directo la hoja de edición para ponerle el nombre o categoría en 1 toque.
- Interruptor **"Leer SMS y correos de bancos (Bre-B)"** y chip de prueba `Bre-B SMS $8.000` en **Cuenta y conexiones**.

## [1.6.3] - 2026-12-31

### Cambiado
- **Bloqueo con huella desactivado por defecto (migración automática):** ya no pide huella cada vez que entras a la app; abre directo al micrófono.
- **Frecuencia configurable si vuelves a activarlo:** en **Cuenta → Seguridad** puedes elegir **Cada 15 min** (predeterminado), **Cada 1 hora**, **1 vez al día** o **Siempre**, persistiendo el último desbloqueo incluso si cierras la app.
- **Botón rápido en la pantalla de bloqueo:** opción **"Desactivar huella para no pedirla más"** tras confirmar tu huella una última vez.

## [1.6.2] - 2026-12-31

### Agregado
- **Botón Borrar al registrar gastos e ingresos:**
  - Durante el dictado por voz en vivo: botón **Borrar** para cancelar el registro al instante sin guardar nada.
  - En la tarjeta de confirmación (voz o captura bancaria): botón **Borrar** / **Borrar todo**, más botón de papelera por movimiento cuando dictas varios a la vez.
  - En el formulario de **Nuevo gasto / ingreso** y **Editar gasto / ingreso**: botones para limpiar monto y descripción en un toque, botón **Borrar / Cancelar** al lado de **Guardar**, y borrado con opción **Deshacer** al editar.

## [1.6.1] - 2026-12-31

### Agregado
- **Respuesta directa tipo WhatsApp en la notificación (`RemoteInput` + `QuickReplyBankReceiver`):** cuando Nequi confirma un envío sin monto (*"Tu plata llegó con éxito"*), MicrofGastos muestra al instante un aviso con botón **Anotar monto** para escribir o dictar `"25 mil a Juan"` o `"15000"` **sin abrir la app ni desbloquear**.
- Botón **Activar y probar respuesta rápida ahora** en **Cuenta y conexiones**.
- Suite ampliada a **72 pruebas unitarias**.

## [1.6.0] - 2026-12-31

### Agregado
- **Compartir comprobante de Nequi/bancos → MicrofGastos (OCR 100% offline con ML Kit):** al terminar un envío en Nequi, toca **Compartir → MicrofGastos** sobre la imagen del comprobante y la app extrae automáticamente monto, destinatario, banco, fecha y categoría sin internet.
- **Aviso rápido cuando Nequi oculta el valor:** si Nequi envía *"Tu plata llegó con éxito · Envío exitoso"* sin incluir el monto en pesos, MicrofGastos lanza un aviso instantáneo para anotar el valor en un toque.
- **Reconexión robusta en Android 16 / HyperOS:** pausa de 400 ms al reiniciar el `NotificationListenerService` para evitar que PackageManager fusione el toggle.
- Suite ampliada a **71 pruebas unitarias**.

## [1.5.1] - 2026-12-31

### Corregido y mejorado
- **Reconexión automática del servicio bancario en Xiaomi/POCO (HyperOS):** el servicio `BankNotificationListenerService` ahora reporta estado real de conexión en vivo (`onListenerConnected`), solicita reconexión automática (`requestRebind`) tras actualizaciones del APK y escanea notificaciones bancarias recientes aún activas al reconectarse.
- **Acceso directo a Inicio automático (Xiaomi/POCO):** nuevo diagnóstico real en **Cuenta y conexiones** con botones de un toque para reconectar el servicio o activar *Inicio automático en segundo plano*.
- **Parser bancario colombiano ampliado:** corregido falso descarte en compras con *tarjeta de crédito*, soporte para Bre-B, Transfiya, `EXTRA_TEXT_LINES` y nuevas redacciones reales de Nequi, Nu, Bancolombia y Daviplata.

## [1.5.0] - 2026-12-31

### Agregado
- **Pantalla de acceso con Google (`WelcomeLoginScreen` + `AppEntryGate`):** flujo minimalista al instalar la app (o al cerrar sesión) para iniciar con **Continuar con Google**, restaurando automáticamente todo tu historial y categorías desde tu Google Drive privado.
- **Desbloqueo con huella dactilar (AndroidX `BiometricPrompt` nativo):** protección biométrica con huella o PIN del teléfono al abrir la app y al volver de segundo plano, con interruptor de activación verificada en **Cuenta y conexiones**.
- Suite ampliada a **65 pruebas unitarias**.

## [1.4.0] - 2026-12-31

### Agregado
- **Respaldo privado en Google Drive (`appDataFolder`):** vinculación opcional con tu cuenta de Google para respaldar automáticamente gastos, ingresos y categorías aprendidas en una carpeta privada oculta de tu Drive (sin backend propio ni acceso a otros archivos).
- **Restauración con fusión sin duplicados:** al vincular tu cuenta en una reinstalación o nuevo celular, restaura automáticamente todos tus registros y los fusiona con cualquier dato local usando claves deterministas `SHA-256`.
- **Android Auto Backup explícito:** reglas `backup_rules.xml` y `data_extraction_rules.xml` incluyendo `microfgastos.sqlite`.
- Suite ampliada a **61 pruebas unitarias**.

## [1.3.0] - 2026-12-31

### Agregado
- **Captura automática de Nequi y bancos colombianos (`NotificationListenerService` nativo en Kotlin):** detecta transferencias recibidas, envíos, pagos QR, tarjeta Nequi, PSE y retiros incluso con la app cerrada, 100% local y sin pedir claves bancarias.
- **Conectores configurables:** **Nequi** activo por defecto + switches opcionales para **Bancolombia**, **Daviplata**, **Nu Colombia** y **Lulo Bank**.
- **Motor anti-ruido y deduplicación (`BankNotificationParser`):** descarta promociones, ofertas de crédito, códigos OTP y rechazos; genera huella `SHA-256` única para evitar registros duplicados y aprovecha tu memoria aprendida de categorías.
- **Pantalla `Conexiones` (estilo Ajustes minimalista):** estado en vivo, asistente para *Configuración restringida* en Android 13–16, selector *Automático* vs *Revisar antes*, bandeja de confirmación opcional, **probador en vivo** con notificaciones reales y bitácora diagnóstica.
- **Migración segura Drift `v2 → v3`** (`source`, `externalHash`, `status`, `app_preferences`, `bank_capture_logs`), etiqueta de origen en Historial y columna `Origen` en CSV.
- Suite ampliada a **59 pruebas unitarias**.

## [1.2.1] - 2026-12-27

### Agregado
- Firma de lanzamiento permanente (`release` keystore) para garantizar actualizaciones directas encima de versiones anteriores sin desinstalar ni perder datos locales.
- Workflow automático de GitHub Actions (`release.yml`) que compila, firma y publica `MicrofGastos.apk` en Releases al etiquetar una nueva versión (`v*`).

## [1.2.0] - 2026-12-27

### Agregado
- Segmentador multi-movimiento capaz de separar varios gastos e ingresos en una sola frase **sin comas ni puntuación**, tal como transcribe Android Speech-to-Text.
- Silenciador nativo en Android (`MainActivity.kt` + `AndroidBeepSilencer`) para eliminar los pitidos fuertes del micrófono al iniciar y detener la escucha, reemplazados por vibración háptica sutil.
- Soporte ampliado de transcripción en vivo (hasta 4 líneas, 45s de escucha, 4s de pausa).
- Suite ampliada a **38 pruebas unitarias** cubriendo frases continuas reales con y sin comas.

## [1.1.0] - 2026-12-27

### Agregado
- Manejo completo de **ingresos** por voz (salarios, pagos, deudas cobradas, devoluciones, ventas, regalos) y frases mixtas con gastos e ingresos juntos.
- 6 categorías de ingreso (`Salario`, `Cobro`, `Trabajo`, `Ventas`, `Regalo`, `Otros ingresos`) con aprendizaje automático por palabra.
- Migración segura de Drift SQLite (`schemaVersion 1 → 2`) sin pérdida de datos.
- Nuevo informe creativo en **Estadísticas**: balance `Recibiste vs Gastaste`, barra de conservación/ahorro, tarjeta narrativa **Resumen rápido**, navegación entre periodos anteriores, gráfico comparativo dual y CSV con columna `Tipo` y `Flujo (COP)`.
- Filtro `Todo / Gastos / Ingresos` en Historial y selector `Gasto / Ingreso` en el editor.

## [1.0.0] - 2026-12-27

### Agregado
- Versión inicial de **MicrofGastos** para Android con diseño monocromático blanco y negro estilo Apple (`ThemeMode.system`).
- Registro de gastos por voz en español de Colombia (`es_CO`) con intérprete local `RuleBasedExpenseParser` (montos en cifras y letras, `lucas`, `mil`, `millón`, fechas `hoy`/`ayer`/`antier`, 13 categorías y aprendizaje de correcciones).
- Historial diario con subtotales, filtros, búsqueda, swipe para eliminar con Deshacer y edición.
- Estadísticas semanales, mensuales y anuales con `fl_chart` y exportación completa a CSV.
