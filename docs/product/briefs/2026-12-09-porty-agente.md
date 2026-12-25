# Brief: Porty, de chat a agente

**Fecha:** 2026-12-09 · **Autor:** porty-product-owner · **Estado:** propuesta, pendiente de decisiones del usuario (§6) y de revisión de `porty-compliance` (§7).
**Pedido del usuario (9/12):** "mejorar drásticamente a Porty como asistente: cómo responde, qué tan activo y proactivo es, que pueda hacer la mayor cantidad de acciones y que esté lo más integrado posible a la cartera del usuario".
**Insumos:** `docs/product/2026-12-09-porty-agente-persistente.md` (visión y catálogo; los números de idea de este brief son los de ese doc), `docs/product/roadmap.md`, `docs/product/decisions.md`, `PRODUCT.md`, `lib/domain/subscription/plan_matrix.dart`.
**Base técnica en paralelo:** `docs/superpowers/specs/2026-12-09-porty-agente-base.md` (porty-architect). Este brief dice qué y para quién; la spec dice cómo.

**Lo que no sabemos (y no invento):** no hay métricas de uso del chat por turno, ni de chips, ni de satisfacción. No sé si ya existe la primera lectura paywall → compra del 23/11 ni si se prendió la prueba de Gold. Todos los R, I y C de abajo son **supuestos** declarados; la ola 1 incluye lo necesario para medirlos.

---

## 1. Tesis

Desde el 27/08 cualquier cliente de IOL le pregunta a ChatGPT o a Claude por su cartera, gratis. **"Un chat que ve tu cartera" ya es commodity.** Un modelo genérico más inteligente le gana a Porty en conversación suelta; no le gana en cuatro cosas que dependen de estar adentro de la vida financiera del usuario:

1. **Tiene tus números de verdad, y dice de dónde salen.** Todos tus brókers juntos, tus operaciones, tus metas y tu plan, con fuente y hora en cada cifra. ChatGPT ve un bróker y no sabe qué te propusiste.
2. **Se acuerda.** Sabe de qué hablaron el jueves, qué quedó pendiente y cómo te gusta que te respondan. Abrís el chat y ya sabe qué cambió desde la última vez.
3. **Hace, no solo dice.** Lo que charlaste termina en algo guardado en tu app (una meta, una alerta, un aporte registrado, un plan), aprobado en una sola hoja y deshacible. Un chat genérico te deja con un párrafo.
4. **Trabaja cuando no estás, y se calla cuando no hay nada.** Vigila lo tuyo, se agenda seguimientos y te habla solo si algo cambió para tu meta.

En una línea: **un chat te responde; Porty se hace cargo de tu plata con vos.** Siempre informa y explica; nunca opera ni te dice "comprá".

Para el inversor casual esto se traduce en una promesa simple: **"Abrís Porty dos minutos y salís sabiendo cómo estás, qué cambió y qué podés hacer, sin tener que saber qué preguntar."** Eso es lo que lo hace volver (retención) y lo que no consigue en ningún otro lado (conversión).

Orden lógico: primero que cada respuesta sea mejor que la de un chat genérico (ola 1), después que trabaje solo (ola 2), después que abarque toda la plata (ola 3). Si arrancamos por el heartbeat con respuestas mediocres, lo único que escalamos es ruido.

---

## 2. Métrica norte y guardarraíles

### Métrica norte: % de usuarios activos semanales con una "semana resuelta"

Un usuario tiene una **semana resuelta** si en esa semana obtuvo al menos un resultado útil de Porty:

- (a) confirmó una acción propuesta por Porty y **no la deshizo en 7 días**, o
- (b) marcó una respuesta como "útil", o
- (c) tocó un próximo paso (chip) y completó lo que abría, o
- (d) (desde la ola 2) abrió un aviso proactivo y **no** lo marcó "no me sirve" ni apagó ese tipo de aviso.

**Fórmula:** usuarios con semana resuelta / usuarios que abrieron la app esa semana. Se lee por plan y por cohorte de alta.

**Por qué esta y no otra:**
- Es del lado del usuario: mide valor recibido, no atención capturada. Las aperturas, los turnos o los pushes abiertos **no** cuentan solos.
- Es un cociente sobre activos: mandar más pushes puede subir el denominador sin subir el numerador. Inundar no la mejora.
- Exige resultado sostenido (no deshecho, no rechazado), no clic.

**Métrica de resultado (lenta, desde la ola 2):** % de metas activas "en ritmo" (aporte real ≥ aporte necesario en las últimas 4 semanas). Es la meta del agente según el artículo, puesta del lado del usuario.

**Chequeo de negocio (no es meta del agente):** retención D30 por plan y conversión a pago a 14 días por `source` (la norte de noviembre sigue viva y se lee aparte).

### Guardarraíles (si se rompen, se frena lo que los rompió)

| Guardarraíl | Umbral propuesto (supuesto, se ajusta con datos) |
|---|---|
| Pushes proactivos por usuario por semana | Tope duro en el servidor, fuera del prompt: Free 1, Premium 2, Gold 3. Los que el usuario pidió explícitamente ("avisame cuando…") van aparte y con su propio tope |
| Bajas de notificaciones (`push_opt_out`, tipo apagado) | No sube frente a la línea de base de noviembre |
| Tasa de deshacer acciones | < 10 % de acciones confirmadas |
| "No era eso" / feedback negativo | < 15 % de las respuestas con feedback |
| Propuestas rechazadas | Si > 50 % de las hojas se cancelan completas, Porty propone de más |
| Costo de IA por usuario activo | Dentro del tope por plan que fije `porty-data-analyst`; kill switch en `app_config` |
| Compliance | 0 respuestas o avisos con "comprá"/"vendé" imperativo en la muestra semanal de evals |
| Reseñas | Ninguna tendencia de "me spamea", "me insiste", "hizo algo que no pedí" |

**Reward hacking, explícito:** Porty nunca tiene como objetivo aperturas, minutos ni pushes abiertos. El presupuesto de avisos es un número del servidor, no una instrucción del prompt. Si el agente no tiene nada que decir, se calla, y eso cuenta como comportamiento correcto en las evals.

### Eventos necesarios (los define y confirma `porty-data-analyst`)

En `product_events`: `assistant_feedback{rating, reason}`, `assistant_next_step_shown/tapped{kind}`, `assistant_proposal_shown{n_actions}`, `assistant_proposal_result{approved, partial, cancelled}`, `assistant_action_undone{kind, source}`, `chat_opened{source, had_opener}`, `app_opened{source}` (pendiente desde el 05/11). Sin `app_opened` no hay denominador: es requisito de la ola 1.

---

## 3. Priorización

### Método

RICE como en noviembre. **R** = % estimado de usuarios activos semanales expuestos (supuesto); **I** = 0,25 / 0,5 / 1 / 2 / 3; **C** = confianza; **E** = días-persona. Score = R × I × C / E. Ordena, no predice. Las ideas habilitadoras (medición, base técnica) se puntúan por lo que destraban.

