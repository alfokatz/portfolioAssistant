# Operar desde Porty, fase 1: órdenes de práctica en eToro

**Fecha:** 2026-12-30 · **Estado:** implementada y apagada; falta la tarea 0 (probarla contra eToro) · **Pedido:** comprar y vender desde la app, al estilo de Astor · **Alcance original:** solo la cuenta demo. **Desde el mismo día opera la cuenta real**, por pedido del usuario: ver la sección 0

## 0. Qué quedó distinto al implementarla

**Cambio de alcance (2026-12-30): cuenta real.** El usuario pidió desarrollarlo para operar acciones reales y hacerlo desde el chat. Donde el resto del documento diga otra cosa, manda esto:

- **Nombres:** `practice-trade` pasó a ser `trading`, y las tablas `practice_*` son `trading_*`. La demo quedó como modo de prueba (`TRADING_ENVIRONMENT=demo`).
- **D2 y "fuera de alcance: plata real" ya no valen.** Sigue siendo otro cliente OAuth y `etoro-sync` sigue siendo de solo lectura (D1).
- **D3 cambia:** la función sigue sin escribir en `positions`. Después de una orden real, la app pide una sincronización de eToro para que Inicio la muestre.
- **Real y demo no se cruzan:** cada conexión y cada orden guardan de qué cuenta son, y el servidor rechaza las de la otra.
- **Chat:** alcanza con "comprá 100 de Apple". Si el usuario habla de practicar y la cuenta es la real, no se le ofrece la orden. Se puede conectar eToro desde la misma tarjeta. Un "sí" escrito sigue sin mandar nada.
- **Confirmar es deslizar:** la tarjeta y la hoja muestran "Deslizá para comprar" (o vender). Al llegar al final, el teléfono pide Face ID, huella o código, y recién ahí sale la orden. Donde dice "botón", vale esto.
- **Teléfono sin bloqueo:** con plata real no se puede operar.
- **Costo:** se consulta para las compras; si falta o no se entiende, "No informado".
- **Sigue apagado en producción** hasta cumplir la sección 2b de `docs/runbooks/trading.md`.

La tarea 0 sigue pendiente: se escribió el código sin haber llamado nunca a la API de órdenes de eToro. Lo que falta confirmar está aislado en `trading/etoro_orders.ts` y sale apagado.

- **Cómo se resuelve una duda:** por el id de la orden (va como referencia a eToro), no comparando la cartera. Solo una venta sin id de cierre se compara contra las acciones que quedaban en esa compra.
- **`unresolved` no es definitivo:** si eToro contesta más tarde, pasa a ejecutada o rechazada.
- **Tope de pedidos:** 40 por minuto y no 12, porque la app pregunta el estado seguido.
- **Monto mínimo:** US$10 fijos hasta conocer el de eToro.
- **Costo:** la tarjeta dice "No informado" hasta confirmar la ruta.
- **Datos del preview:** se guardan en `practice_orders.preview`, para poder mostrar la misma orden después.
- **Confirmar es deslizar:** la tarjeta y la hoja muestran "Deslizá para comprar" (o vender). Al llegar al final, el teléfono pide Face ID, huella o código, y recién ahí sale la orden. Donde dice "botón", vale esto.
- **Teléfono sin bloqueo:** se confirma con una hoja y no deslizando, porque deslizar no funciona con lector de pantalla.
- **Respuesta perdida al confirmar:** si el servidor todavía tiene un borrador, la app lo anula ahí antes de ofrecer otro precio. Así una confirmación demorada no puede ejecutarse después.
- **Chat:** en práctica se compra en dólares y se vende en acciones. Si el usuario da lo otro, Porty pregunta y no convierte. El monto tiene que estar escrito en números. Solo cuenta lo que el usuario escribió: una pregunta que tocó puede traer un titular ajeno.
- **`assistant_turn_policy.dart` no existe:** esa lógica vive en `assistant_toolset.dart`.

## 1. Objetivo

El usuario escribe o toca "comprar US$100 de Apple", ve una tarjeta con todo lo que va a pasar, la confirma, y la orden se ejecuta en su cuenta **demo** de eToro. Porty nunca elige el activo ni el monto y nunca manda una orden sin confirmación.

La fase responde dos preguntas antes de tocar plata real:

1. ¿Podemos mandar órdenes sin duplicarlas, perderlas ni mostrar un estado falso?
2. ¿Comprar desde Porty se siente mejor que abrir eToro?

**Listo** = una compra y una venta de punta a punta desde un build de develop, y todos los criterios de la sección 6 cumplidos.

