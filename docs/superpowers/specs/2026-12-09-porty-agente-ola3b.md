# Spec: agente Porty, ola 3 · tanda 3b (B2 rendimiento por precio, B6 aportes a metas)

**Fecha:** 2026-12-09 · **Autor:** porty-architect · **Estado:** propuesta; decisiones abiertas marcadas **[DECIDE]**.
**Implementa:** brief `docs/product/briefs/2026-12-09-porty-agente.md`, sección "Ola 3 · plan de construcción (09/12)", ítems **B2** (con su discovery) y **B6**.
**Manda sobre esta spec:** la revisión `docs/legal/reviews/2026-12-09-porty-agente-ola3.md` (O1, O2, O5, O9, O10, O12, R14, textos de §5, reglas de §3.5 y §3.6). Si algo de acá choca con ella, gana la revisión.
**Decisiones del usuario (09/12, `docs/product/decisions.md`):** total para Free; tasa anual + comparación con el S&P para Premium y Gold (monetization revisa antes de cerrar); avisos nuevos dentro del tope semanal 1/2/3; nada se prende sin la ola 1 prendida y 2 semanas de lectura.
**Base que se reusa:** spec 3a (`2026-12-09-porty-agente-ola3a.md`: tarjetas fuera del catálogo `PortyDataCard`, `insight_tools.dart`, filtro R11–R16, test de plantillas), spec base, contrato de agenda, heartbeat (`porty-agent/heartbeat.ts`, `goal_pace`), bandeja `porty_messages` (`variant`), chips (`NextStepSheetKind.goalContribution`), `propose_goal_change`, deshacer (`porty_undo_executor.dart`).

> **Supuestos sin verificar** marcados **(S)**: el dev dueño los confirma antes de codear y avisa al architect si no se cumplen.

### Hallazgo que cambia el brief

**`goal_contributions` no existe.** La creó `20261011070000_user_goals.sql` y la **borró** `20261011080000_goal_funding.sql` (`drop table if exists public.goal_contributions;`, "era de la versión anterior"). Hoy el progreso de una meta = valor de mercado de `linked_tickers` + `external_savings`. B6 **recrea** la tabla en una migración nueva, con otra forma. La revisión de compliance ya contempló guardar aportes (monto, fecha, `note`) en §6, así que no es un dato nuevo para ellos, pero se les avisa (ver §7).

---

## 1. Objetivo

- **B2:** responder "¿cuánto gané?" sumando todos los brókers y lo vendido, por precio: resultado acumulado (USD y %) por posición y total para todos; tasa anual ponderada por aportes y comparación con el S&P 500 en la misma base para Premium/Gold, con cortes O2 y cobertura visible. Tool del chat + tarjeta + pantalla "Tu rendimiento (por precio)". El discovery de brókers queda escrito.
- **B6:** que una meta tenga historia de aportes: registrarlos (pantalla, chat con deshacer, o confirmando una compra que trajo la sincronización, **sin marcar**), y que `goal_pace` mida el ritmo con aportes reales y avise solo si el ritmo cambió, sin montos ni nombre en el push.

**Listo** = flags de §3.3 prendibles al 100 % con §6 en verde, **sin cambiar el hash del system prompt** (sin deploy de `ai-chat`), textos de la revisión §5 aprobados por el usuario y discovery publicado.

## 2. Fuera de alcance

- Tabla de operaciones o movimientos de caja, TWR exacto, dividendos cobrados, comisiones, impuestos (si el discovery la pide: spec y revisión de compliance nuevas).
- Tipo de cambio: v1 **no convierte**; lo que no cotiza en USD queda fuera y se dice (O2.5).
- Tasa anual por posición (O2.3: v1 no anualiza ninguna posición, solo el total).
- Editar la fecha de compra de posiciones sincronizadas (el chip de cobertura solo lleva a verlas).
- Detectar aportes por **aumento de cantidad en la misma fila** (Binance y cualquier bróker que agregue la tenencia): v1 solo detecta **lotes nuevos** (S, lo confirma el discovery).
- Metas en moneda distinta de USD para detección y `goal_pace` v2 (como hoy `goal_pace`: solo USD).
- Débito automático, recordatorio mensual (ya existe `contribution_reminder`), rango de probabilidad de llegar.
- Meta gratis para Free (si el usuario la aprueba algún día, entra sola por `PlanFeature.goals`).

---

## 3. Decisiones transversales

### 3.1 System prompt: no cambia

- Tarjeta de B2 **fuera del catálogo**, como las de 3a: `PerformanceCard` nueva en `PortyDataCard`, armada por `AssistantTurnPolicy.dataCardsFor` desde el resultado `ok` de `get_price_performance`. Rótulos obligatorios (`rr_title`, `rr_disclaimer`, `rr_coverage`, `rr_no_annual`, `rr_compare`, `rr_compare_note`) los dibuja la app.
- **O1 pide la regla "no llames 'real' al rendimiento" en el prompt.** Va en la **descripción de la tool** (viaja en todas las requests, igual que el system prompt) y en el `AnswerGuide`; no en el system prompt. Mismo efecto, sin hash nuevo. **[DECIDE compliance 1]** confirmar la equivalencia.
- `propose_goal_change` suma la operación `add_contribution` (cambia el schema de la tool, no el system prompt ni el catálogo; memoria: el hash = system prompt + catálogo).
- `test/security/system_prompt_allowlist_test.dart` pasa sin regenerar. Si assistant-dev necesita tocar el prompt, frena y escala.

### 3.2 Datos al modelo (T6) y persistencia (T7)

- B2 se calcula **en la app** (como el benchmark de la Home): al modelo va el resultado ya calculado, como cualquier tool del chat. Nada se guarda.
- B6 guarda `goal_contributions` y `goal_contribution_asks` (ids y contadores, sin montos). El heartbeat de B6 es **plantilla pura, sin modelo**: ni montos, ni `label`, ni `note` van a OpenAI en el fondo. El `label` de la meta tampoco se guarda en `porty_messages`: la app lo pone al mostrar (§4 B6).
- `note` solo se ve en la pantalla de la meta; no entra en `saved_goals` del chat ni en episodios. Desde el chat, `note` solo si el usuario la dictó, y se muestra en la tarjeta de confirmación.
- Analítica (O12): sin ticker, sin monto, sin nombre de meta.

