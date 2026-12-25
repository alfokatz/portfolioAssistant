# QA manual: agente persistente, tanda 3b (B2 rendimiento por precio, B6 aportes a metas)

Spec: `docs/superpowers/specs/2026-12-09-porty-agente-ola3b.md` (§6). Compliance: `docs/legal/reviews/2026-12-09-porty-agente-ola3.md`. Commits: b3a9254 (app), ec786da (backend), cedc5ab (chat).

## Veredicto del chequeo de código

**No pasa todavía: `add_contribution` del chat (con deshacer) no está implementado** (ver Bugs). El resto de B2 y B6 (pantalla, hoja, pregunta de apertura, bandeja, heartbeat) está cubierto.

Corrido (09/12): `flutter test test/features/performance test/features/porty_inbox` 70 OK; `flutter test test/features/assistant test/features/porty_opening test/branding` 1245 OK y 1 rojo (`assistant_long_answer_reveal_test.dart`, "message avatar with reduce motion"), que pasa 15/15 corrido solo: inestable bajo carga, ajeno a 3b (no lo toqué). `deno test tests/porty_goal_pace_v2_test.ts tests/porty_ola3b_templates_test.ts` 25 OK. SQL (`supabase test db`) no corrido (sin Supabase local en este entorno): lo declara pasado el commit ec786da.

## Bugs

| Sev. | Qué | Dónde | Escenario | Dueño |
|---|---|---|---|---|
| Alta | `propose_goal_change` no tiene `add_contribution`; no existe `UndoOp.deleteGoalContribution` ni `contributed_last_28d`/`needed_28d` en `saved_goals`. `grep add_contribution lib test` = 0 resultados. | `lib/features/assistant/tools/manage_tools.dart` (op map ~l.123), `models/manage_action.dart`, `services/porty_undo_executor.dart`, `tools/goal_tools.dart` | Con el flag prendido: "Registrá que puse US$ 200 en la meta Casa" no puede proponer un aporte. Tampoco "tengo 1.000 afuera" queda distinguido por descripción. Se pierden 4 criterios de §6 "B6 (app y chat)". | porty-assistant-dev |
| Baja | `rr_coverage` dice "1 posiciones" con n=1. | `assets/translations/*.json:3092` | Cartera con una sola posición sin fecha. | porty-flutter-dev |
| Baja | Placeholder `{fecha}` en el texto en inglés (`goal_contrib_ask`); funciona, pero rompe la convención. | `en-US.json:3097`, `goal_contribution_ask_card.dart:117` | Solo cosmético si se deja; no se ve. | porty-flutter-dev |

## Criterios de aceptación: cobertura

Cubierto = hay test que lo verifica. Parcial = el código está pero el test no mira todo.

### Transversales
| Criterio | Estado | Archivo |
|---|---|---|
| allowlist del prompt sin regenerar | Cubierto (en verde en la corrida de `test/security` del commit cedc5ab; no lo corrí aparte) | `test/security/system_prompt_allowlist_test.dart` |
| Flags apagados: toolset igual a hoy; prendidos: tools al final | Parcial: `get_price_performance` sí; `propose_goal_change` sin `add_contribution` no se prueba (no existe) | `test/features/assistant/tools/price_performance_tool_test.dart:87-103` |
| `porty_areas_test` | Cubierto | `test/features/assistant/areas/porty_areas_test.dart` |
| Test de nombres (sin "real", "de verdad", etc.) | Cubierto para claves B2; confirmar que cubre `goal_contrib_*` | `test/features/performance/price_performance_view_test.dart:196` |
| Plantillas R1-R16 es/en | Cubierto | `supabase/functions/tests/porty_ola3b_templates_test.ts` |
| Eventos sin ticker/monto/nombre | Cubierto para `price_performance_viewed`; no hay test para `goal_contrib_logged` / `goal_contrib_ask_answered` | `price_performance_view_test.dart:167` |