## 2. Fuera de alcance

- **Plata real.** El código de esta fase no contiene ninguna ruta de operación real de eToro. Pasar a real es otra spec, con otra revisión.
- Producción: no se muestra en builds de prod ni se cargan sus secretos ahí.
- Órdenes límite, stop loss, take profit, apalancamiento, venta en corto, CFD, cripto y activos fuera de EE. UU.
- Órdenes con el mercado cerrado (quedarían pendientes y habría que poder cancelarlas).
- Vender varias compras del mismo activo en un solo paso (ver D5).
- Otros brókers, órdenes programadas o automáticas, y que Porty sugiera qué operar.
- Plan pago, paywall y lista de espera. Medir la demanda es la fase 2: con testers no se puede.

## 3. Cómo funciona

```
Pantalla Práctica o chat
   → preview   (el servidor valida, cotiza y guarda un borrador que vence)
   → tarjeta   (precio, costo, efectivo que queda, "dinero virtual")
   → confirmar (Face ID / código del teléfono)
   → confirm   (el servidor toma el borrador UNA vez, revalida y manda la orden)
   → estado    (ejecutada | rechazada | no sabemos todavía)
```

### 3.1 Decisiones

| # | Decisión | Por qué |
|---|---|---|
| D1 | **Función nueva `practice-trade`**, sin tocar la garantía de `etoro-sync` | `etoro-sync` promete no tener forma de mandar una orden y rechaza cualquier permiso `:write`. Esa promesa sigue siendo cierta para producción. |
| D2 | **Otro cliente OAuth en eToro** ("Porty Práctica"), solo con permisos demo | El refresh token rota y eToro habla de uno por usuario y cliente: con el mismo cliente, una conexión podría voltear a la otra. Además, un secreto filtrado no permite tocar cuentas reales. |
| D3 | **La práctica no se mezcla con la cartera.** Nada se escribe en `positions` ni `closed_positions` | Un activo virtual sumado al total real sería el peor error posible en Porty. |
| D4 | **Ante la duda, no se reintenta.** Un timeout deja la orden en `unknown` | Reintentar puede comprar dos veces. |
| D5 | **Se vende una compra por vez** (entera o una parte) | eToro cierra por posición. Vender "todo Apple" con 4 compras son 4 órdenes y puede quedar a medias. |
| D6 | **Interruptor + entorno.** Se ve solo si `AppEnv` es develop **y** `practice_trading` incluye al usuario | Un binario de tienda con una función escondida es riesgo de rechazo de Apple. |
| D7 | **La tarjeta va fuera del catálogo del chat** (`PortyDataCard`, vía `AssistantTurnPolicy`) | El modelo no puede escribir ningún dato de la orden, no cambia el hash del prompt y nunca entra en "confirmar todo junto" (`ActionBatch`). |

## 4. Contrato de datos

### 4.1 Tablas

Migración nueva: `supabase/migrations/<timestamp>_practice_trading.sql`. Idempotente, con permisos explícitos como en `20261217100000_explicit_table_grants.sql`.

**`practice_connections`** (el usuario lee la suya; escribe solo la función)

| Columna | Tipo |
|---|---|
| `user_id` | uuid PK, FK `auth.users` `on delete cascade` |
| `etoro_sub` | text |
| `status` | text: `connected` \| `reconnect_required` \| `disconnected` |
| `granted_scopes` | text[] |
| `connected_at`, `updated_at` | timestamptz |
| `lock_until` | timestamptz (un solo refresco u orden a la vez por usuario) |

**`practice_tokens`** y **`practice_oauth_states`**: misma forma y mismas reglas que `etoro_tokens` (puntero a Vault) y `etoro_oauth_states` (incluido el handle de un solo uso). Sin policies: solo service role.

**`practice_orders`** (el usuario lee las suyas; escribe solo la función)

| Columna | Tipo | Nota |
|---|---|---|
| `id` | uuid PK | viaja como `x-request-id` al mandar la orden |
| `user_id` | uuid FK `on delete cascade` | |
| `client_request_id` | uuid | `unique (user_id, client_request_id)`: un doble toque da el mismo borrador |
| `origin` | text: `screen` \| `chat` | |
| `side` | text: `buy` \| `sell` | |
| `ticker`, `company_name` | text | |
| `instrument_id` | int | |
| `amount_usd` | numeric | solo compras |
| `position_id` | text | solo ventas: la compra que se cierra |
| `units` | numeric | solo ventas |
| `quote_price`, `quote_at` | numeric, timestamptz | lo que se mostró |
| `estimated_cost_usd` | numeric null | null si eToro no lo informó |
| `status` | text | ver 4.2 |
| `reject_reason` | text null | código nuestro, nunca el texto crudo de eToro |
| `etoro_order_id`, `etoro_position_id` | text null | |
| `filled_price`, `filled_units` | numeric null | |
| `expires_at`, `created_at`, `submitted_at`, `resolved_at` | timestamptz | |

