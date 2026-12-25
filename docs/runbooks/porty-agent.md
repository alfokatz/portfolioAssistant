# Porty agente: operación (F1 episodios hoy; las demás fases suman acá)

Spec: `docs/superpowers/specs/2026-12-09-porty-agente-base.md` (con su adenda de compliance). Revisión: `docs/legal/reviews/2026-12-09-porty-agente.md`.

## Piezas de F1

| Qué | Dónde |
|---|---|
| Tabla, RPCs y retención | `supabase/migrations/20261209100300_porty_episodes.sql` |
| Núcleo (corridas, ajustes, guardas, flags) | `supabase/migrations/20261209100000_porty_agent_core.sql` |
| Función | `supabase/functions/porty-episode/` (`handler.ts` HTTP y orden, `episode.ts` validación y respaldo, `store.ts` base) |
| Compartido | `_shared/porty_agent/{guard,llm,pricing,compliance,numbers,pii,prompts}.ts` |
| Tests | `supabase/functions/tests/porty_episode_test.ts`, `supabase/tests/porty_episodes_db_test.sql`, fixture `tests/fixtures/porty_pii_cases.json` |

## Contrato de `POST /functions/v1/porty-episode`

JWT del usuario en `Authorization: Bearer`. Cuerpo JSON de hasta 48 KB.

```json
{
  "conversation_id": "uuid",
  "started_at": "2026-12-09T13:02:11Z",
  "ended_at": "2026-12-09T13:09:40Z",
  "language": "es",
  "turn_count": 7,
  "turns": [{"at": "…", "user": "≤ 500", "porty": "≤ 1200", "tools": ["get_quote"]}],
  "actions": [{"kind": "alert", "op": null, "ticker": "MELI", "status": "confirmed"}],
  "snapshot": {"as_of": "…", "total_value_usd": 12450.3,
               "holdings": [{"ticker": "MELI", "price": 1720.5, "weight_pct": 18.2}]}
}
```

- `turn_count` es **opcional** (entero ≥ 1, tope 200): el total de turnos de la conversación. Sin él vale `turns.length`. Hace falta cuando se mandan solo los últimos 30 turnos (charla larga), para que el servidor distinga una versión nueva de una vieja.
- `turns`: se usan los últimos 30; los textos largos se recortan (no es error). `tools` se acepta y se ignora. `actions` hasta 10, `holdings` hasta 15. `kind`, `op` y `status` en `[a-z_]{1,30}`; `ticker` mayúsculas/minúsculas (se guarda en mayúsculas) o vacío.
- `ended_at` no puede estar más de 10 minutos en el futuro ni antes de `started_at`.
- El servidor tapa datos personales conocidos antes de mandar a OpenAI (`pii.ts`). La app hace la misma limpieza localmente con `porty_pii_cases.json`.

Respuestas (siempre JSON):

| HTTP | Cuerpo | Qué hacer en la app |
|---|---|---|
| 200 | `{"status":"ok","degraded":false,"episode":{"id","summary","open_loops":[{"id","text","kind","status","source"}],"tickers":[…]}}` | borrar la transcripción pendiente |
| 200 | `{"status":"ok","degraded":true,"episode":{…}}` | igual; se guardó el respaldo determinista (el modelo falló o no pasó la validación) |
| 200 | `{"status":"skipped","reason":"…"}` | borrar la pendiente salvo `daily_cap`/`budget`/`kill_switch` (reintentar otro día) |
| 400 | `{"error":{"type":"invalid_body","message"}}` | bug de la app; no reintentar |
| 401 | `unauthorized` | sesión vencida |
| 413 | `body_too_large` | recortar y no reintentar igual |
| 429 | `rate_limited` | reintentar más tarde |
| 500 | `internal_error` | reintentar más tarde (la transcripción pendiente queda) |

`reason` de `skipped`: `disabled` (flag apagado), `remember_off`, `no_notice` (aviso sin reconocer o versión vieja), `too_short`, `daily_cap` (20 por día UTC), `budget` (tope mensual del plan), `kill_switch` (interruptor, fase apagada, cortacircuito o guarda ilegible), `stale` (ya hay una versión con igual o más turnos).

