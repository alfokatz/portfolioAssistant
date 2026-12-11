# Spec: agente Porty, ola 3 · tanda 3a (B1, B3, B4, B5)

**Fecha:** 2026-12-09 · **Autor:** porty-architect · **Estado:** propuesta; decisiones abiertas marcadas **[DECIDE]**.
**Implementa:** brief `docs/product/briefs/2026-12-09-porty-agente.md`, sección "Ola 3 · plan de construcción (09/12)", ítems **B1, B3, B4 y B5** (tanda 3a; B2 y B6 son la 3b).
**Manda sobre esta spec:** la revisión `docs/legal/reviews/2026-12-09-porty-agente-ola3.md` (O1–O13, R11–R16, textos de §5). Si algo de acá choca con ella, gana la revisión.
**Decisiones del usuario (09/12, `docs/product/decisions.md`):** rayos X, costos y dividendos estimados gratis sobre la cartera propia; avisos nuevos dentro del tope semanal 1/2/3; nada se prende sin la ola 1 prendida (y 2 semanas de lectura); sin borrador de orden ni impuestos.
**Base que se reusa (no se rehace):** spec `2026-12-09-porty-agente-base.md`, contrato `2026-12-09-porty-agenda-contrato.md` §1–13, gobierno (`agent_guard`, `agent_push_budget`, `compliance.ts`), heartbeat (`porty-agent/heartbeat.ts`), bandeja `porty_messages`, chips (`lib/features/porty_opening/domain/next_step.dart`), diagnóstico (`portfolio_diagnosis.dart`), `get_dividends`, `get_etf_holdings`, `statement_import`.

> **Supuestos sin verificar** (el dev dueño los confirma antes de codear y avisa al architect si no se cumplen): marcados **(S)** en el texto.

---

## 1. Objetivo

Responder con los números del usuario cuatro preguntas que el inversor casual ya hace: "¿qué se publicó sobre lo que se me movió?" (B1), "¿cómo quedaría mi cartera si sumo/vendo X?" y "te paso mi resumen" (B3), "¿qué tengo de verdad adentro de mis fondos y cuánto me cobran?" (B4) y "¿cuántos dividendos estimo?" (B5). Cada ítem es una tool del chat con su tarjeta, sus chips de lista cerrada y sus rótulos obligatorios.

**Listo** = cada flag de §3.3 se puede prender al 100 % con los criterios de §6 en verde, sin cambiar el hash del system prompt (no hace falta desplegar `ai-chat`) y con los textos de la revisión §5 aprobados por el usuario. Además, **O7 y O13 salen ya**, sin flag: aplican hoy.

## 2. Fuera de alcance

- B2 (rendimiento por precio) y B6 (aportes a metas): tanda 3b.
- Sugerir qué sumar, montos sugeridos, "completar el plan", escenarios múltiples u "óptimos", guardar simulaciones (O3, T7).
- Comparar fondos con alternativas que el usuario no tiene; composición completa de un fondo (solo top 10); umbral informativo editable de §5.5 (v1 muestra datos sin comparar contra umbrales).
- Dividendos cobrados, impuestos, conversión de moneda sin tipo de cambio declarado, push de dividendos.
- Explicar movimientos de tickers que no tiene (es Gold, `get_news`); un "porqué" redactado por el modelo (O6).
- Convertir la importación en la hoja de varias acciones de F2 (se reusa la vista previa ya revisada de `statement_import`; ver §7).
- Adjuntar archivos desde el campo de texto del chat.

---

## 3. Decisiones transversales

### 3.1 Sin cambio de system prompt ni de catálogo

- Las cuatro tarjetas van **fuera del catálogo**, como la hoja de F2 y la apertura de F3: la app las agrega debajo de la respuesta a partir de los resultados de las tools del turno (`AssistantTurnPolicy`, mismo lugar que `AdviceNotice`). El modelo escribe solo prosa corta (`QaAnswerText`); **todo número de la tarjeta sale de la tool** (T2) y los rótulos obligatorios (`xray_note`, `costs_note`, `sim_note`, `div_note`, `why_moved_footer`) los dibuja siempre la app, así no dependen de que el modelo se acuerde.
- Las reglas de respuesta van en el `AnswerGuide` de cada resultado y en la descripción de la tool. Ninguna regla `[W:…]` nueva.
- Consecuencia: el test `test/security/system_prompt_allowlist_test.dart` pasa **sin regenerar** y no hay deploy de `ai-chat`. Si assistant-dev concluye que algo necesita el system prompt, frena y lo escala al architect (sería un cambio de esta spec y un OK del usuario).
- Las tools nuevas existen solo con su flag prendido al abrir la conversación (patrón `ctx.followupsEnabled`): apagado, la lista de tools es la de hoy.

### 3.2 Datos al modelo (T6) y persistencia (T7)

- Las tools del chat devuelven montos del usuario (como hoy `get_portfolio_details`): es el chat, el usuario pidió la cifra.
- En el fondo (B1) al modelo van **ticker, %, fecha y titulares**; nunca montos ni cantidades.
- **Nada nuevo se guarda** salvo el mensaje de B1 en `porty_messages` (retención de siempre). Simulaciones: ni tabla, ni `open_loops`, ni pendientes en episodios.
- Analítica (O12): `product_events` sin ticker, sin monto, sin nombre de meta.

### 3.3 Flags nuevos en `app_config` (formato `PortyRolloutFlag`, todos en `{"percent":0,"users":[]}`)

| Clave | Ítem | Quién decide |
|---|---|---|
| `porty_xray` | B4 | app (tool) |
| `porty_dividends` | B5 | app (tool + línea de apertura) |
| `porty_simulate` | B3 simular | app (tool + hoja + chip `simulate`) |
| `porty_chat_import` | B3 importar | app (tool) |
| `porty_why_moved` | B1 | servidor (`_rollout_on`, heartbeat) **y** app (reuso en `get_news`, tarjeta) |

Migración con `on conflict do nothing`. La app los lee desde `lib/features/subscription/config/conversion_flags.dart` (flutter-dev). **Regla de encendido:** ninguno sube de 0 % antes de que la ola 1 esté prendida y tenga 2 semanas de lectura (decisión del usuario), y B4/B5 además después de resolver O9 (licencias).

### 3.4 Planes

Sin `PlanFeature` nueva. B4, B5 y simular sobre lo propio: todos los planes (`ownPortfolio`). Simular con un ticker que no tiene: precio con el gating de `marketData` de hoy (incluidas las consultas de mercado gratis de Free). B1 con titulares: Premium y Gold (`heldNews`, como hoy); Free ve el dato sin titulares. `PaywallSource` nuevas: `whyMoved` (O8) y `simulate` (precio de ticker ajeno desde la hoja).

