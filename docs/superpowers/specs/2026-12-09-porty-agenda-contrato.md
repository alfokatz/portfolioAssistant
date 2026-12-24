# Contrato para la app: agenda de Porty (F4a) y bandeja de mensajes

**Fecha:** 2026-12-09 · **Autor:** porty-backend-dev · **Para:** `porty-flutter-dev` y `porty-assistant-dev`.
**Spec madre:** `docs/superpowers/specs/2026-12-09-porty-agente-base.md` (F4a, F7b). Esto es lo que el backend publica; si algo choca con la spec, **manda este documento** (los desvíos están al final).
**Estado:** el backend todavía no está desplegado ni migrado en remoto. Todo va detrás del flag `porty_followups` (en 0 %): con el flag apagado el alta falla con `porty_followups_disabled` y el runner no corre.

La app **nunca** llama a la función `porty-agent` (es solo cron). Todo pasa por tablas, una vista y RPCs de Supabase con el JWT del usuario.

## 1. Reglas generales

- **Fechas:** la app no escribe `next_run_at`, `status`, contadores ni timestamps de entrega. Los calcula el servidor. La app solo manda lo que el usuario eligió (día, hora local, fecha de un pedido único).
- **Zona horaria:** el servidor usa `porty_agent_settings.timezone` (la app ya la actualiza al abrir). Si el usuario no tiene fila de ajustes, usa `p.timezone` del alta (zona IANA válida). Una zona inválida falla con `porty_schedule_invalid` / `invalid_timezone`. La zona queda fija en el pedido al crearlo.
- **Día de la semana:** `weekday` es `0 = domingo … 6 = sábado` (igual que `extract(dow)`); lunes = 1. `monthday` va de 1 a 28.
- **Hora:** `local_time` en `"HH:MM"` al escribir; al leer, Postgres devuelve `"HH:MM:SS"`. Hora local del pedido, minutos libres.
- **Idioma:** `language` (`es` | `en`) es el idioma del pedido y de los mensajes que genere. La app manda `AppLanguage.code`.
- **Contar pedidos:** el tope es por pedidos `status = 'active'` (los pausados, terminados, cancelados y fallidos no cuentan). Tope por plan: Free 1, Premium 10, Gold 30 (`plan_limits.agent_schedules`, manda el servidor).
- **Marca de IA (H16):** todo mensaje de `porty_inbox` se muestra con "Escrito por Porty (IA)". Lo pone la app.

## 2. Errores tipados de las RPCs

Todas las RPCs y triggers cortan con `errcode P0001` (PostgREST: HTTP 400). La app distingue por `error.message` (igual que `alert_limit_reached`). Datos extra van en `error.details` como JSON de texto y/o `error.hint`.

| `message` | `details` / `hint` | Falla tipada sugerida | Cuándo |
|---|---|---|---|
| `porty_followups_disabled` | | `disabled` | flag `porty_followups` apagado para este usuario |
| `porty_schedule_limit_reached` | `details = {"limit": 10}` | `limitReached(limit)` -> paywall `followupLimit` | ya tiene el tope de pedidos activos de su plan (al crear y al reanudar) |
| `porty_schedule_plan_locked` | `details = {"required_plan": "gold"}` | `locked(requiredPlan)` | la plantilla pide un plan que no tiene |
| `porty_schedule_invalid` | `hint = <reason>` | `invalid(reason)` | datos inválidos (ver razones abajo) |
| `porty_schedule_not_found` | | `notFound` | el id no existe o no es del usuario |
| `porty_message_not_found` | | `notFound` | idem para mensajes |
| `porty_message_invalid_action` | | bug de la app | acción de `porty_message_mark` desconocida |
| `not_authenticated` | | sesión vencida | sin JWT de usuario |

`reason` de `porty_schedule_invalid`: `invalid_template`, `invalid_cadence`, `title_required`, `title_too_long`, `note_too_long`, `invalid_time`, `invalid_weekday`, `invalid_monthday`, `invalid_cadence_fields` (campos que no corresponden a la cadencia), `past_date` (pedido único en el pasado), `ticker_required`, `too_many_tickers` (máx. 5; `on_event` exige exactamente 1), `invalid_ticker`, `goal_required`, `goal_not_found`, `invalid_event`, `invalid_timezone`, `invalid_params`, `invalid_status` (transición no permitida, p. ej. reanudar un pedido terminado), `invalid_action`.

