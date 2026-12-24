# Porty, agente persistente: visión y catálogo de ideas

**Fecha:** 2026-12-09 · **Pedido del usuario:** "Llevar a Porty a la altura de los persistent agents" y "que sea el mejor asistente de finanzas del mundo: no te limites, sé creativo, que sea un agente integral".
**Fuente:** LangChain, *Building Persistent Agents* (8/12/2026), https://www.langchain.com/blog/building-persistent-agents
**Estado:** borrador de visión. Foco pedido por el usuario: §3.0 (Porty como asistente). Lo prioriza `porty-product-owner` y la base técnica la especifica `porty-architect`. Nada de esto está aprobado todavía.

---

## 1. Qué dice el artículo (resumen)

Un **agente persistente**:

1. **Persigue una meta, no una tarea.** Tiene un resultado medible y una responsabilidad continua. Mide su avance y se corrige solo.
2. **Está siempre prendido:**
   - **Reacciona a eventos**: del mundo, de horarios fijos del desarrollador o de horarios que se agenda él mismo.
   - **Está siempre disponible**: atiende al usuario aunque esté trabajando de fondo (un orquestador más workers asíncronos).
   - **Es proactivo**: un *heartbeat* periódico con una lista de chequeo que puede reescribir (si no hay nada, se queda callado) y un *scheduler* para agendarse seguimientos propios. Agendarse solo es lo que lo diferencia de un agente "ambiente".
3. **Mejora con el tiempo** gracias a la memoria. Aprende de cuatro señales:
   - **Semilla**: el conocimiento inicial.
   - **Feedback**: correcciones del usuario.
   - **Resultados**: lo que pasó después, que llega días más tarde.
   - **Descubrimiento**: lo que encuentra por el camino.

   El desafío no es guardar la memoria sino mantenerla útil. Para eso propone **dreaming**: una corrida programada que relee las trazas recientes y compacta, actualiza y limpia la memoria. La memoria tiene alcances: de usuario, de agente (compartida entre usuarios) y de organización.
4. **Es multijugador y está en varios lugares.** El estado vive fuera de cualquier pantalla: algo empieza en un lugar y sigue en otro. Los permisos dependen de quién está hablando.

Tres miradas para que se comporte bien:

- **Diseñado**:
  - **Arnés**: resumen y descarga de contexto, *progressive disclosure* de tools y skills, middleware con chequeos deterministas, subagentes asíncronos y una tool para autoagendarse.
  - **Runtime**: API de threads y runs, cron, colas con prioridad (lo interactivo antes que lo de fondo), ejecución durable, aprobaciones que esperan sin gastar cómputo y streaming desacoplado del cliente.
- **Observado**: trazas de cada corrida con resultados diferidos atados a ellas, evals offline (fallas reales convertidas en dataset) y online (puntuar tráfico vivo), y búsqueda de patrones de falla.
- **Gobernado**: límites deterministas **fuera del prompt**. Responde cinco preguntas: qué agentes existen, para quién actúan, qué pueden hacer, cómo se apagan y qué hicieron. Topes de gasto por hora como cortacircuitos, un *kill switch* y un registro de auditoría.

Advertencia clave: **reward hacking**. Un agente con una meta puede hacer trampa para cumplirla. En Porty: si la meta fuera "retención", el agente podría inundar de notificaciones. Las metas tienen que estar del lado del usuario y los límites tienen que ser duros.

---

## 2. Dónde está Porty hoy