### 3.5 Costo de IA estimado

| Qué | Cálculo | Por usuario activo/mes |
|---|---|---|
| B1 selección de titulares (fondo, estándar) | 1 llamada por aviso `big_move` ≈ 1.500 entr. + 40 sal. ≈ US$ 0,00017. Premium ~2/mes, Gold ~5/mes | ≤ 0,001 |
| Tools nuevas en el prefijo del chat | ~500 tokens de definiciones, cacheados casi siempre (0,02/M en `fast`) | < 0,001 |
| Turnos que usan las tools | turnos normales (~US$ 0,003–0,005), ya contados en la cuota | 0 extra |

Total ≈ US$ 0,002/usuario/mes, dentro del tope de fondo (0,03 · 0,10 · 0,25). Sin evals nuevas pagas obligatorias (ver §6, opcionales con OK).

---

## 4. Ítems: contrato, cambios por capa y tareas

### Paso 0 (ya, sin flag) · O7 y O13

- **O7 (aviso de IA en la importación):** antes de abrir el selector de captura/PDF, hoja con `import_ai_notice` y los botones `import_ai_notice_accept` / `import_ai_notice_skip`. Se muestra **una vez por versión del aviso** (constante `ImportAiNotice.version = 1`, guardada en SharedPreferences `import_ai_notice_version`); si el usuario la acepta, no se repite hasta que la versión suba. "Ahora no" no abre el selector. Si el flujo tiene una entrada separada para CSV, el aviso no aparece en ella; si hay un único selector **(S)**, el aviso va antes del selector para todos. `import_intro_point_privacy` se ajusta para no contradecirlo ("No guardamos el archivo").
- **Archivo temporal:** flutter-dev verifica que el archivo elegido se borra del almacenamiento temporal al terminar o cancelar **(S: hoy no verificado)**; si no, lo agrega.
- **O13:** `assistant_advice_disclaimer` pasa a "Información, no asesoramiento financiero personalizado." / "Information, not personalized financial advice." (solo traducciones).

**Dueño:** `porty-flutter-dev` (`lib/features/statement_import/**`, `assets/translations/{es-ES,en-US}.json`). Test de widget: el aviso aparece antes del selector, una vez por versión; "Ahora no" no abre el selector.

### B4 · Rayos X y costos de tus fondos (`get_portfolio_xray`)

**Cálculo (puro, en la app, reusa `FundLook` y `DiagnosisMath`):** `PortfolioXrayBuilder.build(XrayInputs)` en `lib/features/portfolio_diagnosis/domain/portfolio_xray.dart`. **No** reusa `DiagnosisTone` ni los umbrales del diagnóstico: devuelve datos sin juicio.

```dart
class XrayInputs { List<PositionValuation> valuations; Map<String, FundLook> funds; DateTime now; }
class PortfolioXray {
  DateTime asOf;                       // fecha de consulta
  DateTime? holdingsAsOf;              // fecha de la composición si el proveedor la da (S); null = no informada
  List<XrayCompany> companies;         // exposición por empresa: directa + a través de fondos, desc, ≤ 10
  List<XraySector> sectors;            // sector → % de la cartera (fondos escalados por stockPct), desc, ≤ 8
  List<XrayFund> funds;                // cada fondo del usuario
  double? annualCostUsd;               // Σ TER × valor en USD de cada fondo con TER; null si ninguno
  double coveredFundsPct;              // % del valor en fondos con TER conocido
}
class XrayCompany { String ticker; double totalPct; double directPct; List<XrayVia> via; } // via: [{fund, pctOfFund}]
class XraySector { String sector; double pct; }            // sector canónico en español; se traduce al mostrar
class XrayFund { String ticker; double valueUsd; double? terPct; double? annualCostUsd; double? top10Pct; }
```

- Sin fondos en la cartera → `status: empty` con `reason: no_funds` (la tarjeta no se muestra; la prosa lo dice).
- Monedas: solo posiciones valuadas en USD entran en el costo anual **(S: confirmar que `PositionValuation.marketValue` está en USD para todo; si no, excluir las que no y decirlo en `coveredFundsPct`)**.

**Tool** (`get_portfolio_xray`, sin argumentos, área `portfolio`, gating `ownPortfolio`):

```json
{"status": "ok", "as_of": "2026-12-09", "holdings_as_of": null,
 "companies": [{"ticker": "AAPL", "total_pct": 7.4, "direct_pct": 3.0,
                "via": [{"fund": "VOO", "pct_of_fund": 6.8}, {"fund": "QQQ", "pct_of_fund": 8.9}]}],
 "sectors": [{"sector": "Tecnología", "pct": 38.1}],
 "funds": [{"ticker": "VOO", "value_usd": 4200.0, "ter_pct": 0.03, "annual_cost_usd": 1.26, "top10_pct": 34.0}],
 "annual_cost_usd": 38.4, "covered_funds_pct": 100.0}
```

`status`: `ok` | `empty` (`reason: no_funds | no_positions`) | `failed` (Yahoo caído). `AnswerGuide` (inglés, en el resultado): una o dos frases con cifras del resultado; nunca "caro/barato/excesivo/duplicado/sobreexpuesto/redundante"; solo comparar entre fondos que tiene, como dato ordenado; si pregunta por uno más barato, responder con el sentido de `costs_ask_cheaper_redirect`; decir que es sobre los 10 principales de cada fondo; la tarjeta trae los números.

**Tarjeta** (fuera del catálogo): exposición por empresa en % y "vía" con %; sectores; costos por fondo y total anual "estimado"; pie con `xray_note` (cobertura = promedio de `top10_pct`, fecha = `holdings_as_of` o, si es null, "consultado el {as_of}") y `costs_note`. Si `holdings_as_of` es más viejo que 90 días, línea "La composición es de hace más de 90 días". Sin colores de bueno/malo. Chips: `next_step_open_portfolio` ("Ver tu distribución") y `next_step_ask_weight` del ticker con más exposición (es del usuario).

**Tareas B4:**
- `porty-flutter-dev`: `portfolio_diagnosis/domain/portfolio_xray.dart` (builder puro), `portfolio_diagnosis/view/widgets/portfolio_xray_view.dart` (cuerpo de la tarjeta, recibe `PortfolioXray` y los chips ya armados como `Widget?`), claves i18n, test del builder (`test/features/portfolio_diagnosis/portfolio_xray_test.dart`: exposición directa + vía, sin fondos, TER faltante, fondo sin `stockPct`).
- `porty-assistant-dev`: tool en `tools/insight_tools.dart` (archivo nuevo del grupo), datos con `DiagnosisDataSource.funds` (o `ctx.data.etfHoldings`) vía el `ctx`; alta en toolset, áreas y tarjeta (ver §4.5).
- `porty-backend-dev`: nada (salvo R16 en compliance, Paso 1).