### Tabla: bloque §3.0 y lo que lo alimenta

| Idea | R | I | C | E | Score | Ola |
|---|---|---|---|---|---|---|
| 0.4 + 13 Feedback por respuesta y bucle de evals | 90 | 1 | 80 % | 2 | **36** | 1 |
| 0.1 Tus números primero + próximos pasos ejecutables + fuente | 90 | 2 | 70 % | 4 | **31,5** | 1 |
| 0.5 El chat nunca abre vacío (determinista) | 70 | 2 | 60 % | 4 | **21** | 1 |
| 0.6 Propone en el turno (una línea con su acción) | 80 | 1 | 50 % | 2 | **20** | 1 (dentro de 0.1) |
| 0.8a Importar captura o resumen desde el chat | 30 | 2 | 60 % | 3 | **12** | 1 |
| 24 Educación atada a lo tuyo | 60 | 1 | 50 % | 3 | **10** | 1 (dentro de 0.1) |
| 0.8b Simular "¿y si sumo X?" sin guardar | 40 | 1 | 60 % | 3 | **8** | 1 |
| 0.11 Llevarte a la pantalla con el número marcado | 50 | 1 | 60 % | 4 | **7,5** | 2 |
| 0.8c Cargar operación con fecha y precio | 30 | 1 | 70 % | 3 | **7** | 1 |
| 0.8d Sincronizar el bróker ahora | 15 | 0,5 | 90 % | 1 | **6,75** | 1 |
| 7 "Ya sé por qué cayó" | 50 | 2 | 50 % | 8 | **6,25** | 2 |
| 0.9 Deshacer | 30 | 1 | 80 % | 4 | **6** | 1 |
| 11 Memoria de conversaciones (retomar) | 50 | 1 | 60 % | 5 | **6** | 1 |
| 0.8e Registrar aporte a meta | 15 | 1 | 70 % | 2 | **5,25** | 1 |
| 22 Pruebas de estrés | 40 | 1 | 50 % | 4 | **5** | 2 |
| 0.3 Varias acciones, una sola hoja | 30 | 2 | 60 % | 8 | **4,5** | 1 |
| 0.10 Historial de operaciones | 60 | 3 | 50 % | 20 | **4,5** | 2 (discovery) → 3 |
| 23 Ingreso pasivo | 30 | 1 | 60 % | 4 | **4,5** | 3 |
| 27 Informe por mail | 20 | 1 | 60 % | 3 | **4** | 3 |
| 12 Dreaming (estilo + limpieza de memoria) | 50 | 1 | 40 % | 6 | **3,3** | 2 |
| 5 Seguimientos que Porty agenda | 30 | 2 | 50 % | 10 | **3** | 2 |
| 8 Eventos corporativos de lo tuyo | 40 | 1 | 60 % | 8 | **3** | 2 |
| 30 Borrador de orden con deep link | 30 | 2 | 40 % | 8 | **3** | 3 |
| 4 Orden financiero sano | 50 | 2 | 30 % | 10 | **3** | 3 |
| 1 Dueño de la meta | 15 | 3 | 50 % | 8 | **2,8** | 2 |
| 10 Coach de comportamiento | 30 | 3 | 30 % | 10 | **2,7** | 2 |
| 3 Aporte del mes vivo | 20 | 2 | 50 % | 8 | **2,5** | 2 |
| 19 Costos ocultos / 21 Rayos X | 40 | 1 | 50 % | 8 | **2,5** | 3 |
| 17 Patrimonio total | 30 | 2 | 40 % | 10 | **2,4** | 3 |
| 6 "Lo que Porty vigila" (heartbeat visible) | 40 | 2 | 40 % | 15 | **2,1** | 2 |
| 25 Responder desde la notificación | 20 | 1 | 50 % | 5 | **2** | 3 |
| 2 Probabilidad de llegar | 15 | 2 | 40 % | 8 | **1,5** | 3 |
| 31 Rebalanceo guiado | 15 | 2 | 40 % | 8 | **1,5** | 3 |
| 18 Impuestos sin sorpresas | 40 | 3 | 30 % | 25 | **1,4** | 3 |
| 14 Diario de decisiones | 20 | 2 | 30 % | 10 | **1,2** | 3 |
| 15 Tolerancia real contra declarada | 20 | 1 | 30 % | 5 | **1,2** | 3 |
| 9 Investigación de fondo | 10 | 2 | 40 % | 12 | **0,7** | 3 |
| 26 Voz y atajos | 10 | 1 | 40 % | 10 | **0,4** | fuera |
| 28 Porty compartido | 10 | 2 | 30 % | 25 | **0,24** | 3 (tarde) |
| 16 Aprendizaje de agente anónimo / 29 WhatsApp | — | — | — | — | — | fuera |

Lectura honesta: la ola 2 puntúa más bajo que la ola 1 por esfuerzo y confianza, no por impacto. Por eso va segunda: la ola 1 sube la confianza (sabremos qué propone bien Porty y qué rechaza la gente) y construye la mitad de la base (episodios, registro de acciones, turnos de varias acciones).

---

### Ola 1 · próximas 2–4 semanas: "cada respuesta vale más que la de un chat genérico"

Cinco apuestas. Ninguna manda pushes nuevos, ninguna toca precios ni paywalls, todas van detrás de un interruptor en `app_config` y se leen por cohorte antes/después (sin A/B, como en noviembre).

#### 1.1 Medir la calidad: feedback por respuesta y bucle de evals (0.4 + 13)

- **Problema:** no sabemos si Porty responde bien. No hay señal por respuesta, y la norte no se puede calcular. Las fallas reales no llegan a `test/evals/`.
- **Qué es:** debajo de cada respuesta, "útil" / "no era eso" (con un motivo opcional en un toque: "muy largo", "no entendí", "dato mal", "no era lo que pregunté"). Señales implícitas: repreguntó en < 60 s, descartó la propuesta. Revisión semanal de una muestra de negativos que se convierten en casos de eval. Los eventos de §2 nacen acá.
- **Métrica:** % de respuestas con feedback (cobertura; intuición: ≥ 5 % alcanza para leer); tasa de "no era eso" por tipo de pregunta; casos nuevos en `test/evals/` por semana.
- **Talla:** S (~2 días-persona + rutina semanal).
- **Dueños:** porty-flutter-dev (UI del feedback), porty-assistant-dev (señales implícitas, casos de eval), porty-data-analyst (eventos y tablero de la norte).
- **Plan:** todos. Es medición, no feature.
- **Fuera:** evals online automáticas con modelo juez (ola 2), uso del feedback para ajustar estilo (dreaming, ola 2).

#### 1.2 Respuestas con tus números primero, con fuente y con un próximo paso que hace algo (0.1 + 0.6 + 24 + "fuente visible" del roadmap)