| Pilar | Lo que ya existe | Brecha |
|---|---|---|
| Meta | `user_goals` con progreso y aportes (`goal_funding`), plan de cartera (`allocation_plans`) | Porty muestra la meta pero no se hace cargo de ella: no la revisa, no avisa si se atrasa y no ajusta el plan |
| Eventos | `daily-jobs` (informe semanal, resultados de empresas, desvío del plan, resumen de la mañana, recordatorio de aporte), alertas de precio, `market-watch`, `notify-dispatch` con `notification_outbox` | Todo con reglas fijas y sin modelo. El usuario no puede pedir "avisame / revisá X tal día" fuera de las alertas de precio |
| Proactivo | `porty_inbox` (hasta 3 insights fijos en la Home) | No hay heartbeat ni autoagenda |
| Disponible | Streaming en el chat | No hay trabajo largo de fondo (investigaciones) que entregue cuando termina |
| Memoria: semilla | Perfil de inversor, `market_tastes` | — |
| Memoria: descubrimiento | `user_memories` (60 datos), `porty_topics` (50 tickers) | — |
| Memoria: feedback | — | No hay señal de feedback sobre las respuestas |
| Memoria: resultados | — | No se cruza si el push se abrió, si la meta avanzó o qué pasó con una decisión |
| Memoria: episodios | — | No hay resúmenes de conversaciones en el servidor: Porty no retoma hilos |
| Memoria: dreaming | — | Las memorias se acumulan hasta el tope sin limpieza ni fusión |
| Varios lugares | App, widget de inicio, push, informe semanal; casi todo el estado está en Supabase | El chat vive en el dispositivo. No hay respuesta desde la notificación, ni voz, ni mail |
| Multijugador | — | Nada compartido (pareja, familia, contador) |
| Observado | Evals offline (`test/evals/`), `product_events`, `ai_usage_monthly` | No hay registro de corridas de fondo, evals online ni resultados atados a cada corrida |
| Gobernado | RLS, proxy `ai-chat` con allowlist, cuotas por plan, tope de rondas sin cobrar, topes de búsqueda, flags en `app_config` | Faltan topes para el trabajo de fondo (gasto por usuario, notificaciones por semana), un kill switch del agente y un registro de lo que Porty hizo, visible para el usuario |

---

## 3. Catálogo de ideas: Porty integral

Sin filtro de costo, en bruto. La talla es orientativa: S = días, M = 1–2 semanas, L = más. El PO prioriza.

### 0. FOCO DEL USUARIO: Porty como asistente

> Pedido explícito del usuario (9/12): "mejorar drásticamente a Porty como asistente: cómo responde, qué tan activo y proactivo es, que pueda hacer la mayor cantidad de acciones y que esté lo más integrado posible a la cartera del usuario. Un verdadero agente funcional que entrega valor".

Este bloque va **primero** en la priorización. El resto del catálogo se ordena según cuánto lo alimenta.

**Hoy Porty ya puede** leer cartera, cotizaciones, fundamentals, noticias, resultados de empresas, ETFs, dividendos, web, plan, watchlist, informe y metas. También **propone con confirmación**: comprar, vender o borrar posiciones manuales; alertas; plan de cartera; watchlist; metas; ajustes; bróker; memoria. Y recuerda datos del usuario.

**Cómo responde (calidad)**
- **0.1 Respuesta con tus números primero.** Cada respuesta abre con el dato concreto de la cartera del usuario y cierra con **1–2 próximos pasos ejecutables** (chips que disparan una acción real, no "¿querés saber más?").
- **0.2 Personalizada de verdad.** Usa estilo, nivel y largo aprendidos (dreaming, idea 12), las metas y el historial de charlas (idea 11). Evita lo genérico que un chat cualquiera también diría.
- **0.3 Turnos de varios pasos con una sola confirmación.** "Armame el plan, creá las alertas y agendame un control mensual": Porty encadena tools y muestra **una sola hoja** que el usuario aprueba completa o por partes.
- **0.4 Bucle de calidad.** Feedback por respuesta (idea 13), evals online sobre una muestra de turnos reales y fallas reales convertidas en casos de `test/evals/`.

**Qué tan activo es (proactivo dentro y fuera del chat)**
- **0.5 El chat nunca abre vacío.** Porty arranca con lo que cambió desde la última charla ("Desde el jueves: MELI −8 %, cobraste un dividendo de KO y vas 2 semanas atrasado con la meta") y retoma lo pendiente.
- **0.6 Propone sin que le pregunten,** dentro del turno: si al responder ve algo relevante (concentración, alerta cerca, meta atrasada), lo menciona en una línea con su acción.
- **0.7 Fuera del chat:** autoagenda, heartbeat, "ya sé por qué cayó" y dueño de la meta (ideas 1, 5, 6, 7).