Índice único parcial: `(user_id) where status in ('submitting','accepted','unknown')`. **La base garantiza una sola orden en vuelo por usuario.**

**RPC** (`security definer`, ejecutables solo por service role):

- `practice_order_claim(p_user_id uuid, p_order_id uuid) → practice_orders | null`: pasa de `previewed` a `submitting` en un solo `update … where status='previewed' and expires_at > now() returning *`. Dos confirmaciones simultáneas: una recibe la fila, la otra `null`.
- `practice_order_resolve(...)`: solo permite las transiciones de 4.2.
- `practice_tokens_store / _read / _delete`: espejo de las de eToro.

**Borrado de cuenta:** sumar las tablas y el secreto de Vault a `_account_purge_before_delete` (partir del cuerpo de `20261106200000`), y que `delete-account` revoque el token de práctica.

**Interruptor:** `app_config.practice_trading = {"percent": 0, "users": []}` con `on conflict do nothing`. Se valida en el servidor con `_rollout_on`.

### 4.2 Estados de una orden

```
previewed ──confirm──▶ submitting ──202/200──▶ accepted ──▶ filled
    │                      │                       └──────▶ rejected
    ├─ vence ▶ expired     ├─ rechazo claro ─────▶ rejected
    └─ cancela ▶ cancelled └─ timeout / 5xx ─────▶ unknown ──▶ filled | rejected | unresolved
```

| Respuesta de eToro al mandar la orden | Qué hacemos |
|---|---|
| 2xx | `accepted`, se guarda el id y se consulta hasta resolver |
| 401 | Un refresco del token y un solo reintento (la orden no entró) |
| 400, 403, 422, 429 | `rejected`, con motivo. No se reintenta |
| 5xx, timeout, corte de red, respuesta ilegible | **`unknown`. Nunca se reintenta** |

Una orden en `submitting` de más de 60 s (la función murió en el medio) se trata como `unknown`.

**Resolver `unknown`:** primero por id de orden, si lo tenemos. Si no, se mira la cartera demo:

- compra: una posición del mismo instrumento, abierta después de `submitted_at`, con monto compatible y no asociada a otra orden;
- venta: la posición ya no está o tiene menos unidades.

Si hay **exactamente una** coincidencia, `filled`. Si pasaron 10 minutos sin coincidencia o hay más de una, `unresolved`: la app dice "No pudimos confirmar esta orden. Revisala en eToro antes de repetirla", y recién ahí se puede operar de nuevo.

### 4.3 Edge function `practice-trade`

JWT obligatorio en todo menos `/callback`. Los errores usan `typedError`, como `etoro-sync`.

**Cierre de seguridad:** la función responde `503 practice_not_configured` si falta cualquiera de sus secretos o si `PRACTICE_PROJECT_REF` no coincide con el ref de `SUPABASE_URL`. Un secreto copiado a producción no la prende.

| Ruta | Entrada | Salida |
|---|---|---|
| `POST /connect/start` | — | `{ authorizeUrl }` |
| `GET /callback` | de eToro | 302 a `porty-etoro://callback` con handle |
| `POST /connect/complete` | `{ handle }` | `{ status, reason? }` |
| `POST /disconnect` | — | `{ revoked }` |
| `POST /portfolio` | — | ver abajo |
| `POST /orders/preview` | ver abajo | `{ order }` |
| `POST /orders/confirm` | `{ orderId }` | `{ order }` |
| `POST /orders/cancel` | `{ orderId }` | `{ order }`, solo desde `previewed` |
| `POST /orders/status` | `{ orderId }` | `{ order }`, intenta resolver |

Al conectar se exigen `demo:read` y `demo:write`. **Si eToro concede cualquier permiso que no sea de la lista demo, se revoca y se aborta** (`unexpected_scope`).

