<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/hero-light.svg" />
  <img alt="MicrofGastos — Un toque. Una frase." src="docs/assets/hero-light.svg" width="100%" />
</picture>

<br /><br />

<a href="https://github.com/javieravila1/MicrofGastos/releases/latest">
  <img src="https://img.shields.io/github/v/release/javieravila1/MicrofGastos?style=for-the-badge&label=Descargar_APK&color=000000&logo=android&logoColor=FFFFFF" alt="Descargar última versión APK" />
</a>
&nbsp;
<a href="https://github.com/javieravila1/MicrofGastos/actions/workflows/ci.yml">
  <img src="https://img.shields.io/github/actions/workflow/status/javieravila1/MicrofGastos/ci.yml?branch=main&style=for-the-badge&label=CI&color=1C1C1E&logo=githubactions&logoColor=FFFFFF" alt="Estado de CI" />
</a>
&nbsp;
<img src="https://img.shields.io/badge/Pruebas-61%20passing-1C1C1E?style=for-the-badge&logo=dart&logoColor=FFFFFF" alt="61 pruebas unitarias" />
&nbsp;
<img src="https://img.shields.io/badge/100%25_Local-Sin_Backend-1C1C1E?style=for-the-badge&logo=sqlite&logoColor=FFFFFF" alt="100% Local" />

<br /><br />