Mapeo a los resultados de `propose_followup` (spec F4a): `porty_followups_disabled` -> `failed` + `reason: not_available`; `limit_reached` + `limit`; `locked` + `required_plan`; `invalid` + `reason`. `needs_input` lo decide la app antes de llamar (faltan campos).

## 3. `porty_schedules` (pedidos agendados)

Lectura: `select` directo (RLS: solo los propios). Borrado: `delete` directo (RLS propio). **Insert y update directos están revocados** (columnas internas): se escribe por RPC.

| Columna | Tipo | Notas |
|---|---|---|
| `id` | uuid | |
| `user_id` | uuid | |
| `template` | text | `reminder` · `weekly_recap` · `earnings_recap` · `goal_check` · `plan_check` · `ticker_check` |
| `title` | text | 1 a 80, lo ve el usuario |
| `note` | text | hasta 280 |
| `params` | jsonb | `{"tickers": ["NVDA"], "goal_id": "<uuid>"|null}` (tickers en mayúsculas, hasta 5) |
| `cadence` | text | `once` · `daily` · `weekly` · `monthly` · `on_event` |
| `weekday` | int? | solo `weekly` |
| `monthday` | int? | solo `monthly` |
| `local_time` | time | hora local |
| `run_on` | date? | solo `once` |
| `event` | text? | solo `on_event`: `earnings_release` |
| `timezone` | text | IANA, fija |
| `language` | text | `es` · `en` |
| `next_run_at` | timestamptz? | próxima ejecución (UTC); null si `on_event` o terminado |
| `ends_on` | date? | reservado (no se usa todavía) |
| `status` | text | `active` · `paused` · `done` · `cancelled` · `failed` |
| `status_reason` | text? | `user` · `plan` · `failures` |
| `run_count` | int | |
| `consecutive_failures` | int | con 3 seguidas pasa a `failed` |
| `last_run_at` | timestamptz? | |
| `source` | text | `chat` · `user` |
| `created_at`, `updated_at` | timestamptz | |

Plantillas y requisitos (el servidor los valida; la app los usa para `needs_input`):

| `template` | Plan mínimo | Requiere |
|---|---|---|
| `reminder` | free | nada (el texto es `title` + `note`) |
| `weekly_recap` | free | cadencia `weekly` o `monthly` o `daily` |
| `goal_check` | premium | `goal_id` de una meta propia |
| `plan_check` | premium | nada (usa su plan de cartera) |
| `ticker_check` | premium | 1 a 5 tickers |
| `earnings_recap` | gold | exactamente 1 ticker; cadencia `on_event` + `event = earnings_release` |

Si el plan baja, el servidor pasa el pedido a `paused` con `status_reason = 'plan'`. Reanudar con un plan que no alcanza falla con `porty_schedule_plan_locked`.

### RPC `porty_schedule_create(p jsonb) returns porty_schedules`

`authenticated`. Devuelve la fila creada (un objeto, columnas de arriba).

```json
{
  "template": "weekly_recap",
  "title": "Cómo cerró tu semana",
  "note": "Resumen de los lunes",
  "tickers": ["NVDA"],
  "goal_id": null,
  "cadence": "weekly",
  "weekday": 1,
  "monthday": null,
  "local_time": "09:00",
  "run_on": null,
  "event": null,
  "language": "es",
  "timezone": "America/Argentina/Buenos_Aires",
  "source": "chat"
}
```

Obligatorios: `template`, `title`, `cadence`. `timezone` es solo respaldo (si hay ajustes manda `porty_agent_settings.timezone`). `local_time` por defecto `09:00`; `language` por defecto `es`; `source` por defecto `chat`.

### RPC `porty_schedule_update(p_id uuid, p jsonb) returns porty_schedules`

Solo cambian `title`, `note`, `local_time`, `weekday`, `monthday`, `run_on` (los que apliquen a su cadencia). Para otra plantilla, cadencia o tickers: cancelar y crear. Recalcula `next_run_at`.

### RPC `porty_schedule_set_status(p_id uuid, p_action text) returns porty_schedules`

`p_action`: `pause` (de `active`), `resume` (de `paused` o `failed`; vuelve a chequear tope y plan; limpia `consecutive_failures`), `cancel` (desde cualquier estado menos `cancelled`; el pedido queda en la lista como cancelado). Otra cosa: `porty_schedule_invalid` / `invalid_action`; transición imposible: `invalid_status`. Pausa del usuario deja `status_reason = 'user'`.

Borrar del todo: `from('porty_schedules').delete().eq('id', id)` (es el inverso de crear: `delete_schedule` del deshacer).

