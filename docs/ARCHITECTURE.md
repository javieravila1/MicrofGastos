# Arquitectura de MicrofGastos

MicrofGastos está diseñada bajo dos restricciones centrales: **latencia cero** (todo corre en el dispositivo sin red ni cuentas) y **desacoplamiento limpio** para evolucionar cada pieza sin reescribir la app.

## Capas

| Capa | Carpeta | Responsabilidad |
| :--- | :--- | :--- |
| **Datos** | `lib/data/` | Esquema SQLite en Drift (`Expenses`, `CategoryOverrides`), migración v1→v2, repositorio reactivo (`Stream<List<ExpenseItem>>`) y exportación CSV RFC-4180 con BOM UTF-8. |
| **Lógica** | `lib/logic/` | Contrato `ExpenseParser`, motor `RuleBasedExpenseParser`, catálogo de 19 categorías (13 gasto / 6 ingreso), formateo COP (`$1.600`), controlador de voz, silenciador nativo Android y motor de estadísticas narrativas. |
| **Interfaz** | `lib/ui/` | Tema Material 3 monocromático (`ThemeMode.system`) con cifras tabulares, pantalla principal voice-first, historial filtrado, estadísticas y hoja modal de edición/ingreso manual. |

## Segmentador multi-movimiento sin comas

El motor de dictado de Android (`SpeechRecognizer`) normalmente entrega transcripciones continuas sin signos de puntuación:

```text
"Hoy gasté 5000 de gasolina le regalé 3000 pesos a Celeste me compré un helado de 4000"
```

En lugar de dividir ingenuamente por espacios o conjunciones, `RuleBasedExpenseParser` detecta primero todos los montos monetarios válidos (`_findAllAmounts`) y analiza la **brecha de tokens** entre cada par de montos consecutivos en 4 prioridades:

1. **Separadores fuertes:** `,`, `;`, `también`, `además`, `luego`, `después`, `aparte`, `pero`.
2. **Iniciadores de cláusula:** fechas relativas (`hoy`, `ayer`, `antier`) o verbos de acción (`le regalé`, `me compré`, `gasté`, `pagué`, `eché`, `me pagaron`, `recibí`, `Carlos me devolvió`), respetando cláusulas relativas (`que me debían`).
3. **Conjunción `y` / `e`:** toma la última de la brecha para preservar conceptos compuestos como `"pan y café"`.
4. **Inferencia posicional:** distingue `[CONCEPTO] [MONTO]` frente a `[MONTO] [prep] [CONCEPTO]`.

## Cómo reemplazar el intérprete por IA en el futuro

El contrato está completamente aislado en `lib/logic/voice_parser.dart`:

```dart
abstract interface class ExpenseParser {
  ParseResult parse(
    String transcript, {
    DateTime? referenceDate,
    Map<String, ExpenseCategory> learnedCategories = const {},
  });
}
```

Para cambiar el motor local por un LLM o clasificador on-device, basta con reemplazar la implementación registrada en `expenseParserProvider` dentro de `lib/logic/providers.dart`.

## Silenciador nativo de pitidos en Android

`android/app/src/main/kotlin/com/microfgastos/microfgastos/MainActivity.kt` expone el canal `com.microfgastos/audio`:

- Antes de invocar `SpeechToText.listen()`, silencia con `flag = 0` (sin UI de volumen) únicamente los canales activos donde `SpeechRecognizer` reproduce sus pitidos (`STREAM_MUSIC`, `STREAM_NOTIFICATION`, `STREAM_SYSTEM`, tolerando restricciones de *No Molestar*).
- Al terminar el dictado (o inmediatamente en `onPause()` / `onDestroy()` / timeout de seguridad), restaura el estado original de cada canal.

## Captura automática de Nequi y bancos (100% local)

Para detectar transferencias y pagos sin pedir credenciales bancarias ni usar servidores externos, la app combina dos capas:

1. **Servicio nativo Kotlin (`BankNotificationListenerService.kt` + `PendingBankEventStore.kt`):**
   - Escucha en segundo plano únicamente los paquetes bancarios autorizados por el usuario (`com.nequi.MobileApp` por defecto; opcionales Bancolombia, Daviplata, Nu y Lulo).
   - Ignora notificaciones agrupadas (`FLAG_GROUP_SUMMARY`) o persistentes (`FLAG_ONGOING_EVENT`), extrae `EXTRA_BIG_TEXT` completo y guarda cada evento en una cola local atómica (`SharedPreferences`) incluso con Flutter cerrado.
2. **Intérprete bancario en Dart (`BankNotificationParser`):**
   - Descarta promociones, préstamos preaprobados, códigos OTP y rechazos mediante lista negra.
   - Exige verbo explícito de transacción completada para clasificar `Ingreso` vs `Gasto`, extrae contraparte/comercio, aplica categorías + aprendizaje del usuario y genera una huella `SHA-256` única (`externalHash`) en ventanas de 2 minutos para impedir duplicados.

## Persistencia y migraciones

- `schemaVersion = 1`: tabla `expenses` y tabla `category_overrides`.
- `schemaVersion = 2`: migración no destructiva (`m.addColumn(expenses, expenses.type)`) con valor por defecto `'expense'`.
- `schemaVersion = 3`: migración no destructiva agregando `source`, `externalHash` y `status` en `expenses`, más tablas `app_preferences` y `bank_capture_logs` para conservar el 100% de registros previos al actualizar el APK.