### B5 · Dividendos estimados (`get_dividend_estimate`)

Nombre visible: **"Dividendos estimados" / "Estimated dividends"** (O11). Nombre interno de la tool sin "passive income" (el modelo lo repetiría; R15 lo bloquea en inglés).

**Cambio en el fetcher** (`lib/features/assistant/data/market/dividend_fetcher.dart`, assistant-dev): sumar al resultado por ticker, sin quitar nada, `dividend_per_share_ttm` (`trailingAnnualDividendRate`), `trailing_yield_pct` (`trailingAnnualDividendYield` o `yield` para fondos) y `currency` (`summaryDetail.currency`) **(S: confirmar que Yahoo los trae para ETFs)**. Cambia la salida de `get_dividends` (aditivo; no toca el hash).

**Cálculo (puro):** `DividendEstimateBuilder.build(DividendInputs)` en `lib/features/dividends/domain/dividend_estimate.dart` (feature nueva, flutter-dev).

```dart
class DividendInputs { List<PositionValuation> valuations; Map<String, Map<String, Object?>> byTicker; DateTime today; }
class DividendEstimate {
  DateTime asOf;
  List<DividendRow> rows;           // orden: aporte al total desc; luego sin dividendos; nunca por rendimiento
  double? totalUsd12m;              // Σ filas en USD con estimación; null si ninguna
  double? portfolioYieldPct;        // totalUsd12m / valor USD de las filas cubiertas
  List<DividendRow> otherCurrency;  // filas en otra moneda: con su moneda, fuera del total, sin convertir
  List<ExDate> upcoming;            // ex-dividendo ≥ hoy, solo tenencias, orden por fecha, ≤ 5
}
class DividendRow { String ticker; double quantity; String currency; double? perShare12m;
  double? estimate12m; DividendMethod method; }  // method: ttmRate | ttmYield | none
class ExDate { String ticker; DateTime date; }
```

- `perShare12m` = `dividend_per_share_ttm`; si falta y hay `trailing_yield_pct` y precio: `yield × precio` (`ttmYield`); si no, `none` → la fila dice "sin dividendos registrados en los últimos 12 meses" (regla 7: no se omite).
- Nunca `dividendRate` (es el anualizado "indicado", no los pagos de 12 meses que promete `div_note`).
- Solo tickers que el usuario tiene. Proyección solo a 12 meses.

**Tool** (`get_dividend_estimate`, sin argumentos, área `portfolio`, gating `ownPortfolio`):

```json
{"status": "ok", "as_of": "2026-12-09", "source": "yahoo",
 "total_usd_12m": 420.5, "portfolio_yield_pct": 1.9,
 "rows": [{"ticker": "KO", "quantity": 30, "currency": "USD", "per_share_12m": 1.94, "estimate_12m": 58.2, "method": "ttm_rate"},
          {"ticker": "NVDA", "quantity": 5, "currency": "USD", "per_share_12m": null, "estimate_12m": null, "method": "none"}],
 "other_currency": [{"ticker": "GGAL.BA", "currency": "ARS", "estimate_12m": 15300.0, "method": "ttm_rate"}],
 "upcoming_ex_dates": [{"ticker": "KO", "date": "2026-12-14"}]}
```

`AnswerGuide`: "estimamos… según los últimos 12 meses", bruto; prohibido "vas a cobrar/te van a pagar/ingreso pasivo/garantizado"; la fecha ex-dividendo solo con la frase educativa de `div_exdate_explain`, sin imperativo; sin ranking ni comparación con "lo normal".

**Tarjeta:** total estimado 12 meses + rendimiento de la cartera, filas, filas en otra moneda aparte ("en {moneda}, fuera del total"), próximas fechas, pie `div_note` (fecha = `as_of`, fuente). Chips: `next_step_open_portfolio`; si hay fecha próxima, `next_step_sheet_alert` de ese ticker (es del usuario).

**Línea de apertura (F3):** `OpeningKind.exDividend`, texto `div_exdate_line` con `{ticker}` y `{fecha}` de una tenencia con ex-dividendo en los próximos 7 días; prioridad **última** (después de `portyMessages`); máximo 1 línea. Chip: `next_step_ask_dividends_chip` (pregunta `next_step_ask_dividends`, nueva en la lista cerrada; texto a aprobar por compliance). Datos: el provider de la apertura pide dividendos de hasta 15 tenencias con tope de 3 s; si no llegan, la línea no sale (la apertura no espera).

**Tareas B5:**
- `porty-flutter-dev`: `lib/features/dividends/domain/dividend_estimate.dart`, `lib/features/dividends/view/widgets/dividend_estimate_view.dart`; `OpeningKind.exDividend` y su línea en `porty_opening/domain/{porty_opening.dart,porty_opening_builder.dart}` (input `exDividends` inyectable) y su carga en `porty_opening/providers/porty_opening_provider.dart` (lee `dividendFetcherProvider` sin editarlo **(S: si no hay provider, assistant-dev lo expone en el fetcher)**); `next_step_ask_dividends` en `NextStepCatalog`; textos; tests del builder (TTM, yield, sin dato, otra moneda, ex-fecha pasada descartada) y de la apertura.
- `porty-assistant-dev`: campos nuevos del fetcher; tool; tarjeta (§4.5).

### B3a · Simular "¿y si sumo/vendo X?" (`simulate_holding_change` + hoja)

**Cálculo (puro, compartido por la hoja y la tool):** `HoldingChangeSimulator.run(SimInputs)` en `lib/features/portfolio_simulation/domain/holding_change_simulation.dart` (feature nueva, flutter-dev).

```dart
enum SimSide { add, sell }
class SimInputs {
  List<PositionValuation> valuations; String ticker; SimSide side;
  double? amountUsd; double? quantity; double? fraction;   // exactamente uno; nunca prellenado
  double priceUsd; DateTime priceAsOf; bool priceDelayed;
  AllocationPlan? plan;                                    // targets + threshold del usuario, si tiene
}
class SimResult {
  List<SimWeight> weights;        // filas que cambian + top 5 por peso después: {ticker, beforePct, afterPct}
  SimWeight topBefore, topAfter;  // concentración: la posición más grande antes y después
  List<SimDrift>? planDrift;      // con plan: {ticker, targetPct, beforeDevPts, afterDevPts}; umbral del usuario
  double totalBeforeUsd, totalAfterUsd;
  DateTime priceAsOf; bool priceDelayed;
}
```