La app no tiene que mandar nada hasta que el usuario reconozca el aviso (S2/H1): escribe `porty_agent_settings.remember_notice_version = 1` y `remember_notice_at = now()` desde la tarjeta de primer uso. La versión vigente es `handlerConfig.noticeVersion` en `handler.ts`; si se sube, todos vuelven a `no_notice` hasta ver el aviso nuevo.

## Orden de verificaciones (antes de llamar al modelo)

1. JWT, límite de 6/min por usuario, tamaño y forma del pedido.
2. Guardas globales y tope de gasto (`agent_guard`, `agent_budget_status`): interruptor, fase `episodes`, `model_calls`, cortacircuito, tope mensual.
3. Flag `porty_episodes` (`_rollout_on`).
4. `remember_conversations`.
5. Aviso reconocido y versión vigente (S2).
6. Tope de 20 episodios con modelo por usuario y día.
7. Mínimo de texto del usuario (20 caracteres).
8. Conversación ya guardada con igual o más turnos.

Cada skip decidido por el servidor (guardas, `no_notice`, `daily_cap`, `too_short`) deja una fila en `porty_runs` (`status = skipped`, `visible = false`, sin costo). `disabled`, `remember_off` y `stale` no dejan fila (elección del usuario o reenvío).

## Interruptores (los mueve el usuario, no un agente)

- Guardas en `porty_agent_config` (clave `guard`; solo service_role, no se lee desde la app): todo el fondo `{"enabled": false}`, solo episodios `{"episodes": false}`, sin modelo `{"model_calls": false}`. El cortacircuito es por plan (`tier_caps`: free corta primero; el gasto de free no apaga Premium ni Gold).
- Rollout: `app_config.porty_episodes` = `{"percent": N, "users": [...]}`.
- Desde el 2026-12-25 la migración `20261225100000_all_flags_on.sql` prende todos los interruptores al 100 % (decisión del usuario), `20261225110000` vuelve a apagar `porty_lean_prompt` y `20261225220000` apaga lo que guarda o reutiliza charlas (`porty_episodes`, `porty_dreaming`, `porty_answer_feedback`), salvo para quien esté en `users`. En producción rige recién cuando `develop` pasa a `main`.
- **No prender `porty_episodes`, `porty_dreaming` ni `porty_answer_feedback` en producción** hasta que estén publicadas la Política de Privacidad y las etiquetas de las tiendas, y aceptado el DPA con OpenAI (revisión §6).

## Deploy (lo corre el usuario, con su OK)

```bash
supabase db push                              # migración 20261209100300_porty_episodes.sql
supabase secrets set OPENAI_API_KEY=...       # solo en el entorno de la función
supabase functions deploy porty-episode       # config.toml: verify_jwt = false (valida el JWT ella misma)
```

Después, con el flag en 0 %, probar con un usuario de la lista (`users`) antes de subir el porcentaje.

## Retención (S6)

- `porty_episodes`: **180 días** y como mucho **50 por usuario**, purga diaria `porty-episodes-retention` (06:23 UTC, `porty_episodes_purge()`). Motivo de los 180 días: el historial es visible para el usuario en "Charlas recientes" y lo borra cuando quiere. El usuario eligió 180; la revisión de compliance recomendaba 90 (el chat lee solo 30 días). Bajar el plazo es un cambio de una línea en la migración nueva.
- `porty_runs`: `looked_at` y `outcome` se vacían a los 90 días y la fila se borra a los 13 meses (`porty_runs_purge()`, cron `porty-runs-retention`). Las corridas de episodio guardan solo conteos, nunca texto.
- `porty_messages` (F4): todavía no existe; cuando exista, su purga (30 días después de `expires_at`) entra en la migración de F4.
- Dispositivo: la app borra `porty_episode_pending` (SharedPreferences) al cerrar sesión y al eliminar la cuenta (tarea de la app).
- Borrar la cuenta borra todo por `on delete cascade`; `supabase/tests/account_deletion_db_test.sql` lo vigila.
- Backups de Supabase: lo borrado sale de las copias según el plan contratado. **A confirmar** y reflejar en la política.

## Acceso y exportación (S16)