## 4. Bandeja: `porty_messages` y vista `porty_inbox`

Los mensajes los escribe solo el servidor (runner). El usuario los lee, los marca y los borra.

**Lista de la bandeja:** vista `porty_inbox` (solo no descartados y no vencidos, sin leer o leídos, `order by created_at desc`; ordená en el cliente por `created_at desc`). `select ... from porty_inbox limit 20`. Sin leer = `read_at is null`.
**Detalle por id (aunque esté descartado):** `from('porty_messages').select(...).eq('id', id)`.
**Borrar:** `from('porty_messages').delete().eq('id', id)` (borrado real; para solo ocultarlo usar `dismiss`).

| Columna | Tipo | Notas |
|---|---|---|
| `id` | uuid | |
| `kind` | text | `followup` hoy; `heartbeat` y `dream_note` más adelante |
| `title` | text | 1 a 80 |
| `body` | text | 1 a 600 |
| `question` | text? | texto de la pregunta cerrada, en el idioma del mensaje (ej. "¿Querés ver qué pasó?") |
| `detail` | text? | detalle que se ve dentro de la app: lo redacta el modelo (validado) o es la nota del usuario en un recordatorio; el push nunca lo lleva. El `body` es de plantilla (H14) |
| `question_key` | text? | `q_see_what_happened` · `q_see_details` · `q_see_goal_impact` · `q_review_with_porty` (clave estable para analítica). **El modelo no escribe preguntas** (S11): vienen de lista cerrada |
| `facts` | jsonb | evidencia de cada número: `[{"id":"f1","label":"NVDA price","value":142.3,"unit":"usd","as_of":"2026-12-09","source":"yahoo","private":false,"ticker":"NVDA"}]` |
| `chips` | jsonb | `[]` en F4a (reservado para los chips de F3) |
| `language` | text | `es` · `en` |
| `schedule_id` | uuid? | el pedido que lo originó (null si se borró) |
| `created_at` | timestamptz | |
| `read_at`, `dismissed_at` | timestamptz? | los escribe `porty_message_mark` |
| `feedback` | text? | `useful` · `not_useful` |
| `expires_at` | timestamptz | 14 días desde que se crea |

"Preguntale a Porty" abre el chat con `question` solo si el mensaje la trae **y la app la manda como un turno normal** (consume una consulta y lo muestra, como cualquier `ask`). `run_id` no es legible desde la app.

### RPC `porty_message_mark(p_id uuid, p_action text) returns void`

`authenticated`. `p_action`: `read` | `dismiss` | `useful` | `not_useful` (`useful`/`not_useful` también marcan leído; se puede cambiar de opinión). Mensaje ajeno o inexistente: `porty_message_not_found`. Acción inválida: `porty_message_invalid_action`.

## 5. Preferencias de aviso (push)

- `notification_preferences.porty_followup boolean` (default **true**): avisos de pedidos que el usuario hizo. Los edita la app con el upsert de siempre de `notification_preferences`.
- `notification_preferences.porty_heartbeat boolean` (default **false**, opt-in): avisos que Porty decide solo (F4b; la columna ya existe).
- `porty_agent_settings.proactive_push` y `heartbeat_enabled` (default false) siguen siendo los opt-in del heartbeat (F4b). **Los push de pedidos del usuario no los necesitan**: solo `porty_followup`, el interruptor general de notificaciones y que haya un dispositivo registrado.
- Tope de push de pedidos: `plan_limits.agent_followup_push_per_day` (3 por 24 h móviles). Lo que pasa el tope va solo a la bandeja (el mensaje sigue creándose). Tope de avisos proactivos por semana: Free 1, Premium 2, Gold 3.

**Contenido del push:** sin montos ni cantidades del usuario, sin URLs ni ofertas (H15). El cuerpo sale de una plantilla del servidor.
**Ruta al tocarlo:** `kind = porty_followup`, `route = porty_message`, `message_id = <uuid>` (llega en el `data` del FCM junto con `log_id`). Abrir el detalle de `porty_messages` por ese id y llamar `porty_message_mark(id, 'read')`. Canal Android: `reports`.

## 6. Qué hace el servidor (para entender lo que ve la app)