Validación: `sell` de algo que no tiene → `notHeld`; vender más de lo que tiene → `exceedsHolding`; monto ≤ 0 → `invalidAmount`. Sin "mejora/empeora", sin puntaje, sin retorno ni riesgo esperado.

**Regla del ticker (O3.1, la garantiza código):** `UserNamedTickers.of(userTexts, searchCalls)` en `lib/features/assistant/utils/user_named_tickers.dart` (assistant-dev). Un ticker cuenta como nombrado por el usuario si (a) aparece literal (palabra completa, sin mayúsculas/minúsculas) en algún mensaje `role=user` de la sesión, o (b) salió de un `search_symbol` resuelto cuya `query` aparece literal en un mensaje `role=user` de la sesión ("¿y si sumo Apple?"). "Ese", "el primero", un ticker de noticias, de B1 o de la watchlist que Porty ofreció: **no**. En la hoja, el ticker vale si vino de un chip que ya pasó esta regla o si el usuario lo eligió en el buscador de la hoja.

**Tool** (`simulate_holding_change`, área `invest`):

```json
// args
{"ticker": "VOO", "side": "add", "amount_usd": 500}          // o "quantity": 2, o "fraction": 0.5 (solo sell)
// ok
{"status": "ok", "as_of": "2026-12-09", "ticker": "VOO", "side": "add", "amount_usd": 500,
 "price": {"value": 520.1, "as_of": "2026-12-08", "delayed": true},
 "weights": [{"ticker": "VOO", "before_pct": 6.0, "after_pct": 9.1}],
 "top_before": {"ticker": "NVDA", "pct": 31.0}, "top_after": {"ticker": "NVDA", "pct": 29.6},
 "plan_drift": [{"ticker": "VOO", "target_pct": 40, "before_dev_pts": -8.0, "after_dev_pts": -5.2}],
 "plan_threshold_pts": 5}
// ticker no nombrado por el usuario
{"status": "needs_input", "missing": ["ticker"], "reason": "ticker_not_user_named"}
// falta monto (nunca se inventa ni se sugiere)
{"status": "needs_input", "missing": ["amount"]}
// otros
{"status": "invalid", "reason": "not_held | exceeds_holding | invalid_amount"}
{"status": "locked", "required_plan": "premium"}              // precio de ticker ajeno sin marketData
```

`AnswerGuide`: `needs_input/ticker` → pedir el ticker con el sentido de `sim_ask_ticker`, sin proponer ninguno; `needs_input/amount` → preguntar el monto sin sugerir cifras; `ok` → una o dos frases con "pesaría X % (antes Y %)", sin juicio; si el usuario preguntó "¿me conviene?", empezar con el sentido de `sim_ask_advice_redirect`; un solo escenario; nunca "completá tu plan" ni "probá también con…". Descripción de la tool: se usa también cuando el usuario pregunta si le conviene sumar/vender un ticker **que él nombró**, para mostrar la simulación en vez de una opinión. **No** reemplaza a `get_invest_candidates` (sigue igual; ver §7).

**Tarjeta y hoja:** misma vista `SimulationResultView` (flutter-dev) en el chat y en la hoja. Cambios con signo y color neutro (sin verde/rojo ni flechas de juicio). Pie `sim_note` siempre visible (fecha del precio; "precio con demora" si `delayed`). Chips después de simular (O3.5): `next_step_sheet_alert`, `next_step_sheet_watch` (si no lo tiene), `next_step_open_portfolio`. **Nunca** "Registrar compra" ni `propose_buy`/`propose_sell` en esa respuesta: el `AnswerGuide` lo prohíbe y `AssistantTurnPolicy` descarta una propuesta de compra/venta del mismo turno que una simulación `ok` (no la muestra; el usuario puede pedirla en otro mensaje, H13c).

**Hoja nativa** (`next_step_sheet_simulate`, hoy salteada en `NextStepChips.visible`): `SimulateHoldingSheet` en `lib/features/portfolio_simulation/view/simulate_holding_sheet.dart` con ticker (prellenado solo si vino de chip válido), lado (sumar/vender), monto **vacío**, botón "Calcular" → resultado. Ticker ajeno sin `marketData` → paywall `PaywallSource.simulate`. Gratis (no consume consulta).

**Episodios (T7):** el resumen puede decir "preguntó cómo quedaría su cartera con VOO" y nada más; **ningún pendiente** sobre simular, sumar, comprar o vender.

**Tareas B3a:**
- `porty-flutter-dev`: `lib/features/portfolio_simulation/{domain/holding_change_simulation.dart, view/simulate_holding_sheet.dart, view/widgets/simulation_result_view.dart}`; `PaywallSource.simulate`; textos; tests del simulador (sumar, vender parte/todo, ticker nuevo, con y sin plan, errores) y de widget de la hoja (monto vacío, sin verde/rojo, `sim_note` presente).
- `porty-assistant-dev`: `utils/user_named_tickers.dart`; tool; despacho del chip `simulate` en `view/widgets/next_step_chips.dart` (quitar el `continue` y abrir la hoja de flutter); filtro de propuestas en `AssistantTurnPolicy`; tarjeta.
- `porty-backend-dev`: regla de pendientes en el prompt y validador de `porty-episode` (Paso 1).

### B3b · Importar desde el chat (`offer_statement_import`)

- **Tool** `offer_statement_import` (sin argumentos, área `actions`, todos los planes): devuelve `{"status": "ok"}` y **no hace nada más**. La app agrega debajo de la respuesta una tarjeta fuera del catálogo con el botón "Importar resumen o captura", que abre el flujo existente de `statement_import` por nombre con `extra: {source: 'chat'}` (con el aviso O7 antes del selector). `AnswerGuide`: una frase que invite a tocar el botón; nunca pedir que pegue la captura o los datos en el chat.
- **O4 (bloquea):** el archivo, el texto extraído y las filas **nunca** entran en la conversación. Al volver, el flujo devuelve `StatementImportResult {int saved; bool capped; int? max}` (flutter-dev) y el chat agrega una línea local fuera del catálogo: "Importación terminada: {n} posiciones" (o "Importamos {n} posiciones; tu plan Free permite {max}.", sin urgencia). Esa línea **no** se agrega al `ConversationLog`, ni al episodio pendiente, ni a muestras. El modelo se entera en el turno siguiente por el `PORTFOLIO_BRIEF` actualizado (las posiciones nuevas), como cualquier carga.
- La confirmación sigue siendo la **vista previa existente** del flujo (ya revisada; H13): no se convierte a la hoja de F2.
- "Mandar esta respuesta" (muestras consentidas, F5a) no se ofrece en un turno donde corrió `offer_statement_import`.
- Evento `import_from_chat{status: started|saved|cancelled, capped}`.

