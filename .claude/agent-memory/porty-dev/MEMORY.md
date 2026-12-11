# Memoria de porty-dev

## De porty-flutter-dev

- No hay Flutter en la máquina: bajar `flutter_linux_<ver>-stable.tar.xz` de storage.googleapis.com al scratchpad y usar su `bin` (pub get no toca pubspec.lock).
- Widget tests con precios: si el FutureProvider resuelve en el mismo `pump(500ms)` que el timer de 300 ms, `DelayedLoaderVisibility` muestra el skeleton; hacer `pump()` x2 antes del pump largo.
- `pumpWidget` de otro `ProviderScope` en el mismo test no reemplaza los `overrideWith`: un escenario por `testWidgets`.
- El tema ya pone `showDragHandle: true` en los bottom sheets: no dibujar otra manija.
- `dart format` en archivos legacy reformatea todo el archivo: copiar antes al scratchpad y revertir si mete ruido fuera de tus líneas. El hook bloquea `dart format` con variables o pipes: listar paths literales.
- Los sources del paywall deben cumplir `^[a-z][a-z0-9_]{2,59}$` (assert en `show`): usar `PaywallSource.snake` para nombres de enum.
- Una flow que cierra sesión desmonta la pantalla que la lanzó: usar `ProviderScope.containerOf(context)`, no `ref`; y `PortyLoader` se expande (Expanded): en una hoja/Column min hay que darle SizedBox con alto.
- `dart format --output=none` sobre una copia en /tmp NO sirve para saber si el original estaba formateado (distinta versión de lenguaje): correrlo en el lugar con `--output=none` y formatear solo los archivos que ya salen limpios.
- Tests que abren el paywall desde otras pantallas: spreadear `PaywallHarness().overrides` (test/features/subscription/paywall_test_harness.dart) y leer `h.events`; el teaser del informe semanal queda abajo, subir `tester.view.physicalSize` o el tap no pega.
- Cambiar `PlanMatrix` rompe tests de `test/features/assistant` (no son del flutter-dev): avisar a porty-assistant-dev en vez de tocarlos.
- El hook bloquea `dart format` si va en el mismo comando que `cd`/`sed`/`;`: un comando solo, paths absolutos literales.
- Widget nativo: workmanager iOS usa el `uniqueName` como id del BGTask (debe estar en BGTaskSchedulerPermittedIdentifiers) y registra el handler solo; el isolate de fondo no tiene easy_localization (textos del widget se leen del JSON con `WidgetTexts`).
- Con Xcode 27 `pod install` (y por ende `flutter build ios`) falla por objectVersion 70 del pbxproj: backup del pbxproj, `sed` a 60, `LANG=en_US.UTF-8 pod install`, restaurar el backup, y compilar con `xcodebuild -workspace Runner.xcworkspace -scheme Runner -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO` (no con flutter build, que vuelve a borrar Pods).
- Extensión iOS nueva = ciclo de build en Runner: mover "Embed Foundation Extensions" antes de "Thin Binary" en buildPhases. Los colorsets generan `Color.<nombre>`: no declarar extensiones con el mismo nombre.
- Android: estilos con punto (`PortyWidget.Total`) necesitan `parent=""`; `sed -i` en macOS pide `''`, y un `&&` cortado deja los heredocs escribiendo en el cwd equivocado.
- Widget nativo: `flutter build ios` puede fallar por Dart en edición del otro agente; compilar solo la extensión con `xcodebuild -workspace Runner.xcworkspace -scheme PortyWidgetExtension -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO build` y chequear la decodificación con un swiftc scratch (stub de PortyEntry + SnapshotStore + PortyWidgetItems) contra test/fixtures/home_widget.
- Hook de `dart format`: sin pipes (`| tail`) ni `cd`; paths absolutos literales, también para test/.
- `youtube_player_iframe` 6.x y `webview_flutter_wkwebview` 3.27 exigen Flutter 3.47 (suben el piso del lock): usar 5.2.2 y tope `<3.27.0`. En 5.x `origin` es también el `host` del iframe: no poner uno propio.
- Notifiers que leen `homeProvider` revientan en widget tests sin Supabase: try/catch o callback inyectado.
- Widget Android: sin SDK ni Maven (429) no hay forma de compilar Kotlin acá; el selector (PortyFeedPicker, solo org.json) se puede probar con un proyecto kotlin("jvm") en el scratchpad si Maven responde. Caras nuevas se buscan por getIdentifier (necesitan tools:keep en values/widget_keep.xml).

## De porty-backend-dev