**Qué puede hacer (más acciones, siempre con confirmación)**
- **0.8 Nuevas acciones:**
  - Registrar aportes a metas.
  - Agendar seguimientos y editar "lo que vigilo".
  - Importar un resumen de cuenta o una captura **desde el chat**.
  - Sincronizar el bróker ahora.
  - Cargar operaciones con fecha y precio.
  - Simular "¿y si sumo X?" sin guardar.
  - Generar y compartir un informe.
  - Exportar para el contador.
  - Ajustar las notificaciones.
  - Borradores de orden con deep link al bróker (idea 30) y rebalanceo guiado (idea 31).
- **0.9 Deshacer.** Toda acción de Porty se puede deshacer desde el aviso que aparece debajo de la respuesta y desde "Lo que hizo Porty".

**Qué tan integrado está a la cartera**
- **0.10 Historial de operaciones, no solo posiciones.** Compras, ventas, aportes, dividendos y comisiones con fecha. Con eso hay rendimiento real (ponderado por tiempo y por plata), resultado realizado contra no realizado, costo por lote (ya existe `snaptrade_lots`) y efectivo disponible por bróker.
- **0.11 Porty ve todo lo que el usuario ve** (ya existe `screen_context`) y además puede **llevarlo** a la pantalla exacta con los números marcados.
- **0.12 Patrimonio, costos, rayos X, impuestos e ingreso pasivo** (ideas 17–23) como tools del chat, no solo como pantallas.

### A. Porty se hace cargo de tus metas

1. **Dueño de la meta (M).** Cada meta activa queda "a cargo" de Porty. Una revisión semanal compara el ritmo real con el necesario y avisa solo si algo cambió: "Vas 3 semanas atrasado con la Neo. Con 40 USD más por mes llegás en marzo igual". Es la meta medible del artículo aplicada al usuario.
2. **Probabilidad de llegar (M).** Simulación de escenarios (Monte Carlo con volatilidades históricas) por meta: "Hoy tenés 72 % de chances de llegar a tiempo". Se recalcula sola cada semana y muestra qué palanca mueve más la aguja: aporte, plazo o mezcla.
3. **Aporte del mes vivo (S–M).** El usuario dice qué día cobra. Ese día Porty arma la distribución del aporte según el plan y las metas, y después **detecta el aporte** en la sincronización del bróker ("Vi que compraste 2 VOO, lo anoté en tu meta").
4. **Orden financiero sano (M).** Antes de invertir: fondo de emergencia, deudas caras y metas cortas. Porty arma "tu escalera" y te ubica en ella. Es lo que haría un buen planificador financiero y casi ninguna app de cartera lo hace.

### B. Siempre prendido (eventos y proactividad)

5. **Pedidos en lenguaje natural que Porty agenda (M) [base técnica].** "Todos los lunes contame cómo cerró la semana", "cuando NVDA presente resultados explicame qué pasó", "recordame en marzo revisar el plan". Una tool `schedule_followup`, únicos o recurrentes, que entrega en la bandeja y por push. Es el Scout de Harmonic aplicado a Porty.
6. **"Lo que Porty vigila por vos" (M) [base técnica].** El heartbeat como pantalla: una lista visible y editable de lo que Porty chequea (concentración, metas, alertas, temas que preguntaste, eventos de tus empresas). Porty la propone y la reescribe ("agregué vigilar el dividendo de KO porque lo mencionaste"). El usuario la ve, la edita y la apaga. Es transparencia total.
7. **"Ya sé por qué cayó" (M).** Cuando una tenencia se mueve fuerte, Porty prepara la explicación **antes** de que el usuario pregunte (noticias, contexto, peso en su cartera) y la deja lista en la bandeja. Al abrir la app, la respuesta ya está.
8. **Eventos corporativos de tus empresas (M).** Splits, dividendos cobrados y por cobrar, cambios de ratio de CEDEARs, fusiones, *delistings*, cambios de calificación y presentaciones relevantes en la SEC, explicados en una línea con su efecto en tu cartera.
9. **Investigación de fondo (M–L).** "Investigá a fondo si me conviene sumar bonos". Corre en segundo plano (web, datos, cartera) y entrega un informe en minutos. Mientras tanto el chat sigue disponible: son los subagentes asíncronos del artículo.
10. **Coach de comportamiento (M).** Porty detecta patrones típicos del inversor casual: abrir la app 15 veces en un día de caída, vender en pánico, comprar lo que subió en redes. Responde con calma y contexto histórico ("caídas así hubo 9 desde 2010; en promedio tardaron X meses en recuperarse"). Es la ayuda que más plata le ahorra al inversor casual y un diferencial fuerte frente a un chat genérico.