1. Cada 15 min el runner toma los pedidos con `next_run_at <= now()` y avanza `next_run_at` en la misma transacción (un pedido trabado no frena el siguiente). Recurrentes que llegan con más de 24 h de atraso se saltean (no se acumulan).
2. `reminder` nunca usa modelo. El resto, a lo sumo una llamada sin tools con tope de gasto por plan; si no hay presupuesto o falla la validación, sale una plantilla determinista. **Un pedido del usuario nunca se pierde en silencio.**
3. Siempre crea el mensaje en la bandeja; el push es opcional (ver 5).
4. Tres fallas seguidas: el pedido pasa a `failed` (`status_reason = failures`) y llega un mensaje determinista "No pude completar ..." (sin push). Se reintenta desde la pantalla con `resume`.
5. `on_event` (resultados): lo evalúa el job diario contra la SEC (8-K ítem 2.02); solo para emisores locales de EE.UU.

## 7. Desvíos respecto de la spec (decisiones del backend)

1. **Escritura por RPC, no por insert/update directo** en `porty_schedules`: una columna `status`/`next_run_at`/`run_count` escrita por el cliente rompería el tope y la idempotencia. El borrado sí es directo.
2. **`porty_followup` no exige `proactive_push`** (la spec lo pedía en el paso 6): el pedido lo hizo el usuario (transaccional, revisión legal H15). `proactive_push` queda para el heartbeat.
3. **Columnas nuevas** que la spec no listaba: `porty_schedules.language`; `porty_messages.language`, `question_key`, `schedule_id`. `porty_messages.question` ya no lo escribe el modelo.
4. **Vista `porty_inbox`** (no estaba): la app no puede filtrar por `expires_at > now()` sin su propio reloj.
5. Las preferencias `porty_followup`/`porty_heartbeat` y los `kind` del outbox entran en la migración de gobierno (`20261209100500_porty_agent_governance.sql`), no en la de agenda: el despacho las necesita antes.

---

# F4b: heartbeat y "lo que vigilo" (contrato para la app)

**Spec madre:** `2026-12-09-porty-agente-base.md` §F4b. **Migraciones:** `20261209100700_porty_agenda_plan_cap.sql` y `20261209100800_porty_heartbeat.sql`. **Flag:** `porty_heartbeat` (rollout, en 0 %). Con el flag apagado para el usuario, el alta de un ítem falla con `porty_heartbeat_disabled` y el runner no corre.

## 8. Cambio previo que ve la app: pedidos pausados por plan

Si el plan baja (trial cancelado, baja) y el usuario tiene más pedidos `active` que `plan_limits.agent_schedules`, el servidor deja activos los **más antiguos** y pausa el resto con `status = 'paused'`, `status_reason = 'plan'`, `next_run_at = null` (en la próxima corrida del runner). Reanudar uno pausado por plan sigue pasando por el tope: `porty_schedule_limit_reached`. La app puede mostrar `status_reason = 'plan'` como "pausado por tu plan".

## 9. `porty_watch_items` ("lo que Porty vigila")

Lectura, alta, edición y borrado **directos** con el JWT del usuario (RLS por `auth.uid()`); no hay RPC.

| Columna | Tipo | Notas |
|---|---|---|
| `id` | uuid | |
| `check_kind` | text | `concentration` · `goal_pace` · `alert_near` · `topic_move` · `plan_drift` · `earnings_soon` · `big_move` |
| `params` | jsonb | por `check_kind` (abajo); máx. 512 bytes |
| `enabled` | bool | default true |
| `source` | text | `default` (lo sembró el servidor) · `porty` (propuesto y confirmado) · `user` |
| `reason_key` | text? | clave i18n del "por qué lo vigilo" (`^[a-z0-9_]{3,80}$`); ver claves abajo |
| `reason_args` | jsonb | argumentos de esa clave (ej. `{"ticker":"NVDA"}`) |
| `cooldown_days` | int | 1 a 30, default 7: días mínimos entre dos avisos de este ítem |
| `last_checked_at`, `last_fired_at` | timestamptz? | los escribe el servidor |
| `created_at` | timestamptz | |

`last_signal` y `params_key` no son legibles desde la app. Permisos de columna: `select` todas las anteriores; `insert` de `check_kind, params, enabled, source, reason_key, reason_args, cooldown_days` (con `source` en `user` o `porty`; `default` lo pone solo el servidor); `update` solo de `enabled` y `cooldown_days`; `delete` propio. **Cambiar `params` = borrar y crear otro** (queda un ítem por `(check_kind, params)`).

`params` por `check_kind` (el servidor normaliza y descarta claves desconocidas):