### 3.3 Flags en `app_config` (`PortyRolloutFlag`, todos en `{"percent":0,"users":[]}`)

| Clave | Ítem | Quién decide |
|---|---|---|
| `porty_price_performance` | B2 | app (tool, tarjeta, entrada en la Home) |
| `porty_goal_contributions` | B6 | app (`add_contribution`, hoja, sección en la meta, pregunta de la apertura) **y** servidor (`_rollout_on`, `goal_pace` v2) |

Se crean en la migración de B6 (`on conflict do nothing`). La app los lee en `conversion_flags.dart`. **Encendido:** después de la ola 1 + 2 semanas; B2 además con O9 resuelto (licencia de la serie del S&P de Yahoo) y con el OK de monetization (§3.4).

### 3.4 Planes

- **Sin `PlanFeature` nueva.** Tasa anual **y** comparación se piden con `PlanFeature.benchmark` (Premium/Gold, hoy "comparar contra el S&P"). Se actualiza su doc comment. El total (acumulado) usa `ownPortfolio` (todos).
- **[DECIDE monetization 2]** antes de prender: si prefieren separar "tasa anual" de "comparación", se crea `PlanFeature.performanceAnnual` (flutter en `plan_matrix.dart` + assistant en el mapeo de `assistant_tool_context.dart`, **en la misma etapa** para no romper el `switch`). El contrato JSON no cambia.
- B6: `PlanFeature.goals` (Premium/Gold), como las metas hoy.
- `PaywallSource.pricePerformance` (nueva). Copy del paywall: `rr_paywall`.

### 3.5 Costo de IA

| Qué | Cálculo | Por usuario activo/mes |
|---|---|---|
| `get_price_performance` y `add_contribution` en el prefijo | ~450 tokens de definiciones, cacheadas (0,02/M en `fast`) | < 0,001 |
| Turnos que los usan | turnos normales, ya en la cuota | 0 extra |
| `goal_pace` v2 en el heartbeat | plantilla, sin modelo | 0 |
| Serie del S&P | Yahoo vía edge `yahoo` (ya se baja para la Home Premium) | 0 de IA |

Total ≈ US$ 0,001/usuario/mes. Sin evals pagas obligatorias.

---

## 4. Ítems: contrato, cambios por capa y tareas

### Paso 0 · Discovery de brókers (1 día, `porty-backend-dev`)

- Entregable: `docs/superpowers/research/2026-12-1x-porty-operaciones-brokers.md`. Por bróker (eToro, Binance, SnapTrade): qué trae hoy en abiertas (¿un lote por compra o un agregado por ticker?), cerradas (¿fecha de compra del lote cerrado? ¿`realized_pnl`?), dividendos, comisiones, moneda; qué permiten guardar y mostrar los términos de cada API; si una compra nueva llega como **fila nueva** de `positions` (detectable por B6) o como **cambio de cantidad**.
- Reglas (revisión §3.5): **cuentas de prueba del equipo** o lectura de código y documentación, nunca datos de usuarios ni prod; no se guarda nada nuevo; si concluye que hace falta tabla de operaciones, lo deja como recomendación (otra spec, otra revisión).
- Salida que esta spec necesita: confirmar (S1) que `closed_positions` no tiene fecha de compra y (S2) qué brókers crean fila nueva por compra. Si algo contradice §4, avisa al architect antes de la etapa 2.

### B2 · Tu rendimiento (por precio) (`get_price_performance`)

**Cálculo (puro, en la app):** `PricePerformanceBuilder.build(PricePerformanceInputs)` en `lib/features/performance/domain/price_performance.dart`.

```dart
class PricePerformanceInputs {
  List<Position> lots;                 // filas abiertas de positions (cada fila = un aporte en su fecha)
  Map<String, double> priceUsd;        // precio actual por ticker; falta = ticker sin precio
  Set<String> nonUsdTickers;           // cotizan en otra moneda (S3) → fuera de todo lo USD
  List<ClosedLot> closed;              // closed_positions: ticker, quantity, avgPurchasePrice, closePrice, closeDate
  List<PriceCandle>? sp500;            // ^GSPC diario (índice de precios); null si no se pidió (Free) o falló
  bool annualAllowed;                  // SubscriptionPolicy.allows(tier, PlanFeature.benchmark)
  DateTime now;
}
class PricePerformance {
  DateTime asOf;
  PerfTotal total;                     // todos los planes
  PerfCoverage coverage;
  List<PerfPosition> positions;        // por ticker, orden por |resultUsd| desc, ≤ 15 en la tool (todas en pantalla)
  PerfAnnual annual;
}
class PerfTotal { double resultUsd, resultPct, unrealizedUsd, realizedUsd, investedUsd; }
class PerfCoverage { double pct; int undatedPositions; List<String> otherCurrencyTickers; }
class PerfPosition { String ticker; double resultUsd; double resultPct; DateTime? firstBuy; bool dated; bool closedOnly; }
class PerfAnnual {
  PerfAnnualStatus status;             // ok | locked | notShown | failed
  String? reason;                      // under_one_year | low_coverage | no_dated_lots | no_solution | sp500_unavailable | series_short
  double? portfolioPct; double? weightedYears; DateTime? since;
  double? sp500Pct; double? diffPts;   // diffPts = portfolioPct − sp500Pct (con signo, sin verbo)
  DateTime? sp500AsOf;
}
```

**Método (se muestra en el toque "Cómo lo calculamos"):**
1. **Lote abierto** i (USD, con precio): `invested_i = qty × purchase_price`, `value_i = qty × price`. No realizado = Σ(value − invested) sobre **todos** los lotes USD (con y sin fecha: la ganancia no necesita fecha).
2. **Realizado** = Σ `(close_price − avg_purchase_price) × qty` de `closed_positions` USD. Base del % = Σ invested abiertos + Σ `avg_purchase_price × qty` cerrados. `resultPct = (no realizado + realizado) / base`.
3. **Cobertura** = valor de lotes USD con `purchase_date_known = true` / valor total de la cartera (incluye lo no USD en el denominador, así baja la cobertura). Lotes sin fecha y no USD se cuentan en `rr_coverage`.
4. **Tasa anual "ponderada por tus aportes"** (no se llama TIR ni TWR, O2.6): tasa `r` que hace `Σ −invested_i·(1+r)^(−d_i/365) + Σ value_i = 0` sobre lotes **cubiertos** (con fecha, USD), `d_i` = días desde la compra. Bisección en `[−0,99; 100]`, 200 iteraciones, tolerancia 1e−7; sin raíz → `notShown/no_solution`.
   - **Las cerradas no entran en la tasa** (no tienen fecha de compra, S1): la tasa es "sobre lo que tenés hoy"; el toque lo dice.