```jsonc
// POST /portfolio
{ "cashUsd": 98450.10,
  "positions": [{ "positionId": "123", "ticker": "AAPL", "name": "Apple", "units": 0.41,
                  "openPrice": 243.9, "openedAt": "2026-12-30T15:02:00Z",
                  "currentPrice": 244.1, "sellable": true }],
  "asOf": "2026-12-30T15:04:00Z" }

// POST /orders/preview: compra
{ "clientRequestId": "…", "origin": "screen", "side": "buy", "ticker": "AAPL", "amountUsd": 100 }
// POST /orders/preview: venta ("units" ausente = toda la compra)
{ "clientRequestId": "…", "origin": "screen", "side": "sell", "positionId": "123", "units": 0.2 }

// order (salida de preview, confirm, cancel y status)
{ "id": "…", "side": "buy", "ticker": "AAPL", "companyName": "Apple",
  "amountUsd": 100, "units": null, "positionId": null,
  "quotePrice": 243.9, "quoteAt": "…", "estimatedUnits": 0.41, "estimatedCostUsd": 1.0,
  "cashAfterUsd": 98350.10, "weightAfterPct": 3.2,
  "status": "previewed", "rejectReason": null, "expiresAt": "…",
  "filledPrice": null, "filledUnits": null }
```

`cashAfterUsd`, `weightAfterPct` (peso en la cartera **de práctica**) y `estimatedUnits` se calculan en el preview y no se guardan.

| Error | HTTP | Cuándo |
|---|---|---|
| `practice_disabled` | 403 | el interruptor no lo incluye |
| `practice_not_connected`, `practice_reconnect_required` | 409 | |
| `order_in_flight` | 409 | ya hay una orden en curso |
| `order_expired` | 410 | pasaron los 2 minutos |
| `price_moved` | 409 | se movió más de 1 % desde el preview: devuelve un `order` nuevo para volver a confirmar |
| `instrument_not_allowed` | 422 | no es acción o ETF de EE. UU., o no se compra como activo real sin apalancar |
| `ticker_ambiguous`, `ticker_not_found` | 422 | |
| `market_closed` | 422 | |
| `amount_out_of_range`, `insufficient_cash`, `daily_limit` | 422 | |
| `quote_unavailable` | 503 | sin precio no hay tarjeta |

**Topes (en el servidor, un solo objeto de configuración):** US$1.000 por compra, 10 órdenes mandadas por día, borrador de 2 minutos, 12 pedidos por minuto. El mínimo por compra es el que informe eToro.

Todas las validaciones corren en preview **y otra vez** en confirm.

### 4.4 Llamadas a eToro

No pude abrir el portal de eToro desde la sesión. Esta tabla sale de resultados de búsqueda y de la investigación del 08/10; **la tarea 0 la confirma antes de escribir código.**

| Para qué | Ruta | Confianza |
|---|---|---|
| Comprar | `POST /api/v2/trading/execution/demo/orders` con `action`, `transaction`, `instrumentId`, `orderType`, `amount`, `orderCurrency`, `leverage` | Alta la ruta, media los campos |
| Estado de la orden | `GET /api/v2/trading/execution/demo/orders/{orderId}` | Media: puede ser otra acción sobre la misma ruta |
| Vender | `POST /api/v1/trading/execution/demo/market-close-orders/positions/{positionId}`, con unidades opcionales | Alta la ruta, baja los campos |
| Si se puede operar | `POST /api/v2/trading/info/demo/eligibility` | Media |
| Costo estimado | "what-if trading cost breakdown" de demo | Media, falta la ruta |
| Cartera | `GET /api/v1/trading/info/demo/pnl` | Alta: ya la usa `etoro-sync` |
| Permisos | `etoro-public:demo:read` y `etoro-public:demo:write` | Alta que existen; falta confirmar que `demo:write` alcance para operar o si hace falta `trade.demo:write` |

Límite publicado: 20 operaciones por minuto por usuario.

### 4.5 Chat

Tool `propose_practice_order`: `{ side, ticker, amount_usd?, units? }`. Se registra solo si la práctica está prendida para el usuario.

- **Solo prepara.** Valida y devuelve `{ status: "ok", practice_order_request: {...} }` con lo que pidió el usuario. La app dibuja la tarjeta y **la tarjeta** pide el preview.
- **Al modelo no le llega ningún dato de eToro** (precio, efectivo, posiciones, resultado). Los términos de eToro limitan usar su contenido con modelos y todavía no hay respuesta escrita.
- El ticker tiene que haberlo nombrado el usuario (`UserNamedTickers`) y el monto también. Si falta algo, `needs_input`: Porty pregunta y nunca propone un número.
- Confirmar es solo con el botón. Un "sí, dale" escrito en el chat no manda nada.
- **Choque con `propose_buy`:** hoy "compré 100 de Apple" *registra* una compra hecha afuera. La práctica se usa solo si el usuario dice práctica, demo o virtual. "Comprá Apple" a secas pregunta: "¿Registro una compra que ya hiciste o la hacemos en práctica?".
- Venta con varias compras del activo: la tarjeta muestra la lista y el usuario elige cuál.