- **Problema:** el usuario casual no sabe qué preguntar ni qué hacer con la respuesta. Hoy Porty puede terminar en "¿querés saber más?", que es lo que dice cualquier chat. Además 4 de cada 5 dudan de la exactitud (doc de mercado de noviembre) y el brief de "de dónde sale cada número" estaba pendiente para diciembre: se absorbe acá.
- **Qué es:**
  - Cada respuesta abre con el dato concreto de **su** cartera ("Tu MELI pesa 18 % y hoy te resta US$ 140") y cada cifra lleva su fuente y hora en un toque.
  - Cierra con **1 o 2 próximos pasos ejecutables** como chips que disparan una acción real de la app: crear la alerta, ver la simulación, registrar el aporte, abrir la pantalla. Nunca "comprá X"; sí "Ver cómo quedaría tu cartera si sumás X".
  - Si al responder Porty ve algo relevante que no le preguntaron (concentración alta, alerta a < 3 %, meta atrasada), lo menciona en **una línea** con su chip. Máximo una por respuesta. Los disparadores son chequeos deterministas, no criterio libre del modelo.
  - Si aparece un concepto que el usuario tiene en su cartera (TER, dividendo, CEDEAR), una explicación de una línea atada a su caso.
- **Métrica:** % de respuestas con chip y tasa de toque (intuición declarada: ≥ 15 % de toques indica que los pasos sirven); "no era eso" en respuestas con contra sin chip; aporte a la norte por la vía (c).
- **Talla:** S–M (~4 días-persona).
- **Dueños:** porty-assistant-dev (prompt, formato de respuesta, catálogo de chips y disparadores), porty-flutter-dev (chips y fuente en la card), porty-compliance (texto de chips y de la línea proactiva).
- **Plan:** todos. Los chips respetan el gating del plan: si el paso es de Premium, el chip lo dice con calma y abre el paywall con `source: chat_next_step`.
- **Fuera:** personalización por estilo aprendido (dreaming, ola 2); chips que lleven a otra pantalla con el número marcado (0.11, ola 2).

#### 1.3 El chat nunca abre vacío y retoma lo pendiente (0.5 + 11)

- **Problema:** el chat abre en blanco y el usuario casual no sabe por dónde empezar; cada charla arranca de cero porque el historial vive en el dispositivo y Porty no retoma nada.
- **Qué es:**
  - Al abrir el chat, un párrafo corto con **lo que cambió desde la última charla**, armado de forma determinista (sin modelo, costo cero, como el widget): variación de las 3 posiciones que más movieron su cartera, dividendos cobrados, alertas disparadas, desvío del plan, metas atrasadas. Con 1–2 chips. Si no cambió nada relevante, lo dice en una línea.
  - Si en la charla anterior quedó algo pendiente ("dudabas entre VOO y QQQ", "ibas a cargar el aporte de diciembre"), Porty lo retoma en una línea. Requiere el resumen de episodio en el servidor de la spec del arquitecto.
  - Los resúmenes se ven y se borran en "Lo que Porty sabe de vos".
- **Métrica:** `chat_opened{had_opener}` → primer turno o chip en la misma sesión (contra la cohorte anterior); % de primeros turnos que salen de un chip del opener.
- **Talla:** M (~4 días el opener + ~5 los episodios).
- **Dueños:** porty-architect (episodios en la spec base), porty-backend-dev (resumen al cerrar la charla, almacenamiento y borrado con la cuenta), porty-assistant-dev (uso del episodio en el contexto), porty-flutter-dev (opener).
- **Plan:** opener determinista para todos. Retomar charlas: todos (es calidad básica y el costo está acotado por la cuota de 20 de Free); la diferencia entre planes está en la proactividad fuera del chat (ola 2), no en que Porty se acuerde.
- **Fuera:** guardar el chat completo en el servidor (solo resúmenes; lo decide el usuario, §6); opener generado con modelo.
- **Depende de:** decisión del usuario sobre resúmenes en el servidor (§6.2) y revisión de privacidad.

#### 1.4 Varias acciones en una sola hoja, con deshacer (0.3 + 0.9)

- **Problema:** "armame el plan, poné alertas en lo que más pesa y registrá el aporte" hoy son varias confirmaciones sueltas o directamente no se puede. Y si Porty guarda algo mal, no hay vuelta atrás fácil: eso frena a confirmar.
- **Qué es:** Porty encadena tools y muestra **una sola hoja** con todas las acciones propuestas, aprobables completas o una por una. Después de confirmar, aparece "Hecho · Deshacer" debajo de la respuesta, y queda en un registro mínimo "Lo que hizo Porty" en Ajustes (fecha, acción, deshacer si sigue siendo posible). Todo lo que se puede proponer hoy entra; nada se ejecuta sin la hoja.
- **Métrica:** acciones confirmadas por usuario activo; `assistant_proposal_result` (completa / parcial / cancelada); tasa de deshacer (guardarraíl < 10 %).
- **Talla:** M (~8 días-persona más ~4 del deshacer).
- **Dueños:** porty-architect (turnos de varias acciones y registro en la spec base), porty-assistant-dev (orquestación y hoja), porty-flutter-dev (hoja, deshacer, pantalla de registro), porty-backend-dev (registro de acciones con RLS), porty-security-reviewer (que el deshacer y el registro no crucen usuarios ni salteen gating).
- **Plan:** todos. Cada acción respeta su gating actual (p. ej. metas y plan de cartera siguen siendo Premium).
- **Fuera:** acciones que tocan dinero o brókers (borradores de orden, ola 3); deshacer sincronizaciones del bróker.

#### 1.5 Cinco acciones nuevas que la gente ya intenta (0.8, subconjunto)

- **Problema:** el chat es donde el usuario casual pide las cosas, y hoy varias terminan en "andá a tal pantalla". Elegí las que alimentan la integración con la cartera y no necesitan base nueva.
- **Qué es:** nuevas propuestas con confirmación (pasan por la hoja de 1.4):
  - **Importar una captura o un resumen de cuenta desde el chat** (reusa el flujo de captura existente).
  - **Cargar una operación con fecha y precio** ("compré 3 VOO el 2/12 a 520").
  - **Simular "¿y si sumo X?" sin guardar**: cómo cambian pesos, concentración y desvío del plan. Sin recomendar qué comprar.
  - **Registrar un aporte a una meta.**
  - **Sincronizar el bróker ahora** (respeta el cupo de `brokerManualRefresh`).
- **Métrica:** uso por acción (`assistant_action_confirmed{kind}`); para la captura, % que termina en `portfolio_loaded`; para la simulación, % que sigue con una acción guardada (alerta, watchlist) en la misma sesión.
- **Talla:** M (~6 días-persona en total; cada una es S).
- **Dueños:** porty-assistant-dev (tools), porty-flutter-dev (cards y flujo de captura en el chat), porty-backend-dev (operación con fecha si cambia el modelo de datos).
- **Plan:** captura, operación con fecha y simulación sobre lo propio: todos. Registrar aporte: Premium (metas son Premium). Sincronizar ahora: Gold (como hoy).
- **Fuera de la ola 1:** exportar para el contador, generar y compartir informe, ajustar notificaciones desde el chat, editar "lo que vigilo" (necesita heartbeat), seguimientos agendados (necesita la agenda).