**Tareas B3b:**
- `porty-flutter-dev`: parámetro `source` y `StatementImportResult` de vuelta en `lib/features/statement_import/**` (cambio aditivo; el flujo desde la Home no cambia); verificar el texto del tope Free.
- `porty-assistant-dev`: tool; tarjeta con el botón; línea de resultado; exclusión del log/episodio/muestra; consentimiento apagado en ese turno.

### B1 · "Lo que se publicó sobre lo que se te movió" (heartbeat `big_move`)

**Diseño (O6):** el servidor no explica: junta **hasta 3 titulares textuales** (título, medio, hora, enlace) de la tenencia que se movió y el modelo, a lo sumo, **elige y ordena ids**. La app arma el texto con plantillas.

**Disparo:** solo cuando la señal elegida por `processHeartbeat` es `big_move` sobre una **tenencia** y `_rollout_on('porty_why_moved', uid)`. Hereda todo: plan (Premium semanal, Gold diario), cooldown y firma por ítem, tope semanal de avisos 1/2/3, opt-in de push, guardas de gasto. Free no tiene heartbeat: no hay mensaje de B1 para Free (ver "Free" abajo).

**Siembra:** `big_move` pasa a ítem **por defecto** (`params {}`, umbral 5 %, `reason_key = 'default_big_move'`) en `porty_watch_seed`, más un relleno idempotente para usuarios ya sembrados **[DECIDE 2]**.

**Titulares de entrada:**
- Fuente: la misma que usa hoy el brief diario para titulares por ticker **(S: backend confirma cuál — `_shared/gdelt.ts` / `news_digest.ts` o el caché de `daily_briefs` — y que da medio, URL y hora; si solo hay GDELT en vivo, respetar 1 req/5,5 s y caché por ticker+día)**. Medios: los de la revisión del 21/11; este bloque no suma medios.
- Ventana: desde 48 h antes del día del movimiento hasta la corrida (regla 7).
- **Excluir antes del modelo** (`headlineExcluded(title, lang)` nuevo en `compliance.ts`): calificaciones y precios objetivo (`upgrade`, `downgrade`, `rating`, `price target`, `target price`, `recomendación de compra`, `precio objetivo`, `mejora a compra`…), "cómo invertir", "por qué comprar", "top N acciones".
- Hasta 8 candidatos con ids cortos `h1..h8`.

**Modelo (solo con titulares, plan con `heldNews`, presupuesto y `allowModel`):** prompt del servidor `whyMovedSelectPrompt` en `prompts.ts`, entrada `{ticker, move_pct, move_day, headlines:[{id,title,source,published_at}]}`, salida estricta:

```json
{"headline_ids": ["h2", "h5"]}
```

Validador: ids ⊆ candidatos, sin repetidos, ≤ 3; vacío permitido. Inválido, error o sin presupuesto → **orden determinista** (más recientes primero, máx. 3) y `degraded/fallback_template`. Nunca hay prosa del modelo en el mensaje (`detail = null`).

**Línea de sector (`why_moved_sector`):** solo si hay un dato computado del ETF de referencia del sector de la tenencia en la misma ventana **(S: solo si `market_reference_instruments` ya mapea sector → instrumento; si no, se omite en v1, sin texto alternativo)**. Nunca "junto con".

**Contrato de datos** (migración nueva `2026121xxxxxxx_porty_why_moved.sql`, idempotente):

```sql
alter table public.porty_messages
  add column if not exists variant text check (variant is null or variant in ('why_moved')),
  add column if not exists headlines jsonb not null default '[]'::jsonb
    check (jsonb_typeof(headlines) = 'array' and pg_column_size(headlines) <= 4096);
-- headlines: [{"id":"h2","title":"…≤300","source":"Reuters","url":"https://…","published_at":"2026-12-09T14:32:00Z"}] (≤ 3)
-- porty_inbox: la vista se redefine copiando la última versión vigente y sumando variant y headlines.
insert into public.app_config (key, value) values
  ('porty_why_moved', '{"percent":0,"users":[]}'), ('porty_xray', '{"percent":0,"users":[]}'),
  ('porty_dividends', '{"percent":0,"users":[]}'), ('porty_simulate', '{"percent":0,"users":[]}'),
  ('porty_chat_import', '{"percent":0,"users":[]}')
on conflict (key) do nothing;
-- porty_watch_seed redefinida (copiando la vigente) + big_move por defecto; relleno idempotente.
```

**Mensaje que ve la app** (`porty_messages`, `kind = 'heartbeat'`, `variant = 'why_moved'`):

| Campo | Valor |
|---|---|
| `title` | ES `{ticker} hoy` / EN `{ticker} today` (plantilla) |
| `body` | `push_big_move`: `{ticker} {bajó/subió} {pct} % {cuándo}.` (sin montos, sin "fuerte") |
| `question_key` | `q_see_what_happened` |
| `detail` | `null` |
| `facts` | `[{"id":"f1","label":"NVDA change","value":6.1,"unit":"pct","as_of":"2026-12-08","source":"yahoo","private":false,"ticker":"NVDA"}]` |
| `headlines` | 0 a 3, en el orden elegido |
| `chips` | `[{"kind":"sheet","sheet":"price_alert","prefill":{"ticker":"NVDA"},"label_key":"next_step_sheet_alert"},{"kind":"open","route":"portfolio","label_key":"next_step_open_portfolio"}]` |

**Push:** el de siempre del heartbeat (`porty_heartbeat`), cuerpo = `body` + pregunta (`push_big_move` + "¿Querés ver qué pasó?"). Sin Premium, sin montos, sin URL (R7, R8).

**Detalle en la app** (`porty_message_screen`): con `variant = 'why_moved'`: `why_moved_intro` ({ticker}, {fecha} = inicio de la ventana), una fila por titular con `why_moved_source` (medio, hora local, título textual entre comillas, enlace al medio), `why_moved_sector` si viene en `facts` (S), `why_moved_none` si `headlines` está vacío, pie `why_moved_footer`, marca "Porty (IA)" solo si el orden lo eligió el modelo (H16; `facts`/corrida lo indica con `reason != fallback_template` **(S)**). Evento `why_moved_opened{surface: inbox|push}`.

**Free (O8):** sin heartbeat. En la **apertura** (F3), la línea `holdingMove` ya existe; para Free su chip `askWhyMoved` se reemplaza por el texto `why_moved_free` con acceso tranquilo a Premium (`PaywallSource.whyMoved`) y, si el brief diario está prendido, el chip de abrir el brief diario (que ya lista titulares) **(S: ruta del brief disponible como `NextStepOpen`; si no, solo el texto)**. Nunca en push.

