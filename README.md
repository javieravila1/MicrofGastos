# MicrofGastos

Aplicación móvil Android minimalista (blanco y negro, estilo Apple) para registrar **gastos e ingresos por voz** en español de Colombia (`es_CO`) y pesos colombianos sin decimales (`$1.600`), con almacenamiento 100% local y sin backend.

## Funcionalidades principales

- **Un toque y una frase:** abre directo en el micrófono con transcripción en vivo, guardado automático y confirmación breve con **Deshacer** y **Editar** (sin pitidos molestos del micrófono en Android).
- **Intérprete local por reglas (`es_CO`):**
  - Entiende montos en cifras y palabras (`1.600`, `1600`, `mil seiscientos`, `5 mil`, `20 lucas`, `un millón doscientos`).
  - Entiende fechas relativas (`hoy`, `ayer`, `antier`).
  - Detecta automáticamente **gastos**, **ingresos** (pagos, quincena, plata que te debían, devoluciones, ventas, regalos) y **múltiples movimientos en una sola frase** incluso sin comas.
  - Aprende tus correcciones de categoría por palabra.
  - Si no detecta monto, hay silencio o permiso denegado, no guarda nada y ofrece ingreso manual.
- **Categorías:** 13 categorías de gasto (`Comida`, `Chucherías`, `Mercado`, `Transporte`, `Gasolina`, `Servicios`, `Hogar`, `Salud`, `Educación`, `Ropa`, `Entretenimiento`, `Tecnología`, `Otros`) y 6 categorías de ingreso (`Salario`, `Cobro`, `Trabajo`, `Ventas`, `Regalo`, `Otros ingresos`).
- **Historial:** agrupado por día con subtotal, filtros (`Todo` / `Gastos` / `Ingresos`, `Hoy`, `Semana`, `Mes`, `Rango`, `Categoría`), búsqueda por texto, deslizar para eliminar con **Deshacer** y tocar para editar.
- **Estadísticas e informe:** selector `Semana` / `Mes` / `Año` con navegación de periodos anteriores, balance (`Recibiste` vs `Gastaste`), lectura rápida narrativa, gráfico de barras comparativo (`fl_chart`), ranking de categorías, día de mayor gasto, gasto más alto, mayor ingreso y comparación con el periodo anterior.
- **Respaldo:** exportación completa a CSV UTF-8 (`Fecha,Tipo,Descripción,Categoría,Monto (COP),Flujo (COP)`).

## Stack y arquitectura

- **Flutter / Dart** · Material 3 (modo claro y oscuro según el sistema)
- **Riverpod** (estado), **Drift / SQLite** (persistencia local), **speech_to_text** (`es_CO`), **fl_chart** (gráficos)
- Arquitectura por capas en `lib/`:
  - `lib/data/` — base de datos Drift (`database.dart`), repositorio y exportador CSV.
  - `lib/logic/` — servicio aislado `ExpenseParser` (`RuleBasedExpenseParser`), categorías, formateadores COP, controlador de voz, silenciador nativo Android y cálculo de estadísticas.
  - `lib/ui/` — tema monocromático, pantallas (`Home`, `Historial`, `Estadísticas`) y hoja de edición/ingreso manual.

## Desarrollo local

```bash
flutter pub get
dart run build_runner build
flutter analyze
flutter test
flutter build apk --release
```