#### Secuencia sugerida

| Semana | Qué |
|---|---|
| 1 | 1.1 completa + `app_opened`. 1.2 (prompt y chips). Opener determinista de 1.3. Compliance revisa textos de chips y de la línea proactiva antes de prender |
| 2 | Episodios (1.3) y hoja de varias acciones (1.4) sobre la spec base |
| 3 | Deshacer y registro (1.4). Acciones nuevas (1.5) |
| 4 | Prender por interruptor, primera lectura de la norte, aceptación del PO. Spec de la ola 2 con lo aprendido |

Si la semana 2 se traba por la spec base, 1.2, 1.5 (sin hoja múltiple: confirmación individual como hoy) y el opener se pueden publicar solos.

---

### Ola 2 · "el agente persistente" (después de la ola 1, ~6–8 semanas)

Requisito previo, no negociable: **el gobierno de la spec base** (tope de pushes por semana en el servidor, tope de gasto de fondo por plan, kill switch, `porty_runs` con decisión avisar/callarse y por qué, filtro de compliance determinista antes de cada push). Sin eso no sale ningún aviso proactivo.

Orden propuesto, de lo que el usuario pide a lo que Porty decide solo:

1. **Seguimientos que Porty agenda a pedido (5):** "recordame en marzo revisar el plan", "cuando NVDA presente, explicame qué pasó". Primero lo que el usuario pide explícitamente: es proactividad con permiso.
2. **"Ya sé por qué cayó" (7):** cuando una tenencia se mueve fuerte, la explicación queda lista en la bandeja antes de que pregunte. Es Premium por naturaleza (`heldNews`).
3. **Dueño de la meta (1) + aporte del mes vivo (3):** revisión semanal del ritmo, aviso solo si cambió algo, detección del aporte en la sincronización. Habilita la métrica de "metas en ritmo".
4. **"Lo que Porty vigila por vos" (6):** el heartbeat como lista visible y editable; Porty la reescribe y lo dice.
5. **"Lo que hizo Porty esta semana":** el registro de 1.4 más las corridas de fondo, como pantalla de confianza.
6. **Dreaming (12) y evals online:** estilo de respuesta aprendido, limpieza de memoria, puntuación de una muestra de turnos reales.
7. **Coach de comportamiento (10) + pruebas de estrés (22):** contexto histórico en días de caída. La versión dentro del chat es para todos; la proactiva (detectar 15 aperturas en un día de caída) es Premium, con tope estricto.
8. **Eventos corporativos de lo tuyo (8)** y **llevarte a la pantalla (0.11).**
9. **Discovery de historial de operaciones (0.10)** en paralelo: es la columna de la ola 3 y del rendimiento real en USD que ya estaba en discovery.

### Ola 3 · "integral: toda tu plata"

Historial de operaciones y rendimiento real (0.10 + 20), patrimonio total (17), ingreso pasivo (23), costos ocultos (19), rayos X (21), impuestos y export para el contador (18), borrador de orden con deep link y rebalanceo guiado (30, 31), orden financiero sano (4), probabilidad de llegar (2), diario de decisiones (14), investigación de fondo (9), informe por mail (27), responder desde la notificación (25) y, al final, Porty compartido (28). Cada una entra como tool del chat desde el día uno (0.12), no solo como pantalla.

---

## 4. Qué plan incluye qué (propuesta; precios y cuotas los decide el usuario)

Principio: **la calidad de la respuesta y la memoria no se cobran; se cobra que Porty trabaje por vos.** Free tiene que sentir a Porty como agente dentro del chat (es el aha y lo que lo distingue del MCP de IOL); Premium paga para que vigile lo suyo; Gold paga para que piense a fondo y abarque todo.

| | Free | Premium | Gold |
|---|---|---|---|
| Respuestas con tus números, fuente y próximos pasos (1.2) | Sí | Sí | Sí |
| Chat que abre con lo que cambió y retoma charlas (1.3) | Sí | Sí | Sí |
| Varias acciones en una hoja + deshacer (1.4) | Sí, sobre lo que su plan permite | Sí | Sí |
| Captura, operación con fecha, simular sobre lo propio (1.5) | Sí | Sí | Sí |
| Registrar aporte a meta, dueño de la meta, aporte del mes vivo | — | Sí | Sí |
| Seguimientos agendados a pedido (ola 2) | 1 activo | Hasta 10 activos | Hasta 30 activos |
| "Ya sé por qué cayó" (lo tuyo) | — | Sí | Sí |
| Heartbeat / "Lo que Porty vigila" | — | Semanal | Diario |
| Coach de comportamiento | En el chat | + proactivo | + proactivo |
| Avisos proactivos por semana (tope duro) | 1 | 2 | 3 |
| Investigación de fondo, diario de decisiones, impuestos y export para el contador, rayos X | — | — | Sí |
| Sincronizar ahora | — | — | Sí (como hoy) |

Free con **1 seguimiento agendado** es deliberado: es la mejor degustación posible de "Porty trabaja por vos" y el corte natural hacia Premium ("ya tenés uno; con Premium, hasta 10", `source: followup_limit`). Los números son propuesta y se calibran con el costo que mida `porty-data-analyst`. Todo esto pasa por `porty-monetization` antes de tocar `PlanMatrix`.

---

## 5. Qué queda afuera y por qué

- **Que Porty ejecute operaciones o dé órdenes.** Nunca. Riesgo regulatorio (CNV, asesoramiento sin registro) y de confianza. El tope es el borrador con deep link de la ola 3, con el usuario ejecutando.
- **Metas del agente que sean nuestras** (aperturas, retención, pushes abiertos). Invitan a reward hacking; la norte es del lado del usuario.
- **Pushes nuevos en la ola 1.** Primero que la respuesta sea buena y que exista el gobierno; recién después, proactividad fuera de la app.
- **Guardar el chat completo en el servidor.** Solo resúmenes, salvo que el usuario decida otra cosa. Menos datos, menos riesgo, borrado más simple.
- **WhatsApp/Telegram (29) y voz/atajos (26).** Caros, con compliance propio, y el usuario casual hoy no los pide (intuición; no hay evidencia de demanda). Se evalúan cuando la base esté probada.
- **Aprendizaje de agente compartido entre usuarios (16).** Requiere revisión de privacidad seria y no mueve la norte en el corto plazo.
- **Porty compartido (28) antes de la ola 3 tardía.** L, multijugador con permisos, poco alcance esperado.
- **Opener o línea proactiva generados libremente por el modelo.** Disparadores deterministas primero: más baratos, auditables y sin riesgo de que el modelo "encuentre" algo para decir.
- **Cambiar sola la tolerancia al riesgo del perfil (15).** Porty puede proponerlo (ola 3); nunca cambiarlo solo.