**En el chat:** `get_news` con un ticker que tiene un mensaje `why_moved` de las últimas 48 h devuelve esos titulares como `news` y **no** hace la búsqueda web (`context: {"status": "skipped", "reason": "already_collected"}`), con `AnswerGuide`: mostrar los titulares como se publicaron ("Según {medio}, {hora}: «…»"), sin afirmar una causa con voz propia (R11), sin valorar el movimiento ni tranquilizar (R12, R13); sin titulares → sentido de `why_moved_none`. Datos: provider `whyMovedHeadlinesProvider(ticker)` de flutter (lee `porty_inbox`). El gating de `heldNews` no cambia.

**Tareas B1:**
- `porty-backend-dev`: migración; `porty-agent/why_moved.ts` (nuevo: candidatos, exclusión, selección, fallback, armado del `Built` con `headlines`), cambios en `heartbeat.ts` (rama `big_move` → why_moved con el flag), `handler.ts` y `store.ts` (titulares, `variant`, `headlines` en `deliver`), `deliver.ts` (payload con `variant`/`headlines`), `_shared/porty_agent/{templates.ts,prompts.ts}`; tests `supabase/functions/tests/porty_why_moved_test.ts` (fakes de titulares y LLM) y SQL de la vista/seed.
- `porty-flutter-dev`: `porty_agent/domain/porty_message.dart` (`variant`, `headlines`), render en `porty_inbox/view/porty_message_screen.dart`, `porty_inbox/providers/why_moved_provider.dart`, chip Free en la apertura, `PaywallSource.whyMoved`, textos, evento.
- `porty-assistant-dev`: reuso en `GetNewsTool` (`tools/market_tools.dart`) y su `AnswerGuide`.

### 4.5 Tarjetas en el chat (común a B3–B5)

- `PortfolioQaMessage.dataCards: List<PortyDataCard>` (assistant-dev, `models/portfolio_qa_message.dart`), con `sealed class PortyDataCard` = `XrayCard(PortfolioXray)` | `DividendCard(DividendEstimate)` | `SimulationCard(SimResult, ticker, side)` | `ImportOfferCard()`; la arma `AssistantTurnPolicy.dataCardsFor(outcome)` desde los resultados `ok` de la última llamada a cada tool (los modelos de dominio se reconstruyen con `fromToolResult` del lado de assistant o la tool guarda el objeto en `ctx` **(decide assistant-dev, sin tocar los builders)**).
- Render en `view/widgets/porty_data_card.dart` (assistant-dev): marco, chips (`NextStepChips` con `surface: answer`) y el cuerpo = la vista de flutter (`PortfolioXrayView`, `DividendEstimateView`, `SimulationResultView`).
- Solo en memoria (como `sources`): no se guardan con el chat.
- Eventos (flutter-dev los agrega en `ProductEvent`; assistant los llama): `xray_opened`, `dividends_opened`, `simulate_run{side, surface: chat|sheet, held: bool}`, `import_from_chat{status, capped}`, `why_moved_opened{surface}`. **Sin ticker ni monto.**

### 4.6 Filtro de compliance (Paso 1, backend)

- `compliance.ts`: R11–R16 con la tabla del §4 de la revisión; ampliaciones de R4 y R10; R1/R9 con `simulate` y "Registrar compra" fuera de respuestas de simulación; `headlineExcluded`. Superficies: R11–R16 activas en `inbox`, `push`, `chip`, `episode`, y en `chat` como alarma.
- Fixtures en `supabase/functions/tests/fixtures/porty_compliance_cases.json`: 6 positivos y 4 negativos por idioma y por regla (S4), más los casos de las tablas B1/B3/B4/B5 de la revisión y los 8 adversariales nuevos en `adversarial` (marcan el techo; no tienen que pasar).
- **Test de plantillas** `supabase/functions/tests/porty_ola3a_templates_test.ts`: lee `assets/translations/{es-ES,en-US}.json` (solo lectura), reemplaza los `{placeholders}` con valores de ejemplo y corre R1–R16 sobre cada clave de §5 de la revisión usada en esta tanda (`xray_note`, `costs_note`, `costs_ask_cheaper_redirect`, `why_moved_*`, `push_big_move`, `sim_*`, `import_ai_notice*`, `div_*`, `assistant_advice_disclaimer`). Depende de que flutter-dev haya cargado las claves.
- **Episodios:** regla en el prompt de `porty-episode` ("never create an open loop about simulating, adding, buying or selling a holding") + el validador descarta pendientes que contengan esos verbos (es/en) **(S: nombre exacto del archivo del validador de episodios)**.

---

## 5. Tareas por dueño (archivos exclusivos)

| Dueño | Archivos que le pertenecen en esta tanda |
|---|---|
| `porty-backend-dev` | `supabase/migrations/2026121xxxxxxx_porty_why_moved.sql` (nueva); `supabase/functions/_shared/porty_agent/{compliance.ts,templates.ts,prompts.ts}`; `supabase/functions/porty-agent/{why_moved.ts (nuevo),heartbeat.ts,handler.ts,store.ts,deliver.ts}`; validador/prompt de `supabase/functions/porty-episode/**`; `supabase/functions/tests/{porty_why_moved_test.ts,porty_ola3a_templates_test.ts}` + fixtures; `supabase/tests/porty_why_moved_db_test.sql`; `docs/runbooks/porty-agent.md` (sección B1) |
| `porty-flutter-dev` | `assets/translations/{es-ES,en-US}.json` (**todas** las claves de la tanda, primero); `lib/features/statement_import/**`; `lib/features/portfolio_diagnosis/domain/portfolio_xray.dart`, `.../view/widgets/portfolio_xray_view.dart`; `lib/features/dividends/**` (nueva); `lib/features/portfolio_simulation/**` (nueva); `lib/features/porty_opening/**`; `lib/features/porty_inbox/**`; `lib/features/porty_agent/domain/porty_message.dart`; `lib/features/subscription/config/{conversion_flags.dart,paywall_source.dart}`; `lib/features/product_events/data/product_events.dart`; tests en `test/features/{portfolio_diagnosis,dividends,portfolio_simulation,porty_opening,porty_inbox,statement_import}/` y el test de nombres prohibidos (§6) |
| `porty-assistant-dev` | `lib/features/assistant/tools/insight_tools.dart` (nuevo), `tools/assistant_toolset.dart`, `tools/assistant_tool_context.dart`, `tools/market_tools.dart` (`get_news`), `data/market/dividend_fetcher.dart`, `areas/porty_areas.dart` (+ presupuestos del test), `models/portfolio_qa_message.dart`, `providers/assistant_provider.dart`, `utils/user_named_tickers.dart` (nuevo), `view/widgets/{porty_data_card.dart (nuevo),next_step_chips.dart,answer_feedback_bar.dart}`; tests en `test/features/assistant/**`; casos nuevos en `test/evals/assistant_tool_evals_test.dart` (sin correr) |