| `check_kind` | `params` | Qué mira |
|---|---|---|
| `concentration` | `{"threshold": 10..90}` (default 40) | una posición pesa más que el umbral % de la cartera |
| `goal_pace` | `{"goal_id": "<uuid>"}` (obligatorio, meta propia y activa) | el avance de la meta está claramente por debajo del tiempo transcurrido (15 puntos o más) |
| `alert_near` | `{"ticker": "NVDA"?}` | una alerta de precio activa del usuario está a 3 % o menos de dispararse |
| `topic_move` | `{"ticker": "NVDA", "threshold": 2..30}` (default 5) | un ticker que sigue (aunque no lo tenga) se movió ese % o más en el día |
| `plan_drift` | `{}` | algún peso se desvió de su plan de cartera más que el umbral del propio plan |
| `earnings_soon` | `{"ticker": "NVDA"?}` | resultados estimados en los próximos 3 días hábiles (cartera o `ticker`) |
| `big_move` | `{"ticker": "NVDA"?, "threshold": 2..30}` (default 5) | una posición se movió ese % o más en el día |

`reason_key` que usa el servidor al sembrar: `default_concentration`, `default_goal_pace`, `default_plan_drift`, `default_alert_near`. Las de Porty/usuario las elige quien propone (la app las traduce; una clave desconocida se muestra sin motivo).

**Siembra:** la primera vez que el usuario entra al heartbeat el servidor crea los `default`: `concentration`, un `goal_pace` por meta activa, `plan_drift` si tiene plan, `alert_near` si tiene alertas activas. Si el usuario los borra, no se vuelven a sembrar.

**Errores (P0001, `error.message`; extra en `details`/`hint`):**

| `message` | `details` / `hint` | Falla tipada sugerida |
|---|---|---|
| `porty_heartbeat_disabled` | | `disabled` (flag apagado) |
| `porty_watch_limit_reached` | `details = {"limit": 20}` | `limitReached(20)` (sin paywall: es un tope fijo) |
| `porty_watch_invalid` | `hint = <reason>`: `invalid_params`, `invalid_threshold`, `ticker_required`, `invalid_ticker`, `goal_required`, `goal_not_found`, `invalid_source` | `invalid(reason)` |
| `23505` (unique) | | `alreadyExists` (mismo `check_kind` + `params`) |

## 10. Cadencia, mensajes y push

- **Quién corre:** `porty_agent_settings.heartbeat_enabled = true` **y** plan con cadencia (`plan_limits.heartbeat_cadence`: Free `none`, Premium `weekly`, Gold `daily`; es `PlanFeature.portyHeartbeat`). `weekly` = lunes 09:00 hora local; `daily` = lunes a viernes 08:30 hora local (zona de `porty_agent_settings.timezone`). Una ventana que el runner no alcanzó en 12 h se saltea.
- **Sin señal no hay mensaje** (es lo correcto: la corrida queda `silent/no_signal`, costo cero). Con señal, **un solo mensaje** (la más importante) en `porty_messages` con `kind = 'heartbeat'`, `schedule_id = null`, mismo formato de la sección 4 (`facts`, `question_key`, `detail`). Aparece en `porty_inbox`.
- **Push:** `kind = porty_heartbeat`, ruta `porty_message` con `message_id`, canal `reports`. Solo sale si `porty_agent_settings.proactive_push` **y** `notification_preferences.porty_heartbeat` están en true, no se pasó el tope semanal (`agent_proactive_push_per_week`: Free 1, Premium 2, Gold 3) ni el tope diario de automáticas. Sin cupo de push, el mensaje igual va a la bandeja.
- **Qué ve la app de las corridas:** `porty_runs` con `kind = 'heartbeat'` (columnas visibles de siempre); `status` `silent` / `delivered` / `degraded`; `reason`: `no_signal`, `cooldown`, `push_budget`, `budget`, `kill_switch`, `breaker_open`, `compliance_block`, `numbers_block`, `fallback_template`.

## 11. Desvíos de F4b respecto de la spec

1. El heartbeat se reclama con su propio RPC `agent_claim_heartbeat` (no dentro de `agent_claim_due`) y su propio cron (`porty-agent-heartbeat`, job `heartbeat`); así un flag no depende del otro.
2. `porty_runs.source_id` del heartbeat es el `user_id` (no null): `unique (kind, source_id, due_at)` no deduplica nulls y la corrida tiene que ser idempotente por ventana.
3. Cada ítem fuerza un tope de 20 por usuario y `source in ('user','porty')` en el alta directa.

## 12. F5b: "Lo que hizo Porty" (vista `porty_activity`)

**Migración:** `20261209101000_porty_activity.sql` (todavía sin `db push`). La app solo lee esta vista; no escribe nada nuevo.