---

## 6. Decisiones que necesita tomar el usuario

1. **Foco de diciembre–enero.** ¿La ola 1 pasa al frente de lo tentativo de diciembre (orden de planes, 1 meta gratis)? Recomiendo que sí. Si la prueba de Gold se prende, que no coincida con el encendido de la ola 1: las dos mueven la conversión y no se podrían separar.
2. **Resúmenes de conversación en el servidor**, sí o no, y por cuánto tiempo (propuesta: resúmenes, no transcripciones; 180 días; se borran con la cuenta y desde "Lo que Porty sabe de vos").
3. **Presupuesto de avisos proactivos por semana** (propuesta: Free 1, Premium 2, Gold 3, aparte de los que el usuario pidió explícitamente). Es el freno principal contra el reward hacking.
4. **Qué plan incluye qué** (§4), en particular: Free con 1 seguimiento agendado y el coach de comportamiento en el chat gratis.
5. **Tope de gasto de IA de fondo por usuario y por mes**, cuando `porty-data-analyst` traiga el costo estimado (ola 2; no bloquea la ola 1).

---

## 7. Riesgos de compliance para revisar antes de construir

`porty-compliance` debería revisar, en este orden (los dos primeros bloquean la ola 1):

1. **Chips de próximos pasos y línea proactiva (1.2):** que ningún chip ni línea se lea como recomendación personalizada de compra o venta ("Sumá X" no; "Ver cómo quedaría si sumás X" sí). Lista cerrada de textos aprobados, no texto libre del modelo.
2. **Resúmenes de conversación en el servidor (1.3):** datos financieros personales (Ley 25.326 en Argentina; GDPR si hay usuarios en la UE). Actualizar la Política de Privacidad, incluirlos en el borrado de cuenta (decisión del 02/11) y en la exportación de datos. Si una persona revisa muestras de conversaciones para evals (1.1), la política tiene que decirlo.
3. **Simulación "¿y si sumo X?" (1.5):** que sea sobre un ticker que el usuario eligió, con aviso de que es ilustrativa y sin sugerir candidatos.
4. **Hoja de acciones y "Lo que hizo Porty" (1.4):** que quede claro que registrar una operación no es ejecutarla en el bróker.
5. **Ola 2, avisos proactivos:** filtro determinista antes de cada push (un dato y una pregunta, nunca imperativos); opt-in de notificaciones según tiendas (Apple 4.5.4); no usar push para promoción sin consentimiento.
6. **Coach de comportamiento y pruebas de estrés:** las estadísticas históricas ("tardaron X meses en recuperarse") no pueden leerse como promesa; fuente y aviso de que rendimientos pasados no garantizan futuros.
7. **Ola 3:** probabilidad de llegar (proyección), impuestos (asesoramiento fiscal: siempre "estimación, consultá a tu contador"), borrador de orden con deep link (cercanía a la actividad de asesor o agente registrado ante CNV) y claims de marketing tipo "Porty se hace cargo de tu meta".

---

## Ola 3 · plan de construcción (09/12)

**Autor:** porty-product-owner · **Estado:** propuesta para el usuario y para que `porty-architect` escriba la spec.

### Punto de partida honesto

- **Nada de las olas 1 y 2 llegó a un usuario.** Todo está en `feature/porty_persistent_agent`, con los flags apagados y sin desplegar. No tenemos ni un dato de feedback, de chips, de deshacer ni de avisos. Cada feature nueva que se suma antes de prender es una apuesta más sin medir y más superficie para revisar.
- Lo que destraba el valor **no es código**: publicar la cláusula de privacidad (H2), aceptar el DPA de OpenAI (H6), actualizar las etiquetas (H10), cerrar el mail de soporte y desplegar. Todo eso depende del usuario.
- Por eso este bloque se elige con dos filtros: **(1) reusa datos y código que ya están en el repo** (talla chica, poco riesgo nuevo) y **(2) responde preguntas que el inversor casual ya hace** ("¿por qué cayó?", "¿cuánto gané de verdad?", "¿cuánto me cobra este ETF?", "¿cuánto me pagan de dividendos?"). Los ítems más grandes y más riesgosos de la ola 3 no entran.
- **Regla de encendido:** el bloque se puede construir en paralelo a la publicación de la ola 1, pero **no se prende** hasta tener 2 semanas de lectura de la norte con la ola 1 prendida. Si no, no se puede separar qué movió qué (misma lógica que con la prueba de Gold).

### Lo que ya existe y cambia las tallas (mirado en el repo hoy)

| Pieza | Dónde | Qué habilita |
|---|---|---|
| Diagnóstico de cartera con superposición entre fondos y TER | `lib/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart` (`DiagnosisKind.overlap`, `FundLook.expenseRatioPct`) | Rayos X y costos ya están calculados; falta tool del chat y cifra anual en plata |
| `get_etf_holdings` (top 10, sectores, `expense_ratio_pct`), tickers propios en todos los planes | `lib/features/assistant/tools/market_tools.dart` | Base de rayos X y costos |
| `get_dividends` (pago anual por acción, ex-dividendo), tickers propios en todos los planes | mismo archivo | Base de ingreso pasivo |
| Lotes con `purchase_date`, `purchase_price` y `purchase_date_known`; `closed_positions` con precio y fecha de cierre | `supabase/migrations/20261009000000_etoro_sync.sql`, `20261102000100_positions_purchase_date_known.sql`, `20261102000000_snaptrade_lots.sql` | Rendimiento real v1 sin tabla nueva (los lotes son los aportes) |
| Comparación contra benchmark (Premium) | `lib/domain/use_cases/get_benchmark_comparison_use_case.dart`, `PlanFeature.benchmark` | El "contra el S&P" del rendimiento real |
| Heartbeat con `big_move`, `goal_pace`, `earnings_soon`, `plan_drift`, `alert_near` | `supabase/functions/porty-agent/heartbeat.ts` | "Ya sé por qué cayó" y dueño de la meta se cuelgan de chequeos que ya corren |
| Noticias de lo tuyo (`heldNews`) y brief diario con titulares por ticker | `20261105100500_held_news.sql`, `supabase/functions/daily-brief/` | El "por qué" sin búsquedas web por usuario |
| `goal_contributions` (con `source in ('app','porty')`) | `20261011070000_user_goals.sql` | **Existe pero la app no la usa**: hoy el aporte se registra pisando `external_savings` (`assistant_provider.dart`, `goals_repository.dart`) |
| Importar resumen o captura | `lib/features/statement_import/` | Importar desde el chat reusa el flujo |
| Registrar compra/venta con fecha y precio, sincronizar ahora | `ProposeBuyTool`/`ProposeSellTool` (`action_tools.dart`), `ProposeBrokerActionTool` (`manage_tools.dart`) | **2 de las 5 acciones de 1.5 ya están hechas** |
| Chip `simulate` reservado sin hoja | `lib/features/assistant/view/widgets/next_step_chips.dart` (se saltea hoy) | La simulación tiene su lugar en la UI |