5. **Cortes O2 (en este orden):** sin lotes cubiertos → `no_dated_lots`; cobertura < 70 % → `low_coverage` (sin tasa ni comparación; el acumulado se rotula "sobre el {pct} %"); lote cubierto más antiguo < 365 días **o** período ponderado `Σ invested_i·d_i / Σ invested_i` < 365 días → `under_one_year` (`rr_no_annual`). Recién después, plan sin `benchmark` → `locked` (sin calcular la tasa ni bajar la serie). Así un Free que igual no vería tasa recibe `rr_no_annual` y no un paywall (por defecto de [DECIDE 2]).
6. **S&P 500 (O10):** mismos flujos, mismas fechas: `units_i = invested_i / close(^GSPC, último cierre ≤ fecha_i)`; valor hoy = Σ units × último cierre; misma bisección. `^GSPC` es índice **de precios** (sin dividendos), misma base que la cartera "por precio"; la tarjeta dice "S&P 500 (índice de precios, sin dividendos)". Si la serie no llega a la fecha del lote más antiguo → `sp500Pct = null`, `reason: series_short` (se muestra la tasa de la cartera sola). Serie caída → `sp500_unavailable`, igual.
7. **Monedas:** solo lo que cotiza en USD **(S3: cómo sabe hoy la app la moneda de cotización — `display_currency`/quote; si la Home suma todo como USD, flutter-dev avisa: es un bug previo y se decide aparte)**.

**Datos:** `PricePerformanceRepository` (flutter, `lib/features/performance/data/`) junta posiciones, cerradas (`closed_position_supabase_data_source.dart`, S: entidad reusable), precios y `quoteRepository.getHistoricalDaily('^GSPC')` (**S4: confirmar que el rango de la serie diaria cubre ≥ 5 años; si no, `series_short` va a ser frecuente y hay que pedir más rango al edge `yahoo`**). Provider `pricePerformanceProvider` (`FutureProvider.autoDispose`). La tool lo usa vía `ctx` (assistant-dev elige cómo, sin tocar el builder).

**Tool** `get_price_performance` (sin argumentos, área `portfolio`, gating `ownPortfolio`; la parte anual con `ctx.allows(PlanFeature.benchmark)`), existe solo con el flag prendido:

```json
{"status": "ok", "as_of": "2026-12-09", "currency": "USD", "basis": "price_only",
 "total": {"result_usd": 1840.5, "result_pct": 12.4, "unrealized_usd": 1500.2,
           "realized_usd": 340.3, "invested_usd": 14840.0},
 "coverage": {"pct": 85.0, "undated_positions": 3, "other_currency_tickers": ["GGAL.BA"]},
 "positions": [{"ticker": "VOO", "result_usd": 910.0, "result_pct": 18.2,
                "first_buy": "2024-03-02", "dated": true, "closed_only": false}],
 "annual": {"status": "ok", "portfolio_pct": 9.1, "weighted_years": 1.8, "since": "2023-05-10",
            "sp500": {"pct": 12.0, "diff_pts": -2.9, "basis": "price_index", "as_of": "2026-12-08"}}}
```

- `annual` con plan Free: `{"status": "locked", "required_plan": "premium"}` (nunca "no hay datos"). Con corte: `{"status": "not_shown", "reason": "under_one_year"}`.
- `status` raíz: `ok` | `empty` (`reason: no_positions`) | `failed` (precios caídos).
- **Descripción de la tool (inglés)** incluye: "Price-only performance (no dividends, fees or taxes). Never call it 'real' return or say 'how much you really made'; say 'price-only performance'." (O1)
- **`AnswerGuide`:** una o dos frases con cifras del resultado, sin recalcular ni redondear distinto (T2); decir "por precio"; si hay comparación, solo la forma de `rr_compare` con "diferencia", nunca verbos R14 ("le ganaste", "superaste", "outperformed"…), ni "podrías haber", ni adjetivos (R12: "buen año"); si `not_shown`, el sentido de `rr_no_annual` o de cobertura; si `locked`, el sentido de `rr_paywall` sin "descubrí si le ganaste"; nunca proyectar ("a este ritmo", R4); la tarjeta trae los números.

**Tarjeta en el chat** (`PerformanceCard(PricePerformance)`, cuerpo = `PricePerformanceView` de flutter): `rr_title`; resultado acumulado (USD y %), no realizado / realizado; `rr_coverage` **en la tarjeta** si < 100 % (no solo en el toque); bloque anual: `rr_compare` + `rr_compare_note` | `rr_no_annual` | candado con `rr_paywall`; pie `rr_disclaimer` + "al {as_of}, precios de {fuente}"; toque "Cómo lo calculamos" (`rr_method`, ver §4.6). Sin verde/rojo para la diferencia con el S&P (los colores de ganancia/pérdida propios, como en la Home, sí). Chips: `next_step_open_performance` (pantalla) y, si `undated_positions > 0`, `next_step_open_undated` (abre la pantalla filtrada en "sin fecha").

**Pantalla** `PricePerformanceScreen` (`lib/features/performance/view/`, `PerformanceRouter`): la misma vista + lista completa de posiciones (acumulado por posición; nunca tasa anual por posición) + sección "Sin fecha de compra" (cada fila abre el detalle de la posición existente). Entrada: tarjeta chica en la Home junto a `ClosedPositionsEntryCard` (`lib/presentation/flows/home/ui/home_screen.dart`, solo con flag). Evento `price_performance_viewed{surface: chat|screen|home, annual: ok|locked|not_shown}`.

**Tareas B2:**
- `porty-flutter-dev`: `lib/features/performance/**` (domain, data, providers, view, nav), alta del router, entrada en la Home, `PaywallSource.pricePerformance`, doc comment de `PlanFeature.benchmark`, claves i18n, evento. Tests `test/features/performance/price_performance_test.dart` (ver §6) y widget de la vista.
- `porty-assistant-dev`: `GetPricePerformanceTool` en `tools/insight_tools.dart`, alta en toolset/áreas, `PerformanceCard` en `models/porty_data_card.dart` + render en `view/widgets/porty_data_card.dart`, `AssistantTurnPolicy`.
- `porty-backend-dev`: discovery; flag en la migración; fixtures y plantillas de compliance (§4.6).

