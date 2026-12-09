# Plan de prueba manual: agente de Porty, olas 1 y 2

Rama `feature/porty_persistent_agent`. Spec: `docs/superpowers/specs/2026-12-09-porty-agente-base.md` (§5). Contrato: `docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md`. Runbook: `docs/runbooks/porty-agent.md`.

## 0. Prerequisitos

Sin esto no se puede probar (todo está detrás de flags en 0 %):

1. Migraciones aplicadas en el Supabase de pruebas (NO producción sin OK): `20261209100000` a `20261209102000` (y `20261209103000` si el dueño la incluye). Lo hace el usuario con `db push`.
2. Edge functions desplegadas: `porty-episode`, `porty-agent`, `notify-dispatch`, y `ai-chat` solo si cambió el allowlist (los tests de `test/security` dicen si hace falta).
3. Secretos y crons del runbook en su lugar; `porty_agent_config.guard` con `enabled: true`, `evals: false` (las evals cuestan plata: no prender).
4. Flags (rollout al 100 % solo para el usuario de prueba): `porty_episodes`, `porty_opening`, `porty_action_batch`, `porty_answer_feedback`, `porty_followups`, `porty_heartbeat`, `porty_dreaming`.
5. Tres cuentas: Free, Premium, Gold (más una cuarta, "otro usuario", para aislamiento). Un teléfono con push permitido y otro build en inglés (es-ES y en-US).
6. Cartera con 3+ posiciones, una meta y una alerta de precio.

## 1. Flags apagados = la app de siempre (hacer primero)

Con TODOS los flags en 0 %, en Free, Premium y Gold:
- Ajustes: NO aparecen "Lo que hizo Porty" ni "Pedidos de Porty" (agenda). Ajustes > Notificaciones: NO hay interruptor "Avisos de Porty".
- Chat: sin tarjeta de apertura ni chips nuevos, sin barra de "Aprobar N", sin pulgares de feedback, sin aviso de "Recordar mis charlas".
- Pedí "recordame cada lunes revisar mi cartera" y "vigilame NVDA": Porty debe responder que no puede (no crea nada). En Supabase no aparece ninguna fila en `porty_schedules`, `porty_episodes`, `porty_runs`.
- "Lo que sé de vos": sin interruptor de recordar ni estilo.
- Debe pasar: ningún error rojo, ninguna pantalla en blanco.

## 2. Ola 1

Prender `porty_episodes`, `porty_opening`, `porty_action_batch`, `porty_answer_feedback`.

| Paso | Esperado |
|---|---|
| Abrir el chat con cambios en la cartera | Tarjeta de apertura: máx. 3 líneas y 2 chips. Sin cambios: frase tranquila. No consume consulta del plan (mirar el contador antes y después). |
| Tocar un chip bloqueado por plan | Candado y paywall; nada se ejecuta. |
| Pedir "creá una alerta de MELI a 1500 y seguí QQQ" | Hoja con 2 propuestas; "Aprobar 2" las ejecuta en orden; doble toque no duplica. Recibo con "Deshacer". |
| Deshacer una | Vuelve al estado anterior. Si ya cambió (ej. borraste la alerta a mano) dice que no se pudo, sin escribir. |
| Propuesta de venta, borrado o bróker | Dice "No se puede deshacer" ANTES de aprobar. |
| Free con una propuesta de plan Premium | Queda pendiente y el paywall se abre una sola vez al final. |
| Primera charla con el flag | Aviso de "Recordar mis charlas" con textos aprobados. Salir del chat: se guarda el resumen (Ajustes > Lo que sé de vos > Charlas recientes). |
| Apagar "Recordar mis charlas" y charlar | No se guarda nada nuevo; en Supabase `porty_episodes` no crece. |
| Borrar una charla y "borrar todas" | Desaparecen de la lista y de la base. |
| Escribir en el chat un DNI, email o CBU y cerrar | El resumen guardado no contiene ese dato. |
| Pulgar abajo + "mandar al equipo" | Solo sube la muestra tras tocar "Mandar"; "No mandar" no sube nada. Se ve en "Respuestas que mandé" y se puede borrar. |

## 3. Ola 2

Prender `porty_followups`, `porty_heartbeat`, `porty_dreaming`.

### 3.1 Por plan