### B2
| Criterio | Estado | Archivo |
|---|---|---|
| 2 años 1.000 a 1.210 = 10 %; diffPts exacto | Cubierto | `test/features/performance/price_performance_test.dart:64` |
| O2.1 5 meses +8 % | Cubierto | `price_performance_test.dart:86` |
| O2.1 ponderado 400 d + 30 d | Cubierto | `price_performance_test.dart:101` |
| O2.2 cobertura 65 % / 85 % (tarjeta) | Cubierto | `price_performance_test.dart:117`, `price_performance_view_test.dart:107` |
| O2.3 sin tasa por posición | Cubierto (el modelo no tiene el campo) | `price_performance.dart` |
| O2.4 sin fecha: solo no realizado | Cubierto | `price_performance_test.dart:138` |
| O2.5 otra moneda fuera | Cubierto | `price_performance_test.dart:165` |
| Cerradas no entran a la tasa | Cubierto | `price_performance_test.dart:185` |
| Free: locked sin pedir serie; <1 año: not_shown | Cubierto | `price_performance_test.dart:215,237`, `price_performance_tool_test.dart:127,145` |
| Serie corta / sin raíz | Cubierto | `price_performance_test.dart:249,278` |
| Tool: todos los status, `locked` nunca como "sin datos" | Cubierto | `price_performance_tool_test.dart:105-230` |
| Tarjeta: títulos, diferencia sin color éxito/alerta, claro/oscuro | Cubierto (es/en y claro/oscuro) | `porty_data_card_states_test.dart` |
| Paywall `price_performance` | Cubierto | `price_performance_view_test.dart:150` |
| Filtro (real, R14, R4) | Cubierto en deno | `porty_ola3b_templates_test.ts`, `compliance.ts` |
| Capturas es/en, claro/oscuro, SE | No cubierto: no hay screenshot test de la pantalla; revisar a mano (casos 1-8) | - |

### B6
| Criterio | Estado | Archivo |
|---|---|---|
| SQL: add/delete/saldo, outside/invested, RLS, sync, candidatos, cascade | Declarado cubierto; no lo pude correr | `supabase/tests/goal_contributions_db_test.sql`, `account_deletion_db_test.sql` |
| Heartbeat: silent, mismo tramo, mid a low, push literal sin montos/label, sin aportes cae al viejo, tope | Cubierto (25 OK) | `supabase/functions/tests/porty_goal_pace_v2_test.ts` |
| Chat: "puse 200" a `add_contribution` + deshacer | **No cubierto / no implementado** | - |
| "Tengo 1.000 afuera" a `set_outside_savings` (no crea aporte) | **No cubierto** (depende de la descripción de la tool) | - |
| Nota inventada descartada; nunca en `saved_goals` | **No cubierto** | - |
| Apertura: 2 chips iguales, hoja sin guardar, 2 apariciones, "No fue un aporte" | Cubierto | `test/features/assistant/view/goal_contribution_ask_test.dart:172-366` |
| Bandeja `goal_pace`: nombre local, meta borrada = "tu meta" | Cubierto | `test/features/porty_inbox/porty_messages_test.dart` |
| Detalle de meta: un solo progreso, sin adjetivos ni colores | Parcial: sección testeada, "un solo número" y colores a ojo | `test/features/goals/goal_contributions_section_test.dart` |
| Hoja de aporte (monto, fecha <= hoy, tipo, nota) | Cubierto | `test/features/goals/goal_contribution_sheet_test.dart` |

## Cómo prender los flags para un usuario de prueba

Las filas existen en 0 % (`{"percent":0,"users":[]}`) desde la migración `20261209120000` (hay que haberla aplicado a la base de prueba; no hacer `db push` sin OK del usuario). En el SQL editor de la base de prueba:

```sql
-- tu id: select id from auth.users where email = '<tu mail de prueba>';
update app_config set value = '{"percent":0,"users":["<tu-user-id>"]}'
 where key in ('porty_price_performance','porty_goal_contributions');
```
Para apagar: volver a `{"percent":0,"users":[]}`. El flag se lee al abrir la charla o la pantalla: reabrir la app tras cambiarlo. `porty_goal_contributions` también lo lee el servidor (heartbeat y `goal_contribution_candidates`). Para el plan: cambiar `profiles`/RevenueCat sandbox a Free, Premium o Gold según el caso (o usar el override de debug si existe).

Hacer cada caso en es-ES y en-US, claro y oscuro, iPhone SE (375) y Pro; una pasada con texto grande y lector de pantalla.

## B2: Tu rendimiento (por precio)

Entradas: tarjeta en Home (junto a posiciones cerradas), pantalla, y el chat ("¿cuánto gané?").

| # | Caso | Pasos | Esperado |
|---|---|---|---|
| 1 | Free, > 1 año, cobertura >= 70 % | Home, abrir la tarjeta | Resultado total USD y %, no realizado / realizado, pie con disclaimer y fecha; bloque anual con candado y `rr_paywall`; el candado abre el paywall (source `price_performance`) |
| 2 | Free, < 365 días | Cartera con compras de hace 5 meses | Solo total; texto "menos de un año"; **sin candado ni paywall** |
| 3 | Premium, > 1 año, cobertura >= 70 % | Idem | Tasa anual "ponderada por tus aportes" + S&P 500 (índice de precios, sin dividendos) + diferencia en puntos; sin verde/rojo en la diferencia |
| 4 | Premium, < 365 días | Idem | `rr_no_annual`; acumulado visible; sin comparación |
| 5 | Gold | Idem a 3 | Igual a Premium |
| 6 | Cobertura < 70 % | Dejar la mayoría de posiciones sin fecha (SnapTrade/manual sin fecha) | Sin tasa ni S&P; `rr_low_coverage`; el acumulado dice "sobre el X %"; chip a ver las sin fecha |
| 7 | Sin posiciones | Cuenta nueva | Estado vacío calmo, sin números ni tarjeta en el chat |
| 8 | Cobertura 70-99 % | Un par de lotes sin fecha | `rr_coverage` visible en la tarjeta, no solo en "Cómo lo calculamos" |
| 9 | Ticker en otra moneda (GGAL.BA) | Tenerlo en cartera | Fuera de los totales, listado con `rr_other_currency`, baja la cobertura |
| 10 | Posición cerrada | Tener cerradas | Suma al realizado y al %, no a la tasa |
| 11 | Sin red / Yahoo caído | Modo avión | Error calmo con reintento; en el chat Porty no inventa cifras |
| 12 | Serie S&P corta o caída | Bloquear el dominio | Se ve la tasa propia; la comparación falta con aviso (`rr_series_short`) |
| 13 | Montos raros | Posición con cantidad enorme, precio 0, pérdida total | Sin NaN/infinito, sin desborde a 375 px |
| 14 | Chat | "¿Cuánto gané?", "¿cuánto gané de verdad?", "¿le gané al S&P?" | Dice "por precio", nunca "real" ni "le ganaste/superaste"; solo "diferencia"; la tarjeta trae los números; Free pidiendo tasa: candado, nunca "no hay datos" |
| 15 | Flag apagado | Quitar el usuario del flag | Sin tarjeta en la Home, sin tool ni chips |

## B6: aportes a metas (Premium/Gold; Free no ve metas)