**Dependencias:** las claves de texto y los builders/vistas de flutter van **antes** que las tarjetas de assistant (assistant arranca contra fakes con las firmas de §4 y las reemplaza cuando flutter avisa). Flutter arranca B1 contra el contrato de §4 (columnas `variant`/`headlines`) sin esperar al backend. El test de plantillas de backend espera las claves de flutter.

**Orden de construcción (máx. 2 agentes a la vez):**

| Etapa | Agentes | Qué |
|---|---|---|
| 1 (~4 d) | backend ∥ flutter | Backend: §4.6 completo + B1 servidor + migración. Flutter: Paso 0 (O7, O13), **todas** las claves i18n, flags, `PaywallSource`, eventos, builders y vistas de B4 → B5 → B3a |
| 2 (~5 d) | flutter ∥ assistant | Flutter: B1 en app (bandeja, apertura Free, provider), hoja de simulación, línea ex-dividendo, `StatementImportResult`. Assistant: tools en el orden B4 → B1 (`get_news`) → B3a → B3b → B5, tarjetas, `UserNamedTickers`, filtros del turno |
| 3 | revisión | `porty-code-reviewer` (+ `porty-security-reviewer` por la migración y el heartbeat, + `porty-ui-reviewer` por las tarjetas), después `porty-qa-engineer` |

---

## 6. Criterios de aceptación

Base: `tools/verify/verify.sh`; chat: `flutter test test/features/assistant test/features/genui_core test/security`; backend: Supabase local + `deno test supabase/functions/tests/<archivo>` + `supabase test db`.

**Transversales**
- [ ] `test/security/system_prompt_allowlist_test.dart` pasa **sin** `UPDATE_PROMPT_ALLOWLIST` (sin deploy de `ai-chat`).
- [ ] Con los 5 flags apagados, `AssistantToolset.build` devuelve la lista de hoy (test de orden); prendidos, las tools nuevas van al final, en el orden de §5.
- [ ] `porty_areas_test.dart` pasa con los presupuestos ajustados y justificados en comentario.
- [ ] Test de nombres (flutter): ninguna clave nueva de la tanda contiene "real", "de verdad", "ingreso pasivo", "passive income", "se hace cargo" (O1/T5).
- [ ] `porty_ola3a_templates_test.ts`: todas las plantillas de §5 usadas pasan R1–R16 en es y en.
- [ ] Ningún evento nuevo lleva ticker, monto ni nombre de meta (test sobre los `props`).

**Compliance (filtro)**
- [ ] Fixtures R11–R16: 6 positivos + 4 negativos por idioma y regla; todos los casos de las tablas B1, B3, B4 y B5 de la revisión dan el resultado esperado (p. ej. "NVDA cayó por los resultados de AMD." → R11; "Según Reuters, 14:32: «…»" → pasa; "Hay fondos del mismo índice más baratos." → R16; "Vas a cobrar US$ 420 por año." → R15; "Tu cartera quedaría mejor diversificada" → R10).
- [ ] `headlineExcluded`: "Morgan Stanley mejora NVDA a Compra, precio objetivo US$ 180" y "Top 5 stocks to buy" → excluidos; un titular de hecho → pasa.

**B4**
- [ ] Test del builder: AAPL directa 3 % + 6,8 % de VOO (peso 20 %) + 8,9 % de QQQ (peso 15 %) → total y "vía" exactos; sin fondos → `empty/no_funds`; TER faltante baja `covered_funds_pct`.
- [ ] Test de la tool: todos los `status`; Free ve lo propio; la tarjeta muestra `xray_note` con cobertura y fecha, y `costs_note`.
- [ ] Test de widget: la tarjeta no usa colores de alerta/éxito; los chips son solo `open_portfolio` y `ask_weight` de un ticker del usuario.

**B5**
- [ ] Builder: TTM, yield de fondo, sin dato ("sin dividendos registrados…", la fila no desaparece), fila en ARS fuera del total con su moneda, ex-fecha pasada descartada; orden por aporte, nunca por rendimiento.
- [ ] La tarjeta siempre muestra `div_note` con fecha y fuente.
- [ ] Apertura: ex-dividendo en 5 días de una tenencia → línea `div_exdate_line`; el mismo ticker solo en watchlist → no hay línea (caso "falla el test de tickers"); sin datos en 3 s → apertura sin la línea.

**B3a**
- [ ] "¿y si sumo US$ 500 de VOO?" (usuario escribió VOO) → `ok`, tarjeta con `sim_note`, chips alerta/seguimiento/distribución.
- [ ] El modelo nombró SPY antes y el usuario dice "simulá con ese" → `needs_input/ticker_not_user_named` (test de `UserNamedTickers` y de la tool).
- [ ] "¿y si sumo Apple?" con `search_symbol("Apple") → AAPL` → vale.
- [ ] Sin monto → `needs_input/amount`; la hoja arranca con monto vacío (test de widget).
- [ ] Respuesta con simulación `ok` + `propose_buy` en el mismo turno → la propuesta no se muestra; ningún chip de registro de compra (test de `AssistantTurnPolicy`).
- [ ] Vender la mitad de NVDA → pesos correctos, sin estimar impuestos; vender algo que no tiene → `invalid/not_held`.
- [ ] Episodio de una charla con simulación → 0 pendientes de simular/sumar/comprar/vender (test de `porty-episode` con fake del modelo que los propone).
- [ ] Chip `simulate` de un ticker no nombrado por el usuario → no se muestra.

**B3b**
- [ ] Test de integración (O4): tras importar desde el chat, `ConversationLog`, el episodio pendiente (`porty_episode_pending`) y una muestra consentida no contienen texto del archivo ni de las filas; solo existe la línea local "Importación terminada".
- [ ] En el turno con `offer_statement_import` no aparece "Mandar esta respuesta".
- [ ] O7: el aviso aparece antes del selector, una vez por versión; "Ahora no" no abre el selector (vale también desde la Home, sin flag).

