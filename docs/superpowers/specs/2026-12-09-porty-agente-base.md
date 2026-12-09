# Spec: base técnica del agente Porty

**Fecha:** 2026-12-09 · **Autor:** porty-architect · **Estado:** propuesta, con decisiones pendientes del usuario y del PO (marcadas **[DECIDE]**).
**Implementa:** `docs/product/briefs/2026-12-09-porty-agente.md` (olas 1 y 2) sobre la visión `docs/product/2026-12-09-porty-agente-persistente.md` §4.
**Lectura previa para cada dueño:** skills `porty-architecture` y `porty-assistant`; `docs/architecture/porty-assistant-tool-calling.md`.


> **Adenda de compliance (9/12, obligatoria; manda sobre el texto de abajo).** La revisión `docs/legal/reviews/2026-12-09-porty-agente.md` aprobó la ola 1 **con cambios**. Los cambios **S1–S16** de su §2 son parte de esta spec, aunque el texto de abajo todavía no esté reescrito. Leelos antes de implementar. Los que cambian el esquema van en la **primera** migración de cada fase:
> - **S1** (F7a): `porty_agent_settings` suma `remember_notice_version int` y `remember_notice_at timestamptz`. `heartbeat_enabled` y `proactive_push` pasan a `default false`. `remember_conversations` queda en `default true`, pero solo es efectivo con el aviso reconocido.
> - **S2** (F1): el servidor exige `remember_notice_at` no nulo, con la versión vigente; si no, la corrida es `skipped/no_notice`.
> - **S5**: F7b se parte en dos. **F7b-1** (`_shared/porty_agent/compliance.ts` con las reglas del §5 de la revisión, fixtures y test) pasa al **paso 0 de la ola 1**, junto con F7a. F7b-2 (presupuesto de avisos, cortacircuito, `notify-dispatch`) queda en la ola 2.
> - **S12** (F5a): `porty_eval_samples` suma `consent_version int` y `consented_at timestamptz`, obligatorios para `chat_consented`. Los casos de eval se reescriben, nunca se copian.
> - **S8, S9 y S10** (F2 y F3): la hoja premarca solo lo que se pidió en el turno. Chips y línea proactiva salen de la lista cerrada y de las plantillas del §5.4 y §5.5 de la revisión, fuera de la prosa del modelo.
>
> **No se prenden** `porty_episodes`, la subida de muestras ni los chips hasta que el usuario publique la Política de Privacidad y las etiquetas de las tiendas (§6 de la revisión).

---

## 1. Objetivo

Que Porty deje de ser un chat que empieza de cero en cada apertura y pase a ser un agente que **se acuerda** (episodios), **hace varias cosas con una sola aprobación y las deja deshacer** (hoja de acciones), **abre sabiendo qué cambió** (apertura determinista) y **trabaja cuando el usuario no está, sin hacer ruido** (agenda, heartbeat, dreaming), con **límites duros fuera del prompt** y un **registro visible** de todo lo que hizo.

"Listo" por fase = el flag de la fase en `app_config` se puede prender al 100 % sin superar los topes de costo y de avisos, y los criterios de §5 pasan. Cada fase se publica sola.

## 2. Fuera de alcance

- **Guardar el chat completo en el servidor.** Solo resúmenes (episodios) y, con consentimiento explícito por respuesta, muestras para evals (F5).
- **Un agente con tools en el servidor.** El runner de fondo no corre el loop de tools de la app: hace un chequeo determinista y, si hay algo, **una** llamada sin tools que redacta. El trabajo profundo sigue en el chat (el aviso trae la pregunta lista).
- Ideas de producto que usan esta base pero tienen spec propia: "ya sé por qué cayó" (7), dueño de la meta (1), aporte vivo (3), coach (10), las acciones nuevas de 1.5 y la línea proactiva dentro de la prosa (1.2, trabajo de prompt).
- **Dividendos cobrados** en la apertura: no hay historial de operaciones (idea 0.10). La apertura no los menciona hasta que exista.
- **Deshacer** ventas, borrados de posición, borrado de meta, borrado de memoria y acciones de bróker (ver F2, tabla de inversos).
- Que Porty agregue o cambie ítems de "lo que vigilo" **sin confirmación** (v1: solo con propuesta confirmada).
- Responder desde la notificación, mail, voz, multijugador.

---

## 3. Decisiones transversales

### 3.1 Orden de construcción y tallas

| Paso | Fase | Talla | Ola | Depende de |
|---|---|---|---|---|
| 0 | **F7a** Núcleo de gobierno: libro de corridas `porty_runs`, `porty_agent_settings`, guardas en `app_config`, tope de gasto | S (2 d) | 1 | — |
| 1 | **F1** Episodios | M (5 d) | 1 | F7a |
| 1 | **F2** Hoja de varias acciones + deshacer + registro de acciones | M–L (10 d) | 1 | — (F7a no) |
| 1 | **F5a** Feedback por respuesta | S (2 d) | 1 | — |
| 2 | **F3** Apertura proactiva + chips de próximos pasos | M (4 d) | 1 | F1 (con respaldo sin F1) |
| 3 | **F7b** Gobierno de avisos: presupuesto semanal, filtro de compliance, interruptor de corte, cortacircuito global | S–M (3 d) | 2 | F7a |
| 4 | **F4a** Agenda a pedido (`propose_followup`, runner, bandeja, push) | L (8 d) | 2 | F7b |
| 5 | **F4b** Heartbeat y "lo que vigilo" | M (5 d) | 2 | F4a |
| 5 | **F5b** Resultados diferidos, evals online, pantalla "Lo que hizo Porty" completa | M (4 d) | 2 | F4a |
| 6 | **F6** Dreaming semanal | M (4 d) | 2 | F1, F5a |

Dentro de un paso, los tres dueños trabajan en paralelo contra el contrato. Ninguna fase de la ola 2 sale sin F7b (requisito del brief).

### 3.2 Las tres decisiones de fondo

1. **El trabajo de fondo vive en funciones nuevas, no en `ai-chat` ni en `daily-jobs`.** `porty-episode` (JWT del usuario) y `porty-agent` (cron). `ai-chat` sigue siendo un proxy delgado con prompts de la app. `daily-jobs` sigue determinista y en lote. El agente necesita leases, reintentos, llamadas al modelo y un interruptor propio: mezclarlo con `daily-jobs` acopla sus fallas y su tiempo de corrida (límite de pared de la edge function) con avisos que ya funcionan.
2. **Los prompts de fondo son del servidor** (`supabase/functions/_shared/porty_agent/prompts.ts`), con salida JSON estricta y validadores deterministas (números, compliance, largos, tickers). Así cambian sin publicar la app y no hay "GPT gratis": la app solo manda datos estructurados con tope de tamaño. Esto difiere del informe semanal (prompt de la app + allowlist) a propósito: el informe se arma en la app; esto no.
3. **`porty_runs` es el libro de todo trabajo del modelo fuera del chat desde la fase 1** (episodios incluidos): costo, decisión (avisar o callarse) y motivo. El tope de gasto por usuario, el cortacircuito, la pantalla "Lo que hizo Porty" y las evals online leen de ahí. Una sola tabla, no una por feature.

Otras decisiones:

- **El modelo de fondo** es `gpt-6-luna` en tarifa **estándar** (sin `service_tier: fast`: no hay usuario esperando), `reasoning_effort: none`, `store: false`, `response_format: json_schema` estricto. Si `gpt-6-luna` no acepta `json_schema` estricto, usar `json_object` más el mismo validador (riesgo R3).
- **Los números de lo que se manda al usuario no los inventa el modelo:** el validador exige que cada número del texto esté en los `facts` que recibió (mismo criterio que `AnalysisProseCheck.numbersIn`, portado a TS, bilingüe). Si falla, el texto sale de una plantilla determinista.
- **Identidad en el fondo:** el runner usa la service role, pero **solo a través de RPCs `security definer` que reciben `p_user_id`, tocan únicamente filas de ese usuario y están revocadas para `anon`/`authenticated`**. El plan se vuelve a leer en cada corrida (si bajó de plan, la corrida se saltea con `reason = plan`). No se firman JWTs de usuario en el servidor.
- **Todo lo que Porty recuerda, agenda o vigila tiene RLS de lectura y borrado para su dueño**, FK `on delete cascade` a `auth.users` y entra en la guardia de catálogo de `supabase/tests/account_deletion_db_test.sql`.
- **Interruptores:** un flag por fase con formato `PortyRolloutFlag` (`{"percent","users"}`), evaluado con `public._rollout_on(key, uid)` en el servidor y con `PortyRolloutFlag` en la app (mismo FNV-1a). Más un objeto de guardas `porty_agent_guard` (no es flag de rollout) para el interruptor de corte y los topes globales.
- **Prompt del chat:** las fases que cambian el system prompt (F1 regla `[W:RESUME]`; F4 tools nuevas en la lista y regla; F6 regla `[W:STYLE]`) regeneran el hash del allowlist y **requieren desplegar `ai-chat` antes de publicar la app**. F2, F3 y F5a no tocan prompt ni catálogo: sus widgets van **fuera del catálogo** (estilo `AssistantQuietNotice`) y sus instrucciones al modelo van en `AnswerGuide`.

### 3.3 Flags en `app_config`

| Clave | Formato | Quién decide | Fase |
|---|---|---|---|
| `porty_episodes` | rollout | servidor (`porty-episode`) **y** app (para no mandar la transcripción si está apagado) | F1 |
| `porty_action_batch` | rollout | app | F2 |
| `porty_answer_feedback` | rollout | app | F5a |
| `porty_opening` | rollout | app | F3 |
| `porty_followups` | rollout | app (tool) **y** servidor (trigger de alta y runner) | F4a |
| `porty_heartbeat` | rollout | servidor | F4b |
| `porty_dreaming` | rollout | servidor | F6 |
| `porty_agent_guard` | objeto (abajo) | servidor | F7a/F7b |