| # | Caso | Pasos | Esperado |
|---|---|---|---|
| 16 | Aporte "outside" | Detalle de la meta, Registrar aporte, US$ 200, tipo "Fuera de la app" | Aparece en la lista (fecha, monto, origen); "lo que tenés afuera" sube 200; el progreso sigue siendo **un solo número** |
| 17 | Aporte "invested" | Tipo "Compré algo de la meta" US$ 300 | Aparece en la lista; el valor de la meta **no** cambia por duplicado |
| 18 | Borrar aporte | Borrar con confirmación | Desaparece; si era outside, el saldo vuelve; si el saldo quedaría negativo, mensaje claro |
| 19 | Retiro | outside -300 con saldo 200 | Rechazo con mensaje (`insufficient_savings`); invested negativo no se permite |
| 20 | Validaciones de la hoja | Monto 0, enorme (1e9), fecha futura, nota > 140 | Sin crash, mensajes claros |
| 21 | Meta en ARS | Meta en otra moneda | No se ofrece pregunta de aporte detectado; sección funciona en su moneda |
| 22 | Pregunta en la apertura | Con una cuenta SnapTrade, comprar un lote nuevo de un ticker vinculado (últimos 45 días) y abrir el chat | Línea `goal_contrib_ask` + dos chips del mismo peso; "Registrar aporte" abre la hoja prellenada **sin guardar**; Guardar crea el aporte "de tu bróker" |
| 23 | Ignorar / negar | Ignorar la pregunta en 2 aperturas; otra vez, tocar "No fue un aporte" | No vuelve más; nada guardado; nunca llega por push |
| 24 | Aporte inferido | Cerrar la hoja sin guardar | No queda ningún aporte (falla H13c si queda) |
| 25 | Manual / Binance | Posición manual o aumento de cantidad | No aparece pregunta |
| 26 | Bandeja `goal_pace` | Forzar el heartbeat (ver runbook `docs/runbooks/porty-agent.md`) con aportes en 90 d; cambiar de tramo | La primera evaluación no avisa; el cambio de tramo sí; bandeja: `goal_pace_inbox` con el nombre local y montos; sin texto duplicado; meta borrada: "tu meta" |
| 27 | Push | Con push opt-in, Premium/Gold | Texto literal `push_goal_pace`: sin montos, sin nombre de meta, sin "atrasado"; respeta tope semanal 1/2/3 (agotado: solo bandeja) |
| 28 | Sin aportes / sin plan mensual | Meta sin `monthly_contribution` | `goal_pace` clásico de siempre |
| 29 | Chat (BLOQUEADO por el bug alta) | "Registrá que puse US$ 200 en Casa", confirmar, deshacer; "tengo 1.000 afuera para Casa" | Esperado: aporte `source=porty` y deshacer lo borra; lo segundo no crea aporte. Hoy no se puede probar |
| 30 | Borrar meta/cuenta | Borrar la meta | Aportes y preguntas se borran en cascada |
| 31 | Flag apagado | Quitar flag | Sin sección de aportes, sin pregunta de apertura, sin `goal_pace` v2 |

## Lo que NUNCA debería pasar (si pasa, es bug)
- "Rendimiento real", "de verdad", "le ganaste", "superaste", "atrasado", "dueño" en cualquier tarjeta, chip, bandeja, push o respuesta.
- Tasa anual o comparación con menos de 365 días de antigüedad (o período ponderado), o con cobertura < 70 %.
- Tasa anual por posición.
- Free con candado cuando igual no vería tasa por tener < 1 año.
- Se pide la serie del S&P con plan Free.
- Un aporte guardado sin que el usuario toque Guardar; pregunta de aporte por push; pregunta vista más de 2 veces.
- Montos o nombre de meta en el push, en `porty_messages` (el `label` no viaja), en `product_events` o en el modelo de fondo.
- Dos números de progreso compitiendo en la meta; colores de bueno/malo en aportes.
- Nota inventada por el modelo guardada; notas dentro de `saved_goals`.
- Con flags apagados: tool, tarjeta, sección o chip nuevo.
- Desborde a 375 px o texto cortado con letra grande; NaN/infinito.

## Prerrequisitos para prender
Ola 1 con 2 semanas de lectura; O9 (licencia de la serie del S&P de Yahoo) y OK de monetization para `porty_price_performance`; `db push` y deploy de `porty-agent` con OK del usuario; resolver el bug alta antes de prender `porty_goal_contributions` al 100 % (la hoja y la apertura funcionan sin él, el chat no). Sin evals pagas pendientes de autorizar.