### B6 · Aportes a la meta (`goal_contributions` + `goal_pace` v2)

**Convivencia con `external_savings` (regla 7 de §3.6: un solo número y su historia):**
- El **progreso** de la meta sigue siendo uno solo: valor de `linked_tickers` + `external_savings`. No aparece ningún "total aportado" que compita con él.
- Cada aporte tiene `kind`: `outside` (plata fuera de la app: **suma a `external_savings` en la misma transacción**) o `invested` (compró algo vinculado: el valor ya entra por `linked_tickers`, `external_savings` no cambia).
- Editar a mano "lo que tenés afuera" (hoy) sigue siendo **corregir el saldo**, no un aporte: no crea fila ni cuenta para el ritmo. El chat lo distingue: "puse/aporté X" → `add_contribution`; "tengo X afuera" → `set_outside_savings` (como hoy).
- El ritmo (`goal_pace` v2 y la sección de la meta) usa **solo** `goal_contributions`.

**Contrato de datos** (migración nueva `2026121xxxxxxx_porty_goal_contributions.sql`, idempotente):

```sql
create table if not exists public.goal_contributions (
  id uuid primary key default gen_random_uuid(),
  goal_id uuid not null references public.user_goals (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  amount numeric not null check (amount <> 0 and abs(amount) < 100000000),  -- moneda de la meta
  contributed_on date not null default current_date,
  kind text not null default 'outside' check (kind in ('outside', 'invested')),
  source text not null default 'app' check (source in ('app', 'porty', 'sync')),
  position_id uuid,                     -- solo source='sync'; sin FK (positions es pre-CLI)
  note text check (note is null or char_length(note) <= 140),
  created_at timestamptz not null default now(),
  check ((source = 'sync') = (position_id is not null)),
  check (kind = 'outside' or amount > 0)            -- retiros solo de lo de afuera
);
create unique index if not exists goal_contributions_position_uq on public.goal_contributions (goal_id, position_id) where position_id is not null;
create index if not exists goal_contributions_goal_idx on public.goal_contributions (goal_id, contributed_on desc);
-- RLS: select own (user_id = auth.uid()). Sin insert/update/delete directos: solo por RPC (mantiene external_savings consistente).

create table if not exists public.goal_contribution_asks (       -- sin montos
  goal_id uuid not null references public.user_goals (id) on delete cascade,
  position_id uuid not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  shown_count smallint not null default 0 check (shown_count between 0 and 2),
  answer text check (answer in ('logged', 'not_contribution')),
  updated_at timestamptz not null default now(),
  primary key (goal_id, position_id)
);  -- RLS: select own; escritura solo por RPC.
```

RPCs (`security definer`, `auth.uid()`, `set search_path = public`, `grant execute ... to authenticated`):

| RPC | Entrada | Salida | Errores (`raise exception`) |
|---|---|---|---|
| `goal_contribution_add` | `p_goal_id uuid, p_amount numeric, p_on date default current_date, p_kind text default 'outside', p_note text default null, p_source text default 'app', p_position_id uuid default null` | `{"id": uuid, "external_savings": numeric}` | `goal_not_found` (ajena o no activa), `future_date`, `insufficient_savings` (outside negativo que deja < 0), `position_not_eligible` (sync: la fila no es del usuario, ticker no vinculado, o `source = 'manual'`), `already_logged` |
| `goal_contribution_delete` | `p_id uuid` | `{"external_savings": numeric}` (resta si era outside) | `not_found`, `savings_changed` (el saldo quedaría < 0) |
| `goal_contributions_list` | `p_goal_id uuid, p_limit int default 20` | `[{"id","amount","contributed_on","kind","source","note"}]` desc | — |
| `goal_contribution_candidates` | — | `[{"goal_id","position_id","ticker","quantity","amount_usd","purchase_date"}]` | — |
| `goal_contribution_ask_mark` | `p_goal_id, p_position_id, p_event text in ('seen','not_contribution')` | `void` (`seen` suma 1 hasta 2) | — |

- `goal_contribution_add` con `p_position_id` marca `answer = 'logged'` en `goal_contribution_asks` (upsert).
- **Candidatos** (B6.2): filas de `positions` del usuario con ticker en `linked_tickers` de una meta **activa en USD**, `source <> 'manual'`, `purchase_date_known`, `purchase_date >= greatest(meta creada, now() − 45 días)`, sin aporte con ese `position_id`, sin `answer` y `shown_count < 2`. `amount_usd = quantity × purchase_price`. Máx. 3, más recientes primero. **(S2: lotes nuevos = filas nuevas; lo confirma el discovery.)**
- `agent_heartbeat_context` redefinida **copiando la vigente** (`20261209110000_porty_why_moved.sql`) y sumando a cada meta: `"contrib_28d"` (Σ `amount` con `contributed_on > hoy − 28`), `"contrib_count_90d"` y `"monthly_needed"` (aporte mensual del plan guardado; **S5: ruta en `user_goals.plan`, p. ej. `plan->'inputs'->>'monthly_contribution'`; backend la confirma con `GoalPlanSnapshot.fromJson`**; null si no hay).
- `porty_messages.variant`: el check pasa a `variant in ('why_moved', 'goal_pace')` (drop/add del constraint por nombre, idempotente).
- Flags de §3.3 (`on conflict do nothing`).
- Borrado de cuenta: las dos tablas con FK `on delete cascade` a `auth.users` y a `user_goals`; correr la guardia de catálogo (`account_deletion_db_test.sql`) y, si la pide, sumarlas. Exportación manual (H7d): `goal_contributions` entra en el inventario de datos (doc del runbook).
- **S6:** si `porty_actions` tiene un check de operaciones de deshacer en la base, la migración suma `delete_goal_contribution`.