Todos arrancan en `{"percent": 0, "users": []}` (migración con `on conflict do nothing`). `porty_agent_guard`:

```json
{
  "enabled": true,
  "model_calls": true,
  "push": true,
  "episodes": true, "followups": true, "heartbeat": true, "dreaming": true, "evals": false,
  "max_hourly_usd": 2.0,
  "max_daily_usd": 20.0,
  "model": "gpt-6-luna"
}
```

`enabled: false` corta todo el fondo (episodios, runner, dreaming) en la próxima corrida; `model_calls: false` deja solo lo determinista (recordatorios, silencios); `push: false` deja solo la bandeja. El cortacircuito se abre solo si lo gastado por `porty_runs` en la última hora o el día supera el tope: se comporta como `model_calls: false` hasta que baje, y loguea `breaker_open`. Cambios quedan en `app_config_history` (trigger existente).

### 3.4 Costo de IA estimado (por usuario activo y por mes)

**Supuestos:** usuario activo = abre el chat al menos una vez en el mes; 8 conversaciones, 25 turnos y 2,5 rondas por turno al mes. Precios `gpt-6-luna` por 1M tokens: estándar 0,10 entrada / 0,01 cacheada / 0,50 salida; `fast` (el chat) el doble (migraciones `20261014120000` y `20261014130000`). Un turno de chat hoy cuesta ~US$ 0,003–0,005.

| Fase | Qué gasta | Cálculo | Free | Premium | Gold |
|---|---|---|---|---|---|
| F1 | Resumen por charla + brief más largo en el chat | 8 × (2.500 entr. + 250 sal.) = 0,003; +400 tokens sin caché × 62 rondas × 0,20/M = 0,005 | 0,008 | 0,008 | 0,008 |
| F2 | Nada (sin modelo) | — | 0 | 0 | 0 |
| F3 | Nada (determinista). Un chip "preguntar" es un turno normal que el usuario elige | — | 0 | 0 | 0 |
| F4 | Redacción solo cuando hay señal | 1 llamada ≈ 3.000 entr. + 300 sal. = 0,00045. Free: 1 pedido, ~2 llamadas. Premium: heartbeat semanal con señal la mitad de las semanas (2) + 3 pedidos (~7). Gold: heartbeat diario con señal 30 % (7) + 6 pedidos (~14) | 0,001 | 0,004 | 0,010 |
| F5 | Juez de evals sobre una muestra global (~100 casos/semana ≈ US$ 0,05/semana en total) | prorrateado | ~0 | ~0 | ~0 |
| F6 | Dreaming semanal | 4 × (4.000 entr. + 600 sal.) = 0,003 | 0,003 | 0,003 | 0,003 |
| **Total** | | | **≈ 0,012** | **≈ 0,015** | **≈ 0,021** |

Es el costo de 3 a 6 turnos de chat por mes. Sensibilidad: si el fondo usara `fast`, ×2; con un modelo 10× más caro, ×10 (sigue < US$ 0,25 en Gold). **Tope propuesto [DECIDE con data-analyst]:** `plan_limits.agent_monthly_usd` = Free 0,03 · Premium 0,10 · Gold 0,25 (5–10× lo esperado: cortacircuito, no presupuesto).

---

## 4. Fases: contrato, cambios y tareas por dueño

Convenciones de todas las migraciones: archivo **nuevo** e idempotente (`create table if not exists`, `create or replace`, `drop policy if exists`, `on conflict do nothing`); cada tabla con datos del usuario: FK `on delete cascade` y alta en la guardia de catálogo de `account_deletion_db_test.sql`. Nombres de migración orientativos; el backend fija el timestamp.

### F7a · Núcleo de gobierno (paso 0)

**Contrato de datos** (migración `2026121000xxxx_porty_agent_core.sql`):

```sql
-- Libro de corridas: todo uso del modelo fuera del chat, y toda decisión de fondo.
create table if not exists public.porty_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('episode','followup','heartbeat','dream','eval')),
  source_id uuid,                 -- schedule_id / episode_id / null
  due_at timestamptz,             -- ocurrencia agendada (idempotencia)
  status text not null default 'running' check (status in
    ('running','silent','delivered','done','degraded','skipped','failed')),
  reason text check (reason ~ '^[a-z_]{2,40}$'),
  -- no_signal | cooldown | budget | push_budget | plan | kill_switch | breaker_open
  -- | compliance_block | numbers_block | fallback_template | too_short | daily_cap | error
  attempts int not null default 0,
  locked_until timestamptz,
  model text,
  prompt_tokens int not null default 0,
  cached_tokens int not null default 0,
  completion_tokens int not null default 0,
  cost_usd numeric(12,6) not null default 0,
  looked_at jsonb not null default '{}'::jsonb check (pg_column_size(looked_at) <= 4096),
  message_id uuid,                -- porty_messages (F4)
  outcome jsonb not null default '{}'::jsonb check (pg_column_size(outcome) <= 2048),
  undo jsonb check (undo is null or pg_column_size(undo) <= 16384),  -- F6
  visible boolean not null default true,
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  unique (kind, source_id, due_at)
);
create index if not exists porty_runs_user_created_idx on public.porty_runs (user_id, created_at desc);
create index if not exists porty_runs_cost_idx on public.porty_runs (created_at) where cost_usd > 0;
-- RLS: select propio (sin columnas internas: la app lee la vista porty_activity, F5b). Escritura: solo service role.

-- Preferencias del agente, una fila por usuario.
create table if not exists public.porty_agent_settings (
  user_id uuid primary key references auth.users (id) on delete cascade,
  remember_conversations boolean not null default true,  -- [DECIDE] default
  heartbeat_enabled boolean not null default true,       -- efectivo solo si el plan lo incluye
  proactive_push boolean not null default true,
  timezone text not null default 'America/Argentina/Buenos_Aires'
    check (public._valid_timezone(timezone)),            -- la app la actualiza al abrir
  answer_length text check (answer_length in ('short','medium','long')),          -- F6
  answer_level text check (answer_level in ('basic','intermediate','advanced')),  -- F6
  answer_tone text check (answer_tone in ('casual','neutral')),                   -- F6
  style_notes text check (char_length(style_notes) <= 140),                       -- F6
  style_source text check (style_source in ('dream','user')),                     -- F6
  style_updated_at timestamptz,
  updated_at timestamptz not null default now()
);
-- RLS: select/insert/update propio (with check user_id = auth.uid()).

-- Límites por plan (espejo en PlanSpec donde la app los muestra).
alter table public.plan_limits
  add column if not exists agent_monthly_usd numeric(8,4) not null default 0.03,
  add column if not exists agent_schedules int not null default 1,
  add column if not exists heartbeat_cadence text not null default 'none'
    check (heartbeat_cadence in ('none','weekly','daily')),
  add column if not exists agent_proactive_push_per_week int not null default 1,
  add column if not exists agent_followup_push_per_day int not null default 3;
-- Valores iniciales [DECIDE]: free 0.03/1/none/1/3 · premium 0.10/10/weekly/2/3 · gold 0.25/30/daily/3/3

insert into public.model_prices (model, input_per_mtok, cached_input_per_mtok, output_per_mtok, allowed)
values ('gpt-6-luna:standard', 0.10, 0.01, 0.50, false)   -- allowed=false: ai-chat no lo acepta
on conflict (model) do nothing;
```

RPCs (todas `security definer`, `set search_path = public`, solo `service_role` salvo que se diga):

| RPC | Firma | Qué hace |
|---|---|---|
| `agent_guard()` | `returns jsonb` | `porty_agent_guard` + `breaker_open` calculado (suma de `cost_usd` de la última hora y del día vs topes) |
| `agent_budget_status(p_user_id uuid)` | `returns jsonb` `{spent_month_usd, cap_usd, ok, tier}` | gasto del mes calendario UTC en `porty_runs`; `ok = spent < cap` |
| `agent_record_run(p jsonb)` | `returns uuid` | inserta una corrida ya terminada (uso: episodios, dreaming) |

**Tareas:**
- `porty-backend-dev`: la migración; `supabase/functions/_shared/porty_agent/guard.ts` (lee `agent_guard` y `agent_budget_status`, decide `allowModel`/`allowPush`), `_shared/porty_agent/llm.ts` (`callJson({system, user, schema, maxTokens}) → {json, usage, costUsd}`, Chat Completions, sin `fast`), `_shared/porty_agent/pricing.ts` (costo con `model_prices` `<model>:standard`); tests SQL `supabase/tests/porty_agent_core_db_test.sql` y Deno `supabase/functions/tests/porty_agent_guard_test.ts`; alta de tablas en `account_deletion_db_test.sql`.
- `porty-flutter-dev`: `PlanSpec.agentScheduleLimit` y `PlanSpec.heartbeatCadence` (enum `HeartbeatCadence {none, weekly, daily}`) en `lib/domain/subscription/plan_matrix.dart`, más `PlanFeature.portyHeartbeat` (Premium y Gold) **[DECIDE monetization]**; la fila de `porty_agent_settings` (repositorio `lib/features/porty_agent/data/porty_agent_settings_repository.dart`, modelo `domain/porty_agent_settings.dart`), con upsert de `timezone` al abrir la app.
- `porty-assistant-dev`: nada.

### F1 · Episodios