Procedimiento manual hasta que haya exportación en la app. Plazos de la Ley 25.326: acceso en **10 días corridos** (art. 14.2); rectificación o supresión en **5 días hábiles** (art. 16.2). El pedido llega por mail a la casilla de privacidad (la casilla real todavía falta definirla).

1. Verificar la identidad respondiendo desde el mail de la cuenta.
2. Con acceso a la consola de Supabase con 2FA (máximo 2 personas nombradas del equipo), correr en el SQL editor con el `user_id` de la cuenta. **No pegar los resultados en chats, issues, Slack ni sesiones de asistentes de IA.**
3. Anotar en la bitácora (quién, qué usuario, cuándo, tipo de pedido).

```sql
-- Episodios (resúmenes, pendientes, tickers, acciones, foto de cartera)
select * from public.porty_episodes where user_id = '<uid>' order by ended_at;
-- Corridas de fondo (sin costo ni modelo interno si se prefiere: ver columnas públicas)
select id, kind, status, reason, looked_at, outcome, created_at
from public.porty_runs where user_id = '<uid>' order by created_at;
-- Preferencias y aviso reconocido
select * from public.porty_agent_settings where user_id = '<uid>';
-- Acciones registradas y muestras que el usuario mandó con consentimiento
select * from public.porty_actions where user_id = '<uid>' order by created_at;
select * from public.porty_eval_samples where user_id = '<uid>' order by created_at;
```

Entregar el resultado en CSV o JSON por el mismo mail. Supresión: el usuario puede borrar desde la app (`porty_episodes_clear()`); si lo pide por mail, `delete from public.porty_episodes where user_id = '<uid>';` y lo mismo para las demás tablas, y confirmar por escrito. Cuando existan `porty_messages`, `porty_schedules` y `porty_watch_items`, se suman a esta lista.

## Riesgo R10: OpenAI conserva hasta 30 días

`store: false` en Chat Completions **no** es "no se guarda": OpenAI puede conservar los registros de monitoreo de abuso hasta **30 días** (más si lo exige la ley), salvo que la cuenta tenga Zero Data Retention aprobado. Lo que sí es cierto: los datos de la API no se usan para entrenar modelos.

- Nunca escribir "OpenAI no guarda tus charlas" ni "se borran al instante" (app, política, ficha de tiendas). Decir "no los usa para entrenar" y "puede conservarlos hasta 30 días para detectar abusos".
- El servidor manda `store: false` igual (menos superficie) y solo lo mínimo: textos limpios de datos personales conocidos, sin fechas, sin foto de cartera, sin user id.
- Para evaluar con el abogado: pedir Zero Data Retention a OpenAI para el flujo de episodios (necesita aprobación de OpenAI). Antes de prender el flag: aceptar el DPA con OpenAI y confirmar la región de Supabase (transferencia internacional, art. 12).
- Tapar datos personales conocidos **no es anonimizar**: en los textos al usuario nunca decir "anónimo" ni "anonimizado".

## Verificación local

```bash
cd supabase/functions
deno check porty-episode/index.ts
deno test --allow-net --allow-env --allow-read tests/porty_episode_test.ts   # puros: sin Supabase
tools/verify/sql-tests.sh                                                      # con Supabase local: porty_episodes_db_test.sql
```

---

# F4a: pedidos agendados (`porty-agent`) y gobierno de avisos (F7b-2)

Contrato para la app: `docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md`. Todo va detrás del flag `porty_followups` (0 %).

## Piezas

| Qué | Dónde |
|---|---|
| Gobierno (topes de push, prefs `porty_followup`/`porty_heartbeat`, kinds, `push_dispatch_context`) | `supabase/migrations/20261209100500_porty_agent_governance.sql` |
| Agenda (tablas, trigger, RPCs, crons, retención) | `supabase/migrations/20261209100600_porty_agenda.sql` |
| Runner | `supabase/functions/porty-agent/{index,handler,checks,deliver,store}.ts` |
| Plantillas, prompt del detalle | `_shared/porty_agent/{templates,prompts}.ts` |
| Push | `notify-dispatch/{kinds,templates,dispatch,store,porty_recheck}.ts` |
| Tests | `tests/porty_agent_test.ts`, `tests/porty_agent_templates_test.ts`, `tests/notify_dispatch_test.ts`, `supabase/tests/porty_agenda_db_test.sql`, `porty_agent_governance_db_test.sql` |