- Entorno sin Deno ni Supabase CLI ni daemon de Docker: Deno sale rápido con `npm install --prefix <scratchpad>/deno deno`; los tests de funciones que usan `helpers.ts` necesitan `supabase start` (sin stack, correr solo los puros con `--filter`, poniendo `SERVICE_ROLE_KEY=dummy ANON_KEY=dummy` porque `helpers.ts` crea el cliente al importar).
- `initdb`/`pg_ctl` no corren como root y los padres del scratchpad son 700: para validar SQL usar PGlite (`npm install @electric-sql/pglite` en el scratchpad, import por ruta absoluta a `dist/index.js`) con un stub de `auth.users`, `auth.uid()` y roles anon/authenticated/service_role.
- `create or replace view` solo deja agregar columnas al final: copiar la definición vigente entera (buscar la última migración que la toca) y sumar abajo.
- Los default privileges de Supabase le dan todo a `service_role` en tablas nuevas de `public`: `grant select, insert` suma, no restringe.
- Tablas con FK a `auth.users` que escribe un webhook: un usuario borrado hace fallar el insert (23503) y el proveedor reintenta para siempre; reintentar con `user_id: null`.
- `deno lint` marca `no-import-prefix` en todos los tests (`jsr:`/`npm:` inline): es el estilo del repo, no corregir.
- Webhooks con usuario borrado: además del insert propio, `upsert_subscription_from_provider` también falla con 23503 (FK de `user_subscriptions`); registrar `user_deleted` y responder 2xx.
- Antes de crear una migración no pedida, buscar en `docs/superpowers/specs/` si el timestamp ya está reservado para otra spec, y confirmar con el coordinador si la original ya se subió: si no se subió, se edita esa y no se agrega una de corrección.
- PGlite con la cadena completa de migraciones: stubs de roles, `auth.users` (email, email_confirmed_at, raw_app_meta_data), `auth.uid()` que lea `request.jwt.claims` (así setean el JWT los tests SQL) y `vault` (secrets, create_secret, update_secret, decrypted_secrets). Con eso pasan 11 de los 12 `*_db_test.sql`; `porty_topics` es flaky en PGlite (empates de clock_timestamp), no es una regresión.
- Probar los tests SQL nuevos con mutaciones de la migración (sacar una línea y ver que el test falle): un test que pasa a la primera no prueba nada.
- `rate_limit_hit` inserta en `api_rate_limits` (FK a auth.users): para un uid borrado devuelve 23503. Sirve para detectar "ya borrado".
- El inventario de una spec puede estar viejo (`goal_contributions` se borró en goal_funding): la guardia de catálogo tiene que salir de `information_schema`, no de la lista de la spec.
- Tests SQL con `\i supabase/migrations/...` (psql, desde la raíz): para PGlite preprocesar reemplazando el `\i` por el contenido; no mezclar dos tests en la misma instancia (el jwt/estado de uno rompe al otro).
- Topes mensuales (`web_search_quota_hit`, `news_context_quota_hit`): mes UTC; `news_context_usage.count` = pedidos/día, `units` = búsquedas sin caché (mes). Las booleanas viejas delegan en las nuevas: toda RPC nueva necesita `grant execute ... to service_role` explícito tras el `revoke`.
- Cambiar límites de `plan_limits` en tests de edge: usar `withPlanLimit` de `tests/helpers.ts` (restaura en finally); `withNewsProvider` hace lo mismo con `news_provider`.
- `normalizeTicker` cambia `-` por `.`: para comparar contra `positions.ticker` usar el ticker crudo del pedido (`newsAllowed`).

## De porty-assistant-dev

- 2026-11-02 Paywall medible: `TurnAbortedException.reason` es un `ChatPaywall(reason, source)` (en assistant_toolset.dart); los sources de cards se arman con `PaywallSource.snake` (camelCase o "+" rompían el assert de `show`). Cambiar solo el string del source no mueve el hash del prompt (verificado).
- Entorno: no hay Flutter en el PATH del contenedor; se baja el SDK estable al scratchpad para correr tests. El hook bloquea `dart format` con flags aunque se listen archivos.
- 2026-11-03 Línea de cuota baja (3c): la decide el provider tras `refresh()` (no el modelo), una vez por mes UTC en SharedPreferences `quota_nudge_shown`; no toca prompt (allowlist verde sin flag). El `RevealEntrance` ignora toques hasta terminar el fade: en tests pumpear ~2 s antes de tocar el link.
- 2026-11-03 Falla de grounding (por lectura, sin eval): una llamada mixta (ticker propio + ajeno `locked`) volvía `ok` y `_tickersOf` aceptaba la card del ajeno con números de memoria; ahora `AssistantGroundingCheck` excluye los `locked` (por ticker o `locked_tickers`). Consulta de mercado gratis: el estado del plan se lee DESPUÉS de `subscription.refresh()` (antes de eso el tier es Free y Premium llamaba a la RPC); el turn id sale de `service.log.currentTurn.id`, sin tocar genui_core.
- 2026-11-05 i18n de cards: claves `qa_*` (709) vía merge_keys; `test/features/assistant|genui_core` y `test/genui` tienen `flutter_test_config.dart` que carga es-ES (tests que buscaban la key literal pasaron a texto). Números de la app siguen en formato US (Intl.defaultLocale no se fija); `QaFormat.decimal` usa `qa_decimal_separator`. Enums const con texto → getters con `tr()`.