**Qué se guarda:** por conversación, un resumen corto, hasta 3 pendientes ("open loops"), los tickers tocados, las acciones de la charla (deterministas, de la app) y una foto mínima de la cartera al cerrar (determinista, para la apertura de F3). **Nunca la transcripción.**

**Cuándo:** la app genera un `conversation_id` (uuid) en `bootstrap`. Manda el episodio (upsert por `conversation_id`):
1. al salir de la conversación (dispose de la pantalla o del sheet) o al pasar la app a `paused` con el chat abierto, si hubo al menos un turno con respuesta final y turnos nuevos desde el último envío;
2. cada 10 turnos en una charla larga (la entrada queda acotada y un cierre forzado no pierde todo);
3. al próximo `bootstrap`, si quedó una transcripción pendiente en `SharedPreferences` (`porty_episode_pending`, ≤ 48 KB, se guarda después de cada turno y se borra con 200 o `skipped`).
No se manda si `porty_episodes` está apagado o `remember_conversations` es `false`.

**Quién y con qué modelo:** la función nueva `porty-episode` con prompt del servidor y `gpt-6-luna` estándar. El mismo pedido recibe los pendientes del episodio anterior y devuelve su estado (resuelto o no) para cerrarlos.

**Contrato de datos** (migración `..._porty_episodes.sql`):

```sql
create table if not exists public.porty_episodes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  conversation_id uuid not null,
  started_at timestamptz not null,
  ended_at timestamptz not null,
  turn_count int not null check (turn_count between 1 and 200),
  language text not null check (language in ('es','en')),
  summary text not null check (char_length(summary) between 1 and 600),
  open_loops jsonb not null default '[]'::jsonb check (jsonb_typeof(open_loops) = 'array' and jsonb_array_length(open_loops) <= 4),
  -- [{"id":"l1","text":"…≤160","kind":"question|decision|task","status":"open|resolved|dismissed","source":"model|app"}]
  tickers text[] not null default '{}' check (cardinality(tickers) <= 10),
  actions jsonb not null default '[]'::jsonb check (pg_column_size(actions) <= 2048),
  snapshot jsonb check (snapshot is null or pg_column_size(snapshot) <= 2048),
  prompt_version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, conversation_id)
);
create index if not exists porty_episodes_user_recent_idx on public.porty_episodes (user_id, ended_at desc);
-- RLS: select y delete propios. Insert/update: solo service role.
```

RPCs para la app (`authenticated`, operan sobre `auth.uid()`):
- `porty_episode_dismiss_loop(p_episode_id uuid, p_loop_id text) returns void`: marca `dismissed`.
- `porty_episodes_clear() returns int`: borra todos los del usuario.

Retención **[DECIDE usuario, propuesta del PO: 180 días]**: `porty_episodes_purge()` borra lo que tiene más de 180 días y deja como mucho 50 por usuario; `cron.schedule('porty-episodes-retention', '23 6 * * *', ...)` en la misma migración (patrón de `20261113000200_landing_events_retention.sql`).

**`POST /functions/v1/porty-episode`** (JWT obligatorio; Dio vía `PortyEdgeClient`):

```json
// request (≤ 48 KB)
{
  "conversation_id": "5b2f0c1e-0c1a-4b8e-9d55-0f3c2a7e9b11",
  "started_at": "2026-12-09T13:02:11Z",
  "ended_at": "2026-12-09T13:09:40Z",
  "language": "es",
  "turns": [                                   // últimos 30 como máximo
    {"at": "2026-12-09T13:02:30Z",
     "user": "¿VOO o QQQ para sumar este mes?",          // ≤ 500 chars
     "porty": "Tu cartera ya tiene 40 % en tecnología…",  // prosa visible, ≤ 1.200 chars
     "tools": ["get_quote", "compare_tickers"]}
  ],
  "actions": [{"kind": "alert", "op": null, "ticker": "MELI", "status": "confirmed"},
              {"kind": "manage", "op": "goal_holdings", "ticker": "", "status": "pending"}],
  "snapshot": {"as_of": "2026-12-09T13:09:40Z", "total_value_usd": 12450.3,
               "holdings": [{"ticker": "MELI", "price": 1720.5, "weight_pct": 18.2}]}   // ≤ 15
}
```

```json
// 200
{"status": "ok", "episode": {"id": "…", "summary": "Dudaba entre VOO y QQQ para el aporte de diciembre…",
  "open_loops": [{"id": "l1", "text": "Decidir entre VOO y QQQ para el aporte de diciembre", "kind": "decision", "status": "open", "source": "model"}],
  "tickers": ["VOO", "QQQ"]}}
// 200 sin guardar
{"status": "skipped", "reason": "disabled | remember_off | too_short | daily_cap | budget | kill_switch"}
// 400 invalid_body · 401 unauthorized · 413 body_too_large · 429 rate_limited
```

Reglas del servidor, en orden: JWT → `_rollout_on('porty_episodes')` y `remember_conversations` → guardas (`agent_guard`, `agent_budget_status`) → tope de 20 episodios por usuario y día (`porty_runs` kind `episode`) → **limpieza de datos personales** (mails, teléfonos, CBU/CVU de 22 dígitos, DNI/CUIT, tarjetas: casos en `supabase/functions/tests/fixtures/porty_pii_cases.json`, que también usa el test de Dart) → modelo → validación (largos; tickers ⊆ los que aparecen en la transcripción, acciones o snapshot; números del resumen ⊆ los de la transcripción; filtro de compliance de F7b) → upsert (si llega uno con `turn_count` menor que el guardado, se ignora) → cierra pendientes del episodio anterior → `porty_runs` (`kind = episode`, costo). Si el modelo falla o no valida: respaldo determinista (resumen = primera pregunta recortada + tickers; pendientes solo los de la app, como las propuestas que quedaron sin confirmar) y `status = degraded`.

**En el chat:** clave nueva `recent_episodes` en `PORTFOLIO_BRIEF` (el brief no entra en el hash): los últimos 3 episodios de los últimos 30 días, sin el de la charla actual.

```json
"recent_episodes": [
  {"when": "2026-12-05", "summary": "…", "open_loops": [{"id": "e1.l1", "text": "…", "kind": "decision"}]}
]
```

Regla nueva del prompt `[W:RESUME]` (inglés, corta): retomar como mucho **un** pendiente en **una** línea cuando sea relevante o en el primer turno; si el usuario no lo retoma, no insistir; nunca sacar números de un resumen (los números salen de tools o del brief). **Cambia el hash → desplegar `ai-chat` antes de publicar la app.**

**Tareas:**
- `porty-backend-dev`: migración `..._porty_episodes.sql`; `supabase/functions/porty-episode/{index.ts,handler.ts}`; `_shared/porty_agent/pii.ts`, `_shared/porty_agent/numbers.ts` (números bilingües, port de `AnalysisProseCheck.numbersIn`), `_shared/porty_agent/prompts.ts` (prompt `episode`, versionado); fixture `supabase/functions/tests/fixtures/porty_pii_cases.json`; tests `supabase/functions/tests/porty_episode_test.ts`, `supabase/tests/porty_episodes_db_test.sql`; alta en `account_deletion_db_test.sql`; runbook `docs/runbooks/porty-agent.md` (deploy, secretos, interruptores, retención). Avisa a flutter y assistant cuando el endpoint corre en local.
- `porty-flutter-dev`: `lib/features/porty_memory/domain/porty_episode.dart`, `lib/features/porty_memory/data/porty_episodes_repository.dart` (lee, borra, `dismissLoop`, `clear`; manda al endpoint con `PortyEdgeClient`; fallas tipadas), `lib/features/porty_memory/providers/porty_episodes_provider.dart`; sección "Charlas recientes" y el interruptor "Recordar mis charlas" en `lib/features/porty_memory/view/porty_memory_screen.dart`; flag en `lib/features/subscription/config/conversion_flags.dart`; textos en `es-ES.json` y `en-US.json`; test de Dart que recorre `porty_pii_cases.json` contra la limpieza local. Arranca contra un fake del endpoint.
- `porty-assistant-dev`: `lib/features/assistant/services/episode_recorder.dart` (arma `turns`, `actions` y `snapshot` desde la conversación y `actionProposals`; limpieza local de datos personales con los mismos casos; guarda el pendiente; decide cuándo mandar); llamadas desde `providers/assistant_provider.dart` (`conversationId`, eventos de cierre, ciclo de vida); `recentEpisodes` en `tools/assistant_tool_context.dart` y clave en `PortfolioBrief.build` (`tools/portfolio_tools.dart`); regla `[W:RESUME]` en `prompts/assistant_prompt_rules.dart`; presupuesto de área si corresponde; allowlist regenerado. Depende del repositorio de flutter (usa el fake hasta que esté).

### F2 · Varias acciones con una sola aprobación, deshacer y registro

**Idea:** el modelo ya puede llamar varias `propose_*` en la misma ronda (en paralelo). La app las agrupa: si una respuesta trae **2 o más propuestas pendientes**, debajo de la respuesta aparece una barra "3 acciones · Revisar y aprobar" que abre **una hoja** con todas, cada una con su casilla (todas marcadas salvo las que necesitan un dato), el aviso "No se puede deshacer" en las que corresponda y el botón "Aprobar 3". Con una sola propuesta, todo sigue como hoy. Las cards individuales siguen visibles y sincronizadas (mismo `actionProposals`); con el flag prendido, en una respuesta con hoja muestran "Incluida en la hoja" en vez de sus botones.

**Sin cambio de prompt:** la instrucción "si pidió varias cosas, proponelas todas ahora, en paralelo" va en el `AnswerGuide` de los resultados `ok` de las `propose_*`. Barra, hoja y recibo van **fuera del catálogo**.