### 4.6 Textos (español e inglés)

- Etiqueta fija en tarjeta, pantalla y resultado: **"Práctica · dinero virtual"** / **"Practice · virtual money"**.
- Pie de la tarjeta: "Es una simulación en tu cuenta demo de eToro. No usa tu plata y sus resultados no anticipan los de una cuenta real." / "This is a simulation in your eToro demo account. It doesn't use your money, and its results don't predict those of a real account."
- Botones: "Comprar en práctica" / "Buy in practice" y "Vender en práctica" / "Sell in practice".
- Sin festejos, confeti ni verde o rojo llamativo al ejecutar (`PRODUCT.md`: nada de UX de trader).
- Prohibido: "te conviene", "buen momento", "oportunidad".

Los Términos y las fichas de las tiendas dicen que Porty no ejecuta órdenes. Como esto no llega a producción, **no se tocan en esta fase**; son bloqueantes para la siguiente.

### 4.7 Medición

Eventos nuevos en `ProductEvent`: `practice_order_previewed {side, origin}`, `practice_order_confirmed {side, origin, seconds_to_confirm}` y `practice_order_resolved {side, status, reject_reason}`. Sin ticker ni montos.

## 5. Tareas

### Tarea 0. Comprobar que se puede (bloquea todo lo demás)

**Usuario:**
1. Crear en el Builders Portal el cliente "Porty Práctica" con permisos `openid`, demo lectura y demo escritura, y sumar su propio GCID a las cuentas permitidas. Si eToro no deja pedir demo escritura, **frenamos acá**.
2. Habilitar `api-portal.etoro.com`, `www.etoro.com` y `public-api.etoro.com` en la red de la sesión.
3. Autorizar explícitamente la prueba: una compra y una venta de US$50 virtuales.

**Dev:** script en `supabase/functions/scripts/` que solo conoce rutas demo. Deja en `docs/superpowers/research/` los campos reales, sin datos de la cuenta, y contesta:

- ¿Mandar dos veces el mismo `x-request-id` crea una orden o dos?
- ¿Qué devuelve una orden aceptada y cómo se consulta?
- ¿Cómo se ve el mercado cerrado?
- ¿Con qué ruta se obtienen el precio actual, el costo y el instrumento a partir del ticker?

Si algo contradice la sección 4, se corrige la spec antes de seguir.

### Tarea 1. Backend

Archivos: migración nueva · `supabase/functions/practice-trade/{index,handler,orders,etoro_demo,store}.ts` · `supabase/functions/tests/practice_trade_test.ts` · `supabase/tests/practice_trading_db_test.sql` · `supabase/config.toml` (`verify_jwt = false` por el callback) · `delete-account/handler.ts` · `docs/runbooks/practice-trade.md`.

Se reutiliza `EtoroClient` para el login. Único cambio en `etoro-sync/etoro.ts`: `authorizeUrl` acepta una lista de permisos opcional, y sin ella se comporta igual que hoy. `delete-account` importa ese archivo: redesplegar los dos.

### Tarea 2. App (en paralelo con la 1, contra un fake del contrato)

Archivos: `lib/features/practice_trading/{data,domain,providers,nav,view}/` · sus tests · entrada en Ajustes · `ProductEvent` · traducciones es/en · `pubspec.yaml`, `Info.plist` y `MainActivity` por Face ID.

- **Pantalla Práctica:** conectar, efectivo virtual, compras abiertas, órdenes recientes, y botón comprar.
- **Tarjeta de orden:** un solo widget, usado por la pantalla y por el chat.
- **Face ID:** dependencia nueva `local_auth`, con el código del teléfono como alternativa. Si el teléfono no tiene bloqueo, se confirma deslizando (aceptable solo en práctica). Protege contra un toque accidental o un teléfono prestado; no reemplaza las validaciones del servidor.
- Al volver a la app con una orden en curso, consulta su estado. Nunca muestra "ejecutada" sin que lo diga el servidor.

### Tarea 3. Chat (después de la 2)