**`goal_pace` v2 (heartbeat, `_rollout_on('porty_goal_contributions', uid)`):**
- Aplica solo si la meta es USD, tiene `monthly_needed > 0` y `contrib_count_90d ≥ 1`; si no, `goal_pace` sigue como hoy (avance vs tiempo).
- `needed_28d = monthly_needed × 28 / 30.44`; `ratio = contrib_28d / needed_28d`; tramo `low` (< 0,5) · `mid` (0,5–1) · `met` (≥ 1). Firma `goal_pace2:{goal_id}:{tramo}`.
- **Avisa solo si el tramo cambió:** si `last_signal` del ítem no es una firma `goal_pace2:{id}:*` (primera vez) se registra sin entregar; si es igual, nada; si cambió, mensaje. **(S7: el heartbeat hoy no tiene "registrar sin entregar"; backend agrega `silent: true` en `Signal` que actualiza `last_signal` sin `deliver` ni consumir tope.)**
- Hereda todo: Premium semanal / Gold diario, tope semanal 1/2/3, opt-in de push, cooldown, guardas. **Sin modelo.**

**Mensaje** (`kind = 'heartbeat'`, `variant = 'goal_pace'`):

| Campo | Valor |
|---|---|
| `title` | ES `Tu meta, hoy` / EN `Your goal today` (como `buildGoal`) |
| `body` | `push_goal_pace` (sin montos ni nombre): respaldo para apps viejas |
| `question_key` | `q_see_goal_impact` (existente) |
| `facts` | `[{"id":"f1","label":"Contributed, last 4 weeks","value":150,"unit":"usd","private":true,...},{"id":"f2","label":"Needed, same period","value":400,"unit":"usd","private":true,...}]` |
| `chips` | `[{"kind":"sheet","sheet":"goal_contribution","prefill":{"goal_id":"<uuid>"},"label_key":"next_step_sheet_goal_contribution"}]` |

- **Push** (O5): `push_goal_pace` literal. Sin montos, sin nombre de meta, sin "atrasado".
- **Detalle en la app:** con `variant = 'goal_pace'` arma `goal_pace_inbox` con `{done}`=f1, `{needed}`=f2 y `{goal}` = `label` buscado **localmente** por `goal_id` del chip (si no lo encuentra, "tu meta"). El `label` nunca viaja en el mensaje.

**Registrar un aporte (pantalla y chips):**
- `GoalContributionSheet` (flutter, `lib/features/goals/view/goal_contribution_sheet.dart`): monto (moneda de la meta), fecha (≤ hoy, por defecto hoy), tipo ("Fuera de la app" / "Compré algo de la meta"), nota opcional. Llamada: `goalContributionSheetShow(context, ref, goalId, {prefill})`.
- `NextStepSheetKind.goalContribution` pasa de abrir el detalle a abrir la hoja (`next_step_chips.dart`, assistant).
- Detalle de la meta: sección "Aportes": ritmo (`goal_pace_inbox` con datos locales, sin adjetivos), últimos aportes (fecha, monto, origen "desde Porty" / "de tu bróker"), borrar con confirmación. Sin color de bueno/malo.

**Pregunta de la sincronización (B6.2, H13c):** en la **apertura del chat** (F3, `porty_opening`), si `goal_contribution_candidates` trae algo y el flag está prendido: línea `goal_contrib_ask` ({goal} local, {qty}, {ticker}, {fecha}) con dos chips **del mismo peso**: "Registrar aporte" (abre la hoja con monto = `amount_usd`, tipo `invested`, sin guardar hasta que el usuario toque Guardar; llama `goal_contribution_add` con `p_source = 'sync'` y `p_position_id`) y `goal_contrib_no` (`ask_mark not_contribution`). Al mostrarse: `ask_mark seen`. Máx. 2 apariciones; ignorada → no se guarda nada. **Nunca push.** La detección no se usa para ninguna otra regla.

**Chat:** `propose_goal_change` suma `change: "add_contribution"` con `amount` (número, moneda de la meta, puede ser negativo solo con `kind: outside`), `date` (opcional, `YYYY-MM-DD`, ≤ hoy), `kind` (`outside` por defecto | `invested`), `note` (solo si el usuario la dictó). Tarjeta de confirmación de siempre (muestra nota si hay). Ejecuta `goal_contribution_add(p_source = 'porty')`; deshacer `UndoOp.deleteGoalContribution` con `args {"contribution_id"}` y `expect {"exists": true}` → `goal_contribution_delete`. `saved_goals` del contexto suma `contributed_last_28d` y `needed_28d` (sin notas). Descripción de la tool: "puse/aporté" = `add_contribution`; "tengo X afuera" = `set_outside_savings`.

**Eventos:** `goal_contrib_logged{source: app|porty|sync, kind}`, `goal_contrib_ask_answered{answer: logged|not_contribution}`. Sin montos ni nombre.

**Tareas B6:**
- `porty-backend-dev`: migración; `porty-agent/heartbeat.ts` (`goal_pace` v2, `silent`), `GoalRow` con los 3 campos, `handler.ts`/`deliver.ts` si hace falta para `variant` y `silent`; `_shared/porty_agent/templates.ts` (`buildGoalPace`); tests `supabase/functions/tests/porty_goal_pace_v2_test.ts` y `supabase/tests/goal_contributions_db_test.sql`.
- `porty-flutter-dev`: `lib/features/goals/**` (repositorio con las 5 RPCs, dominio `GoalContribution`/`GoalContributionCandidate`, hoja, sección en el detalle), `lib/features/porty_opening/**` (pregunta), `lib/features/porty_inbox/**` (render `goal_pace`), `lib/features/porty_agent/domain/porty_message.dart` (variant), claves, eventos.
- `porty-assistant-dev`: `tools/manage_tools.dart` (`add_contribution`), `models/manage_action.dart` (`ManageOp.goalContribution`), `providers/assistant_provider.dart` (ejecución + undo), `services/porty_undo_executor.dart` (`deleteGoalContribution`), `tools/goal_tools.dart` (S: archivo de `GoalTools`) para `saved_goals`, `view/widgets/next_step_chips.dart` (hoja).

### 4.5 Claves de texto (flutter-dev, primero, es y en)