**Ejecución de la hoja:** `executeBatch(batchId, drafts)` en orden de propuesta, una por una, reusando la lógica de `executeAction` refactorizada para devolver un resultado en vez de abrir el paywall en el medio:

```dart
// lib/features/assistant/models/action_batch.dart
sealed class ActionOutcome {}
final class ActionDone extends ActionOutcome { final PortyActionRecord record; }
final class ActionFailed extends ActionOutcome { final String message; }
final class ActionNeedsPlan extends ActionOutcome {
  final PaywallReason reason; final PaywallSource source; final PlanFeature feature;
}
```

Las fallas no deshacen lo que salió bien (cada línea queda con su estado y el recibo ofrece deshacer lo hecho). Si alguna necesita plan, queda pendiente y el paywall se abre **una vez, al terminar la hoja**. La Home se refresca una sola vez al final. El doble toque se evita igual que hoy (`saving` sincrónico por propuesta, más un `batchId` en curso).

**Deshacer.** Al ejecutar, antes de escribir, la app captura el inverso (`ActionUndo`). El recibo "Hecho · Deshacer" queda debajo de la respuesta y en "Lo que hizo Porty" durante 7 días, si se cumple la precondición.

| Acción | Inverso (`undo.op`) | Precondición (`expect`) |
|---|---|---|
| `buy` | `delete_position` (id del lote creado) | el lote existe y no cambió cantidad ni precio |
| `alert` (crear) | `delete_alert` | la alerta existe |
| `alert_pause` / `alert_resume` | `set_alert_status` al anterior | la alerta existe |
| `alert_delete` | `restore_alert` (se recrea con los mismos campos; id nuevo) | — |
| `watch` / `unwatch` | `unwatch` / `watch` con su `notify` anterior | estado actual = el que dejó Porty |
| `watch_notify_on/off` | `set_watch_notify` al anterior | el ticker sigue en la lista |
| `goal_achieved`, `goal_holdings`, `goal_outside_savings` | `restore_goal` con los campos anteriores | la meta existe |
| `allocation_save` | `restore_allocation` (plan anterior o borrar si no había) | el plan es el que guardó Porty (`updated_at`) |
| `settings_change` | `restore_settings` con los valores anteriores | — |
| `schedule_create` (F4) | `delete_schedule` | el pedido existe |
| `sell`, `delete`, `goal_delete`, `memory_clear`, `broker_*` | **no deshacible en v1** | — |

Venta y borrado quedan afuera porque `positions`/`closed_positions` son anteriores al CLI y su esquema en producción no es el de las migraciones: recrear lotes o revertir una venta FIFO necesita una auditoría de solo lectura en producción antes de prometerlo. **Requisito para `buy`:** `AddPositionUseCase` tiene que devolver el id del lote creado; si hoy no lo devuelve, lo agrega flutter-dev en `lib/domain` + `lib/infraestructure` (cambio aditivo: firma vieja intacta).

```json
// ActionUndo (Dart a mano + JSON en porty_actions.undo), v1
{"v": 1, "op": "delete_position", "position_id": "…", "expect": {"ticker": "VOO", "quantity": 3, "purchase_price": 520.0}}
{"v": 1, "op": "restore_allocation", "plan": {"targets": {"VOO": 60, "QQQ": 40}, "threshold": 5, "notify": true, "frequency": "weekly"}, "expect": {"updated_at": "…"}}
{"v": 1, "op": "restore_settings", "changes": {"porty_haptics": true}}
```

**Contrato de datos** (migración `..._porty_actions.sql`):

```sql
create table if not exists public.porty_actions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  conversation_id uuid,
  turn_id text check (turn_id is null or char_length(turn_id) between 8 and 64),
  proposal_id text not null check (char_length(proposal_id) <= 64),
  batch_id uuid,
  kind text not null check (kind in ('buy','sell','delete','alert','watch','manage')),
  op text check (op is null or op ~ '^[a-z_]{2,40}$'),          -- ManageOp.wire
  label_key text not null check (label_key ~ '^[a-z0-9_]{3,80}$'),  -- texto i18n, nunca texto libre
  label_args jsonb not null default '{}'::jsonb check (pg_column_size(label_args) <= 1024),
  target_ref jsonb not null default '{}'::jsonb check (pg_column_size(target_ref) <= 1024),
  undo jsonb check (undo is null or pg_column_size(undo) <= 4096),
  undo_until timestamptz,
  status text not null default 'done' check (status in ('done','undone','undo_failed')),
  created_at timestamptz not null default now(),
  undone_at timestamptz,
  unique (user_id, proposal_id)
);
create index if not exists porty_actions_user_created_idx on public.porty_actions (user_id, created_at desc);
-- RLS: select propio; insert propio (with check user_id = auth.uid()); sin update ni delete directos.
```

RPC `porty_action_mark_undone(p_id uuid, p_ok boolean) returns void` (`authenticated`, solo filas propias con `status = 'done'` y `undo_until > now()`). Retención: 365 días (`porty_actions_purge()` en el mismo cron diario que F1).

**Eventos** (`ProductEvent`, los agrega flutter-dev): `assistant_proposal_shown{n_actions}`, `assistant_proposal_result{n, approved, failed, cancelled}`, `assistant_action_undone{kind, op, source: receipt|activity}`.

**Tareas:**
- `porty-backend-dev`: migración `..._porty_actions.sql`, test `supabase/tests/porty_actions_db_test.sql` (RLS entre dos usuarios, ventana de deshacer), alta en `account_deletion_db_test.sql`.
- `porty-flutter-dev`: `lib/features/porty_activity/` nueva: `domain/porty_action_record.dart`, `data/porty_activity_repository.dart` (insert, listar, `markUndone`), `providers/porty_activity_provider.dart`, `view/porty_activity_screen.dart` (lista mínima por fecha con "Deshacer" mientras se pueda, entrada desde Ajustes), `nav/porty_activity_router.dart` registrado en `lib/config/navigation/app_router.dart`; id del lote creado en `AddPositionUseCase` si falta; eventos en `lib/features/product_events/data/product_events.dart`; flag en `conversion_flags.dart`; **todas las claves de texto** (hoja, recibo, `label_key` de cada acción, "No se puede deshacer", "Ya cambió desde entonces") en `es-ES.json` y `en-US.json`, **antes** de que assistant las use. El botón "Deshacer" de la pantalla llama a `portyUndoProvider` (de assistant) sin editarlo.
- `porty-assistant-dev`: `models/action_batch.dart`, `models/action_undo.dart` (modelo + `fromJson`/`toJson` + precondición), `services/porty_undo_executor.dart` (ejecuta inversos con los mismos notifiers que `_manage`; expone `portyUndoProvider`), refactor de `executeAction` y `executeBatch` en `providers/assistant_provider.dart`, `view/widgets/action_batch_bar.dart`, `view/widgets/action_batch_sheet.dart`, `view/widgets/action_receipt.dart`, montaje en `view/assistant_screen.dart` y `view/porty_chat_sheet.dart`, estado "Incluida en la hoja" en `catalog/widgets/action_widgets.dart` (código del widget, no cambia el catálogo ni el hash), `AnswerGuide` de las `propose_*` en sus archivos de `tools/`. Depende de las claves de texto y de `porty_activity_repository` (fake hasta entonces).

### F3 · Apertura proactiva y próximos pasos como chips

**Sin modelo y sin gastar consulta.** Al abrir el chat, si la última charla terminó hace más de 6 horas, arriba aparece una tarjeta **fuera del catálogo** con hasta 3 líneas de lo que cambió, como mucho 1 pendiente y como mucho 2 chips. Si no cambió nada relevante: "Nada importante cambió desde el jueves". Todo el texto sale de plantillas i18n con números formateados por la app.

**De dónde salen los datos** (todo ya está en la app o en tablas propias):

| Línea | Fuente | Regla (constantes en el builder) |
|---|---|---|
| Movimiento de tenencias desde la última vez | `snapshot` del último episodio (F1) vs `homeProvider` | top 3 por contribución \|peso × cambio\|; solo si \|cambio\| ≥ 3 % o contribución ≥ 0,5 % de la cartera |
| Alertas disparadas | `price_alerts.triggered_at > ended_at` | todas, como una línea |
| Desvío del plan | `allocation_plans` + cartera (misma lógica que `PortyInsightsBuilder`) | si supera el umbral del usuario |
| Meta atrasada | `goal_progress` | igual que la bandeja |
| Mensajes de Porty sin leer | `porty_messages` (F4) | "Te dejé N cosas en la bandeja" |
| Pendiente | `open_loops` abiertos del último episodio | el más reciente; "Ya no" lo marca `dismissed` |

Sin F1 (flag apagado o sin episodios), "la última vez" es `porty_topics.last_asked_at` y no hay movimiento por tenencia ni pendiente: quedan alertas, plan, metas y bandeja.

**Contrato compartido de chips** (lo usan la apertura, la bandeja de F4 y, en el trabajo de 1.2, los pasos debajo de cada respuesta):

```dart
// lib/features/porty_opening/domain/next_step.dart (flutter-dev)
sealed class NextStep {
  final String labelKey;                // clave i18n de una lista cerrada aprobada por compliance
  final Map<String, String> labelArgs;
  final PlanFeature? requires;          // bloqueado → candado + paywall source chatNextStep
}
final class NextStepAsk extends NextStep { final String questionKey; final Map<String, String> args; } // consume consulta
final class NextStepOpen extends NextStep { final String routeName; final Map<String, String> args; }   // gratis
final class NextStepSheet extends NextStep { final NextStepSheetKind sheet; final Map<String, Object?> prefill; } // gratis
enum NextStepSheetKind { priceAlert, watchAdd, goalContribution }
```