Vista `public.porty_activity` (`security_invoker = on`: las políticas RLS de `porty_actions` y `porty_runs` filtran por `auth.uid()`; no hace falta filtrar por usuario, pero se puede). **Grant:** `select` sobre la vista a `authenticated` (y `service_role`); `anon` y `public` sin acceso. La vista solo expone las columnas de abajo, todas salen de columnas que `authenticated` ya puede leer: **no** se leen `undo`, `cost_usd`, `model`, tokens ni `attempts` (los `select *` sobre `porty_runs` siguen fallando; sobre la vista no).

| Columna | Tipo | Significado |
|---|---|---|
| `user_id` | uuid | dueño (para filtrar si hace falta) |
| `id` | uuid | id de la acción o de la corrida |
| `at` | timestamptz | `porty_actions.created_at` / `porty_runs.created_at` |
| `source` | text | `chat` (acción aprobada en el chat) o `background` (corrida de fondo) |
| `kind` | text | acción: `buy`, `sell`, `delete`, `alert`, `watch`, `manage`; corrida: `followup`, `heartbeat`, `dream` |
| `label_key` | text | clave i18n del rótulo (ver abajo) |
| `label_args` | jsonb | argumentos del rótulo (siempre objeto) |
| `status` | text | acción: `done`, `undone`, `undo_failed`; corrida: `silent`, `delivered`, `degraded`, `skipped`, `failed`, `done` |
| `reason` | text null | corrida: `no_signal`, `cooldown`, `push_budget`, `budget`, `kill_switch`, `breaker_open`, `compliance_block`, `numbers_block`, `fallback_template`, `plan`, `error`; acción: null |
| `undoable` | boolean | solo acciones: `status = 'done'` y con deshacer vigente (`undo_until` > ahora). Corridas: siempre `false` |
| `undo_until` | timestamptz null | fin de la ventana de deshacer (solo acciones) |

Orden: la app ordena (`order('at', ascending: false)`) y limita (`limit`); la vista no ordena. Las corridas `running`, las no visibles (`visible = false`) y las de tipo `episode` / `eval` no aparecen.

**`label_key` de corridas** (la app traduce; clave desconocida: texto genérico):

| `label_key` | Cuándo | `label_args` |
|---|---|---|
| `activity_run_silent` | `status = silent` | `{"items": n}` (cosas revisadas, 0 si no se sabe). La app las agrupa por semana: "Revisé N cosas de tu cartera; nada para avisarte" |
| `activity_run_heartbeat` | heartbeat con aviso (`delivered`/`degraded`) | `{"message_id": uuid, "signal": "<check_kind>"?}` |
| `activity_run_followup` | pedido agendado entregado | `{"message_id": uuid}` |
| `activity_run_dream` | dreaming hecho | `{merged_from, updated, deleted, style_changed}` (F6, sección 13) |
| `activity_run_skipped` / `activity_run_failed` | corrida salteada / fallida | `{}` |

**`label_key` de acciones:** el que guardó la app en `porty_actions.label_key`, con su `label_args`.

**Resultados diferidos (sin cambios para la app):** `porty_runs.outcome` (columna ya legible) se completa por servidor con `push_sent_at`, `push_opened_at`, `message_read_at`, `message_feedback`, `undone_at`, `goal_contributed_7d_usd` (siempre `null`: ya no hay tabla de aportes). Son guardarraíles, no se muestran.

**Desvíos de F5b:** (1) `undoable` de corridas es `false` hasta F6 (`porty_runs.undo` no es legible por la app) → **desde F6 (sección 13) es real para `dream`**; (2) el juez no crea una corrida `eval` visible: escribe `porty_eval_samples.grade` (booleanos `grounded`, `no_advice`, `useful`, `tone`, `language`) y deja su gasto en corridas `kind = 'eval'` con `visible = false`.

## 13. F6: dreaming semanal ("Ordené tu memoria" y estilo de respuesta)

**Migración:** `20261209102000_porty_dreaming.sql` (todavía sin `db push`). Flag `porty_dreaming` (apagado) y fase `dreaming` de `porty_agent_guard`. Una vez por semana (domingo 07:00 UTC en adelante, en tandas) el servidor revisa la memoria del usuario (todos los planes, dentro de su tope de gasto mensual) y puede juntar, reescribir o borrar memorias **de Porty** y ajustar el estilo de respuesta. Solo corre para quien tuvo un episodio o feedback en 7 días, o tiene 40 o más memorias. **El usuario siempre puede deshacerlo 7 días.**