[Descargar APK](https://github.com/javieravila1/MicrofGastos/releases/latest) &nbsp;·&nbsp;
[Cómo funciona](#cómo-piensa-la-app) &nbsp;·&nbsp;
[Arquitectura](#arquitectura) &nbsp;·&nbsp;
[Desarrollo](#desarrollo-local) &nbsp;·&nbsp;
[Changelog](CHANGELOG.md)

</div>

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/mockups-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/mockups-light.svg" />
  <img alt="Pantallas de MicrofGastos: Voz, Historial y Estadísticas" src="docs/assets/mockups-light.svg" width="100%" />
</picture>

<br />

---

## Principio rector

> **Registrar un gasto o un ingreso debe tomar un toque y una frase.**

Sin login. Sin registros. Sin onboarding. Sin anuncios. Sin nube ni APIs de pago.  
Abres la app, tocas el centro, hablas como hablas todos los días en Colombia y sigues con tu vida.

<br />

## Cómo piensa la app

El motor local de interpretación entiende pesos colombianos sin decimales (`$1.600`), modismos, fechas relativas, ingresos, deudas que te pagan y **varios movimientos en una sola frase aunque el dictado de Android no ponga comas**.

| Lo que dices al micrófono | Qué registra automáticamente |
| :--- | :--- |
| *"gasté 1.600 en un pan"* | **Gasto** · `$1.600` · `pan` · `Comida` |
| *"antier pagué 20 lucas en almuerzo"* | **Gasto** · `$20.000` · `almuerzo` · `Comida` *(antier)* |
| *"un millón doscientos en arriendo"* | **Gasto** · `$1.200.000` · `arriendo` · `Servicios` |
| *"me pagaron 50 lucas que me debían"* | **Ingreso** · `+$50.000` · `me debían` · `Cobro` |
| *"Juan me devolvió 30 mil"* | **Ingreso** · `+$30.000` · `Juan` · `Cobro` |
| *"hoy gasté 5000 de gasolina le regalé 3000 pesos a Celeste me compré un helado de 4000"* | **3 Gastos** · `$5.000` `Gasolina` · `$3.000` `le regalé a Celeste` (`Otros`) · `$4.000` `helado` (`Chucherías`) |
| *"me pagaron 50000 que me debían compré un pan de 2000 y eché 10000 de gasolina"* | **1 Ingreso** (`+$50.000` `Cobro`) + **2 Gastos** (`$2.000` `Comida`, `$10.000` `Gasolina`) |

- **Sin falsos positivos:** si no detecta un monto válido, no guarda nada y ofrece repetir o escribir manualmente.
- **Memoria personal:** si corriges la categoría de una palabra (gasto o ingreso), la recuerda en SQLite para futuras frases y transferencias bancarias.
- **Captura automática de Nequi y bancos (100% local):** escucha nativamente notificaciones de **Nequi** (y opcionalmente **Bancolombia**, **Daviplata**, **Nu** y **Lulo**) en segundo plano mediante `NotificationListenerService`, filtra promociones/OTP/rechazos, deduplica con huella `SHA-256` y registra el ingreso o gasto sin pedir jamás contraseñas bancarias.
- **Respaldo privado en tu cuenta de Google (opcional):** vincula tu cuenta de Google desde **Conexiones** para sincronizar y restaurar automáticamente tus registros y categorías aprendidas en la carpeta oculta `appDataFolder` de tu propio Google Drive (sin servidor propio ni acceso a tus archivos).
- **Micrófono silencioso en Android:** silencia nativamente los pitidos fuertes del `SpeechRecognizer` de Android al abrir y cerrar el micrófono, reemplazándolos por vibración háptica sutil.

<br />

## Qué incluye cada vista

<table>
  <tr>
    <td valign="top" width="33%">
      <h3>01 · Voz</h3>
      Abre directo aquí. Arriba, el total de hoy y un pulso discreto del balance del mes. Al centro, un único botón de micrófono con ondas sutiles, transcripción en vivo, guardado automático y confirmación breve con <strong>Deshacer</strong> y <strong>Editar</strong>.
    </td>
    <td valign="top" width="33%">
      <h3>02 · Historial</h3>
      Movimientos agrupados por día con subtotal diario. Filtros combinables por tipo (<code>Todo</code>, <code>Gastos</code>, <code>Ingresos</code>), periodo (<code>Hoy</code>, <code>Semana</code>, <code>Mes</code>, <code>Rango</code>), categoría y búsqueda por texto. Deslizar para eliminar con <strong>Deshacer</strong> y tocar para editar.
    </td>
    <td valign="top" width="33%">
      <h3>03 · Estadísticas</h3>
      Selector <code>Semana</code> / <code>Mes</code> / <code>Año</code> con navegación de cierres anteriores, balance <em>Recibiste vs Gastaste</em>, barra de ahorro, tarjeta narrativa <strong>Resumen rápido</strong>, gráfico comparativo (<code>fl_chart</code>), ranking por categoría y exportación completa a <strong>CSV</strong>.
    </td>
  </tr>
</table>

<details>
<summary><strong>Ver catálogo completo de categorías (13 de gasto · 6 de ingreso)</strong></summary>

<br />

| Gastos (13) | Ingresos (6) |
| :--- | :--- |
| `Comida` · `Chucherías` · `Mercado` · `Transporte` · `Gasolina` · `Servicios` · `Hogar` · `Salud` · `Educación` · `Ropa` · `Entretenimiento` · `Tecnología` · `Otros` | `Salario` · `Cobro` · `Trabajo` · `Ventas` · `Regalo` · `Otros ingresos` |

</details>

<br />

## Arquitectura

Diseño simple por capas (`data`, `logic`, `ui`) con el intérprete aislado detrás del contrato `ExpenseParser` para poder reemplazarlo por un modelo de IA local o en la nube sin tocar el resto de la app.

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/pipeline-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/pipeline-light.svg" />
  <img alt="Flujo de arquitectura de MicrofGastos" src="docs/assets/pipeline-light.svg" width="100%" />
</picture>

<br />

```text
lib/
├── data/       Drift SQLite (schema v3 con migración), repositorio y exportador CSV UTF-8
├── logic/      ExpenseParser (voz sin comas), BankNotificationParser (Nequi/bancos), Riverpod y estadísticas
└── ui/         Tema monocromático claro/oscuro, Home, Historial, Estadísticas, Conexiones y editor
android/
└── ...         BankNotificationListenerService, cola offline persistente y silenciador nativo (Kotlin)
```

Más detalle técnico en [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

<br />

## Desarrollo local

```bash
git clone https://github.com/javieravila1/MicrofGastos.git
cd MicrofGastos
flutter pub get
dart run build_runner build
flutter analyze
flutter test
flutter build apk --release
```

<br />

---

<div align="center">
  <sub>Construido en Flutter &amp; Dart por <a href="https://github.com/javieravila1">Javier Ávila</a> · Licencia <a href="LICENSE">MIT</a></sub>
</div>