Archivos: `lib/features/assistant/tools/practice_tools.dart` · `assistant_toolset.dart` · `areas/porty_areas.dart` · `models/porty_data_card.dart` · `utils/assistant_turn_policy.dart` · tests en los dos idiomas. No toca prompt ni catálogo.

### Tarea 4. Revisión

`porty-code-reviewer` + `porty-security-reviewer` (toca auth, Supabase y brókers) y plan de prueba de `porty-qa-engineer`.

**Orden:** 0 → (1 ∥ 2) → 3 → 4. Si después de la 2 la experiencia no convence, la 3 no se hace.

## 6. Criterios de aceptación

**Seguridad de las órdenes**
- [ ] 20 confirmaciones simultáneas del mismo borrador producen **un** solo POST a eToro (test Deno + SQL).
- [ ] Timeout y 5xx al mandar dejan `unknown` y cero reintentos (test).
- [ ] Con una orden en curso no se puede mandar otra, aunque se llame directo a la función.
- [ ] Un borrador vencido, cancelado o de otro usuario no se puede confirmar.
- [ ] Un test recorre `practice-trade/` y falla si aparece una ruta de operación de eToro sin `/demo/`.
- [ ] Un permiso de cuenta real concedido por eToro se revoca y no se guarda.
- [ ] Con `PRACTICE_PROJECT_REF` de otro proyecto, todas las rutas dan 503.
- [ ] La app (anon/authenticated) no puede insertar ni editar `practice_orders`, ni leer las de otro usuario.
- [ ] Los logs no tienen tokens, ids de usuario, tickers ni montos.

**Producto**
- [ ] Con órdenes de práctica ejecutadas, el total de Inicio y `positions` no cambian.
- [ ] En un build de prod no hay ningún rastro visible.
- [ ] El chat nunca prepara una orden con un ticker o monto que el usuario no dio, en español ni en inglés.
- [ ] "Compré 10 acciones de Apple ayer" sigue registrando la compra como hoy.
- [ ] "Sí, confirmo" escrito en el chat no manda la orden.
- [ ] Todas las pantallas en es/en, claro/oscuro, con texto grande y VoiceOver leyendo monto, activo y "dinero virtual".
- [ ] Borrar la cuenta revoca el token y no deja filas ni secreto en Vault.

**Para dar por buena la fase**
- [ ] 30 órdenes reales en demo (compras, ventas y al menos 3 cortes de red forzados): 0 duplicadas y 0 con un estado distinto al que muestra eToro.
- [ ] `tools/verify/verify.sh`, tests Deno y SQL en verde.

## 7. Riesgos

| Riesgo | Qué hacemos |
|---|---|
| eToro no da permiso de escritura demo a nuestro cliente | Tarea 0 lo descubre antes de construir. Plan B a decidir: demo de otro bróker |
| Los términos limitan el uso a **la propia cuenta** salvo autorización escrita | **Hasta que eToro conteste, prueba solo el dueño de la cuenta de eToro de Porty.** Sumar testers necesita esa respuesta |
| La API es beta y puede cambiar | Cliente aislado en un archivo; una respuesta ilegible es `unknown`, no `filled` |
| Alguien confunde práctica con real | Etiqueta fija, pantalla aparte, D3 |
| La demo sale bien y se asume que falta poco para plata real | No es así: ver abajo |

**Qué falta para plata real, aunque la demo salga perfecta:** autorización comercial de eToro, dictamen de un abogado (CNV y países donde se ofrezca), Términos, Privacidad y fichas nuevas, estrategia con Apple (3.2.1 viii), confirmación reforzada en el servidor, soporte para reclamos y evidencia de demanda. Además hay que revertir la decisión del brief del 09/12 ("Que Porty ejecute operaciones: nunca").

## 8. Alternativas descartadas

- **Simulador propio, sin bróker.** Más barato y sin permisos, pero no prueba lo difícil: órdenes, estados y errores de verdad.
- **SnapTrade para operar.** Lista eToro como solo lectura y cobra más por operar.
- **Robinhood agentic, como Astor.** Solo EE. UU. y exige habilitación como partner.
- **Agent Portfolios de eToro.** Son carteras de un agente que el usuario fondea con dinero propio.
- **Abrir la escritura en `etoro-sync`.** Rompe la garantía de solo lectura de producción (D1).

## 9. Necesita OK del usuario

1. Empezar la tarea 0 y la orden de prueba.
2. Migración y deploy de `practice-trade` en develop. Ojo: **un push que toque `supabase/` despliega solo las funciones en develop.**
3. La dependencia nueva `local_auth`.
4. Cualquier paso hacia plata real.