## Cómo corre

- `porty-agent-tick` (cada 15 min) y `porty-agent-daily` (04:30 UTC) llaman a `porty-agent` con `x-cron-secret`. No llaman a nada mientras `porty_followups` esté en 0 % para todos.
- `tick`: `agent_claim_due` (lease 5 min, 3 intentos con espera lease x 3^n, recurrentes con más de 24 h de atraso se saltean) -> plan -> guardas -> datos y cotizaciones -> texto de plantilla + compliance -> detalle del modelo (solo con presupuesto, nunca en reintentos ni `reminder`) -> `agent_deliver` (mensaje + push atómico e idempotente) -> `agent_finish_run`.
- `daily`: resultados nuevos en la SEC para pedidos `on_event` (8-K ítem 2.02, solo emisores locales).
- El texto del aviso es de plantilla (H14); el modelo solo redacta el "detalle" dentro de la app, con números y tickers acotados a los datos no privados. Los montos privados nunca salen hacia OpenAI.
- Push: tope diario `agent_followup_push_per_day` (3), semanal de heartbeat 1/2/3; `notify-dispatch` vuelve a pasar el filtro (`skip compliance_block`), mira el interruptor (`skip agent_push_off`) y el tope semanal (`skip weekly_budget`).

## Interruptores (los mueve el usuario)

- Cortar todo el fondo: guarda `enabled: false` (ver sección de interruptores arriba). `push: false` deja solo la bandeja. `model_calls: false` deja solo plantillas.
- Apagar pedidos: `update app_config set value = '{"percent": 0, "users": []}' where key = 'porty_followups'` (no se crean ni corren; los existentes quedan).

## Deploy (solo con OK del usuario)

`supabase db push` (dos migraciones nuevas), `supabase functions deploy porty-agent` y `notify-dispatch`. Secrets: `CRON_SECRET`, `OPENAI_API_KEY`, `FCM_SERVICE_ACCOUNT` (ya existen los dos últimos). `[functions.porty-agent] verify_jwt = false` ya está en `config.toml`.

## Retención

`porty_messages_purge()` (cron 06:31 UTC): mensajes 30 días después de vencer; pedidos terminados, cancelados o fallidos 180 días (decisión del backend, a confirmar con compliance).

## Verificación local

`cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-net --allow-env --allow-read tests/porty_agent_test.ts tests/porty_agent_templates_test.ts tests/notify_dispatch_test.ts`; los SQL en PGlite (no hay Docker).

## Ola 2: tope por plan al reclamar y heartbeat (F4b)

- **Tope al bajar de plan** (`20261209100700_porty_agenda_plan_cap.sql`): `agent_claim_due` y `agent_claim_event` llaman a `_porty_enforce_plan_cap`: si hay más pedidos activos que `plan_limits.agent_schedules`, quedan los más antiguos y el resto pasa a `paused` / `status_reason = 'plan'`. Reanudar vuelve a chocar con el tope.
- **Heartbeat** (`20261209100800_porty_heartbeat.sql`, flag `porty_heartbeat` en 0 %): tabla `porty_watch_items`, `porty_watch_seed`, `agent_claim_heartbeat`, `agent_heartbeat_context`; `agent_deliver`/`agent_finish_run`/`agent_run_spend` aceptan corridas `heartbeat`. Cron `porty-agent-heartbeat` cada 30 min (job `heartbeat`, solo con el flag prendido; usa la fase `heartbeat` de la guarda, independiente de `followups`). Weekly = lunes 09:00 local (Premium), daily = lunes a viernes 08:30 local (Gold); ventana no alcanzada en 12 h se saltea.
- **Qué hace una corrida:** evalúa `porty_watch_items` sin modelo (`porty-agent/heartbeat.ts`); sin señal = `silent/no_signal`, costo cero. Cooldown y firma repetida suprimen. Con señal: un solo mensaje (la más importante), re-filtro de compliance (si no pasa, no se manda nada), modelo solo con cupo semanal de proactivos y presupuesto; sin cupo, bandeja con plantilla (`push_budget`).
- **Apagar:** `update app_config set value = '{"percent": 0, "users": []}' where key = 'porty_heartbeat'`, o `agent_guard.features.heartbeat = false`.
- **Deploy (solo con OK del usuario):** `db push` de las dos migraciones y `functions deploy porty-agent`.
- **Verificación:** `deno test -A tests/porty_heartbeat_test.ts tests/porty_agent_test.ts`; SQL: `porty_agenda_plan_cap_db_test.sql`, `porty_heartbeat_db_test.sql` en PGlite.