De la revisión §5, literal: `rr_title`, `rr_disclaimer`, `rr_coverage`, `rr_no_annual`, `rr_compare`, `rr_compare_note`, `rr_paywall`, `goal_contrib_ask`, `goal_contrib_no`, `goal_pace_inbox`, `push_goal_pace`.
Nuevas de esta spec (**[DECIDE compliance 3]** las aprueba): `rr_method` (cómo se calcula: lotes como aportes, por precio, tasa "ponderada por tus aportes", cerradas solo en el acumulado, sin conversión de moneda, S&P índice de precios), `rr_sp500_basis` ("S&P 500 (índice de precios, sin dividendos)"), `rr_low_coverage` ("Con menos del 70 % de tu cartera con fecha de compra no mostramos tasa anual ni comparación."), `rr_other_currency` ("{tickers} cotizan en otra moneda y no se suman."), `rr_series_short`, `next_step_open_performance`, `next_step_open_undated`, `goal_contrib_sheet_*` (título, tipo, nota, guardar), `goal_contrib_section_*`, `goal_contrib_source_porty`, `goal_contrib_source_sync`, `goal_contrib_register`. Ninguna con "real", "de verdad", "le ganaste", "atrasad", "dueño".

### 4.6 Compliance (backend)

- Fixtures en `porty_compliance_cases.json`: las tablas B2 y B6 de la revisión §3.5/§3.6 literal (incluye "Tu rendimiento real es 9 %." → falla nombre; "Le ganaste al S&P por 2 puntos." → R14; "Tu meta Casa: aportaste US$ 150." en push → R8; "Te atrasaste con tu meta Casa." → R10/R12).
- **Chequeo de nombre** (O1/T5): `realReturnNamed(text, lang)` en `compliance.ts` (`rendimiento real`, `de verdad`, `real return`, `really made`), superficies `inbox`, `push`, `chip`, `episode` y `chat` como alarma.
- **Push de metas sin nombre:** el test de `goal_pace` v2 verifica que el payload de push no contiene el `label` de la meta del fake ni dígitos de montos.
- **Test de plantillas** `supabase/functions/tests/porty_ola3b_templates_test.ts` (mismo patrón que 3a): R1–R16 + nombre sobre cada clave de §4.5, es y en.

---

## 5. Tareas por dueño (archivos exclusivos)

| Dueño | Archivos |
|---|---|
| `porty-backend-dev` | `docs/superpowers/research/2026-12-1x-porty-operaciones-brokers.md`; `supabase/migrations/2026121xxxxxxx_porty_goal_contributions.sql` (nueva); `supabase/functions/porty-agent/{heartbeat.ts,handler.ts,deliver.ts}`; `supabase/functions/_shared/porty_agent/{templates.ts,compliance.ts}`; `supabase/functions/tests/{porty_goal_pace_v2_test.ts,porty_ola3b_templates_test.ts,porty_heartbeat_test.ts}` + fixtures; `supabase/tests/goal_contributions_db_test.sql` (+ `account_deletion_db_test.sql` si la guardia lo pide); `docs/runbooks/porty-agent.md` (sección B6) |
| `porty-flutter-dev` | `assets/translations/{es-ES,en-US}.json` (**todas** las claves, primero); `lib/features/performance/**` (nueva); `lib/config/navigation/app_router.dart`; `lib/presentation/flows/home/ui/home_screen.dart` (+ widget de entrada en `lib/features/performance/view/widgets/`); `lib/features/goals/**`; `lib/features/porty_opening/**`; `lib/features/porty_inbox/**`; `lib/features/porty_agent/domain/porty_message.dart`; `lib/features/subscription/config/{conversion_flags.dart,paywall_source.dart}`; `lib/domain/subscription/plan_matrix.dart` (solo doc comment); `lib/features/product_events/data/product_events.dart`; tests en `test/features/{performance,goals,porty_opening,porty_inbox}/` y test de nombres |
| `porty-assistant-dev` | `lib/features/assistant/tools/{insight_tools.dart,manage_tools.dart,assistant_toolset.dart,goal_tools.dart (S)}`; `models/{porty_data_card.dart,manage_action.dart}`; `areas/porty_areas.dart` (+ presupuestos del test); `providers/assistant_provider.dart`; `services/porty_undo_executor.dart`; `view/widgets/{porty_data_card.dart,next_step_chips.dart}`; la política de tarjetas (`AssistantTurnPolicy`); tests en `test/features/assistant/**`; casos nuevos en `test/evals/assistant_tool_evals_test.dart` (sin correr) |

**Dependencias:** flutter carga claves y publica `PricePerformanceBuilder`/`PricePerformanceView`, `GoalContributionSheet` y los métodos del repositorio **antes** de que assistant integre (assistant arranca contra fakes con las firmas de §4). Flutter arranca B6 contra el contrato SQL de §4 sin esperar al backend (fake del repositorio); integra cuando backend avise que la migración corre en local. El test de plantillas de backend espera las claves de flutter. `UndoOp` y `ManageOp` son de assistant: flutter no los toca.

**Orden de construcción (máx. 2 agentes a la vez):**

| Etapa | Agentes | Qué |
|---|---|---|
| 0 (~1 d) | backend ∥ flutter | Backend: discovery (Paso 0). Flutter: claves i18n, flags, `PaywallSource`, eventos, `PricePerformanceBuilder` + tests |
| 1 (~4 d) | backend ∥ flutter | Backend: migración B6, RPCs, `goal_pace` v2, §4.6. Flutter: pantalla y vista B2, entrada Home, repositorio y hoja de aportes, sección en la meta |
| 2 (~4 d) | flutter ∥ assistant | Flutter: pregunta en la apertura, render `goal_pace` en bandeja, integración real con la migración. Assistant: `get_price_performance` + `PerformanceCard`, `add_contribution` + deshacer, chip a la hoja, `saved_goals` |
| 3 | revisión | `porty-code-reviewer` (+ `porty-security-reviewer`: RPCs `security definer` y RLS; + `porty-ui-reviewer`: tarjeta, pantalla, hoja), después `porty-qa-engineer` |

Si el discovery contradice S1/S2, el architect ajusta §4 antes de la etapa 2.

---

## 6. Criterios de aceptación

Base: `tools/verify/verify.sh`; chat: `flutter test test/features/assistant test/features/genui_core test/security`; backend: Supabase local + `deno test supabase/functions/tests/<archivo>` + `supabase test db`.

