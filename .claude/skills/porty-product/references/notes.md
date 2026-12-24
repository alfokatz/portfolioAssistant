# Notas que guardaban los agentes anteriores

## De porty-product-owner

- Registro de decisiones en `docs/product/decisions.md`; roadmap en `docs/product/roadmap.md`; briefs en `docs/product/briefs/`.
- 2026-10-26 (usuario): aha completo en Free, sin prueba de Gold "por ahora"; primera importación de eToro gratis.
- 2026-11-02: no hay datos de conversión; paywall → compra no se medía (PaywallSourceLog en memoria). Primera línea de base esperada el 23/11.
- 2026-11-02: volumen bajo → sin A/B; interruptores en `app_config` + cohortes + `source` por paywall.
- 2026-11-02: la prueba de Gold se propone al usuario para diciembre, aislada; no prenderla junto con otros cambios. **Resuelto el 2026-12-24:** prueba de tienda de 7 días en Premium y Gold (`docs/product/decisions.md`).
- 2026-11-02: IOL MCP (27/08) volvió commodity el "chat sobre tu cartera"; diferenciar por multi-bróker, exactitud con fuente y contenido recurrente.
- 2026-11-02: antes de priorizar algo que se publica, chequear los bloqueos de tienda (borrado de cuenta 5.1.1(v), Términos/Privacidad 3.1.2). El borrado faltaba y me lo marcó compliance después del roadmap.
- 2026-11-05: widget de inicio decidido por el usuario (gratis, montos ocultables); brief en `docs/specs/home-widget-product.md`. No hay evento de apertura de app: hoy no se puede medir frecuencia/hábito (propuse `app_opened{source}`).
- 2026-11-05: widget v1 ampliado con noticias/earnings gateados (sección "Ampliación" del mismo brief). Primer aviso de pago fuera de la app; si Free saca el widget, apagar `widget_teasers`.
- Costo de IA no es el freno (~US$0,006/turno, supuesto); vigilar p99 de Gold pago por búsquedas.

## De porty-architect