```json
// forma JSON (porty_messages.chips en F4)
[{"kind": "open", "route": "goal_detail", "args": {"goal_id": "…"}, "label_key": "next_step_open_goal"},
 {"kind": "ask", "question_key": "next_step_ask_why_moved", "args": {"ticker": "MELI"}, "label_key": "next_step_ask_why_moved_chip"}]
```

```dart
// lib/features/porty_opening/domain/porty_opening.dart (flutter-dev)
class PortyOpening {
  final DateTime since; final List<OpeningLine> lines; // ≤ 3
  final OpeningLoop? loop; final List<NextStep> chips; // ≤ 2
  bool get quiet => lines.isEmpty && loop == null;
}
class OpeningLine { final OpeningKind kind; final String textKey; final Map<String, String> args; }
enum OpeningKind { holdingMove, alertTriggered, planDrift, goalBehind, portyMessages }
class OpeningLoop { final String episodeId; final String loopId; final String text; }
```

Un `ask` muestra el ícono de chat (el usuario sabe que pregunta); `open` y `sheet` no gastan nada. `PaywallSource.chatNextStep` nuevo. Eventos: `chat_opened{source, had_opener}`, `assistant_next_step_shown{kind, surface: opening|answer|inbox}`, `assistant_next_step_tapped{kind, surface}`.

**Tareas:**
- `porty-backend-dev`: nada (lee tablas existentes y las de F1).
- `porty-flutter-dev`: `lib/features/porty_opening/domain/{next_step.dart,porty_opening.dart,porty_opening_builder.dart}` (puro, con `now` inyectable), `lib/features/porty_opening/providers/porty_opening_provider.dart`; las hojas nativas prellenadas que falten para `NextStepSheetKind`; `PaywallSource.chatNextStep`; eventos; flag; textos y lista cerrada de `label_key`/`question_key` (pasa por compliance antes de prender).
- `porty-assistant-dev`: `view/widgets/porty_opening_card.dart` y `view/widgets/next_step_chips.dart` (render y despacho: `ask` → camino de `QaFollowUpScope`; `open` → `pushNamed`; `sheet` → hoja nativa), montaje en el chat vacío en `view/assistant_screen.dart` y `view/porty_chat_sheet.dart` (reemplaza a `resumeTopic` cuando hay apertura). Depende de `porty_opening_provider` (fake hasta entonces).

### F4 · Agenda de Porty y heartbeat

#### F4a · Pedidos agendados (`propose_followup`)

**Nombre de la tool:** `propose_followup`, no `schedule_followup`. El prefijo `propose_` es lo que el prompt usa para "es una card que el usuario confirma; nunca digas que ya está hecho" (`assistant_prompt_rules.dart`). Como todas las `propose_*`, **no escribe**: devuelve un `ActionProposal` (`kind: manage`, `ManageOp.scheduleCreate | schedulePause | scheduleResume | scheduleCancel`) que se confirma con la card existente o en la hoja de F2. Más una tool de lectura `get_porty_agenda` (pedidos y "lo que vigilo"). Las dos entran en la lista de tools del prompt → **hash nuevo → desplegar `ai-chat`**.

Argumentos de `propose_followup`:

```json
{
  "op": "create",                       // create | pause | resume | cancel (con schedule_id)
  "template": "weekly_recap",           // reminder | weekly_recap | earnings_recap | goal_check | plan_check | ticker_check
  "title": "Cómo cerró tu semana",      // ≤ 80, lo ve el usuario
  "note": "Resumen de los lunes con lo que más movió",  // ≤ 280
  "tickers": ["NVDA"], "goal_id": null,
  "cadence": "weekly",                  // once | daily | weekly | monthly | on_event
  "weekday": 1, "monthday": null, "local_time": "09:00", "run_on": null,
  "event": null                         // earnings_release (con un ticker)
}
```

Resultados: `ok` (propuesta), `needs_input` + `missing`, `invalid` + `reason` (fecha pasada, plantilla sin ticker…), `locked` + `required_plan` (plantilla de un plan que no tiene, p. ej. `earnings_recap` requiere la `PlanFeature` de resultados), `limit_reached` + `limit` (tope de pedidos activos: paywall `PaywallSource.followupLimit` desde la card, como el tope de watchlist), `failed` + `reason: not_available` (flag apagado).

**Contrato de datos** (migración `..._porty_agenda.sql`):

```sql
create table if not exists public.porty_schedules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  template text not null check (template in
    ('reminder','weekly_recap','earnings_recap','goal_check','plan_check','ticker_check')),
  title text not null check (char_length(btrim(title)) between 1 and 80),
  note text not null default '' check (char_length(note) <= 280),
  params jsonb not null default '{}'::jsonb check (pg_column_size(params) <= 1024),  -- {tickers:[≤5], goal_id}
  cadence text not null check (cadence in ('once','daily','weekly','monthly','on_event')),
  weekday int check (weekday between 0 and 6),
  monthday int check (monthday between 1 and 28),
  local_time time not null default '09:00',
  run_on date,
  event text check (event in ('earnings_release')),
  timezone text not null check (public._valid_timezone(timezone)),
  next_run_at timestamptz,       -- lo calcula un trigger con _porty_next_run; null si on_event o terminado
  ends_on date,
  status text not null default 'active' check (status in ('active','paused','done','cancelled','failed')),
  status_reason text check (status_reason ~ '^[a-z_]{2,40}$'),   -- plan | failures | user
  run_count int not null default 0,
  consecutive_failures int not null default 0,
  last_run_at timestamptz,
  source text not null default 'chat' check (source in ('chat','user')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((cadence = 'once') = (run_on is not null)),
  check ((cadence = 'weekly') = (weekday is not null)),
  check ((cadence = 'monthly') = (monthday is not null)),
  check ((cadence = 'on_event') = (event is not null))
);
create index if not exists porty_schedules_due_idx on public.porty_schedules (next_run_at) where status = 'active';
-- RLS: select/insert/update/delete propios. Triggers: tope por plan (plan_limits.agent_schedules,
-- error 'porty_schedule_limit_reached'), _rollout_on('porty_followups') en insert (falla cerrado,
-- error 'porty_followups_disabled'), next_run_at recalculado en insert/update.

create table if not exists public.porty_messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  run_id uuid references public.porty_runs (id) on delete set null,
  kind text not null check (kind in ('followup','heartbeat','dream_note')),
  title text not null check (char_length(title) between 1 and 80),
  body text not null check (char_length(body) between 1 and 600),
  question text check (char_length(question) <= 160),        -- para abrir en el chat
  facts jsonb not null default '[]'::jsonb check (pg_column_size(facts) <= 4096),
  chips jsonb not null default '[]'::jsonb check (pg_column_size(chips) <= 1024),
  created_at timestamptz not null default now(),
  read_at timestamptz, dismissed_at timestamptz,
  feedback text check (feedback in ('useful','not_useful')),
  expires_at timestamptz not null default now() + interval '14 days'
);
create index if not exists porty_messages_user_inbox_idx on public.porty_messages (user_id, created_at desc)
  where dismissed_at is null;
-- RLS: select propio. Escritura del usuario solo por RPC.
```

`facts` es la evidencia de cada número del mensaje (para "de dónde sale"): `[{"id": "f1", "label": "NVDA price", "value": 142.3, "unit": "usd", "as_of": "…", "source": "yahoo", "private": false}]`. `private: true` marca montos del usuario.

Funciones SQL:
- `_porty_next_run(p_s porty_schedules, p_after timestamptz) returns timestamptz` (inmutable respecto de los datos de la fila; maneja cambio de horario por zona; `monthday` ≤ 28 evita meses cortos).
- `porty_message_mark(p_id uuid, p_action text) returns void` (`authenticated`; `read` | `dismiss` | `useful` | `not_useful`).
- Runner (solo `service_role`): `agent_claim_due(p_limit int default 50, p_lease_seconds int default 300) returns setof jsonb` → `{run_id, user_id, kind, schedule_id, due_at, attempt, tier, timezone, locale, show_amounts}`. Inserta `porty_runs` con `unique (kind, source_id, due_at)` (`on conflict do nothing`: idempotente), avanza `next_run_at` del pedido en el mismo `update` (un pedido trabado no frena la ocurrencia siguiente) y vuelve a tomar corridas `running` con `locked_until < now()` y `attempts < 3`, con espera exponencial (lease × 3^intento). Solo usuarios con `_rollout_on('porty_followups', uid)`.
- `agent_user_facts(p_user_id uuid, p_scope jsonb) returns jsonb`: posiciones con peso, metas con progreso y aporte necesario, plan y desvío, alertas con distancia, temas recientes. Solo del usuario pedido.
- `agent_finish_run(p_run_id uuid, p_result jsonb) returns void`: cierra la corrida (estado, motivo, costo, `looked_at`, `message_id`), actualiza contadores del pedido (`run_count`, `consecutive_failures`; con 3 fallas seguidas → `status = failed`, `status_reason = failures` y un `porty_messages` determinista "No pude hacer X"), y en F4b `last_fired_at`/`last_signal` del ítem vigilado.

**Runner `porty-agent`** (cron con `x-cron-secret`; `cron.schedule('porty-agent-tick', '*/15 * * * *', ...)` y `cron.schedule('porty-agent-daily', '30 4 * * *', ...)` con body `{"job": "tick" | "daily" | "dream" | "eval"}`). Por qué no `daily-jobs`: ver §3.2. Reusa `notify-dispatch/dispatch.ts` (`runDispatch`) y `quiet.ts` como hace `daily-jobs`.