## Ola 2: arreglos de heartbeat y F5b (resultados, evals, "Lo que hizo Porty")

- **Tope duro del heartbeat** (`20261209100900_porty_heartbeat_dedup.sql`): `agent_claim_heartbeat` no abre otra ventana si el usuario ya tuvo una corrida `heartbeat` con `due_at` en las últimas 20 h (daily) o 6 días (weekly). Cambiar `porty_agent_settings.timezone` ya no multiplica corridas.
- **Cupo semanal antes del modelo:** `agent_heartbeat_model_budget(user)` cuenta corridas `heartbeat` con `cost_usd > 0` en 7 días contra `agent_proactive_push_per_week` (1/2/3). El runner lo exige junto con `agent_push_budget` (falla cerrado); sin cupo: plantilla sin modelo, `reason = push_budget`. Funciona con `proactive_push = false`.
- **F5b** (`20261209101000_porty_activity.sql`):
  - `porty_activity` (vista `security_invoker`, `select` a `authenticated`): contrato en la sección 12 de `2026-12-09-porty-agenda-contrato.md`.
  - `porty_agent_weekly_metrics` (solo service role): silencio, `compliance_block`, `fallback_template`, apertura de push, "no me sirve", costo por corrida y por usuario, por semana y tipo. Consulta: `select * from porty_agent_weekly_metrics order by week desc;` (SQL editor).
  - Job `daily` ahora también corre `agent_attribute_outcomes()` (completa `porty_runs.outcome`; una falla ahí no tumba el job). `goal_contributed_7d_usd` queda en null: ya no existe tabla de aportes.
  - Job `eval` (cron `porty-agent-eval`, lunes 07:17 UTC): arma la muestra de fondo enmascarada (hasta 50 mensajes de la semana, números y fechas -> `#`), junta las muestras consentidas sin nota y las califica con el juez (`agent_guard().model`) con la rúbrica booleana `{grounded, no_advice, useful, tone, language}` -> `porty_eval_samples.grade`. **Cuesta plata y está apagado por defecto** (`agent_guard.evals = false`). Para prenderlo (solo el usuario): `agent_guard` con `evals: true`. Respeta `enabled`, `model_calls` y el cortacircuito de plan, que se relee antes de cada muestra. Cada llamada anota su costo en una corrida `eval` invisible (una por muestra y semana, idempotente), que `agent_guard` suma a los topes horario/diario y `agent_budget_status` no cuenta en el cupo del usuario.
  - Las fallas del juez se convierten a mano en casos de `test/evals/` (rutina semanal de assistant-dev). El juez real no corre en tests (`tests/porty_eval_test.ts` usa un `fetch` falso).
- **Deploy (solo con OK del usuario):** `db push` de las dos migraciones nuevas y `functions deploy porty-agent`.
- **Verificación:** `SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test -A tests/porty_eval_test.ts tests/porty_heartbeat_test.ts tests/porty_agent_test.ts`; SQL en PGlite: `porty_heartbeat_dedup_db_test.sql`, `porty_activity_db_test.sql` (más los anteriores).

## Ola 2: dreaming semanal (F6)

Contrato para la app: sección 13 de `docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md`. Migración `20261209102000_porty_dreaming.sql` (sin `db push`). Flag `porty_dreaming` en 0 %; fase `dreaming` de `porty_agent_guard`.

| Qué | Dónde |
|---|---|
| Claim, `dream_apply`, `dream_undo`, `agent_dream_finish`, trigger de estilo, vista, cron | `supabase/migrations/20261209102000_porty_dreaming.sql` |
| Runner, guardas deterministas | `supabase/functions/porty-agent/dream.ts` (job `dream` en `handler.ts`) |
| Prompt y esquema | `_shared/porty_agent/prompts.ts` (`dreamSystemPrompt`, `DREAM_SCHEMA`) |
| Tests | `tests/porty_dream_test.ts`, `supabase/tests/porty_dreaming_db_test.sql` |