### C. Porty aprende de vos

11. **Memoria de conversaciones (S–M) [base técnica].** Un resumen corto de cada charla, más lo pendiente, en el servidor. Porty retoma: "la semana pasada dudabas entre VOO y QQQ, ¿lo resolviste?".
12. **Dreaming semanal (S–M) [base técnica].** Una corrida que compacta `user_memories` (junta, actualiza y borra lo viejo o contradictorio), saca de las charlas recientes cómo le gusta que le respondan (largo, nivel técnico, tono) y lo guarda como preferencias de estilo. Las dos cosas son visibles en "Lo que Porty sabe de vos".
13. **Feedback en cada respuesta (S).** "Útil", "no era eso" y "más corto". Junto con las señales implícitas (repreguntó, descartó el insight, abrió el push), es lo que alimenta el dreaming y las evals online.
14. **Diario de decisiones (M).** Cuando la sincronización detecta una compra o venta, Porty pregunta en una línea "¿por qué?" y lo guarda. Meses después cierra el círculo: "Compraste TSLA porque esperabas el robotaxi. Desde entonces: +12 %, y el robotaxi se postergó". El usuario aprende de sus decisiones y Porty también: es el aprendizaje por resultados del artículo.
15. **Tolerancia al riesgo real contra declarada (S–M).** Porty compara lo que el usuario dijo en el perfil con lo que hace: si vendió en la caída, quizás su tolerancia es menor. Lo propone, nunca lo cambia solo.
16. **Aprendizaje de agente anónimo (M).** Memoria compartida entre usuarios, sin datos personales: qué explicaciones generan menos repreguntas y qué formatos se entienden mejor. Requiere revisión de privacidad.

### D. Integral: más allá de las acciones

17. **Patrimonio total (M).** Efectivo, plazos fijos, cripto, inmuebles cargados a mano y deudas: el patrimonio neto y su evolución. "Cómo vas" pasa a ser sobre toda tu plata.
18. **Impuestos sin sorpresas (L).** Argentina: Bienes Personales estimado, dividendos y CEDEARs en Ganancias, retención del 30 % de EE. UU. sobre dividendos. Un **resumen anual para tu contador** exportable. Avisos de fechas. Siempre con aviso de que es una estimación.
19. **Costos ocultos (M).** Comisiones del bróker, gasto anual (TER) de cada ETF y *spread* del dólar: "Pagás ~1,2 % por año en costos; con estos cambios bajaría a 0,4 %".
20. **Rendimiento real (M–L, ya en el roadmap).** En USD MEP/CCL y contra inflación, contra un benchmark y contra "si lo hubieras puesto todo en el S&P", con fuente.
21. **Rayos X de la cartera (M).** Exposición mirando dentro de cada ETF: país, sector, moneda y empresa. "VOO y QQQ se pisan en un 40 %. Tu exposición real a Apple es 11 %, no 4 %".
22. **Pruebas de estrés (S–M).** "Así le habría ido a tu cartera de hoy en 2008, en 2020 y en 2022". Contexto para no asustarse, no un pronóstico.
23. **Ingreso pasivo (S–M).** Calendario de dividendos y cupones, lo cobrado y lo proyectado por mes. "Tus dividendos ya pagan tu Netflix".
24. **Educación en contexto (S).** Microexplicaciones atadas a lo que el usuario tiene y le pasa ("tenés un ETF: esto es el TER", "esto que cobraste es un dividendo"), con progreso del tipo "ya entendés 12 conceptos". Nada de cursos genéricos.