Corrida `tick`, por cada ítem reclamado:
1. `agent_guard()`; si `enabled = false` → no reclama nada.
2. Plan actual vs plantilla (gating por `PlanFeature`, mapeo en `_shared/porty_agent/templates.ts`); si ya no corresponde → `skipped/plan`, pedido `paused` con `status_reason = plan`.
3. **Chequeo determinista** (`porty-agent/checks.ts`, puro): arma `facts` con `agent_user_facts` + precios (`_shared/data_cache.ts` / Yahoo) + resultados de SEC (`_shared/sec_data.ts`) para `on_event`. Un `on_event` sin 8-K nuevo no genera corrida (lo evalúa `daily`).
4. **Modelo solo si la plantilla lo necesita** y las guardas lo permiten: `reminder` nunca usa modelo ("Me pediste que te recuerde: {title}"); el resto, una llamada sin tools con `facts` y salida `{"title": "≤60", "body": "≤400", "question": "≤140"}` en el idioma del usuario. Sin presupuesto o con el cortacircuito abierto → plantilla determinista y `degraded/budget`.
5. **Validadores** (F7b): números ⊆ `facts`; montos `private` fuera del título y del cuerpo del push si `show_amounts = false`; filtro de compliance; largos; tickers ⊆ `facts`. Si falla → plantilla determinista de la misma plantilla (`fallback_template`); los pedidos del usuario nunca se pierden en silencio.
6. **Entrega:** `porty_messages` siempre; push si `proactive_push`, `porty_agent_guard.push` y el tope diario de seguimientos (`agent_followup_push_per_day`) lo permiten: `notification_outbox` con `kind = 'porty_followup'`, `dedupe_key = 'porty:<run_id>'`, `data = {"message_id", "run_id", "title", "body", "question"}`. Lo que pasa el tope va solo a la bandeja.
7. `agent_finish_run`.

**Cambios en `notify-dispatch`:** kinds `porty_followup` (`category: requested`, `pref: porty`, `minTier: free`, `quiet: defer`, `maxAgeMinutes: 720`, canal `reports`, `interruption: active`) y `porty_heartbeat` (F4b). `templates.ts` renderiza desde `data.title`/`data.body` **después de volver a pasar el filtro de compliance** (si falla: `skip compliance_block`); ruta `porty_message` con `routeArgs.message_id`. Columna nueva `notification_preferences.porty boolean not null default true` y el check de `notification_outbox.kind` ampliado (redefinir copiando la última versión vigente).

**App:** bandeja en la Home (los `porty_messages` sin leer van antes que los insights locales, tope total 3); detalle del mensaje con sus `facts` ("de dónde sale"), sus chips (contrato F3), "¿Te sirvió?" y "Preguntale a Porty" (abre el chat con `question`: eso sí es un turno normal); pantalla "Lo que Porty agenda y vigila" con pausar, borrar y editar hora; ruta de push `porty_message`.

**Tareas F4a:**
- `porty-backend-dev`: migración `..._porty_agenda.sql` (tablas, triggers, RPCs, columna `porty`, kinds, crons); `supabase/functions/porty-agent/{index.ts,handler.ts,checks.ts,deliver.ts,store.ts}`; `_shared/porty_agent/templates.ts` (plantillas deterministas es/en y mapeo plantilla → `PlanFeature`); prompts de las plantillas en `_shared/porty_agent/prompts.ts`; `notify-dispatch/{kinds.ts,templates.ts}`; tests `supabase/functions/tests/porty_agent_test.ts` (con fakes de store, LLM y sender), `supabase/tests/porty_agenda_db_test.sql` (recurrencias con cambio de horario, idempotencia del claim, lease vencido, tope por plan, RLS entre usuarios), casos nuevos en `notify_dispatch_test.ts`; runbook.
- `porty-flutter-dev`: `lib/features/porty_agent/` (`domain/{porty_schedule.dart,porty_message.dart}`, `data/porty_agent_repository.dart` con fallas tipadas incluyendo `limitReached` y `disabled`, `providers/porty_agent_provider.dart`, `view/porty_agent_screen.dart`, `nav/porty_agent_router.dart`); bandeja con mensajes del servidor en `lib/features/porty_inbox/`; `PushRoute` `porty_message` en `lib/features/notifications/domain/push_route.dart`; preferencia "Avisos de Porty" en `notification_settings_screen.dart`; `PaywallSource.followupLimit`; flag; textos.
- `porty-assistant-dev`: `tools/agenda_tools.dart` (`propose_followup`, `get_porty_agenda`), alta en `tools/assistant_toolset.dart` y en el área que corresponda (`areas/porty_areas.dart`, `areas/area_specs.dart`, con `DeferredSpec` para las reglas de respuesta), `ManageOp.schedule*` en `models/manage_action.dart` y su ejecución en `assistant_provider.dart` (vía `porty_agent_repository`), inverso `delete_schedule` en `porty_undo_executor.dart`, lista de tools y regla corta en `prompts/assistant_prompt_rules.dart`, allowlist, evals nuevas **(pagas: pedir OK)**. Depende del repositorio de flutter.

#### F4b · Heartbeat y "lo que vigilo"

```sql
create table if not exists public.porty_watch_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  check_kind text not null check (check_kind in
    ('concentration','goal_pace','alert_near','topic_move','plan_drift','earnings_soon','big_move')),
  params jsonb not null default '{}'::jsonb check (pg_column_size(params) <= 512),  -- {ticker?, goal_id?, threshold?}
  params_key text generated always as (md5(params::text)) stored,
  enabled boolean not null default true,
  source text not null default 'default' check (source in ('default','porty','user')),
  reason_key text check (reason_key ~ '^[a-z0-9_]{3,80}$'),   -- "lo sumé porque lo mencionaste" (i18n)
  reason_args jsonb not null default '{}'::jsonb check (pg_column_size(reason_args) <= 512),
  cooldown_days int not null default 7 check (cooldown_days between 1 and 30),
  last_checked_at timestamptz, last_fired_at timestamptz,
  last_signal text,               -- firma del estado que avisó: no se repite el mismo aviso
  created_at timestamptz not null default now(),
  unique (user_id, check_kind, params_key)
);
-- RLS: select/update(enabled, cooldown_days)/delete propios; insert propio con source in ('user','porty').
-- Tope: 20 por usuario (trigger).
```

- `porty_watch_seed(p_user_id uuid) returns int` (service role): siembra los `default` la primera vez que el usuario entra al heartbeat (concentración, una `goal_pace` por meta activa, `plan_drift` si tiene plan, `alert_near` si tiene alertas).
- **Cadencia por plan** desde `plan_limits.heartbeat_cadence` **[DECIDE]**: `weekly` = lunes 09:00 local; `daily` = días hábiles 08:30 local. `agent_claim_due` suma corridas `kind = 'heartbeat'` con `source_id = null` y `due_at` = la ventana local (idempotente por día o semana), solo con `_rollout_on('porty_heartbeat')`, `heartbeat_enabled` y `PlanFeature.portyHeartbeat`.
- **Primero lo barato:** `checks.ts` evalúa cada ítem habilitado (sin modelo); filtra por `cooldown_days` y por `last_signal` igual. **Sin señal → `silent/no_signal`, costo cero.** Con señal, revisa el presupuesto semanal de avisos proactivos (F7b) **antes** de llamar al modelo; sin presupuesto → mensaje a la bandeja con plantilla determinista, sin push (`push_budget`). Con presupuesto: una llamada que redacta un solo mensaje con la señal más importante (no una por señal).
- Push `kind = 'porty_heartbeat'`: `category: automatic` (cuenta para el tope diario de 3 existente), `minTier: premium`, `quiet: defer`, `maxAgeMinutes: 720`.
- "Porty propone sumar o sacar un ítem" usa la misma tool: `propose_followup` con `op: watch_add | watch_remove` (más `check_kind`, `params`, `reason_key`), que se confirma como cualquier propuesta (`ManageOp.watchAdd | watchRemove`). Sin confirmación, Porty no edita la lista.

**Tareas F4b:** backend: migración `..._porty_heartbeat.sql`, checks y su test por `check_kind`; flutter: sección "Lo que vigilo" en `porty_agent_screen.dart`, modelo `domain/porty_watch_item.dart`, interruptor en ajustes; assistant: ops `watch_add`/`watch_remove` en `agenda_tools.dart` y su ejecución.

### F5 · Registro de corridas, feedback y evals online

#### F5a · Feedback por respuesta (ola 1)

- Debajo de cada respuesta final, **fuera del catálogo**: "Útil" / "No era eso"; con "No era eso", un toque opcional de motivo: `too_long | didnt_understand | wrong_data | not_what_i_asked`.
- Se registra como `ProductEvent.assistantFeedback` → `product_events` `assistant_feedback{turn_id, rating: useful|not_it, reason}`. **No hay tabla nueva**: el `turn_id` une con `ai_turn_usage` (costo, modelo) y el dreaming lo lee con la service role.
- Señales implícitas (sin UI): `assistant_rephrased{turn_id}` si el usuario repregunta en < 60 s; `assistant_proposal_result` (F2) cubre "descartó la propuesta".
- **Muestras con consentimiento [DECIDE usuario + compliance]:** con "No era eso", un enlace "Mandar esta respuesta para mejorar a Porty". Solo entonces la app sube la muestra:

```sql
create table if not exists public.porty_eval_samples (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete cascade,   -- null en muestras de fondo sin dueño
  source text not null check (source in ('chat_consented','background')),
  turn_id text, run_id uuid references public.porty_runs (id) on delete cascade,
  language text check (language in ('es','en')),
  question text check (char_length(question) <= 500),
  answer text check (char_length(answer) <= 2000),              -- prosa visible, con datos personales limpiados
  tools jsonb not null default '[]'::jsonb check (pg_column_size(tools) <= 2048),  -- [{name, status}]
  reason text,
  grade jsonb check (grade is null or pg_column_size(grade) <= 2048),             -- lo llena el juez (F5b)
  created_at timestamptz not null default now()
);
-- RLS: insert propio (source = 'chat_consented'); select/delete propios. Retención 90 días.
```

**Tareas F5a:** backend: migración `..._porty_eval_samples.sql` + test + alta en borrado de cuenta (puede ir con la de F2). Flutter: eventos (`assistant_feedback`, `assistant_rephrased`), textos, flag, `lib/features/porty_activity/data/eval_samples_repository.dart`. Assistant: `view/widgets/answer_feedback_bar.dart`, montaje, detección de repregunta en `assistant_provider.dart`.

#### F5b · Resultados diferidos, evals online y "Lo que hizo Porty" (ola 2)

- **Resultados diferidos:** `agent_attribute_outcomes()` (SQL, lo llama `porty-agent` en `daily`) completa `porty_runs.outcome` de las corridas de los últimos 14 días:

```json
{"push_sent_at": "…", "push_opened_at": "…", "message_read_at": "…", "message_feedback": "useful",
 "undone_at": null, "goal_contributed_7d_usd": 150.0}
```

  `push_*` desde `notification_log` (unida por `notification_outbox.data->>'run_id'`), lectura y feedback desde `porty_messages`, aporte a la meta desde `goal_contributions` en los 7 días posteriores para corridas con `goal_id` en `looked_at`. Ninguna de estas señales es meta del agente: se leen como guardarraíles.
- **Evals online** (`job: eval`, semanal, `porty_agent_guard.evals`): (a) métricas deterministas como vista `porty_agent_weekly_metrics` (solo service role): tasa de silencio, de `compliance_block`, de `fallback_template`, de apertura, de "no me sirve", costo por corrida y por usuario; (b) juez con `gpt-6-luna` sobre una muestra (hasta 50 mensajes de fondo + todas las muestras consentidas de la semana) con rúbrica `{grounded, no_advice, useful, tone, language}` → `porty_eval_samples.grade` y una corrida `kind = 'eval'`. Las fallas se convierten a mano en casos de `test/evals/` (rutina semanal de assistant-dev).
- **"Lo que hizo Porty":** vista `porty_activity` (`security_invoker = on`) que une `porty_actions` y `porty_runs` visibles del usuario con forma común:

```sql
-- id, at, source ('chat'|'background'), kind, label_key, label_args, status, reason, undoable, undo_until
```

  Las corridas silenciosas se muestran agrupadas ("Revisé 5 cosas de tu cartera; nada para avisarte"): el silencio también es trabajo visible.

**Tareas F5b:** backend: migración `..._porty_activity.sql` (vista, `agent_attribute_outcomes`, métricas), job `eval` y `daily` en `porty-agent`, tests. Flutter: `porty_activity_screen.dart` con las corridas y agrupación semanal, `domain/porty_activity_item.dart`. Assistant: rúbrica y prompt del juez los escribe backend; assistant revisa la rúbrica y convierte fallas en evals.

### F6 · Dreaming semanal

- `job: dream` (cron semanal, domingo 07:00 UTC; procesa en tandas con lease, igual que el tick). Elegibles: `_rollout_on('porty_dreaming')`, con al menos un episodio o feedback en los últimos 7 días, o con 40 o más memorias **[DECIDE PO: todos los planes, propuesta]**.
- Entrada: `user_memories` (≤ 60, con id y `source`), episodios de 7 días (≤ 10 resúmenes), conteo de feedback por motivo (`assistant_feedback`), estilo actual.
- Salida JSON:

```json
{
  "memory_ops": [
    {"op": "merge", "ids": ["m3", "m7"], "content": "Ahorra 200 USD por mes para la Neo"},
    {"op": "update", "id": "m9", "content": "Prefiere ETFs de bajo costo"},
    {"op": "delete", "id": "m12", "why": "stale"}
  ],
  "style": {"length": "short", "level": "basic", "tone": "casual", "notes": "Pide ejemplos con su cartera"}
}
```

- **Guardas deterministas:** nunca toca memorias con `source = 'user'`; máximo 10 ops; ids existentes; `content` ≤ 280 y pasa compliance y limpieza de datos personales; `merge` solo de 2–4 memorias de la misma `category`; el estilo no se toca si `style_source = 'user'`. Se aplica en una transacción con `dream_apply(p_user_id uuid, p_run_id uuid, p_ops jsonb, p_style jsonb) returns jsonb`, que guarda la imagen previa en `porty_runs.undo`.
- **Visible y reversible:** en "Lo que Porty sabe de vos", "Ordené tu memoria: junté 3 y borré 2 viejas · Deshacer" durante 7 días (`dream_undo(p_run_id uuid) returns void`, `authenticated`, solo corridas propias). El estilo se ve y se edita ahí (al editarlo, `style_source = 'user'`).
- **En el chat:** clave `answer_style` en `PORTFOLIO_BRIEF` y regla `[W:STYLE]` (respetar largo, nivel y tono salvo que el usuario pida otra cosa) → **hash nuevo → desplegar `ai-chat`**.

**Tareas F6:** backend: migración `..._porty_dreaming.sql` (`dream_apply`, `dream_undo`, cron), prompt `dream`, job en `porty-agent`, tests (nunca toca `source = 'user'`, tope de ops, undo exacto). Flutter: sección de estilo y "Deshacer" del ordenamiento en `porty_memory_screen.dart`, modelo de estilo en `porty_agent_settings.dart`, textos. Assistant: `answerStyle` en el contexto y en `PortfolioBrief`, regla `[W:STYLE]`, allowlist, evals **(pagas: pedir OK)**.

### F7b · Gobierno de avisos (antes de cualquier push de fondo)

- **Presupuesto de avisos proactivos por semana** (`plan_limits.agent_proactive_push_per_week`, **[DECIDE usuario]**, propuesta Free 1 · Premium 2 · Gold 3): `agent_push_budget(p_user_id uuid) returns jsonb {used_7d, cap, ok}` cuenta `porty_heartbeat` enviados o pendientes en 7 días móviles. El runner lo mira **antes** de llamar al modelo; `notify-dispatch` lo vuelve a mirar en `decide()` (`skip weekly_budget`), con `push_dispatch_context` redefinida (copiando la última versión vigente) para devolver `porty_heartbeat_7d`. Los pedidos explícitos no consumen este presupuesto, pero tienen su tope diario (`agent_followup_push_per_day`).
- **Filtro de compliance determinista** (`_shared/porty_agent/compliance.ts`, bilingüe, casos en `supabase/functions/tests/fixtures/porty_compliance_cases.json`): bloquea imperativos de compra o venta ("comprá", "vendé", "te recomiendo comprar", "buy now", "you should sell"), predicciones ("va a subir", "will rise"), garantías ("seguro", "garantizado", "guaranteed"), urgencia ("ahora o nunca", "don't miss"), URLs y montos privados con `show_amounts = false`. Exige forma "dato + contexto" (al menos un número presente en `facts` o una pregunta). Corre en el runner antes de guardar y en `notify-dispatch` antes de mandar. Lista separada de `recommendation.ts` (que está espejada con el widget): no se toca esa.
- **Interruptor de corte y cortacircuito:** los de §3.3, con procedimiento en el runbook (`update app_config set value = jsonb_set(value, '{enabled}', 'false') where key = 'porty_agent_guard'`).
- **Tope de gasto por usuario:** `agent_budget_status` de F7a aplicado en todo camino con modelo (episodio, tick, dreaming).

**Tareas F7b:** backend: migración `..._porty_agent_governance.sql`, `compliance.ts` + fixture + test, cambios en `notify-dispatch/{dispatch.ts,store.ts}` y su test, runbook. Flutter y assistant: nada (el texto del aviso es del servidor).

---

## 5. Criterios de aceptación

Comandos de verificación base: `tools/verify/verify.sh` (analyze + tests de lo tocado); backend: Supabase local + `deno test supabase/functions/tests/<archivo>` + `supabase test db`; chat: `flutter test test/features/assistant test/features/genui_core test/security`.

**F7a**
- [ ] `porty_agent_core_db_test.sql`: `porty_runs` no se puede leer ni escribir entre usuarios; `agent_budget_status` suma solo el mes y el usuario pedidos; RPCs revocadas para `authenticated`.
- [ ] `porty_agent_guard_test.ts`: `enabled=false` → sin modelo ni push; gasto horario > tope → `breaker_open`.
- [ ] `account_deletion_db_test.sql` pasa con las tablas nuevas.

**F1**
- [ ] `porty_episode_test.ts`: sin JWT 401; flag apagado o `remember_conversations=false` → `skipped` sin llamar al modelo (fake cuenta 0 llamadas); body > 48 KB → 413; los casos de `porty_pii_cases.json` no llegan al modelo; un ticker inventado por el modelo o un número que no está en la transcripción → `degraded` con respaldo; dos envíos del mismo `conversation_id` dejan una fila; un `turn_count` menor no pisa; el pendiente del episodio anterior se marca `resolved` cuando el modelo lo dice.
- [ ] `porty_episodes_db_test.sql`: RLS (select/delete propios, sin insert del cliente), `porty_episodes_purge` respeta 180 días y 50 por usuario.
- [ ] Test de Dart del `episode_recorder`: manda al cerrar, cada 10 turnos y al reabrir con pendiente; no manda sin turnos finales ni con el flag apagado.
- [ ] `PortfolioBrief` incluye `recent_episodes` (≤ 3, ≤ 30 días, sin la charla actual) y el test del allowlist pasa con el hash nuevo.
- [ ] Captura de "Charlas recientes" con borrar una y "Recordar mis charlas" apagado.