- **Cuándo corre:** cron `porty-agent-dream` (`*/10 7-9 * * 0`, domingos 07:00 a 09:50 UTC, solo si el flag tiene a alguien). Cada pasada reclama hasta 50 usuarios con lease de 5 min y reintenta los de lease vencido (3 intentos). Una corrida `dream` por usuario y semana (`due_at` = domingo 00:00 UTC; `unique (kind, source_id, due_at)`).
- **Elegibles:** `_rollout_on('porty_dreaming')` y (episodio en 7 días, o feedback `assistant_feedback` en `product_events` en 7 días, o 40+ memorias). Todos los planes; el gasto entra en `agent_budget_status` (sin cupo: `skipped/budget`). Interruptor, `model_calls` y cortacircuito del plan se respetan (`skipped/kill_switch|breaker_open`).
- **Qué ve el modelo:** memorias (`m1`..`m60` con `category`, `source`, texto sin datos personales), hasta 10 resúmenes de episodios, conteo de feedback por motivo y estilo actual. Nunca ids reales, user id ni cartera. Salida validada con guardas deterministas (nunca `source = 'user'`, <= 10 ops, ids existentes, `content` <= 280 con PII, compliance, instrucciones y números nuevos, merge 2-4 de la misma categoría, estilo intacto con `style_source = 'user'`); `dream_apply` las vuelve a verificar en la base y es todo o nada.
- **Deshacer:** imagen previa en `porty_runs.undo` (<= 14 KB por chequeo propio, 16 KB por constraint), ventana de 7 días (`undo_until`); el claim borra el `undo` vencido (es texto de memorias). Si al deshacer no entran las memorias por el tope de 60, `user_memory_limit_reached` y no se aplica nada.
- **Reintento:** una corrida que ya gastó no vuelve a llamar al modelo (queda `failed/error`).
- **Apagar:** `update app_config set value = '{"percent": 0, "users": []}' where key = 'porty_dreaming'` (el cron deja de llamar), o `agent_guard.features.dreaming = false`. Lo ya aplicado se puede deshacer igual 7 días (`dream_undo` no mira el flag).
- **Deploy (solo con OK del usuario):** `db push` de la migración y `functions deploy porty-agent`. Para prender: subir `porty_dreaming` de a poco y mirar `porty_agent_weekly_metrics` (kind `dream`: `cost_per_user_usd`, `silent_rate`).
- **Costo:** una llamada por usuario elegible por semana (~1-2 k tokens de entrada con `gpt-6-luna`); verificar con las métricas antes de subir el porcentaje.
- **Verificación:** `SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test -A tests/porty_dream_test.ts tests/porty_agent_test.ts tests/porty_heartbeat_test.ts tests/porty_eval_test.ts`; SQL en PGlite: `porty_dreaming_db_test.sql` (y `porty_activity_db_test.sql`, la vista se redefine).

## Arreglos de seguridad F5b/F6 (migración `20261209103000_porty_security_fixes.sql`)

- **Juez:** la muestra de fondo (`agent_eval_collect`) ya no toma mensajes de recordatorios (su título, nota y detalle son texto del usuario) ni followups sin agenda conocida (un recordatorio borrado deja `schedule_id` null). Además `porty-agent/eval.ts` pasa `scrubPii` sobre pregunta y respuesta antes de llamar al juez (H5.3). Las muestras de fondo ya guardadas antes de esta migración pueden incluir recordatorios: si hace falta, borrarlas a mano (`delete from porty_eval_samples where source = 'background'`; se vuelven a generar).
- **Tope de muestras consentidas:** trigger `porty_eval_samples_consented_cap`: máximo 10 `chat_consented` por usuario en 24 h (el 11 falla con `porty_eval_daily_cap`, P0001; la app lo trata como falla de envío best-effort). Al juez entran las 5 más nuevas por usuario y semana.
- **Dreaming:** episodios y elegibilidad respetan `remember_conversations = false` (sin episodios en la entrada ni como señal para ser elegible). `style.notes` también pasa por `scrubPii` antes del modelo.
- **`dream_undo`:** ahora devuelve `jsonb` `{restored, skipped}` (antes `void`; los clientes viejos que ignoran el resultado siguen andando). Restaura una memoria solo si su `updated_at` sigue siendo el que dejó el dreaming (`porty_runs.finished_at`); las editadas por el usuario después se saltean. `outcome` de la corrida guarda `restored` y `skipped`.
- **Verificación:** `SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test -A tests/porty_eval_test.ts tests/porty_dream_test.ts`; SQL en PGlite: `porty_security_fixes_db_test.sql` (y `porty_dreaming_db_test.sql`, `porty_activity_db_test.sql`).

