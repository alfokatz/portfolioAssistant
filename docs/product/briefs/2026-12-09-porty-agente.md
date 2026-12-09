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