- Interruptores de producto: fila en `app_config` con formato `PortyRolloutFlag` (`{"percent","users"}`); en la app se leen desde `lib/features/subscription/config/conversion_flags.dart` (flutter-dev) importando `PortyRolloutFlag` de assistant/data sin editarlo.
- Eventos de producto: siempre `product_events` vía `ProductEvents.log` (enum `ProductEvent`); nunca tablas de eventos nuevas. Tests con fake que extiende `ProductEvents` (ver `first_portfolio_watcher_test.dart`).
- Todo paywall pasa `source` obligatorio (`PaywallSource` en `lib/features/subscription/config/paywall_source.dart`); cada paywall nuevo suma su constante.
- Cambiar la firma de algo que usa el chat: fases A (agregar opcional) → assistant-dev migra → C (volver obligatorio), para no romper la compilación entre dueños.
- El tier lo calcula el webhook de RevenueCat por entitlements: productos nuevos (anuales, promos) no requieren tocar `planFrom`.
- Datos de RevenueCat: `subscription_events` (solo service role, sin evento crudo por PII en `subscriber_attributes`).
- Traducciones son solo de flutter-dev: si assistant-dev necesita textos, la spec lista las claves y flutter-dev las agrega primero.
- Avisos de la app en el chat (cuota, límites) van fuera del catálogo, estilo `AssistantQuietNotice`: no tocan prompt ni allowlist.
- Límites por plan nuevos van como campo de `PlanSpec` (capacidad), nunca `if (tier == ...)`.
- Limpieza al borrar un usuario: trigger `before delete on auth.users` (`_account_purge_before_delete`); toda tabla nueva con datos del usuario lleva FK `on delete cascade` y, si guarda algo fuera de FK (Vault, text user_id, arrays en app_config), se suma al trigger; la guardia de catálogo de `account_deletion_db_test.sql` falla si no.
- `positions`/`closed_positions` son pre-CLI: su esquema en prod no es el de las migraciones; cualquier supuesto sobre FKs o constraints ahí necesita auditoría de solo lectura en prod.
- RevenueCat `GET /v1/subscribers/{id}` crea el cliente si no existe: nunca llamarlo para un uid que puede estar borrado.
- Vault: borrar la fila puntero no borra el secreto; siempre `*_delete` o el trigger de borrado de cuenta.
- Features que necesitan datos de RevenueCat sin tocar `lib/features/subscription/` leen `Purchases` desde su propia carpeta con costura inyectable y usan `revenueCatServiceProvider` solo para leer.
- Inventarios de tablas: buscar también `drop table` en migraciones posteriores; el test de catálogo manda sobre la lista de la spec.
- Interruptores que decide el servidor: `public._rollout_on(key, uid)` (migración 20261103110000, FNV-1a igual a `PortyRolloutFlag.bucket`); si el servidor decide, la app no lee el flag.
- Cupos de regalo (degustaciones, cortesías): contador en servidor, tabla con PK idempotente (por turno o semana) + RPC `consume_*`/`*_status`, límite en `plan_limits` espejado en `PlanSpec`; patrón `weekly_free_analysis`.
- Hash del allowlist = solo system prompt + catálogo: descripciones y resultados de tools (`AnswerGuide`) no lo cambian; teasers nuevos fuera del catálogo para no desplegar `ai-chat`.
- `claim_weekly_report` vigente es la de 20261002130000 (con `disabled`): redefinirla copiando ese cuerpo.
- Tope de posiciones Free vive solo en la app (sin trigger en migraciones); cupos "una vez" que deben sobrevivir reinstalación → tabla PK user_id + RPC claim idempotente por import_id.
- Topes de costo nuevos sobre RPC booleanas ya desplegadas: redefinir la booleana llamando a la nueva jsonb, así el db push protege antes del deploy de functions.
- Cohortes de flags: `app_config_history` (trigger, sin `users`) en vez de prop `flags` en eventos.
- Noticias para Premium solo con news_provider v2 (Google News RSS sin uso comercial); servidor valida con `news_data_allowed` (Gold o Premium + ticker en positions).
- Trabajo en segundo plano nunca usa la sesión de Supabase (rotación de refresh token entre isolates puede cerrar sesión): caché privado + Yahoo directo (sin JWT).
- La Home no muestra variación del día (solo la del rango): toda feature que diga "igual que la Home" para el día necesita `PortfolioDayMove` y decisión de PO.
- Links externos a la app (widget, futuros): esquema propio distinto de `porty://` (auth de supabase_flutter), deep linking de Flutter apagado, navegar por nombre desde un listener tipo `PushOpenListener`.
- Código nativo (ios/, android/) sin dueño propio: segunda instancia de porty-flutter-dev con archivos disjuntos; targets/capabilities de Xcode y App Groups los crea el usuario a mano.
- Noticias/resultados fuera del chat (widget, etc.): solo camino v2 (`headlines` GDELT + `sec`); Finnhub prohibido por licencia; fechas de resultados siempre "estimadas".
- iOS extensiones/widgets: sin nombre de plan ni paywall (Apple 4.4); el aviso abre la app y el paywall va adentro. Android sí puede.
- Conteos de contenido pago para avisos a quien no paga: siempre en servidor (modo count_only por tenencia), nunca bajar el contenido al cliente.
- Snapshot de widget: crecer con campos opcionales en el mismo `v`; extensión y app van en el mismo binario.
- Snapshot del widget: rediseños que cambian layout van en bloque opcional (`v2`) con `v` fijo; el bloque v1 se degrada a algo seguro para un nativo viejo y el nativo nuevo trata "sin bloque" como legado sin tickers.
- Widget: orden/prioridad/histéresis en Dart; cambios por hora como `segments[{from, prio,...}]`; el nativo solo filtra, reordena estable y avanza un cursor propio (`porty_widget_cursor`, reset por `feed_rev`).
- Interacción del widget sin abrir la app: AppIntent iOS 17+ / broadcast explícito al provider en Android; nunca los callbacks de `home_widget` que levantan Dart.
- Preguntas/acciones desde el widget viajan como plantilla cerrada + `ref` a caché privada (nunca texto, ticker ni nombre de meta en la URL).
- Selectores nativos con lógica: implementación de referencia en Dart que genera `feed_cases.json`; Kotlin con test JVM (junit + org.json) y Swift puro Foundation chequeado con `swiftc` fuera del target.
- Contenido por plan que depende de la cartera: edge function que lee positions/watchlist de la base (el cliente no manda tickers); evita abrir `gold_data_allowed` (el claim `generating` del semanal habilita TODO Gold 30 min).
- GDELT: límite global 1 req/5,5 s; para usos masivos, caché por ticker+día y calentamiento por cron, nunca clave por conjunto de tickers de la cartera.
- Contenido general (mercado, temas) se cachea compartido por región/tema/idioma/franja y es gratis en todos los planes; lo pago es el cruce con lo tuyo.
- YouTube: prohibido vender acceso al contenido audiovisual → videos nunca detrás de un plan; usar `playlistItems.list` (1 unidad) de canales en allowlist, nunca `search.list`; purgar metadata ≤30 días.
- Tests de hash de prompts nuevos van fuera de `test/security/` (CODEOWNERS) y se mudan en PR aparte con OK.
- Precio efectivo de ai-chat: gpt-6-luna fast US$0,20/1,00 por M; búsqueda web US$0,01 + tokens de contenido (~US$0,015 por llamada).