### E. En todos lados

25. **Responder desde la notificación (S–M).** Responder o preguntar directo desde el push, sin abrir la app.
26. **Voz y atajos (M).** Siri, Google Assistant y Apple Watch: "Porty, ¿cómo cerró hoy?". Un widget interactivo.
27. **Informe por mail (S).** El informe semanal también en el mail, para quien no abre la app.
28. **Porty compartido (L).** El multijugador del artículo:
    - Cartera y metas de pareja o familia, con permisos por persona (cada uno ve lo suyo y lo compartido).
    - Link de solo lectura para el contador o un asesor.
29. **Canal de mensajería (L, más adelante).** Porty en WhatsApp o Telegram con el mismo estado de la app. Es caro y tiene compliance; se evalúa cuando la base técnica esté probada.

### F. De la respuesta a la acción, siempre con aprobación

30. **Borrador de orden (M).** Porty prepara la operación ("comprar 3 VOO por ~US$1.500, según tu plan") y abre el bróker con un deep link. **El usuario ejecuta.** Porty nunca opera.
31. **Rebalanceo guiado (M).** Paso a paso, con los números exactos, y Porty verifica en la sincronización siguiente que quedó hecho.

---

## 4. La base técnica que necesitan casi todas las ideas

Las ideas 1, 3, 5–10, 11–14 y 27 se apoyan en la misma plataforma. Construirla una vez es la decisión de arquitectura de fondo:

- **Episodios:** resúmenes de conversación en el servidor (idea 11).
- **Agenda de Porty:** una tabla de horarios (únicos o recurrentes, en la zona horaria del usuario) más un runner que despierta, llama al modelo con el contexto del usuario y entrega en la bandeja y por push. Hereda la identidad y el RLS del usuario.
- **Heartbeat:** una lista de chequeo por usuario, editable por Porty y por el usuario, revisada con una cadencia que depende del plan.
- **Corridas registradas (`porty_runs`):** qué miró cada corrida, qué decidió (avisar o callarse), por qué, cuánto costó y qué resultado tuvo después (push abierto, meta movida, feedback).
- **Dreaming:** un job semanal por usuario sobre los episodios y el feedback.
- **Gobierno, fuera del prompt:**
  - Tope de gasto de fondo por usuario y por plan.
  - Presupuesto de notificaciones por semana.
  - Kill switch global en `app_config`.
  - Control de compliance determinista antes de cada push: un dato y una pregunta, nunca "comprá" ni "vendé".
  - **"Lo que hizo Porty esta semana"**, visible para el usuario: el registro de auditoría convertido en feature de confianza.

## 5. Reglas que no se negocian

- Porty informa y explica. **No ejecuta operaciones ni da órdenes de compra o venta.** Cada idea nueva pasa por `porty-compliance`.
- Las metas del agente son las del usuario (llegar a su meta, entender su cartera), nunca métricas nuestras como aperturas o retención.
- Todo lo que Porty recuerda, vigila o agenda se puede ver, editar y borrar.
- El trabajo de fondo usa modelo solo cuando hay algo que pensar. El chequeo barato y determinista va primero; el modelo, después.

## 6. Preguntas abiertas

- ¿Qué plan incluye qué? Ejemplo: Free con 1 pedido agendado, Premium con heartbeat semanal y Gold con diario.
- ¿Costo de IA de fondo por usuario activo y por mes? (`porty-data-analyst`)
- ¿El chat se guarda completo en el servidor o solo en resúmenes? Hay que evaluar privacidad y borrado de cuenta.
- ¿Por qué empezar: por lo más visible (idea 5) o por lo que más le cambia la vida al usuario (ideas 1 y 10)?