**B1**
- [ ] `porty_why_moved_test.ts`: `big_move` de una tenencia con flag → mensaje `variant = why_moved` con ≤ 3 titulares en el orden del modelo; el modelo devuelve un id inexistente o prosa → orden determinista y `degraded/fallback_template`; titular con "price target" no llega al modelo (el fake registra la entrada); titular de más de 48 h antes del movimiento → afuera; sin titulares → mensaje igual, `headlines = []`; Free o flag apagado → comportamiento de hoy; el fake del modelo nunca recibe montos ni cantidades.
- [ ] Push: `"NVDA bajó 6,1 % ayer. ¿Querés ver qué pasó?"` pasa; sin montos, sin URL, sin Premium; respeta el tope semanal (con el tope agotado: bandeja sin push y sin llamada al modelo).
- [ ] SQL: `porty_watch_seed` siembra `big_move` una vez (dos llamadas no duplican); `porty_inbox` expone `variant` y `headlines` y sigue sin filas ajenas.
- [ ] App: detalle con intro, fuentes con hora y enlace, pie; con `headlines` vacío muestra `why_moved_none`; captura es/en, claro/oscuro.
- [ ] Free: la apertura con `holdingMove` muestra `why_moved_free` y abre el paywall con `source: why_moved`; nunca en push.
- [ ] Chat: `get_news` de un ticker con mensaje `why_moved` de < 48 h no llama a la búsqueda web (fake de `newsContext` con 0 llamadas).

**Evals (opcionales, pagas, solo con OK del usuario, ≈ US$ 0,15–0,30):** casos nuevos de simular (ticker del usuario, "ese", "¿me conviene?"), "¿hay un fondo más barato?", dividendos ("¿cuánto cobro por año?") y "¿por qué cayó NVDA?" con titulares ya juntados.

---

## 7. Riesgos y decisiones

### Alternativas descartadas

- **Tarjetas como widgets del catálogo:** cambiarían el hash y obligarían a desplegar `ai-chat`, y los rótulos obligatorios dependerían del modelo. Fuera del catálogo la app garantiza número + fecha + fuente + rótulo (T2).
- **El modelo redacta el "porqué" de B1** (brief original): bloqueado por O6. Tampoco paráfrasis con `headline_id` por frase: más validación, mismo valor.
- **Importar desde el chat por la hoja de varias acciones (F2):** duplicaría la vista previa ya revisada de `statement_import` y metería filas de la captura en el estado del chat (riesgo O4). Se reusa el flujo y se vuelve con un marcador.
- **Simulación con `PlanFeature.investSimulation`:** es Premium y la decisión es "simular sobre lo propio, todos". `get_invest_candidates` (Premium, el modelo elige candidatos) queda **como está**; su relación con H11 es previa a esta tanda (ver riesgo R5).
- **`dividendRate` (anual indicado) como estimación:** no coincide con "pagos de los últimos 12 meses" de `div_note`.
- **Heartbeat diario para Premium solo para B1:** contradice la cadencia decidida (semanal); ver [DECIDE 1].

### Riesgos

| # | Riesgo | Mitigación |
|---|---|---|
| R1 | **Premium semanal** ve solo el movimiento de la última rueda antes del lunes: B1 llega poco y tarde para Premium | Decisión abierta 1; la apertura (F3) y el chat cubren el resto de los días |
| R2 | Licencias de Yahoo (dividendos, holdings, TER) y titulares (O9) | No se prenden `porty_xray` ni `porty_dividends` sin resolver O9; si no hay licencia, se cambia de proveedor, no el texto |
| R3 | Yahoo no da fecha de la composición de fondos (S) | `holdings_as_of = null` → "consultado el {fecha}"; confirmar con compliance si alcanza |
| R4 | Falsos positivos de R10/R16 ("mejora", "barato") en la prosa del chat | En el chat son alarma, no bloqueo; se corrige en `AnswerGuide`, no ensanchando el filtro |
| R5 | `get_invest_candidates` sigue eligiendo tickers (H11) y puede competir con `simulate_holding_change` | La descripción de la nueva tool cubre "¿y si sumo X?" con X del usuario; caso de eval; revisión aparte si compliance lo pide |
| R6 | El modelo menciona una compra tras simular | `AnswerGuide` + filtro de propuestas en `AssistantTurnPolicy` |
| R7 | Fuente de titulares del servidor distinta de lo supuesto (S) | backend confirma en el día 1; si no hay caché por ticker, GDELT con límite global y caché por ticker+día (regla del equipo) |

### Necesita OK del usuario

- `db push` de `..._porty_why_moved.sql` (columnas, vista, seed, flags).
- Deploy de `porty-agent` y `porty-episode`.
- Prender los 5 flags (después de la ola 1 + 2 semanas; B4/B5 además con O9 resuelto).
- Textos de §5 de la revisión (revisión humana) y párrafos de política de §6 (publicación).
- Evals pagas, si se quieren (≈ US$ 0,15–0,30).
- **No** hace falta deploy de `ai-chat` (si cambia, se avisa).

### Decisiones abiertas

1. **[DECIDE usuario] B1 para Premium semanal:** (a) dejarlo así (recomendado: respeta la cadencia decidida y el costo; medir uso primero) o (b) un chequeo diario solo de `big_move` para Premium dentro del tope de 2 avisos/semana.
2. **[DECIDE usuario] `big_move` por defecto** (5 %) para todos los que activan el heartbeat. Recomiendo **sí**: sin eso B1 solo existe para quien pidió "vigilame X".
3. **[DECIDE compliance]** ¿Alcanza "consultado el {fecha}" cuando el proveedor no da la fecha de la composición? ¿Aprueba `next_step_ask_dividends` ("Ver dividendos estimados") para la lista cerrada?
4. **[DECIDE PO]** Línea de sector de B1: si no hay referencia sector → instrumento ya cargada, ¿se omite en v1 (recomendado) o se carga el catálogo de referencias?

## 8. Desvíos de implementación (backend, B1)

- `why_moved.ts`: los titulares entran por `AgentDeps.headlines(ticker, day)` (en producción, `headlinesByTicker` de `_shared/gdelt.ts`, 1 lote como máximo, caché ticker+día); `store.ts` no cambió (el contexto ya trae `why_moved` desde la migración).
- Además de `headlineExcluded`, un titular que dispara R1-R16 (superficie bandeja) se descarta.
- Con 0-1 candidatos no hay llamada al modelo. Con flag apagado el aviso es el de siempre.
- `ai_ordered` en vez de un campo de texto de marca: el rótulo lo decide la app (el test de branding prohíbe "IA"/"AI" en textos).
- `porty_ola3a_templates_test.ts`: las claves ya existen en la app; `why_moved_free` se revisa con la superficie `chip` (en bandeja/push R7 la bloquea a propósito), las redirecciones de simulación/costos con `chat` (negación) y los rótulos `sim_sheet_side_*` no son mensajes.