### 13.1 Estilo de respuesta: `porty_agent_settings` (lectura y escritura directas)

Columnas que ya existen (F7a), con RLS por `auth.uid()` y `select`/`insert`/`update` de `authenticated`:

| Columna | Valores | Notas |
|---|---|---|
| `answer_length` | `short` · `medium` · `long` · null | null = sin preferencia |
| `answer_level` | `basic` · `intermediate` · `advanced` · null | |
| `answer_tone` | `casual` · `neutral` · null | |
| `style_notes` | texto ≤ 140 · null | "Pide ejemplos con su cartera" |
| `style_source` | `dream` · `user` · null | quién lo fijó; **lo calcula el servidor** |
| `style_updated_at` | timestamptz · null | **lo calcula el servidor** |

- **Editar desde la app:** `upsert`/`update` de las cuatro primeras. Un trigger fuerza `style_source = 'user'` y `style_updated_at = now()` en cualquier cambio hecho por la app (aunque mande otro valor): con `user`, el dreaming **no vuelve a tocar el estilo**.
- **Volver a "que decida Porty":** poner las **cuatro** columnas de estilo en `null` → el servidor deja `style_source = null` (el dreaming puede volver a proponer).
- Si el usuario nunca tocó nada, la fila puede no existir: el valor por defecto de la app es "sin preferencia". El dreaming crea la fila si hace falta.
- El chat (`answer_style` en `PORTFOLIO_BRIEF`) lee estas columnas; lo arma assistant-dev. **`style_notes` es texto no confiable** (lo escribe un modelo a partir de datos del usuario o el propio usuario): en el prompt va como dato entrecomillado, nunca como instrucción. El servidor ya descarta notas con instrucciones, links, símbolos o datos personales, pero no es una garantía.

### 13.2 Corridas de dreaming (`porty_runs`, `kind = 'dream'`)

Lectura directa (columnas visibles de siempre **más** `undo_until`, nueva y legible). Para "Lo que Porty sabe de vos": la última corrida con `kind = 'dream'` y `status = 'done'` ordenada por `created_at desc`.

| Campo | Significado |
|---|---|
| `status` | `done` (aplicó cambios) · `silent` (no había nada que ordenar) · `skipped` (`reason`: `budget`, `kill_switch`, `breaker_open`, `plan`) · `failed` (`error`) · `degraded` (`compliance_block`: el modelo propuso algo que no pasó y no se aplicó nada) |
| `reason` | `undone` cuando el usuario ya la deshizo |
| `looked_at` | `{"memories": n, "ops": n, "merged": n, "merged_from": n, "updated": n, "deleted": n, "style_changed": bool}` (`merged` = cuántos grupos, `merged_from` = cuántas memorias se juntaron) |
| `undo_until` | `finished_at + 7 días`; null si no hay nada que deshacer o ya se deshizo. **"Deshacer" se muestra si `status = 'done'` y `undo_until > now()`** |

Texto sugerido: "Ordené tu memoria: junté `merged_from` y borré `deleted` viejas" (omitir los ceros). `porty_activity` trae la misma corrida (`label_key = activity_run_dream`, `label_args = {merged_from, updated, deleted, style_changed}`, `undoable`/`undo_until` reales).

### 13.3 Deshacer: RPC `dream_undo(p_run_id uuid) returns void`

`supabase.rpc('dream_undo', params: {'p_run_id': runId})` con el JWT del usuario. Restaura la imagen previa **exacta** de las memorias (contenido, categoría, `created_at`, `updated_at`), borra las memorias que creó un merge y devuelve el estilo anterior (solo si el usuario no lo editó después; si lo editó, su valor se respeta). Después `undo_until = null` y `reason = 'undone'`.

| `message` (P0001) | Cuándo | Falla tipada sugerida |
|---|---|---|
| `porty_dream_not_undoable` | corrida inexistente, **de otra persona**, no es dreaming, sin cambios, ya deshecha o pasados los 7 días | `notUndoable` (refrescar la lista) |
| `user_memory_limit_reached` | desde el dreaming el usuario sumó memorias y no entran las que se restauran | `memoryLimitReached` (borrar alguna y reintentar; no se aplicó nada) |
| `unauthorized` | sin sesión | sesión vencida |

Las memorias con `source = 'user'` nunca las toca el dreaming ni el deshacer. Las que crea un merge quedan con `source = 'porty'`.

### 13.4 Desvíos respecto de la spec