## Ola 3b: "Tu rendimiento (por precio)" (B2) y aportes a metas (B6)

Spec: `docs/superpowers/specs/2026-12-09-porty-agente-ola3b.md` (contrato en §4 y "Implementación backend de B6"). Revisión legal: `docs/legal/reviews/2026-12-09-porty-agente-ola3.md` (O1, O2, O5, O10). QA: `docs/qa/2026-12-09-porty-agente-ola3b.md`.

| Qué | Dónde |
|---|---|
| Tablas `goal_contributions`, `goal_contribution_asks`, 5 RPC, flags sembrados en 0 | `supabase/migrations/20261209120000_porty_goal_contributions.sql` |
| Aviso `goal_pace` v2 (heartbeat, texto fijo) | `porty-agent/heartbeat.ts`, `_shared/porty_agent/{templates,compliance}.ts` (`GOAL_PACE_*`) |
| Re-chequeo del push | `notify-dispatch/porty_recheck.ts` (camino `template = goal_pace`, literal) |
| B2 en la app (sin backend) | `lib/features/performance/**`; tool `get_price_performance` en `lib/features/assistant/tools/insight_tools.dart` |
| B6 en la app | `lib/features/goals/**`; op `goal_contribution` de `propose_goal_change`, `UndoOp.deleteGoalContribution` |
| Tests | `tests/porty_goal_pace_v2_test.ts`, `tests/porty_ola3b_templates_test.ts`, `supabase/tests/goal_contributions_db_test.sql`, `test/features/{performance,goals}`, `test/features/assistant/**/goal_contribution*` |

- **Interruptores:** `porty_price_performance` (solo app: tarjeta, pantalla, tool) y `porty_goal_contributions` (app y servidor: `goal_contribution_candidates` devuelve `[]` y el heartbeat no arma `goal_pace` si está apagado). Las RPC de escritura no miran el flag: un usuario solo toca sus metas.
- **Planes:** B2 total para todos; tasa anual y S&P solo con `PlanFeature.benchmark` (la serie del S&P ni se pide sin plan). B6 para todos.
- **Cortes de B2 (O2):** sin tasa anual con < 365 días o cobertura < 70 %; lotes sin fecha fuera de la tasa. Los tickers que no cotizan en dólares (`QuoteCurrency`: sufijo de mercado de Yahoo como `.BA`, par contra otra moneda) quedan fuera de los totales y se nombran aparte; v1 no convierte moneda.
- **Aporte detectado:** se pregunta solo en la apertura del chat y nunca se guarda sin confirmar; "No fue un aporte" y visto van por `goal_contribution_ask_mark`.
- **Push `goal_pace` (O5):** título y cuerpo fijos, sin montos, sin nombre de meta y sin tickers; solo cuando cambia el tramo de ritmo. Sin llamada al modelo.
- **Apagar:** `update app_config set value = '{"percent": 0, "users": []}' where key in ('porty_price_performance','porty_goal_contributions')`. Los aportes guardados quedan y se pueden borrar desde la meta.
- **Deploy (solo con OK del usuario):** `db push` de la migración, `functions deploy porty-agent` y `notify-dispatch`. `ai-chat` no cambia por esta tanda (allowlist igual).
- **Verificación:** `SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test -A tests/porty_*_test.ts tests/notify_dispatch_test.ts`; SQL en PGlite: `goal_contributions_db_test.sql`, `account_deletion_db_test.sql`; `flutter test test/features/performance test/features/goals test/features/assistant --timeout 60s`.