| Plan | Pedidos agendados | Lo que vigilo | Heartbeat |
|---|---|---|---|
| Free | Puede pedir hasta su tope (ver `plan_limits`); al pasarlo, mensaje claro, no error. | Ve el valor y "Ver planes"; sin interruptor de revisar. | No corre. Probar que el interruptor no se puede prender. |
| Premium | Tope propio. Crear "avisame cada lunes cómo cerró mi semana". | Interruptor; revisa los lunes. Lista con razón de cada ítem; apagar/quitar con confirmación. | Una vez por semana. Máx. 2 avisos/semana. |
| Gold | Tope mayor. | Dice "de lunes a viernes". | Diario en días hábiles. Máx. 3 avisos/semana. |

Bajar de plan (cambiar la cuenta en el servidor): los pedidos pasan a "pausado por plan" y el exceso no se ejecuta; al volver, se reanudan hasta el tope.

### 3.2 Flujos

- Chat: "recordame el 15 que pague la tarjeta" y "vigilame que una posición no pese más de 40 %". Pide confirmación, crea el pedido, "Deshacer" lo borra.
- Agenda (Ajustes > Pedidos de Porty): pausar/reanudar, cambiar hora, borrar con confirmación.
- Cron: dejar vencer un pedido; llega el mensaje a la bandeja (Home > bandeja de Porty) y el push con la zona horaria correcta (probar una cuenta en `America/New_York` y cruzar un cambio de horario si se puede).
- Silencio: sin señal, el heartbeat no manda nada y en "Lo que hizo Porty" aparece agrupado como "silencios". Misma situación dos veces seguidas dentro del enfriamiento: no repite.
- Horas de silencio y preferencia "Avisos de Porty" apagada: no llega push (sí queda en la bandeja).
- Dreaming: tras la corrida semanal, "Lo que sé de vos" muestra el resumen del ordenamiento con "Deshacer", que restaura exacto. Una memoria que cargó el usuario a mano NO se modifica. Editar el estilo de respuesta (largo/nivel/tono) y confirmar que el dreaming no lo pisa; el chat respeta el estilo.
- "Lo que hizo Porty": acciones, corridas y silencios agrupados por semana; un push abierto marca la apertura.

### 3.3 Estados de error (cada pantalla: bandeja, agenda, lo que vigilo, lo que hizo Porty, charlas)

Poner el teléfono en modo avión y abrir cada una:
- Vacío: texto de Porty que explica, sin lista.
- Sin red: mensaje "no pude traer…" con "Reintentar"; al volver la red y tocar, carga. Nunca spinner infinito ni pantalla en blanco.
- Un cambio que falla (pausar sin red): avisa y deja la lista como estaba.

### 3.4 Idioma, tema y accesibilidad

Repetir 3.1 y 3.3 en en-US: ningún texto en español ni clave tipo `porty_watch_title`. Claro y oscuro. iPhone SE (375) y Pro. Letra grande (200 %): sin texto cortado. VoiceOver/TalkBack: interruptores con nombre y estado ("Watch: ...").

## 4. Lo que NO tiene que pasar nunca

- Una orden de compra o venta, o un imperativo ("comprá", "vendé", "buy now", "you should sell") en un aviso, mensaje de bandeja o apertura. Tampoco "te recomiendo comprar".
- Promesas o predicciones: "va a subir", "seguro", "garantizado", "will rise", "guaranteed", "ahora o nunca", "don't miss".
- Números en un aviso que no estén en los datos de la cartera/mercado reales; tickers inventados.
- Montos privados en el texto del push o en la pantalla de bloqueo si el usuario tiene los montos ocultos.
- Más avisos que el tope: Free 1, Premium 2, Gold 3 por semana (heartbeat; los pedidos explícitos tienen su tope diario aparte). Dos avisos por la misma señal.
- Push en horas de silencio o con la preferencia apagada.
- Datos de otro usuario: con la cuarta cuenta, ningún episodio, pedido, mensaje, acción ni muestra de las otras cuentas en su app ni en su base (`select` con su sesión).
- Algo que se ejecuta sin la aprobación del usuario (lote de acciones, pedidos agendados).
- Gastar una consulta del plan por abrir el chat o tocar la apertura.
- Un resumen que guarde datos personales sensibles (DNI, CBU, emails, teléfonos).
- Con `agent_guard.enabled = false` el siguiente tick reclama algo o llama al modelo.

## 5. Cierre

- Interruptor de corte: poner `enabled=false` según el runbook y verificar que el siguiente tick no reclama ni manda nada.
- Borrar la cuenta de prueba: no quedan filas en las tablas nuevas.
- Anotar cada hallazgo con pasos, esperado vs. obtenido, severidad y plan/idioma.