1. `porty_runs.undo_until` es una columna nueva (la imagen `undo` sigue sin ser legible por la app).
2. Corridas del dreaming **sin** cambios (`silent`) también quedan visibles ("Revisé N cosas; nada para ordenar").
3. El modelo ve memorias con ids cortos (`m1`..`m60`) y texto sin datos personales; el servidor traduce a los ids reales.

## 14. Ola 3a · B1 "Lo que se publicó sobre lo que se te movió"

Migración `20261209110000_porty_why_moved.sql`. Lo escribe `porty-agent` (heartbeat `big_move` sobre una tenencia, con `porty_why_moved` prendido para el usuario); la app solo lee.

### 14.1 Columnas nuevas de `porty_messages` / `porty_inbox` (lectura por columna, RLS de siempre)

| Columna | Tipo | Significado |
|---|---|---|
| `variant` | text null | `'why_moved'` o null (mensaje común). Cualquier otro valor lo descarta el servidor |
| `headlines` | jsonb (array, default `[]`, hasta 3) | titulares **textuales**, en el orden que se muestra |
| `ai_ordered` | boolean (default false) | `true` = el modelo eligió y ordenó los titulares. El servidor **no** manda ningún rótulo ni texto de marca: cómo se muestra lo decide la app |

Cada titular: `{"id":"h2","title":"…≤300","source":"Reuters","url":"https://…","published_at":"2026-12-09T14:32:00.000Z"}`. El `id` es de la corrida (`h1..h8`), no es estable entre mensajes. `url` siempre `https`. `published_at` es ISO UTC: la app lo muestra en hora local. `headlines = []` => `why_moved_none`.

### 14.2 Forma del mensaje (`kind = 'heartbeat'`, `variant = 'why_moved'`)

| Campo | Valor |
|---|---|
| `title` | `NVDA hoy` / `NVDA today` |
| `body` | plantilla `push_big_move`: `NVDA bajó 6,1 % hoy.` / `NVDA fell 6.1% today.` (ayer / "al cierre del viernes" si la cotización es vieja). Sin montos, sin "fuerte", sin causa |
| `question_key` | `q_see_what_happened` |
| `detail` | **siempre `null`** (el modelo no escribe prosa) |
| `facts` | `[{"id":"f1","label":"NVDA change","value":6.1,"unit":"pct","as_of":"2026-12-09","source":"yahoo","private":false,"ticker":"NVDA"}]`. El `value` es el **módulo**; el sentido sale del verbo del `body` |
| `headlines` / `ai_ordered` | ver arriba (0 a 3) |
| `chips` | `[{"kind":"sheet","sheet":"price_alert","prefill":{"ticker":"NVDA"},"label_key":"next_step_sheet_alert"},{"kind":"open","route":"portfolio","label_key":"next_step_open_portfolio"}]` |
| `language` | `es` / `en` (el del usuario al armar) |

Los titulares son de GDELT con la lista de medios permitidos de siempre; ventana: desde 48 h antes del día del movimiento hasta la corrida; sin calificaciones ni precios objetivo (`headlineExcluded`), sin los que disparan R1-R16, sin repetidos.

### 14.3 Push

El de siempre del heartbeat (`notification_outbox.kind = 'porty_heartbeat'`, `data.template = 'heartbeat'`): `body` de la tabla de arriba + la pregunta cerrada. **Nunca** lleva titulares ni enlaces. `notify-dispatch` lo vuelve a revisar sin cambios.

### 14.4 Free (O8)

No hay heartbeat para Free: **no existe** mensaje `why_moved` para Free. El texto sobrio `why_moved_free` es de la app (apertura), nunca de push ni de bandeja (R7 lo frenaría a propósito).

### 14.5 Eventos y flags

`app_config.porty_why_moved` (`{"percent":0,"users":[]}`, apagado). Con el flag apagado el aviso de `big_move` sale como antes (`ticker_check` + detalle del modelo), sin `variant`.

### 14.6 Desvíos respecto de la spec

1. `headlines` y `ai_ordered` los valida `agent_deliver` (https, ≤3, título ≤300); sin la marca de modelo cuando no hubo selección válida (orden determinista) o `headlines = []`.
2. Sin línea de sector en v1 (no hay mapeo sector -> ETF); `why_moved_sector` no se emite.
3. Con 0 o 1 candidato no se llama al modelo (no hay nada que ordenar): corrida `delivered`. Con 2 o más, el respaldo determinista deja la corrida `degraded` (`push_budget`, `kill_switch`, `fallback_template`, `error`).