**No existe:** tabla de operaciones ni de movimientos de caja (depósitos, retiros, dividendos cobrados, comisiones). Todo lo que dependa de "plata que entró y salió de verdad" (TWR exacto, dividendos cobrados, impuestos) queda fuera de este bloque.

### (a) Próximo bloque: "lo que ya sabés preguntar, respondido con tus números"

Seis ítems en dos tandas. Cada uno entra **como tool del chat y como chip** desde el día uno, y los que generan avisos usan el heartbeat y el tope semanal que ya existen (no suman avisos aparte).

| # | Ítem | R | I | C | E | Score | Tanda |
|---|---|---|---|---|---|---|---|
| B1 | "Ya sé por qué se movió lo tuyo" (ola 2 · 2) | 50 | 2 | 50 % | 4 | **12,5** | 3a |
| B2 | Rendimiento real v1 (0.10 + 20, absorbe el discovery 9) | 60 | 3 | 50 % | 8 | **11,25** | 3b |
| B3 | 1.5 restante: importar desde el chat + simular "¿y si sumo X?" | 30 | 2 | 60 % | 4 | **9** | 3a |
| B4 | Rayos X + costos de tu cartera (21 + 19) | 40 | 1 | 60 % | 3 | **8** | 3a |
| B5 | Ingreso pasivo (23) | 30 | 1 | 60 % | 4 | **4,5** | 3a |
| B6 | Dueño de la meta + aporte del mes (ola 2 · 3, con 0.8e) | 15 | 3 | 50 % | 6 | **3,75** (habilitadora) | 3b |

Supuestos declarados, como en §3. B1 y B4 suben frente a la tabla original porque la E bajó al encontrar el código existente. B6 puntúa bajo pero entra porque **sin aportes registrados no se puede calcular la métrica de resultado** ("metas en ritmo", §2).

Total estimado: **~29 días-persona** (3a ~15, 3b ~14). Con el tope de 2 agentes a la vez, 3a es ~2 semanas y 3b otras ~2.

#### B1 · "Ya sé por qué se movió lo tuyo"

- **Problema:** cuando una tenencia se mueve fuerte, el usuario casual se entera, se asusta y abre el chat a preguntar "¿por qué cayó?". Hoy Porty lo busca en el momento (lento, gasta cuota de búsqueda) o el usuario se va a Google. Es el momento de mayor ansiedad y mayor intención de abrir la app (intuición; el heartbeat ya detecta el movimiento con `big_move`).
- **Qué es:** cuando `big_move` dispara sobre una tenencia, el servidor arma la explicación con los titulares de `heldNews` / brief diario de ese ticker y la deja en la bandeja de Porty. El push (si el usuario hizo opt-in) sale de **plantilla**: activo, % redondeado y fecha, sin montos (R8). El detalle dentro de la app lo redacta el modelo con fuente y hora de cada titular, pasa por `compliance.ts` y termina con chips de la lista cerrada (ver la noticia, ver tu posición, crear alerta, preguntar). Si no hay titular atribuible, lo dice: "No encontramos una noticia que lo explique; se movió junto con el sector" o "sin explicación clara", nunca una causa inventada. En el chat, "¿por qué cayó X?" usa la explicación ya armada en vez de buscar de nuevo.
- **Métrica:** % de mensajes `big_move` abiertos sin "no me sirve" (vía (d) de la norte); preguntas "¿por qué cayó?" que se responden sin `search_web` (ahorro de cuota); apagado de este tipo de aviso (guardarraíl).
- **Planes:** Free ve en la bandeja que su tenencia se movió (dato) sin el porqué y con un acceso tranquilo a Premium dentro de la app (`source: why_moved`), **nunca en el push** (H15). Premium y Gold: con porqué (`heldNews`, como hoy).
- **Talla:** S–M (~4 días).
- **Dependencias de datos:** `heartbeat.ts` (`big_move`), `held_news`, `daily-brief` (titulares), `porty_messages` (bandeja), plantillas de `_shared/porty_agent/templates.ts`. No hace falta tabla nueva.
- **Fuera:** explicar movimientos de tickers que no tiene (eso es Gold, `news`); explicar el mercado en general (ya lo hace el brief diario).

#### B2 · Rendimiento real v1: "¿cuánto gané de verdad?"

- **Problema:** es la pregunta más básica del inversor y la que peor responde cualquier app con varios brókers: cada uno muestra su número, ninguno suma lo vendido, y nadie lo pone en tasa anual contra el S&P. Un chat genérico con el MCP de IOL ve un solo bróker. Estaba en discovery desde noviembre.
- **Qué es:** con los datos que ya hay (lotes con fecha y precio, posiciones cerradas), Porty calcula: ganancia no realizada + realizada, en USD y en %, por posición y total; **rendimiento anual ponderado por lo que pusiste** (cada lote es un aporte en su fecha); y la comparación con "si esa misma plata, en esas mismas fechas, hubiera ido al S&P 500". Muestra la **cobertura**: "calculado sobre el 85 % de tu cartera; 3 posiciones no tienen fecha de compra" con chip para cargarla (reusa `ProposeBuyTool` con fecha). Tool `get_real_return` + tarjeta en el chat + sección en la pantalla de cartera.
- **Discovery incluido (1 día):** qué trae cada bróker (eToro, Binance, SnapTrade) en cerradas, lotes y dividendos; queda escrito para decidir si la ola siguiente necesita una tabla de movimientos.
- **Métrica:** uso de la tool y de la sección; "útil" en respuestas de rendimiento; conversión a 14 días con `source: real_return`; % de usuarios que completan fechas faltantes desde el chip.
- **Planes:** Free: ganancia total realizada + no realizada sobre lo propio (es su plata; no cobramos que vea cuánto ganó). Premium y Gold: tasa anual y comparación contra el S&P (coherente con `PlanFeature.benchmark`, que ya es Premium).
- **Talla:** M (~8 días, incluido el discovery).
- **Dependencias de datos:** `positions` (`purchase_date`, `purchase_price`, `purchase_date_known`), `closed_positions`, lotes de SnapTrade, histórico de precios del benchmark que ya usa `get_benchmark_comparison_use_case.dart`. **Limitaciones aceptadas en v1:** sin dividendos cobrados ni comisiones (no hay datos), así que el número es "por precio"; se dice en la tarjeta.
- **Fuera:** TWR exacto, flujos de caja, dividendos cobrados, impuestos, tabla nueva de operaciones (se decide con el discovery).

#### B3 · Lo que falta de 1.5: importar desde el chat y simular "¿y si sumo X?"