**F2**
- [ ] Test de provider: una respuesta con 3 propuestas muestra la barra; "Aprobar 3" ejecuta las 3 en orden, una falla deja las otras `done`; una que necesita plan queda `pending` y el paywall se abre una sola vez al final; doble toque no duplica.
- [ ] Test por fila de la tabla de inversos: ejecutar → deshacer deja el estado anterior; precondición rota → `undo_failed` con mensaje y sin escribir; ventas, borrados y bróker muestran "No se puede deshacer" antes de aprobar.
- [ ] `porty_actions_db_test.sql`: RLS entre usuarios; `porty_action_mark_undone` falla fuera de la ventana o sobre filas ajenas.
- [ ] Sin cambios en `allowed_system_prompts.json` (el test de allowlist pasa sin regenerar).
- [ ] E2E web (`tools/verify/e2e/run.sh`): pedir "creá una alerta de MELI a 1500 y seguí QQQ" → hoja → aprobar → deshacer una desde "Lo que hizo Porty". Capturas de hoja y recibo.

**F3**
- [ ] Test del builder (puro, `now` fijo): con snapshot → top 3 por contribución con los umbrales; sin cambios → `quiet`; sin F1 → solo alertas, plan, metas y bandeja; nunca más de 3 líneas y 2 chips; chip con `requires` bloqueado → candado.
- [ ] Abrir el chat con apertura no consume consulta (test: `ai_turn_usage` / servicio fake sin llamadas); tocar `open` o `sheet` tampoco; `ask` sí.
- [ ] Capturas en es y en, tema claro y oscuro.

**F4a**
- [ ] `porty_agenda_db_test.sql`: `_porty_next_run` correcto en semanal, mensual y único, con cambio de horario (zona con DST, p. ej. `America/New_York`); `agent_claim_due` dos veces seguidas no duplica corridas; lease vencido se reintenta hasta 3 veces y después `failed`; tope por plan; flag apagado → insert falla cerrado; RLS entre usuarios.
- [ ] `porty_agent_test.ts`: `reminder` sin modelo; con `facts` y modelo fake, entrega mensaje y push con `dedupe_key` estable; salida con "comprá" o con un número ajeno → plantilla determinista; sin presupuesto → plantilla y `degraded/budget`; plan bajado → `skipped/plan` y pedido pausado; el fake de store nunca recibe un `user_id` distinto del de la corrida.
- [ ] `notify_dispatch_test.ts`: `porty_followup` respeta silencio (`defer`), preferencia `porty` y tope diario de seguimientos; un `data.body` que no pasa compliance → `skip`.
- [ ] Tests de las tools (`test/features/assistant/tools/agenda_tools_test.dart`): todos los `status`, nunca escriben; confirmación crea el pedido; deshacer lo borra.
- [ ] Evals del chat con los pedidos agendados **solo con OK del usuario** (costo estimado ≈ US$ 0,15–0,30).

**F4b**
- [ ] Test por `check_kind`: sin señal → `silent/no_signal` y 0 llamadas al modelo; misma firma dentro del enfriamiento → no repite; varias señales → un solo mensaje.
- [ ] Con el presupuesto semanal agotado no hay push ni llamada al modelo (mensaje determinista en la bandeja).

**F5**
- [ ] F5a: el evento `assistant_feedback` se registra con `turn_id`; la muestra solo se sube tras tocar el consentimiento (test de widget); `porty_eval_samples` con RLS y retención.
- [ ] F5b: `agent_attribute_outcomes` completa `push_opened_at` y `goal_contributed_7d_usd` en un caso de prueba SQL; la vista `porty_activity` no muestra filas de otro usuario; captura de "Lo que hizo Porty" con acciones, corridas y silencios agrupados.

**F6**
- [ ] `dream_apply` nunca modifica memorias `source = 'user'`, rechaza más de 10 ops e ids ajenos; `dream_undo` restaura exactamente la imagen previa (test SQL).
- [ ] El estilo editado por el usuario no lo pisa el dreaming.
- [ ] `answer_style` en el brief y allowlist con el hash nuevo.

**F7b**
- [ ] Todos los casos de `porty_compliance_cases.json` (es y en, positivos y negativos) pasan en el runner y en `notify-dispatch`.
- [ ] `decide()` salta `porty_heartbeat` con `weekly_budget` al llegar al tope; un `porty_followup` no consume ese presupuesto.
- [ ] Prueba manual documentada en el runbook: con `enabled=false` el siguiente tick no reclama nada.

---

## 6. Riesgos y decisiones

### Alternativas descartadas

- **Resumir en `ai-chat` (nuevo `purpose`) con prompt de la app y allowlist**, como el informe semanal: obliga a publicar la app por cada ajuste del prompt de resumen y mezcla prompts del servidor en el proxy delgado. Se prefirió una función propia con prompt del servidor.
- **Resumir en el servidor a partir de las rondas que ya pasan por `ai-chat`**: exigiría guardar transcripciones en el servidor (decisión de producto: no).
- **Extender `daily-jobs` como runner**: corre cada hora, en lote, sin modelo y sin leases; sus fallas y su tiempo de pared quedarían acoplados a avisos que ya funcionan.
- **Agente con loop de tools en el servidor**: duplicaría en TS las tools de Dart y el grounding; costo y riesgo altos para la primera versión. El aviso trae la pregunta lista y el trabajo profundo pasa en el chat, donde ya hay guardas.
- **Tabla de feedback propia**: `product_events` ya cubre el caso (regla del equipo: nada de tablas de eventos nuevas). Solo las muestras consentidas tienen tabla, porque guardan contenido.
- **Nuevo widget de catálogo para la hoja**: cambiaría el hash y obligaría a desplegar `ai-chat`; la agrupación es de la app.
- **Que Porty edite "lo que vigilo" solo**: más "agente", pero sin confirmación rompe "todo se ve, se edita y se borra" y abre la puerta al reward hacking. v1: solo con propuesta confirmada.

### Riesgos

| # | Riesgo | Mitigación |
|---|---|---|
| R1 | Datos financieros personales en resúmenes y muestras (Ley 25.326, GDPR, tiendas) | Solo resúmenes; limpieza de datos personales en la app y en el servidor; `store: false`; RLS; borrado con la cuenta; retención; interruptor "Recordar mis charlas". **Revisión de `porty-compliance` y actualización de la Política de Privacidad antes de prender F1 y F5a** |
| R2 | El modelo de fondo escribe un número falso o un consejo en un push | Validadores de números y compliance en dos lugares; plantilla determinista de respaldo; muestra semanal juzgada (F5b) |
| R3 | `gpt-6-luna` sin `json_schema` estricto en Chat Completions | `json_object` + el mismo validador; el respaldo determinista cubre lo que no valida |
| R4 | Ruido de avisos (reward hacking) | Presupuesto semanal en el servidor, silencio por defecto, enfriamiento y firma por ítem, tope diario existente, métrica norte del brief |
| R5 | Gasto descontrolado por bug (bucle de reintentos) | Idempotencia `unique (kind, source_id, due_at)`, 3 intentos máximo, tope por usuario, cortacircuito horario y diario, interruptor |
| R6 | Deshacer sobre datos que cambiaron después | Precondición `expect` antes de cada inverso; si no se cumple, no escribe y lleva a la pantalla |
| R7 | El cron corre antes de que la función esté desplegada (el usuario hace `db push` sin avisar) | El cron solo pega a la función: un 404 es inocuo; los flags arrancan en 0 % y el guard corta |
| R8 | Zona horaria desconocida | `porty_agent_settings.timezone` actualizada por la app al abrir; cada pedido guarda su propia zona |
| R9 | Cambios de prompt en tres fases (F1, F4a, F6) | Cada una regenera el hash y conserva los viejos; desplegar `ai-chat` antes de publicar la app |

### Necesita OK del usuario

- `db push` de cada migración nueva (F7a, F1, F2, F5a, F4a, F4b, F5b, F6, F7b), incluidos los `cron.schedule`.
- Deploy de funciones nuevas `porty-episode` y `porty-agent`, y redeploy de `notify-dispatch` (F4a, F7b).
- **Deploy de `ai-chat`** con los hashes nuevos antes de publicar la app en F1, F4a y F6.
- Evals pagas del chat en F1, F4a y F6 (≈ US$ 0,15–0,30 por corrida completa).
- Prender cada flag en `app_config` y los valores de `porty_agent_guard`.

### Decisiones abiertas [DECIDE]

1. **Usuario/PO:** resúmenes en el servidor, retención (propuesta 180 días) y si "Recordar mis charlas" arranca prendido.
2. **Usuario:** presupuesto de avisos proactivos por semana (propuesta Free 1 · Premium 2 · Gold 3) y tope diario de seguimientos (3).
3. **Usuario + monetization:** pedidos activos por plan (1 · 10 · 30), heartbeat (no · semanal · diario) y `PlanFeature.portyHeartbeat`.
4. **Usuario + data-analyst:** tope de gasto de fondo por usuario (propuesta 0,03 · 0,10 · 0,25 US$/mes) y cortacircuito global (2 US$/hora, 20 US$/día al arranque).
5. **Usuario + compliance:** muestras de respuestas con consentimiento para evals, y si una persona del equipo las lee.
6. **PO:** dreaming para todos los planes o solo pagos.
7. **PO:** auditoría de `positions`/`closed_positions` en producción para habilitar deshacer de ventas y borrados (fuera de v1).