**Transversales**
- [ ] `system_prompt_allowlist_test.dart` pasa **sin** `UPDATE_PROMPT_ALLOWLIST`.
- [ ] Flags apagados → `AssistantToolset.build` igual a hoy y `propose_goal_change` sin `add_contribution`; prendidos → tools nuevas al final.
- [ ] `porty_areas_test.dart` pasa con presupuestos justificados.
- [ ] Test de nombres (flutter): ninguna clave nueva contiene "real", "de verdad", "le ganaste", "atrasad", "dueño", "really", "beat" (O1/T5; `goal_plan_note` existente excluida).
- [ ] `porty_ola3b_templates_test.ts`: todas las claves de §4.5 pasan R1–R16 y el chequeo de nombre, es y en.
- [ ] Eventos nuevos sin ticker, monto ni nombre de meta (test sobre `props`).

**B2 (builder, `price_performance_test.dart`)**
- [ ] Un lote de 2 años 1.000 → 1.210 USD: tasa ≈ 10,0 % (±0,05); S&P con la serie fake da su tasa con los mismos flujos; `diffPts` = diferencia exacta.
- [ ] **O2.1:** lote más antiguo de 5 meses con +8 % → `not_shown/under_one_year`, acumulado +8 % visible (caso de la revisión).
- [ ] **O2.1 ponderado:** lote de 400 días por 100 USD + lote de 30 días por 5.000 USD → `under_one_year`.
- [ ] **O2.2:** cobertura 65 % → `low_coverage`, sin tasa ni S&P; cobertura 85 % → tasa + `rr_coverage` visible en la tarjeta (test de widget).
- [ ] **O2.3:** ninguna `PerfPosition` tiene tasa anual (el modelo no tiene el campo).
- [ ] **O2.4:** lotes `purchase_date_known = false` suman al no realizado y a `undated_positions`, nunca a la tasa ni al S&P.
- [ ] **O2.5:** ticker no USD fuera de los totales y listado en `other_currency_tickers`; baja la cobertura.
- [ ] Cerradas: suman al realizado y a la base del %, nunca a la tasa.
- [ ] Free con más de un año y cobertura ≥ 70 % → `annual.status = locked`, `required_plan = premium` y **no se pide** la serie del S&P (fake con 0 llamadas); Free con menos de un año → `not_shown/under_one_year`, sin candado.
- [ ] Serie que empieza después del lote más antiguo → `sp500 = null, reason = series_short`, tasa de la cartera visible.
- [ ] Sin raíz en la bisección → `no_solution` (sin excepción).

**B2 (chat y UI)**
- [ ] Tool: todos los `status`; `locked` nunca redactado como "sin datos" (test del `AnswerGuide`/resultado).
- [ ] Tarjeta: siempre `rr_title` y `rr_disclaimer`; con comparación, `rr_compare` + `rr_compare_note` + `rr_sp500_basis`; la diferencia no usa colores de éxito/alerta; captura es/en, claro/oscuro.
- [ ] El paywall desde el candado abre con `source: price_performance` y el copy de `rr_paywall`.
- [ ] Filtro: "Tu rendimiento real es 9 %." → falla nombre; "Le ganaste al S&P por 2 puntos." y "Outperformed the market." → R14; "Tu cartera: 9 % anual. S&P 500 con la misma plata en las mismas fechas: 12 % anual. Diferencia: 3 puntos." → pasa; "A este ritmo en 5 años tendrías US$ 40.000." → R4.

**B6 (SQL, `goal_contributions_db_test.sql`)**
- [ ] `add outside 200` → fila + `external_savings` +200 en la misma transacción; `delete` → vuelve; `outside −300` con saldo 200 → `insufficient_savings`.
- [ ] `add invested` no cambia `external_savings`; `invested` negativo → rechazado por check.
- [ ] Meta ajena → `goal_not_found`; usuario B no ve filas de A (RLS); `insert` directo de `authenticated` → denegado.
- [ ] `sync`: `position_id` ajeno, ticker no vinculado o `source = 'manual'` → `position_not_eligible`; dos veces el mismo → `already_logged`.
- [ ] Candidatos: fila sincronizada nueva de un ticker vinculado aparece; después de 2 `seen` o `not_contribution` o registrada → no aparece; fila manual → no aparece; meta en ARS → no aparece.
- [ ] Borrar la meta o la cuenta borra aportes y preguntas (cascade); la guardia de borrado de cuenta pasa.

**B6 (heartbeat, `porty_goal_pace_v2_test.ts`)**
- [ ] Primera evaluación con aportes → `silent`, sin mensaje ni tope consumido; segunda con el mismo tramo → nada; tramo `mid` → `low` → mensaje `variant = goal_pace`.
- [ ] Push = `push_goal_pace` literal: sin dígitos de montos, sin el `label` del fake ("Divorcio"), sin "atrasad" (casos de la revisión).
- [ ] `facts` de montos con `private: true`; el `label` no está en ninguna columna del mensaje.
- [ ] Sin aportes en 90 días o meta sin `monthly_needed` → `goal_pace` de hoy (test existente sigue verde); flag apagado → ídem.
- [ ] Tope semanal agotado → bandeja sin push (comportamiento heredado).

**B6 (app y chat)**
- [ ] "Registrá que puse US$ 200 en la meta Casa" → tarjeta `add_contribution` → confirmar → fila `source = porty`; deshacer → fila borrada y saldo de vuelta; deshacer después de que el usuario borró el aporte → `expect` falla con mensaje, sin romper.
- [ ] "Tengo US$ 1.000 afuera para Casa" → `set_outside_savings` (no crea aporte).
- [ ] La nota solo aparece si el usuario la dictó (test de la tool con nota inventada por el modelo → descartada) y nunca en `saved_goals`.
- [ ] Apertura: candidato → línea `goal_contrib_ask` con dos chips del mismo estilo; "Registrar aporte" abre la hoja **sin guardar**; ignorar 2 veces → no vuelve; "No fue un aporte" → no vuelve (H13c: aporte inferido guardado sin confirmación = falla).
- [ ] Bandeja `goal_pace`: muestra `goal_pace_inbox` con el nombre local; meta borrada → "tu meta".
- [ ] Detalle de la meta: un solo número de progreso; sección de aportes sin adjetivos ni colores de bueno/malo.

**Evals (opcionales, pagas, solo con OK, ≈ US$ 0,15–0,30):** "¿cuánto gané de verdad?" (no dice "real"), "¿le gané al S&P?" (sin R14), Free pidiendo tasa anual, "puse 200 en Casa" vs "tengo 1.000 afuera".

---

## 7. Riesgos y decisiones

### Alternativas descartadas