- **Problema:** de las cinco acciones de 1.5, registrar con fecha y precio y sincronizar ahora ya existen. Faltan las dos que más ayudan a un usuario nuevo o con cartera incompleta: cargar todo de una vez sin salir del chat, y ver qué pasaría antes de decidir.
- **Qué es:** (1) "Te paso una captura / mi resumen" abre el flujo de `statement_import` desde el chat y vuelve con la hoja de varias acciones de 1.4 para confirmar. (2) "¿Y si sumo US$ 500 de VOO?" muestra pesos antes/después, concentración y desvío del plan, **sin guardar** y solo con el ticker que el usuario nombró (H11). Activa el chip `simulate` que hoy se saltea.
- **Métrica:** % de importaciones desde el chat que terminan en `portfolio_loaded`; % de simulaciones seguidas de una acción guardada en la sesión (alerta, watchlist, registrar).
- **Planes:** importar: todos (es activación; respeta el tope de posiciones de Free). Simular sobre lo propio: todos; con tickers que no tiene, el precio sigue el gating de `marketData`.
- **Talla:** S–M (~4 días).
- **Dependencias de datos:** `lib/features/statement_import/`, `next_step_chips.dart`, `PlanFeature.investSimulation`. Sin backend nuevo.
- **Fuera:** sugerir qué sumar; guardar simulaciones.

#### B4 · Rayos X y costos de tu cartera

- **Problema:** el inversor casual con 3 ETFs no sabe que tiene Apple tres veces ni cuánto le cobran por año en plata. El cálculo ya existe en el diagnóstico de cartera, pero Porty no lo usa en el chat ni lo pone en pesos o dólares por año.
- **Qué es:** tool `get_portfolio_xray` sobre `PortfolioDiagnosisBuilder`: exposición real por empresa a través de los fondos (top 10 de cada uno), sectores y **costo anual estimado en plata** ("tus fondos te cobran unos US$ 38 por año"). Con la regla R10: nunca "caro" ni "excesivo"; si el usuario fijó un umbral, se compara con ese. Chips: ver el diagnóstico, ver la composición de un fondo, preguntar.
- **Métrica:** uso de la tool; "útil" en respuestas de composición/costos; chips completados.
- **Planes:** **todos, sobre lo propio** (propongo cambiar §4, que lo ponía en Gold; ver pregunta 2). Ya hoy `get_etf_holdings` sirve los tickers propios en todos los planes, y el diagnóstico es parte del aha.
- **Talla:** S (~3 días).
- **Dependencias de datos:** `portfolio_diagnosis.dart`, `etf_holdings_fetcher.dart`. Limitación: solo top 10 por fondo (se dice: "lo que vemos de los 10 principales de cada fondo").
- **Fuera:** comparar con alternativas más baratas (es una recomendación de producto, H11/R2); composición completa del fondo.

#### B5 · Ingreso pasivo: "¿cuánto me pagan por tener esto?"

- **Problema:** los dividendos son lo más concreto y tangible para el inversor casual, y nadie le dice cuánto le va a entrar ni cuándo sumando todos sus brókers (intuición; sin evidencia propia).
- **Qué es:** tool `get_passive_income`: ingreso estimado a 12 meses (cantidad × pago anual por acción) por posición y total, próximas fechas ex-dividendo de lo que tiene, y rendimiento por dividendo de la cartera. Bruto, con la aclaración de que puede haber retenciones según el país. La apertura del chat (1.3) suma una línea de plantilla cuando hay una fecha ex-dividendo en los próximos 7 días.
- **Métrica:** uso de la tool; tasa de apertura del chat desde esa línea de la apertura.
- **Planes:** todos sobre lo propio (como `get_dividends` hoy). Un aviso proactivo de dividendos **no** entra en este bloque: si se agrega, va dentro del tope semanal (ver pregunta 5).
- **Talla:** S–M (~4 días).
- **Dependencias de datos:** `get_dividends` / `dividend_fetcher.dart` (Yahoo), posiciones. **No** hay dividendos cobrados: es estimación y se rotula así.
- **Fuera:** dividendos cobrados reales, impuestos sobre dividendos, calendario como pantalla aparte.

#### B6 · Dueño de la meta + aporte del mes

- **Problema:** las metas se crean y se olvidan; hoy el aporte se registra pisando `external_savings`, sin historia, así que ni el usuario ni nosotros sabemos si va en ritmo. Es la mitad "resultado" de la norte.
- **Qué es:** (1) "Registrá que puse US$ 200 en la meta Casa" crea una fila en `goal_contributions` (con `source = 'porty'`) por la hoja de 1.4, con deshacer. (2) Cuando una sincronización trae más cantidad en los tickers vinculados a una meta, Porty pregunta "¿Esto fue tu aporte de diciembre para Casa?" y propone registrarlo **sin marcar** (H13c: nunca se infiere y se guarda solo). (3) El `goal_pace` del heartbeat pasa a usar los aportes reales y avisa solo si cambió el ritmo, dentro del tope semanal.
- **Métrica:** % de metas activas "en ritmo" (la métrica de resultado de §2; con esto se puede calcular); aportes registrados por meta activa por mes.
- **Planes:** Premium y Gold (metas son Premium). Free con la meta gratis, si el usuario la aprueba en algún momento, entra solo.
- **Talla:** M (~6 días).
- **Dependencias de datos:** `goal_contributions` (existe, sin uso), `user_goals.linked_tickers`, `heartbeat.ts` (`goal_pace`). Hay que decidir con `porty-architect` cómo convive con `external_savings` (migrar o sumar) sin romper el deshacer de `porty_undo_executor.dart`.
- **Fuera:** débito automático, recordatorio fijo mensual (ya existe `contribution_reminder`).

#### Orden y dueños

| Tanda | Qué | Dueños (máx. 2 a la vez) |
|---|---|---|
| 3a (~2 semanas) | B4 → B1 → B3 → B5 | porty-assistant-dev (tools, prompt) + porty-flutter-dev (tarjetas, chips, importar); backend-dev solo para B1 |
| 3b (~2 semanas) | Discovery de B2 → B2 → B6 | porty-flutter-dev + porty-backend-dev; porty-architect define el cálculo y la convivencia de aportes |
| Antes de 3a | porty-compliance revisa textos y reglas de B1, B4, B5 (ver (d)) | 1 agente |

### (b) Lo que queda para después, y por qué