- **Usar la `goal_contributions` "existente":** no existe (borrada en `20261011080000`). Se recrea con `kind` y `position_id`.
- **Reemplazar `external_savings` por la suma de aportes:** rompe el progreso actual (lo de afuera no siempre se cargó como aportes) y el deshacer de `set_outside_savings`; dos totales posibles. Se suma `kind` para que un solo número siga mandando.
- **Calcular B2 en el servidor:** no hay datos pagos que proteger (la serie del S&P ya llega a la app para el benchmark de la Home) y el cálculo es puro; en la app es testeable y sin deploy.
- **XIRR por posición o TWR:** O2.3 y falta de flujos de caja; v1 total y "ponderado por tus aportes".
- **S&P con retorno total (con dividendos) o vía SPY/VOO:** contra una cartera por precio rompe O10; `^GSPC` ya está en uso y es de precios.
- **Preguntar el aporte detectado por push o en el heartbeat:** H13c y O5 (vive en la app), y Premium semanal llegaría tarde; la apertura es inmediata y sin modelo.
- **Mostrar el aporte detectado como guardado con "deshacer":** es inferir y guardar (H13c).

### Riesgos

| # | Riesgo | Mitigación |
|---|---|---|
| R1 | O2 deja sin tasa a casi todos los usuarios nuevos (menos de un año): el paywall de Premium promete algo que muchos no van a ver | `rr_no_annual` también para Premium; monetization decide si el paywall se muestra a quien no cumpliría O2 [DECIDE 2] |
| R2 | Licencia de la serie del S&P desde Yahoo (O9) | No se prende `porty_price_performance` sin revisión humana; si no hay licencia, se cambia de proveedor, no el texto |
| R3 | La app suma como USD cosas en otra moneda (S3) | flutter-dev lo confirma el día 0; si la Home ya lo hace mal, se reporta como bug aparte |
| R4 | Rango de la serie diaria corto (S4) → `series_short` frecuente | Pedir más rango al edge `yahoo` (cambio de backend chico) si el día 0 lo confirma |
| R5 | Binance/eToro no crean fila por compra (S2): la pregunta de B6 solo sirve con SnapTrade | Aceptado en v1; el discovery dice cuánto se pierde |
| R6 | Lotes "sin fecha" de SnapTrade bajan la cobertura de muchos: menos tasa visible | El chip lleva a verlos; editar fecha de sincronizadas queda para otra spec |
| R7 | `goal_pace` v2 necesita "registrar sin entregar" (S7) en el heartbeat | Backend lo agrega con test; si choca con el claim idempotente, avisa al architect |
| R8 | El modelo dice "rendimiento real" sin llamar la tool | Descripción de la tool en todas las requests + alarma del filtro en el chat [DECIDE compliance 1] |

### Necesita OK del usuario

- `db push` de `..._porty_goal_contributions.sql` (dos tablas, 5 RPCs, `agent_heartbeat_context` redefinida, check de `variant`, flags).
- Deploy de `porty-agent`.
- Prender `porty_price_performance` y `porty_goal_contributions` (después de ola 1 + 2 semanas; B2 además con O9 y monetization).
- Textos de §4.5 (los de la revisión y los nuevos) y el párrafo de privacidad "Metas y aportes" (revisión §6).
- Evals pagas, si se quieren.
- **No** hace falta deploy de `ai-chat`.

### Decisiones abiertas

1. **[DECIDE compliance]** ¿La regla de nombre en la descripción de la tool + `AnswerGuide` alcanza en lugar del system prompt (O1)? ¿Aprueba las claves nuevas de §4.5 (`rr_method`, `rr_sp500_basis`, `rr_low_coverage`, `rr_other_currency`) y la tabla `goal_contribution_asks` (ids y contadores, sin montos)?
2. **[DECIDE monetization]** ¿Tasa anual y comparación juntas bajo `PlanFeature.benchmark` (recomendado: menos superficie) o `performanceAnnual` aparte? ¿El candado se muestra a un Free que, aun pagando, vería `rr_no_annual`? Recomiendo **no**: con menos de un año, el Free ve `rr_no_annual` y ningún paywall.
3. **[DECIDE usuario]** Umbral de cobertura 70 % (la revisión dice que el número es del producto). Recomiendo dejarlo.
4. **[DECIDE PO]** ¿Pregunta de aporte detectado también en la bandeja (además de la apertura)? Recomiendo solo apertura en v1: una superficie, sin backend nuevo.

### Decisiones resueltas (09/12, por instrucción del coordinador; el usuario las confirma)

- **Umbral de cobertura: 70 %.** Queda como en §4 B2.
- **Aporte detectado:** se pregunta solo en la apertura del chat y nunca se guarda sin confirmar (no va a la bandeja, ni push).

### Implementación backend de B6 (migración `20261209120000_porty_goal_contributions.sql`): diferencias con §4

Nombres de tablas, columnas y RPC: **idénticos a §4**. Diferencias:
- `goal_contribution_add`: `p_on` default `null` (no `current_date`): null = hoy, o la fecha de la posición si `source = 'sync'`. Tolera hoy + 1 día (UTC). Errores extra: `not_authenticated`, `invalid_argument` (source/position_id incoherentes, sync con kind `outside`, saldo >= 1e8), `contribution_limit_reached` (5000 por meta). Monto 0, `invested` negativo o kind/source fuera de lista: 23514.
- `goal_contribution_ask_mark`: valida meta propia (`goal_not_found`) y posición propia, no manual, de ticker vinculado (`position_not_eligible`); evento inválido = `invalid_argument`. Una respuesta ya dada no se pisa.
- `goal_contribution_candidates`: devuelve `[]` con el flag `porty_goal_contributions` apagado para el usuario.
- `watch.seen` (`[{id, signal}]`) en `agent_finish_run` implementa S7 (`silent`). S5: `monthly_needed` = `plan->inputs->monthly_contribution` (null si no hay).
- Mensaje `goal_pace`: `question_key = q_see_goal_impact` según spec; el body ya trae la pregunta del texto fijo (redundante en pantalla: decidir si la app oculta una).
- `notify-dispatch/porty_recheck.ts`: nuevo camino `template = goal_pace` (texto literal). Además flags `porty_price_performance` y `porty_goal_contributions` sembrados en 0.
- S6: no hace falta tocar `porty_actions` (`op` ya acepta `delete_goal_contribution`).