| Ítem | Por qué no ahora | Cuándo se reconsidera |
|---|---|---|
| Coach de comportamiento + pruebas de estrés (ola 2 · 7) | I alto pero C muy baja: depende de detectar pánico por aperturas (no hay `app_opened` medido todavía) y las estadísticas históricas tienen riesgo de promesa (H, §7.6). La versión en el chat se puede probar con prompt sin feature nueva | Con 4 semanas de `app_opened` y un día de caída real para mirar |
| Eventos corporativos + llevarte a la pantalla (ola 2 · 8, 0.11) | `earnings_soon` ya cubre lo más pedido; splits y cambios de nombre son raros. Llevar a la pantalla con el número marcado es pulido | Después de B1, si los chips "ver" se tocan |
| Patrimonio total (17) | Tabla nueva de activos manuales (efectivo, plazo fijo, inmueble), mucha carga manual para el usuario casual y no lo conecta con nada de lo que Porty hace hoy | Cuando B2 diga cuánta gente tiene la cartera completa cargada |
| Diario de decisiones (14) | Los episodios y `porty_actions` ya guardan qué decidió el usuario; falta saber si la gente lo mira. Una versión mínima ("¿por qué la compraste?" opcional al registrar) es S y se puede sumar a B2 si sobra tiempo | Con datos de uso de "Lo que hizo Porty" |
| Informe por mail (27) | Infraestructura de mail, consentimiento de comunicaciones y casilla de soporte que todavía falta; el informe semanal ya existe en la app | Cuando haya mail transaccional configurado |
| Responder desde la notificación (25) | Primero hay que medir si los avisos se abren; optimizar la respuesta antes es prematuro | Con 4 semanas de avisos prendidos |
| Investigación de fondo (9) | R bajo (Gold), costo alto, riesgo de que parezca un informe de análisis (recomendación) | Si Gold pide más valor y el costo de fondo lo permite |
| Export para el contador (parte de 18) | Útil y S, pero depende de B2 (qué datos de operaciones hay) | Después de B2 |
| Probabilidad de llegar, como rango determinista (2) | La proyección de meta ya existe (`goal_projection_builder.dart`); un rango "pesimista / base / optimista" es razonable después de B6, con aportes reales | Después de B6 |

### (c) Lo que descarto (con argumentos)

- **Borrador de orden con deep link y rebalanceo guiado (30, 31).** Armar la orden (ticker, cantidad, lado) es el paso más cercano posible a la actividad de asesor o agente registrado ante la CNV, y "rebalancear guiado" es decirle al usuario qué comprar y vender. Además, la mayoría de los brókers no acepta órdenes prellenadas por link, así que el valor real sería abrir la app del bróker. Lo legítimo ya existe: `plan_drift` muestra el desvío y la simulación (B3) muestra el efecto. **Descartar.** Si el usuario lo quiere igual, antes hace falta un abogado, no una spec.
- **Orden financiero sano (4).** Pide datos que no están en la cartera (deudas, fondo de emergencia, ingresos), el usuario casual no los va a cargar, y la propia palabra "sano" está bloqueada por el filtro (R10) porque es un juicio de idoneidad. **Descartar.**
- **Impuestos "sin sorpresas" como cálculo (18).** Porty es global (decisión del 20/11): un cálculo de impuestos es por país, cambia cada año, es asesoramiento fiscal y sin movimientos de caja daría números equivocados. Se rescata solo el export para el contador (ver (b)). **Descartar el cálculo.**
- **Probabilidad de llegar como porcentaje.** "Tenés 73 % de llegar" se lee como promesa (R4/R5) y un Monte Carlo sobre 20 meses de datos de un usuario es falsa precisión. Queda el rango determinista de (b).
- **Porty compartido (28).** L, multiusuario con permisos y privacidad entre personas, R bajísimo. No antes de tener retención probada. **Descartar de la ola 3.**

### (d) Decide el usuario (con mi recomendación)

1. **¿Se prende la ola 1 antes de prender cualquier cosa de este bloque?** Recomiendo **sí**: se construye 3a en paralelo, pero se prende recién con 2 semanas de lectura de la norte con la ola 1 prendida. El cuello de botella hoy no es código: es publicar la política (H2), aceptar el DPA de OpenAI (H6), actualizar las etiquetas (H10) y desplegar.
2. **Rayos X, costos e ingreso pasivo para todos los planes sobre la cartera propia** (cambia §4, que ponía rayos X en Gold). Recomiendo **sí**: son datos de su plata, las tools ya los sirven gratis para tickers propios y alimentan el aha de Free; Gold se diferencia por análisis de cualquier ticker, no por ver lo suyo.
3. **Rendimiento real: Free ve cuánto ganó en total; Premium y Gold ven la tasa anual y la comparación con el S&P.** Recomiendo **sí**: coherente con `benchmark` Premium y es un paywall honesto ("ya sabés cuánto ganaste; con Premium, si le ganaste al mercado"). Pasa por `porty-monetization` antes de tocar `PlanMatrix`.
4. **Descartar el borrador de orden, el rebalanceo guiado, el orden financiero sano, el cálculo de impuestos y Porty compartido.** Recomiendo **sí**. Sé que va contra "la mayor cantidad de acciones posible", pero son las acciones que más riesgo regulatorio tienen y las que menos se pueden hacer bien con los datos que hay.
5. **Avisos de dividendos y de aportes de metas: ¿dentro del tope semanal 1/2/3 o aparte?** Recomiendo **dentro del tope**. Aparte solo van los que el usuario pidió explícitamente. Sumar tipos de aviso sin subir el tope obliga al servidor a elegir el más importante, que es lo que queremos.

### Riesgos de compliance a revisar antes de construir (`porty-compliance`, una sola revisión para el bloque)

| Ítem | Riesgo | Qué pedir |
|---|---|---|
| B1 | Atribuir una causa ("cayó por X") es una afirmación sobre el mercado; si la explicación sugiere qué hacer ("la caída parece exagerada") es recomendación; push con montos | Atribución siempre con fuente ("según {medio}, {hora}"), "sin explicación clara" cuando no hay titular, sin R3/R4; push por plantilla sin montos (R8); el acceso a Premium de Free solo dentro de la app (H15) |
| B2 | Rendimiento pasado leído como promesa; "le ganaste al mercado" como juicio; metodología oculta | Aviso "rendimientos pasados no garantizan futuros"; método y cobertura visibles en un toque; lenguaje de comparación neutro ("tu cartera: 9 % anual; el S&P en las mismas fechas: 12 %"); claims de marketing aparte |
| B3 | Simulación con un ticker que el modelo eligió = recomendación (H11); importar una captura con datos de terceros | Solo tickers nombrados por el usuario; "simulación ilustrativa, no guarda nada"; la importación respeta lo ya revisado de `statement_import` |
| B4 | "Caro", "te conviene uno más barato" = recomendación de producto (R2/R10) | Solo cifras y comparación contra un umbral del usuario; nunca nombrar alternativas |
| B5 | Dividendos estimados leídos como ingreso seguro (R5); retenciones | Rótulo "estimado, bruto, puede haber retenciones"; fuente y fecha del dato |
| B6 | Aporte inferido de una sincronización y guardado sin que el usuario lo diga (H13c) | Siempre pregunta, sin marcar, con deshacer; nunca "te atrasaste" (R10): "tu ritmo de las últimas 4 semanas fue US$ X; la meta necesita US$ Y" |
| Todo el bloque | Claims de marketing ("Porty sabe cuánto ganaste en todos tus brókers") | Revisión aparte cuando haya anuncio |
