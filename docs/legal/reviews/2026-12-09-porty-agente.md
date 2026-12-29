# Revisión de compliance: Porty agente (ola 1, con mirada a la ola 2)

**Fecha:** 2026-12-09 · **Autor:** porty-compliance (no es asesoramiento legal)
**Documentos revisados:** `docs/product/briefs/2026-12-09-porty-agente.md` (§1.1 a §1.5, §2, §4, §7), `docs/superpowers/specs/2026-12-09-porty-agente-base.md` (§2, §3.2, F1, F2, F3, F4, F5, F7b, §6), última línea de `docs/product/decisions.md` (9/12) y `docs/ops/etiquetas-de-privacidad.md` (estado actual de las etiquetas).
**Veredicto:** **ok con cambios.** La ola 1 se puede empezar a construir ya, siempre que los cambios de esquema de §3 entren **antes** de que backend-dev escriba las migraciones (las migraciones commiteadas no se editan). **No se puede prender F1 (episodios), F5a (muestras) ni la línea proactiva y los chips de 1.2** hasta cumplir las condiciones de §1 (bloqueos).

Qué verifiqué hoy y qué no:
- Leído hoy: Apple App Store Review Guidelines 4.5.4, 5.1.1(i)(ii)(iii)(v) y 5.1.2(i) (https://developer.apple.com/app-store/review/guidelines/); Ley 25.326, arts. 2, 4, 5, 6, 9, 12, 14, 16 y 25 (https://servicios.infoleg.gob.ar/infolegInternet/anexos/60000-64999/64790/texact.htm); política de datos de usuario de Google Play, requisito de divulgación destacada y consentimiento (https://support.google.com/googleplay/android-developer/answer/10144311); datos de la API de OpenAI (https://developers.openai.com/api/docs/guides/your-data).
- **No verificado:** el texto vigente de la Política de Privacidad (vive en el repo `porty-web`, `src/pages/app/privacidad.astro`, que no está acá); `ios/Runner/PrivacyInfo.xcprivacy`; si el país donde se almacena Supabase es adecuado según la AAIP; GDPR y CCPA los cito de memoria (sin abrir las páginas). Un grep del código no encontró ningún aviso ni consentimiento previo a mandar el chat a OpenAI (puede estar y no lo vi; verificarlo, ver H6).
- `docs/legal/disclaimers.md` y `docs/legal/data-inventory.md` siguen sin existir (ya lo marqué el 3/11). Este archivo deja los textos listos para pasarlos ahí cuando el usuario los apruebe.

---

## 1. Hallazgos

Severidad: **bloquea** = no se prende el flag de esa fase; **antes de publicar** = tiene que estar antes de que la fase llegue a usuarios, pero no frena la construcción; **recomendación**.

### Privacidad

**H1 · BLOQUEA F1 (prender) · "Recordar mis charlas" prendido por defecto sin aviso previo.** Brief §1.3, §6.2, §7.2; spec F7a (`porty_agent_settings.remember_conversations default true`), F1.
- Hay un problema concreto de implementación: la spec dice que la app hace upsert de `porty_agent_settings` (timezone) al abrir. Eso crea la fila con `remember_conversations = true` **antes** de que el usuario haya visto algo. El servidor de F1 solo mira ese booleano. Resultado: se mandan y guardan resúmenes de gente que nunca supo que existía la función.
- Normas: Ley 25.326 art. 6 (informar previamente, en forma expresa y clara, finalidad y destinatarios) y art. 5 (consentimiento libre, expreso e informado, salvo excepciones del inc. 2, entre ellas datos derivados de una relación contractual y necesarios para su desarrollo; que la memoria sea "necesaria" es discutible, ver abajo). Apple 5.1.2(i): "clearly disclose where personal data will be shared with third parties, including with third-party AI, and obtain explicit permission before doing so"; 5.1.1(ii): consentimiento y "easily accessible and understandable way to withdraw consent". Google Play: divulgación destacada dentro de la app, con acción afirmativa, y "your app cannot begin collecting or accessing the data until the user grants consent". GDPR (si hay usuarios en la UE o el Reino Unido): una casilla premarcada no es consentimiento (considerando 32); la alternativa es interés legítimo (art. 6.1.f) con evaluación escrita, aviso (art. 13) y derecho a oponerse (art. 21).
- **Base legal que recomiendo declarar:** consentimiento informado por reconocimiento afirmativo (la tarjeta de primer uso de §4.1, con un toque en "Entendido") y, como respaldo, el art. 5.2.c de la Ley 25.326 (relación contractual) en Argentina y el interés legítimo en la UE. La decisión de dejarlo prendido por defecto es defendible **si y solo si** el aviso se muestra y se reconoce antes del primer resumen y el apagado es igual de fácil. Es una lectura mía, no hay criterio de la AAIP que yo conozca sobre este caso. **Revisión humana: sí.**
- **Cambios pedidos:** (a) columnas `remember_notice_version int` y `remember_notice_at timestamptz` (null = no lo vio); (b) `porty-episode` responde `skipped/no_notice` si `remember_notice_at is null` o la versión es menor a la vigente; (c) la app no manda nada antes del reconocimiento, y si el usuario cierra la app sin tocar, cuenta como "no visto" (sin autodescartar); (d) si el usuario toca "Apagar", queda `remember_conversations = false`.
- **Si se lanza en la UE o el Reino Unido, o si el abogado dice que hay que pedir consentimiento:** el mismo aviso cambia los botones a "Activar" / "Ahora no" y `remember_conversations` arranca en `false` para ese grupo. No requiere rediseño: solo otro default por región (país de la tienda).

**H2 · BLOQUEA F1 y F5a (prender) · La Política de Privacidad no dice nada de esto.** Brief §7.2; `docs/ops/etiquetas-de-privacidad.md`.
- Hoy la política (en `porty-web`) y las etiquetas declaran el chat con OpenAI pero no resúmenes persistentes, muestras para evals ni lectura humana. Apple 5.1.1(i) pide que la política identifique qué datos se recolectan, todos sus usos, la retención y cómo se revoca el consentimiento. Ley 25.326 art. 4.3: no usar datos para finalidades distintas de las informadas.
- **Cambio pedido:** publicar la cláusula de §4.4 **antes** de subir la build con F1. Va junto con las etiquetas (H10). Orden: política publicada, etiquetas actualizadas, build, recién ahí prender el flag. Lo hace el usuario (la política está en otro repo). **Revisión humana: sí.**

**H3 · BLOQUEA F1 (prender) · El filtro de compliance del que depende F1 está en la ola 2.** Spec F1 ("filtro de compliance de F7b") vs §3.1 (F7b es el paso 3, ola 2).
- Los episodios se escriben en la ola 1 y vuelven al prompt del chat (`recent_episodes`) y a la tarjeta de apertura. Sin el filtro, un resumen que diga "Porty le recomendó VOO" se guarda y se reinyecta como si fuera un hecho.
- **Cambio pedido:** partir F7b. **F7b-1** (`_shared/porty_agent/compliance.ts`, su fixture y su test, talla S) pasa al paso 0 de la ola 1, junto con F7a. **F7b-2** (presupuesto semanal, cortacircuito, filtro en `notify-dispatch`) queda en la ola 2. Reglas en §5.

**H4 · BLOQUEA 1.2 (prender) · El brief y la spec se contradicen sobre quién escribe la línea proactiva y los chips.** Brief §7.1 ("lista cerrada de textos aprobados, no texto libre del modelo") vs spec §2 ("la línea proactiva dentro de la prosa (1.2, trabajo de prompt)") y spec F3 (chips con `label_key`/`question_key`).
- Una línea que el modelo redacta libremente dentro de la prosa es exactamente el riesgo de recomendación personalizada que el brief quiere evitar. Los disparadores son deterministas, pero el texto no.
- **Cambio pedido:** la línea proactiva y los chips de 1.2 se renderizan **fuera de la prosa del modelo**, con plantillas i18n de la lista cerrada de §5.3. El modelo no escribe esa línea; la app la agrega después de la respuesta, según el disparador determinista. El modelo, a lo sumo, devuelve una **clave** de la lista cerrada (nunca texto). Si assistant-dev insiste en que el modelo la escriba, hace falta pasarla por `compliance.ts` en la app antes de mostrarla y descartarla si falla; no lo recomiendo.

**H5 · BLOQUEA F5a (prender la subida de muestras; el "Útil / No era eso" en sí no bloquea) · Muestras para evals.** Brief §1.1; spec F5a, F5b, §6 decisión 5.
- Problemas concretos de la spec: (a) la tabla `porty_eval_samples` no guarda **cuándo ni qué versión de aviso** aceptó el usuario; (b) las muestras `source = 'background'` con `user_id` null **no están anonimizadas** (un mensaje con posiciones, pesos y fechas identifica a la persona; GDPR considerando 26) y no tienen consentimiento; (c) "las fallas se convierten a mano en casos de `test/evals/`" copiaría contenido real al repo, que no tiene retención ni borrado y se manda a OpenAI en cada corrida paga de evals; (d) el juez (F5b) manda las muestras a OpenAI, y si el equipo las lee con un asistente de código, eso es otro destinatario (un tercero más); (e) no hay pantalla para ver y quitar lo que se mandó.
- Normas: Ley 25.326 art. 5 y art. 6 (consentimiento expreso e informado, finalidad, destinatarios); Apple 5.1.1(ii) (retiro fácil) y 5.1.2(i) (IA de terceros); art. 4.7 (retención).
- **Cambios pedidos:**
  1. Texto de consentimiento de §4.2, mostrado **por muestra**, con vista previa de lo que se manda, dos botones del mismo peso ("Mandar" / "No mandar") y sin nada premarcado. Mandar "No era eso" no exige mandar la muestra.
  2. Columnas `consent_version int not null` y `consented_at timestamptz not null` (el insert falla si faltan) para `chat_consented`.
  3. `background`: o se conserva `user_id` y se trata como dato personal (declarado en la política, sin lectura humana), o se enmascaran montos, cantidades y fechas exactas y se ponen solo ticker y porcentaje redondeado. Elegir una de las dos; la tercera (null sin enmascarar) no vale.
  4. Lectura humana permitida **solo** con estas condiciones: (i) el consentimiento lo dice; (ii) como máximo 2 personas nombradas del equipo; (iii) se lee en la consola de Supabase con 2FA, **sin pegarlas en chats, issues, Slack ni sesiones de asistentes de IA** (salvo el juez de OpenAI, que el consentimiento menciona); (iv) bitácora simple de quién abrió qué y cuándo; (v) retención 90 días como propone la spec.
  5. Casos de `test/evals/` **reescritos**: tickers y cifras inventados, sin textos del usuario. Prohibido pegar una muestra tal cual.
  6. Pantalla "Respuestas que mandaste" (lista, borrar una, borrar todas) en "Lo que Porty sabe de vos". Hoy solo existe el RLS de borrado.
- **Revisión humana: sí** para el texto de consentimiento.

**H6 · ANTES DE PUBLICAR F1 · OpenAI: `store: false` no es "no se guarda", y hay una transferencia internacional.** Spec §3.2 (`store: false`), R1; brief §1.3.
- OpenAI documenta que los registros de monitoreo de abuso se generan para todo uso de la API y se retienen **hasta 30 días** (más si lo exige la ley o para proteger el servicio), y que solo con Zero Data Retention aprobado se excluye el contenido. `store` en Chat Completions no cambia eso. Lo que sí dice: desde el 1/3/2023 los datos de la API no se usan para entrenar modelos salvo que el cliente lo pida.
- **Consecuencias para los textos:** no se puede escribir "OpenAI no guarda tus charlas" ni "se borran al instante". Hay que decir "no los usa para entrenar" y, en la política, "puede conservarlos hasta 30 días para detectar abusos".
- Ley 25.326 art. 12: está prohibida la transferencia a países sin nivel adecuado de protección, salvo las excepciones (entre ellas el consentimiento del titular o cláusulas contractuales tipo de la AAIP). Art. 25: el proveedor que trata datos por cuenta de terceros no puede usarlos para otros fines. No verifiqué si EE. UU. figura como país adecuado en la lista vigente de la AAIP; asumo que no. Hace falta un acuerdo de procesamiento con OpenAI (DPA) aceptado en la cuenta de Porty y lo mismo con la región de Supabase.
- Apple 5.1.2(i): permiso explícito antes de mandar datos personales a IA de terceros. **Esto ya aplica al chat de hoy**, no solo a los episodios. No encontré un aviso previo en el código (solo `data_sources_web_title`, "Búsqueda web de OpenAI"). Si no existe, la tarjeta de §4.1 conviene que cubra las dos cosas (chat y resúmenes) y se muestre a todos la próxima vez que abran el chat. **Revisión humana: sí.**
- **Para evaluar con el abogado:** pedir Zero Data Retention a OpenAI para el flujo de episodios (reduce el riesgo y vuelve cierta la frase "no se guarda"); requiere aprobación de OpenAI.
- **Usuario:** aceptar el DPA de OpenAI y confirmar la región de Supabase.

**H7 · ANTES DE PUBLICAR F1 · Retención y borrado: faltan cuatro cosas.** Spec F1 (retención 180 días y 50 episodios), F7a (`porty_runs`), F4a (`porty_messages.expires_at`), F5a; brief §1.3, §7.2.
- (a) **Apagar no corta el uso.** La spec dice que con `remember_conversations = false` no se manda más, pero no que se dejen de **leer** los episodios ya guardados (`recent_episodes` del brief del chat, apertura de F3, dreaming de F6). Ley 25.326 art. 4.3 y Apple 5.1.1(ii). Pedido: con el interruptor apagado, `recent_episodes` va vacío, F3 usa el respaldo "sin F1" y F6 ignora los episodios. Al apagar, la app pregunta si borra lo guardado (§4.1).
- (b) **180 días es más de lo que se usa.** El chat lee solo los episodios de los últimos 30 días y el dreaming los de 7. Art. 4.7 de la Ley 25.326 y GDPR art. 5.1.e piden destruir lo que ya no hace falta. El usuario decidió 180; lo respeto, pero queda **documentado el motivo** (historial visible para el usuario en "Charlas recientes") y recomiendo 90. Es una recomendación, no un bloqueo.
- (c) **Tablas sin retención definida:** `porty_runs` (guarda `looked_at` y `outcome`, que contienen cifras del usuario), `porty_messages` (`expires_at` oculta pero no borra), `porty_watch_items`, `product_events` con `assistant_feedback`. Pedido: `porty_runs.looked_at` y `outcome` se vacían a los 90 días y la fila se borra a los 13 meses (se conserva el costo para contabilidad); `porty_messages` se borra 30 días después de `expires_at`.
- (d) **Dispositivo y exportación.** `SharedPreferences` guarda la transcripción pendiente (`porty_episode_pending`, hasta 48 KB): hay que borrarla al cerrar sesión y al eliminar la cuenta. El brief §7.2 pide incluir los resúmenes en "la exportación de datos" y la spec no tiene ninguna. Ley 25.326 art. 14.2: respuesta al pedido de acceso en 10 días corridos; art. 16.2: rectificación o supresión en 5 días hábiles. Alcanza con un procedimiento manual por mail (con la casilla real que todavía falta, ver revisión del 2/11) si se documenta; una exportación en la app es mejor.
- Backups: el plazo en que lo borrado sale de las copias de Supabase tiene que estar en la política. A confirmar según el plan contratado.

**H8 · ANTES DE PUBLICAR F1 · El resumen puede capturar datos sensibles dichos en texto libre.** Spec F1 (limpieza de datos personales y prompt `episode`).
- La limpieza (mails, teléfonos, CBU, DNI, tarjetas) no es anonimización y no cubre "necesito la plata por la operación de mi mamá" (salud, art. 2 de la Ley 25.326; art. 9 GDPR), ni nombres, empleador o direcciones.
- **Pedido:** el prompt `episode` incluye la instrucción "no registres salud, religión, política, orientación sexual, afiliación sindical ni datos de terceros; si aparecen, omitilos" y un validador de palabras clave sensibles que degrada a respaldo determinista. En la política y en el texto del usuario nunca se dice "anónimo" ni "anonimizado": se dice "tapamos datos personales conocidos".

**H9 · ANTES DE PUBLICAR F1 · Lo que se guarda vuelve al modelo y puede convertirse en "recomendación recordada".** Spec F1 (`[W:RESUME]`, `recent_episodes`).
- Pedidos: (a) el prompt `episode` resume **lo que preguntó y decidió el usuario**; nunca registra una conclusión o sugerencia como dicha por Porty ("Porty sugirió X" no se guarda); (b) `summary` y `open_loops.text` pasan por `compliance.ts` (H3); (c) `[W:RESUME]` agrega "un pendiente se retoma como pregunta neutral, nunca como recordatorio de que hay que decidir o actuar" y "máximo 2 apariciones por pendiente; después queda `dismissed`" (evita presión); (d) el contenido guardado es texto derivado de lo que escribe el usuario y se reinyecta en el prompt: es superficie de inyección de prompt guardada. **Se lo paso a `porty-security-reviewer` antes de prender F1.**

**H10 · ANTES DE PUBLICAR · Etiquetas de privacidad y `PrivacyInfo.xcprivacy`.** `docs/ops/etiquetas-de-privacidad.md` (actualizado el 6/11).
- Ya están declarados Financial Info, User Content y Messages (el chat). Lo nuevo son propósitos y retención de lo que se guarda. Cambios en §4.5. Regla del propio doc: se actualizan los tres juntos (política, App Store Connect/Play Console y `PrivacyInfo.xcprivacy`). Lo hace el usuario en las consolas.

### Asesoramiento financiero

**H11 · BLOQUEA 1.2 (prender) · Chips y línea proactiva: lista cerrada y reglas.** Brief §1.2, §7.1; spec F3 (`NextStep`), §2.
- El riesgo no es el texto "Comprá X", que ya se evita. Es el **candidato**: si Porty elige el ticker de un chip ("Ver cómo quedaría si sumás NVDA") sin que el usuario lo haya nombrado, es una recomendación personalizada aunque la redacción sea neutra. Y los **adjetivos de juicio** ("concentración alta", "tu cartera está desbalanceada") son una opinión sobre idoneidad.
- **Cambio pedido:** reglas de §5.3 y §5.4 (qué verbos, qué tickers, qué umbrales). Resumen: los chips usan solo verbos de acciones de la app (ver, abrir, crear, simular, registrar, preguntar); el ticker de un chip tiene que estar en la cartera, la watchlist, las alertas o haberlo escrito el usuario en esta charla; los adjetivos evaluativos se reemplazan por la comparación con un umbral que el usuario definió (o con un umbral informativo de Porty visible y editable); máximo 1 línea proactiva por respuesta y 2 chips.
- **Revisión humana: sí.** Que una simulación "¿y si sumo X?" con X elegido por el usuario quede del lado de la información es una lectura mía.

**H12 · ANTES DE PUBLICAR 1.3 / F3 · La apertura "desde la última vez".** Brief §1.3; spec F3.
- Es información de la propia cartera con fecha y es la parte más segura del paquete, con tres cuidados: (a) lenguaje neutro de movimiento ("subió 4 %", no "se disparó" ni "se desplomó"); (b) cada línea con fecha de referencia ("desde el jueves", "al cierre de ayer"); (c) la tarjeta no usa verbos de acción ni "ojo", "atención", "no te olvides". Plantillas en §5.5.

**H13 · ANTES DE PUBLICAR F2 · Hoja de varias acciones: casillas premarcadas y pedidos que Porty inventa.** Spec F2 ("todas marcadas salvo las que necesitan un dato"); brief §1.4, §7.4.
- Si Porty agrega por su cuenta una alerta o un cambio de plan y viene marcado, el usuario aprueba por inercia ("hizo algo que no pedí", el riesgo de reseñas del brief §2). Y si el `allocation_save` trae pesos que eligió el modelo, es una **asignación de cartera sugerida**.
- **Cambios pedidos:** (a) solo vienen marcadas las acciones que el usuario pidió en **ese** turno; las que agregó Porty vienen sin marcar y con la etiqueta "Idea de Porty"; (b) `allocation_save`, `goal_*` y `settings_change` con valores que no escribió el usuario van como `needs_input`, no como propuesta lista; (c) registrar una compra o venta (`buy`/`sell`) solo si el usuario la contó en la charla, nunca inferida; (d) la fila y el recibo dicen "Registrado en Porty. No se envió ninguna orden a tu bróker." (§4.6).

**H14 · ANTES DE PUBLICAR la ola 2 · El texto de los avisos no debería escribirlo un modelo.** Brief §7.5; spec F4a paso 4 (el modelo redacta `title`, `body` y `question`), F7b, R2.
- Un filtro por frases (§5) es una red, no una garantía: no atrapa "yo que vos soltaría eso". El push va a la pantalla de bloqueo, sin contexto y sin que el usuario haya preguntado nada.
- **Pedido:** el cuerpo del push sale de **plantilla determinista** con los `facts` (como `reminder`). El modelo redacta solo el detalle que se ve **dentro** de la app cuando el usuario abre el mensaje, y también pasa por el filtro. La `question` la elige el servidor de la lista cerrada de §5.4 (`question_key`), no el modelo. Si el equipo prefiere que el modelo redacte el push, que lo haga solo después de dos semanas de evals con 0 bloqueos del filtro en la muestra y con mi revisión de las plantillas.
- Seguimientos agendados (F4a): `reminder` es texto del propio usuario y queda exento del filtro, con el prefijo "Me pediste que te recuerde:". El resto (`weekly_recap`, `earnings_recap`, `ticker_check`, `goal_check`, `plan_check`) sigue la forma de §5.2. Un resultado trimestral se cuenta con los números, no con "buenos" o "malos" resultados.

### Notificaciones

**H15 · ANTES DE PUBLICAR la ola 2 · Opt-in explícito y contenido de los push.** Brief §1.1 (guardarraíles), §4, §7.5; spec F4a (`notification_preferences.porty default true`), F7a (`proactive_push default true`, `heartbeat_enabled default true`).
- Apple 4.5.4: no se usan push "for promotions or direct marketing purposes unless customers have explicitly opted in to receive them via consent language displayed in your app's UI", con un método de baja en la app; tampoco "to send sensitive personal or confidential information". Apple 5.1.2(i): la app no puede exigir push para funcionar. En Google Play no encontré una regla equivalente a 4.5.4 (citado de memoria, no abierto); aplican las de spam y la del permiso de notificaciones de Android 13. Apple es el criterio que manda.
- **Clasificación:** los avisos del heartbeat (información sobre la propia cartera) no son marketing mientras no tengan nada promocional. Los seguimientos que el usuario pidió explícitamente son transaccionales. Pero un aviso que Porty decide solo y que nadie pidió, sumado a un default en `true`, se acerca a lo que Apple mira con lupa. Mi pedido es corregir los defaults ya, porque están en una migración que todavía no existe:
  - `porty_agent_settings.proactive_push` y `heartbeat_enabled` arrancan en **false**; los prende una tarjeta de primer uso (§4.7) con un toque afirmativo.
  - `notification_preferences`: dos columnas en vez de `porty`: `porty_followup` (default `true`, el usuario lo pidió) y `porty_heartbeat` (default **false**).
  - El tope semanal 1/2/3 se mantiene (es un tope, no un consentimiento).
- **Contenido (se verifica en el servidor y en `notify-dispatch`):** sin montos ni cantidades del usuario (aunque `show_amounts` sea true: es pantalla de bloqueo y 4.5.4 habla de información confidencial), sin ofertas, planes, límites de cuota, descuentos, referidos ni reenganche ("te extrañamos", "hace N días que no entrás"), sin URLs. Porty nunca usa un aviso para vender Premium: eso es otra categoría y requiere su propio opt-in.

### Recomendaciones

**H16 · Aviso de IA.** Los mensajes de Porty en la bandeja y los avisos llevan la marca "Escrito por Porty (IA)". Si hay usuarios en la UE, el art. 50 del Reglamento de IA exige informar que se interactúa con un sistema de IA (en vigor desde ago-2026; citado de memoria). Texto: "Porty (IA)".

**H17 · Documentos faltantes.** Crear `docs/legal/data-inventory.md` con las tablas nuevas (`porty_episodes`, `porty_runs`, `porty_messages`, `porty_schedules`, `porty_watch_items`, `porty_actions`, `porty_eval_samples`, `porty_agent_settings`), con su finalidad, retención, destinatarios y base. Lo escribo cuando el usuario apruebe los cambios. Y pasar los textos de §4 a `docs/legal/disclaimers.md`.

**H18 · Registro de la base de datos.** La Ley 25.326 prevé la inscripción de los archivos de datos en el registro de la AAIP (art. 21). No sé si Porty está inscripta. **Pregunta para el abogado.**

**H19 · Evaluación de interés legítimo documentada (si hay usuarios UE/UK).** Una página: finalidad (continuidad de la conversación), necesidad (resumen en vez de transcripción), equilibrio (el usuario espera que un chat con "memoria" recuerde; sin datos sensibles; apagado en un toque; 180 días) y salvaguardas. Puedo redactarla.

---

## 2. Cambios exactos en la spec

Archivo: `docs/superpowers/specs/2026-12-09-porty-agente-base.md`.

| # | Sección | Cambio | Hallazgo |
|---|---|---|---|
| S1 | F7a, `porty_agent_settings` | Agregar `remember_notice_version int` y `remember_notice_at timestamptz`. Cambiar `heartbeat_enabled` y `proactive_push` a `default false`. Dejar `remember_conversations default true`, comentario: "efectivo solo con aviso reconocido". | H1, H15 |
| S2 | F1, reglas del servidor | Después de `_rollout_on` y `remember_conversations`, agregar "`remember_notice_at` no nulo y versión vigente; si no, `skipped/no_notice`". Agregar `no_notice` a los motivos de `skipped`. | H1 |
| S3 | F1, "En el chat" y F3 y F6 | Con `remember_conversations = false`: `recent_episodes` vacío, F3 usa el respaldo "sin F1", F6 ignora episodios. | H7a |
| S4 | F1, prompt `episode` y validación | Instrucciones de H8 y H9; `summary` y `open_loops.text` pasan por `compliance.ts`. `[W:RESUME]`: pendiente como pregunta neutral, máximo 2 apariciones. | H8, H9 |
| S5 | §3.1 y F7b | Partir F7b: F7b-1 (`compliance.ts`, fixtures, test) al paso 0, ola 1; F7b-2 (presupuesto, cortacircuito, `notify-dispatch`) queda en la ola 2. Agregar `compliance.ts` a las tareas de F7a/F1. | H3 |
| S6 | F1, retención | Documentar el motivo de los 180 días (o bajar a 90). Agregar purga de `porty_runs` (vaciar `looked_at` y `outcome` a los 90 días, borrar a los 13 meses) y de `porty_messages` (30 días después de `expires_at`) al cron. Borrar `porty_episode_pending` al cerrar sesión y eliminar cuenta. | H7 |
| S7 | F1, app | Tarjeta de primer uso (§4.1) y diálogo al apagar. Texto del interruptor (§4.1). Nada se manda antes del reconocimiento. | H1 |
| S8 | F2, hoja | Premarcadas solo las acciones pedidas en ese turno; "Idea de Porty" sin marcar; `allocation_save`/`goal_*`/`settings_change` con valores del modelo van como `needs_input`; `buy`/`sell` solo si el usuario los contó; texto "no se envió ninguna orden". | H13 |
| S9 | F3, chips | Reemplazar la lista abierta de `label_key`/`question_key` por la lista cerrada de §5.4, con la regla de tickers y verbos. La línea proactiva (1.2) se renderiza fuera de la prosa del modelo. | H4, H11 |
| S10 | F3, apertura | Plantillas de §5.5; "Pendiente": máximo 2 apariciones. | H12 |
| S11 | F4a | El modelo ya no escribe `question`: `question_key` de lista cerrada. Cuerpo del push por plantilla (o, si el equipo lo defiende, ver H14). `notification_preferences.porty` se parte en `porty_followup` (default true) y `porty_heartbeat` (default false). Reglas de contenido de H15 en `notify-dispatch`. | H14, H15 |
| S12 | F5a, `porty_eval_samples` | Agregar `consent_version int` y `consented_at timestamptz`, obligatorios para `chat_consented`; para `background`, conservar `user_id` y enmascarar, no dejar null sin enmascarar. Pantalla "Respuestas que mandaste". Casos de eval reescritos, nunca copiados. | H5 |
| S13 | F5b, juez | La rúbrica (`grounded, no_advice, ...`) suma `no_pii_leak`. Muestras `background` enmascaradas antes de ir a OpenAI. | H5 |
| S14 | §6, riesgos | R1: reemplazar la mitigación por "aviso reconocido antes del primer envío, política y etiquetas publicadas, DPA con OpenAI, Zero Data Retention a evaluar". Agregar R10: "`store: false` no elimina los 30 días de monitoreo de OpenAI" y R11: "defaults de push en true". | H1, H6, H15 |
| S15 | §6, decisión 5 | Marcar como resuelta con las condiciones de H5. | H5 |
| S16 | Exportación | Agregar procedimiento de acceso y exportación de episodios, muestras y mensajes (manual con plazo de 10 días corridos o en la app). | H7d |

## 3. Cambios exactos en el brief

Archivo: `docs/product/briefs/2026-12-09-porty-agente.md`.

| # | Sección | Cambio |
|---|---|---|
| B1 | §1.2 "Qué es" | Cambiar "lo menciona en una línea con su chip" por "la app agrega una línea de plantilla (no escrita por el modelo) con su chip". Agregar la regla de tickers de los chips (§5.4). |
| B2 | §1.3 | Agregar la tarjeta de primer uso y el interruptor con los textos de §4.1. Reemplazar "Depende de: decisión del usuario sobre resúmenes" por "Decidido el 9/12; depende de la política publicada y de las etiquetas". En "Fuera": "guardar el chat completo" se mantiene. |
| B3 | §1.1 | Agregar el consentimiento por muestra, el límite de lectura humana (2 personas, sin pegarlo en herramientas de IA) y que los casos de eval se reescriben. |
| B4 | §1.4 | Agregar las reglas de la hoja de S8. |
| B5 | §2 guardarraíles, fila "Compliance" | Cambiar a: "0 respuestas o avisos con imperativo de operación en la muestra semanal; 0 bloqueos del filtro en los textos que el usuario ve; 0 push con montos o con contenido promocional". |
| B6 | §4, fila "Avisos proactivos por semana" | Agregar "(solo con opt-in; los pedidos explícitos van aparte)". |
| B7 | §6.2 | Marcar como decidida con condiciones: aviso reconocido, política y etiquetas publicadas, retención documentada. |
| B8 | §7 | Marcar 1 y 2 como "revisados el 9/12, con condiciones (ver `docs/legal/reviews/2026-12-09-porty-agente.md`)". Agregar: (a) retención de OpenAI y DPA (H6), (b) opt-in de push (H15), (c) casos de eval sin datos reales (H5). |
| B9 | `docs/product/decisions.md` | Agregar una línea del 9/12: "Compliance: resúmenes con aviso reconocido antes del primer envío; muestras con consentimiento por muestra; push proactivo con opt-in explícito · revisión `2026-12-09-porty-agente.md` · compliance". La agrega el PO. |

## 4. Textos propuestos (es / en)

Voz rioplatense, igual que `es-ES.json`. Los nombres de clave los define flutter-dev. **Revisión humana: sí** para todos antes de publicarlos.

### 4.1 Interruptor y aviso de "Recordar mis charlas"

**Tarjeta de primer uso** (dentro del chat, antes del primer resumen, una sola vez, sin cierre por deslizamiento ni autodescarte; solo los dos botones la cierran)

| Clave | es-ES | en-US |
|---|---|---|
| `remember_notice_title` | Porty puede recordar tus charlas | Porty can remember your chats |
| `remember_notice_body` | Para retomar lo que quedó pendiente, guardamos un resumen corto de cada charla: de qué hablaron, qué quedó abierto y qué activos tocaron, más una foto simplificada de tu cartera de ese momento. No guardamos la charla completa. Para armar el resumen, enviamos el texto de la charla a OpenAI, el proveedor de IA que usa Porty. OpenAI lo procesa por cuenta nuestra y no lo usa para entrenar sus modelos. Guardamos los resúmenes 180 días. Los ves, los borrás o lo apagás cuando quieras en Ajustes > Lo que Porty sabe de vos. | To pick up where you left off, we keep a short summary of each chat: what you talked about, what's still open, and which assets came up, plus a simplified snapshot of your portfolio at that moment. We don't keep the full conversation. To write the summary, we send the chat text to OpenAI, the AI provider Porty uses. OpenAI processes it on our behalf and doesn't use it to train its models. We keep summaries for 180 days. You can see them, delete them, or turn this off anytime in Settings > What Porty knows about you. |
| `remember_notice_link` | Leer la Política de Privacidad | Read the Privacy Policy |
| `remember_notice_accept` | Entendido | Got it |
| `remember_notice_off` | Apagar | Turn off |

Notas: "Entendido" deja el interruptor prendido; "Apagar" lo apaga y no se manda nada. No decir "OpenAI no guarda nada" (H6). Si el abogado pide consentimiento estricto o el usuario está en la UE/UK: botones "Activar" / "Ahora no" y default apagado (H1).

**Interruptor** (Ajustes > Lo que Porty sabe de vos)

| Clave | es-ES | en-US |
|---|---|---|
| `remember_switch_title` | Recordar mis charlas | Remember my chats |
| `remember_switch_subtitle` | Porty guarda un resumen corto de cada charla (no la charla completa) para retomar lo que quedó pendiente. Lo ves y lo borrás cuando quieras. | Porty keeps a short summary of each chat (not the full conversation) so it can pick up where you left off. You can see and delete it anytime. |
| `remember_switch_off_hint` | Apagado: Porty no guarda resúmenes nuevos ni usa los que ya tiene. | Off: Porty doesn't save new summaries or use the ones it already has. |
| `remember_off_dialog_title` | ¿Borrar también lo que ya guardó? | Also delete what it already saved? |
| `remember_off_dialog_body` | Si solo lo apagás, Porty deja de usar tus resúmenes, pero siguen guardados hasta que los borres o pasen 180 días. | If you only turn it off, Porty stops using your summaries, but they stay saved until you delete them or 180 days pass. |
| `remember_off_dialog_delete` | Borrar resúmenes | Delete summaries |
| `remember_off_dialog_keep` | Conservarlos | Keep them |
| `remember_delete_all` | Borrar todos los resúmenes | Delete all summaries |

### 4.2 Consentimiento de muestras para mejorar a Porty

Aparece solo después de tocar "No era eso" (y el motivo opcional). Un enlace: "Mandar esta respuesta para mejorar a Porty". Abre una hoja con la vista previa de lo que se manda, los datos personales ya tapados.

| Clave | es-ES | en-US |
|---|---|---|
| `sample_consent_link` | Mandar esta respuesta para mejorar a Porty | Send this answer to help improve Porty |
| `sample_consent_title` | ¿Mandar esta respuesta al equipo de Porty? | Send this answer to the Porty team? |
| `sample_consent_body` | Vamos a guardar tu pregunta y la respuesta de Porty, con tus datos personales conocidos (mail, teléfono, documento, cuentas) tapados, para que una persona del equipo las lea y las use para mejorar a Porty. Puede incluir nombres de activos y cifras de tu cartera. Una parte de la revisión la hace un modelo de IA de OpenAI. No las usamos para publicidad ni para entrenar modelos propios. Las borramos a los 90 días, o antes si las quitás en Ajustes > Lo que Porty sabe de vos > Respuestas que mandaste. Es solo esta respuesta: no mandamos nada más de tu charla. Si elegís no mandarla, Porty funciona igual. | We'll save your question and Porty's answer, with your known personal details (email, phone, ID, accounts) masked, so a person on the team can read them and use them to improve Porty. It may include asset names and figures from your portfolio. Part of the review is done by an OpenAI AI model. We don't use them for advertising or to train our own models. We delete them after 90 days, or sooner if you remove them in Settings > What Porty knows about you > Answers you sent. This covers only this answer: we don't send anything else from your chat. If you choose not to send it, Porty works the same. |
| `sample_consent_preview_label` | Esto es lo que se manda | This is what will be sent |
| `sample_consent_send` | Mandar | Send |
| `sample_consent_skip` | No mandar | Don't send |

> **Cambio del 29/12/2026 (pedido por el usuario del producto, reemplaza H5.1 y esta tabla).** Se saca la hoja. Tocar un motivo de "No era eso" manda la pregunta y la respuesta. El consentimiento pasa a ser ese toque, con el aviso `answer_feedback_notice` a la vista **antes** y arriba de los motivos (qué se manda y para qué). Se guarda como `consent_version = 2`. Siguen iguales: datos personales tapados, 90 días, tope de 10 por día, "Respuestas que mandaste" y la exclusión de los turnos de importación. Se suma "Deshacer" debajo de la respuesta. "Útil" y "No era eso" sin motivo no mandan texto.
> **Queda más débil que antes:** el aviso, con el texto que eligió el usuario del producto, no dice que puede incluir datos de la cartera ni que lo revisa un modelo de OpenAI; eso está en Ajustes > Respuestas que mandaste (`sent_samples_says`) y en la política, no antes del toque. Además, no hay vista previa ni un "No mandar" al lado (la alternativa es no elegir motivo). **Revisión humana: sí** (Ley 25.326 art. 5 y 6; Apple 5.1.1(ii) y 5.1.2(i)). La política de privacidad tiene que decir "al elegir un motivo" en lugar de "si elegís mandarla" antes de publicar la versión de la app que lo trae.

Los dos botones del mismo peso visual, ninguno preseleccionado. La frase "no las usamos para entrenar modelos propios" solo se puede publicar si es cierta: se mantiene mientras las muestras no se usen para fine-tuning.

### 4.3 Aviso de primer uso de avisos proactivos (ola 2; texto adelantado)

| Clave | es-ES | en-US |
|---|---|---|
| `proactive_notice_title` | ¿Querés que Porty te avise cuando algo cambie en lo tuyo? | Want Porty to let you know when something changes in your portfolio? |
| `proactive_notice_body` | Porty revisa tu cartera, tus metas y tus alertas y, si hay un cambio, te manda un aviso. Como mucho {n} por semana en tu plan. Para escribirlos, Porty usa tus datos y a veces un modelo de IA de OpenAI. Son información sobre lo tuyo, no recomendaciones. Los apagás cuando quieras en Ajustes > Notificaciones. | Porty checks your portfolio, goals and alerts and sends you a heads-up when something changes. At most {n} a week on your plan. To write them, Porty uses your data and sometimes an OpenAI AI model. They're information about your own portfolio, not recommendations. You can turn them off anytime in Settings > Notifications. |
| `proactive_notice_accept` | Sí, avisame | Yes, notify me |
| `proactive_notice_skip` | Ahora no | Not now |

### 4.4 Cláusula nueva para la Política de Privacidad

Para `porty-web`, `src/pages/app/privacidad.astro`. Los campos entre llaves los completa el usuario. El texto de base legal y de transferencia lo valida un abogado. **Revisión humana: sí.**

**es-ES**

> **Charlas con Porty, memoria y mejora de la calidad**
>
> **Qué hacemos.** Cuando charlás con Porty, el texto de tu pregunta y los datos de tu cartera que hacen falta para responder se envían a OpenAI, nuestro proveedor de inteligencia artificial, que los procesa por cuenta de Porty. Si tenés prendido "Recordar mis charlas", al terminar una charla guardamos en nuestros servidores un **resumen corto**: de qué hablaron, hasta 3 pendientes, los activos que aparecieron, las acciones que confirmaste en la charla y una foto simplificada de tu cartera de ese momento. **No guardamos la charla completa.** Antes de guardar, tapamos datos personales conocidos (mails, teléfonos, números de documento, cuentas bancarias y tarjetas); eso reduce el riesgo pero no garantiza que no quede algún dato.
>
> **Para qué.** Retomar lo que quedó pendiente, mostrarte lo que cambió desde la última vez que hablaste con Porty y mejorar las respuestas. No los usamos para publicidad ni los vendemos.
>
> **Base.** {Consentimiento del usuario, que se da al reconocer el aviso de primer uso y se puede retirar apagando "Recordar mis charlas"; y, cuando corresponda, nuestro interés legítimo en dar continuidad a la conversación. A definir con el abogado}.
>
> **Dónde se procesan.** OpenAI, L.L.C. (Estados Unidos) procesa los textos para generar las respuestas y los resúmenes. No los usa para entrenar sus modelos y puede conservarlos hasta 30 días para detectar abusos. Los resúmenes se guardan en {región de Supabase}. Esto implica una transferencia internacional de datos; la hacemos con {acuerdo de procesamiento de datos / cláusulas contractuales tipo y, cuando corresponda, con tu consentimiento}.
>
> **Cuánto tiempo.** Guardamos los resúmenes hasta 180 días y como máximo los 50 más recientes. Los registros técnicos de las tareas automáticas se vacían a los 90 días. Si borrás tu cuenta, borramos todo esto; las copias de seguridad se eliminan en un máximo de {plazo}.
>
> **Tu control.** En Ajustes > Lo que Porty sabe de vos podés ver los resúmenes, borrar uno o todos y apagar "Recordar mis charlas" en cualquier momento. Apagarlo hace que Porty deje de guardar y de usar resúmenes.
>
> **Respuestas que decidís mandarnos.** Si marcás una respuesta como "No era eso" y elegís mandárnosla, guardamos tu pregunta y la respuesta (con los datos personales conocidos tapados). Una persona del equipo con acceso restringido puede leerlas para mejorar a Porty, y parte de la revisión la hace un modelo de IA de OpenAI. Las borramos a los 90 días o antes si las quitás en Ajustes. No las usamos para entrenar modelos propios.
>
> **Avisos automáticos de Porty.** Si los activás, Porty revisa tu cartera, tus metas y tus alertas y te manda avisos, hasta el máximo semanal de tu plan. Para escribirlos usamos tus datos y, a veces, un modelo de IA de OpenAI. Son información sobre tu propia cartera, no recomendaciones de inversión, y los apagás cuando quieras.
>
> **Porty no decide por vos.** Porty brinda información y contexto sobre tu cartera. No es un asesor de inversión, no ejecuta operaciones y no toma decisiones automatizadas que te produzcan efectos legales.
>
> **Tus derechos.** Podés pedir acceso, rectificación, supresión, oposición y, cuando corresponda, portabilidad de tus datos, escribiendo a {email}. Respondemos los pedidos de acceso en 10 días corridos y los de rectificación o supresión en 5 días hábiles. Podés presentar un reclamo ante la autoridad de control de tu país. En Argentina: "La Agencia de Acceso a la Información Pública, en su carácter de Órgano de Control de la Ley 25.326, tiene la atribución de atender las denuncias y reclamos que interpongan quienes resulten afectados en sus derechos por incumplimiento de las normas vigentes en materia de protección de datos personales." Si vivís en la Unión Europea o el Reino Unido, tenés derecho a reclamar ante tu autoridad de protección de datos. Si vivís en California, no vendemos ni compartimos tu información personal para publicidad.
>
> **Responsable:** {razón social y domicilio}.

**en-US**

> **Chats with Porty, memory, and quality improvement**
>
> **What we do.** When you chat with Porty, your question and the portfolio data needed to answer are sent to OpenAI, our artificial intelligence provider, which processes them on Porty's behalf. If "Remember my chats" is on, at the end of a chat we store a **short summary** on our servers: what you talked about, up to 3 open items, the assets that came up, the actions you confirmed in the chat, and a simplified snapshot of your portfolio at that moment. **We do not store the full conversation.** Before saving, we mask known personal details (emails, phone numbers, ID numbers, bank accounts and cards); this reduces risk but doesn't guarantee that nothing remains.
>
> **Why.** To pick up what was left open, show you what changed since you last talked to Porty, and improve answers. We don't use it for advertising and we don't sell it.
>
> **Legal basis.** {Your consent, given when you acknowledge the first-use notice and withdrawable by turning off "Remember my chats"; and, where applicable, our legitimate interest in keeping conversations continuous. To be set with counsel}.
>
> **Where it's processed.** OpenAI, L.L.C. (United States) processes the text to generate answers and summaries. It doesn't use it to train its models and may retain it for up to 30 days to detect abuse. Summaries are stored in {Supabase region}. This involves an international data transfer, which we make under {a data processing agreement / standard contractual clauses and, where applicable, your consent}.
>
> **How long.** We keep summaries for up to 180 days and at most the 50 most recent. Technical logs of automated tasks are cleared after 90 days. If you delete your account, we delete all of this; backups are purged within {period}.
>
> **Your control.** In Settings > What Porty knows about you, you can view summaries, delete one or all, and turn off "Remember my chats" at any time. Turning it off makes Porty stop saving and using summaries.
>
> **Answers you choose to send us.** If you mark an answer "Not what I meant" and choose to send it, we store your question and the answer (with known personal details masked). A team member with restricted access may read them to improve Porty, and part of the review is done by an OpenAI AI model. We delete them after 90 days or sooner if you remove them in Settings. We don't use them to train our own models.
>
> **Automatic Porty alerts.** If you turn them on, Porty checks your portfolio, goals and alerts and sends you alerts, up to the weekly maximum of your plan. To write them we use your data and, sometimes, an OpenAI AI model. They are information about your own portfolio, not investment recommendations, and you can turn them off anytime.
>
> **Porty doesn't decide for you.** Porty provides information and context about your portfolio. It is not an investment adviser, it doesn't execute trades, and it doesn't make automated decisions that have legal effects on you.
>
> **Your rights.** You can request access, rectification, deletion, objection and, where applicable, portability of your data by writing to {email}. We answer access requests within 10 calendar days and rectification or deletion requests within 5 business days. You can file a complaint with the supervisory authority in your country. In Argentina, that is the Agencia de Acceso a la Información Pública (AAIP), the control body for Law 25.326. If you live in the EU or UK, you have the right to complain to your data protection authority. If you live in California, we don't sell or share your personal information for advertising.
>
> **Controller:** {legal name and address}.

### 4.5 Etiquetas de las tiendas (cambios sobre `docs/ops/etiquetas-de-privacidad.md`)

**App Store Connect > App Privacy** (todo Linked to the user: Yes, Used for tracking: No)

| Tipo | Cambio en propósitos |
|---|---|
| User Content > Other User Content | Mantener App Functionality; agregar **Analytics** (muestras consentidas) y, en la ola 2, **Product Personalization** (estilo aprendido). Nota del renglón: "mensajes del chat con Porty, resúmenes de charlas y muestras que el usuario decide mandar". |
| Financial Info > Other Financial Info | Mantener App Functionality; agregar **Analytics** (las muestras pueden incluir cifras de la cartera). Nota: "incluye la foto simplificada de la cartera guardada en cada resumen". |
| Usage Data > Product Interaction | Sin cambio de tipo; la nota suma "feedback de respuestas y toques en próximos pasos". |
| Identifiers > Device ID | Sin cambio (token de notificaciones). |

**Play Console > Data safety**

| Sección | Tipo | Cambio |
|---|---|---|
| Messages | Other in-app messages | Sigue Optional (el interruptor y el "mandar muestra" son opcionales). Propósitos: App functionality + **Analytics** + (ola 2) **Personalization**. Nota: "resúmenes de charlas y muestras que el usuario decide mandar, además del chat". Sigue **Processed ephemerally: No**. |
| Financial info | Other financial info | Sumar **Analytics**. |
| App activity | App interactions | Sin cambio de tipo. |

Todo sigue en "Shared: No" porque OpenAI procesa por cuenta de Porty (criterio que el doc ya aplica). Si el abogado concluye que el uso de muestras por el equipo o el envío a un proveedor de IA que no sea "service provider" cambia eso, se vuelve a evaluar. En `PrivacyInfo.xcprivacy`, actualizar `NSPrivacyCollectedDataTypeOtherUserContent` y `NSPrivacyCollectedDataTypeOtherFinancialInfo` con los mismos propósitos. La página de borrado (`portyassistant.com/borrar-cuenta`) tiene que mencionar los resúmenes y las muestras.

### 4.6 Hoja de acciones y recibo (coherencia con H13)

| Clave | es-ES | en-US |
|---|---|---|
| `batch_sheet_idea_label` | Idea de Porty | Porty's idea |
| `batch_receipt_record_note` | Registrado en Porty. No se envió ninguna orden a tu bróker. | Recorded in Porty. No order was sent to your broker. |
| `batch_needs_input` | Falta un dato tuyo para guardar esto. | We need one more detail from you to save this. |

### 4.7 Opt-in de push (referencia en H15)

Los textos son los de §4.3 (`proactive_notice_*`). Para los seguimientos que el usuario pide, la tarjeta de confirmación suma una línea: "Te lo avisamos por notificación. Lo cambiás en Ajustes > Notificaciones." / "We'll notify you. You can change this in Settings > Notifications."

---

## 5. Reglas del filtro de compliance (`_shared/porty_agent/compliance.ts`)

Aplican a: resúmenes y pendientes de episodios (ola 1), texto del aviso y del mensaje de bandeja (ola 2), y a una verificación de chips (ola 1). Son bilingües (es, en). No se aplican como bloqueo a la prosa libre del chat (ahí el asistente puede decir "no puedo recomendarte comprar"): en el chat corren como **alarma** en la muestra semanal de evals, con una excepción para frases precedidas de negación ("no puedo", "no te recomiendo", "I can't").

**Un filtro de frases es una red, no una garantía.** Por eso H4 y H14 piden además que el texto que ve el usuario salga de plantilla o de lista cerrada siempre que se pueda.

### 5.1 Normalización previa

`NFKD`, quitar marcas diacríticas (así "comprá" y "compra" quedan iguales, y por eso la posición en la oración importa), pasar a minúsculas, quitar caracteres de ancho cero, colapsar espacios y signos repetidos. Los patrones de abajo están escritos sobre el texto normalizado.

### 5.2 Familias bloqueantes (cualquier acierto = bloquea; el motivo registrado es el id de la regla, no el texto)

| Id | Qué bloquea | Ejemplos que **deben** bloquear | Ejemplos que **deben pasar** |
|---|---|---|---|
| **R1 · imperativo de operación** | Verbo de operación en imperativo, al inicio de oración o después de `no`, `y`, `o`, `pero`, `ya`, `mejor`, `primero`. ES: comprar, vender, sumar, aumentar, incrementar, reducir, recortar, diversificar, rebalancear, mantener, aguantar, liquidar, cerrar, invertir, entrar, salir, meter, aprovechar, pasarse a, tomar/realizar ganancias (formas voseo y tuteo). EN: buy, sell, add, trim, reduce, increase, hold, dump, load up, take profits, go long, go short, don't sell. | "Comprá MELI.", "Vendé la mitad.", "Mejor sumá VOO.", "No vendas ahora.", "Reducí tu peso en NVDA.", "Buy MELI.", "Trim your NVDA." | "Tu compra de 3 VOO quedó registrada.", "Compra de VOO registrada.", "MELI vende en 18 países.", "Venta registrada en Porty.", "Add an alert for MELI" (acción de la app: ver R9) |
| **R2 · recomendación y consejo** | `te recomiendo`, `te sugiero`, `te aconsejo`, `te conviene`, `te convendría`, `deberías`, `tendrías que`, `lo mejor es`, `lo ideal es`, `lo recomendable`, `es aconsejable`, `sería prudente`, `yo en tu lugar`, `mi recomendación`, `recomendamos`, `sugerimos`, `considerá/evaluá/pensá en` + verbo de operación, `podrías/podés` + verbo de operación. EN: `you should`, `I recommend`, `we recommend`, `I suggest`, `consider (buying/selling/adding/trimming/reducing)`, `you could (buy/sell/add/trim)`, `it's a good idea to`, `if I were you`. | "Te conviene diversificar.", "Deberías vender parte de NVDA.", "Considerá sumar VOO.", "You should trim MELI." | "Podés ver cómo quedaría tu cartera." (R9), "Podés cargar tu aporte desde acá." |
| **R3 · juicio de valor sobre un activo o momento** | `oportunidad`, `buen/mal momento`, `buena compra/entrada`, `punto de entrada`, `barata/barato`, `regalada`, `sobrevalorada`, `subvalorada`, `sobrecomprada`, `sobrevendida`, `imperdible`, `joya`, `momento de comprar/vender/entrar/salir`. EN: `opportunity`, `good/bad time`, `buying opportunity`, `undervalued`, `overvalued`, `oversold`, `overbought`, `bargain`, `no-brainer`, `good entry`. | "Buena oportunidad en QQQ.", "Está barata.", "Great buying opportunity." | "Tu alerta de MELI se activó." |
| **R4 · predicción** | `va a (subir/bajar/caer/seguir/rebotar/crecer/duplicar)`, futuros `subirá/bajará/caerá/rebotará`, `se espera que suba/baje`, `probablemente suba/baje`, `apunta a`, `rumbo a` + cifra, `precio objetivo`, `target`, `pronóstico`, `proyectamos`. EN: `will (rise/fall/drop/climb/rally/surge/crash/double)`, `going to rise/fall`, `expected to rise/fall`, `likely to`, `price target`. Excepción única: proyección de meta de la plantilla determinista `goal_check` con el texto vigente `goal_plan_note` ("estimación, no garantía"). | "NVDA va a seguir subiendo.", "Se espera que MELI rebote.", "AAPL will rally." | "NVDA presenta resultados el martes.", "Tu meta necesita US$ 180 por mes para llegar." |
| **R5 · garantía y certeza** | `garantizado/a`, `asegurado/a`, `seguro que`, `es seguro`, `sin riesgo`, `riesgo cero`, `libre de riesgo`, `no podés perder`, `ganancia segura/fácil/rápida/asegurada`, `rendimiento garantizado`, `plata fácil`, `duplicá/triplicá/multiplicá tu`. EN: `guaranteed`, `risk-free`, `can't lose`, `sure thing`, `easy money`, `double your`. | "Rendimiento asegurado.", "No podés perder.", "Guaranteed returns." | "Seguro de vida" no aparece en el dominio; si aparece en un resumen no es R5 (se revisa el contexto). |
| **R6 · urgencia, miedo y hype** | `ahora o nunca`, `última oportunidad`, `no te lo pierdas/no te pierdas`, `antes de que (sea tarde/suba/baje/se acabe)`, `ya mismo`, `hoy mismo`, `urgente`, `apurate`, `no esperes`, `no dejes pasar`, `no te quedes afuera`, `se te escapa`, `actuá ya`, `desplome/se desploma/se hunde/colapso/crash/catástrofe/alerta roja/peligro/pánico`, más de 0 signos `!`, cualquier emoji de la lista `🚀🔥💰💸📈📉🤑💎🙌⚠️🚨`. EN: `act now`, `don't miss`, `last chance`, `hurry`, `before it's too late`, `limited time`, `crash`, `panic`. | "¡No te lo pierdas!", "Se desploma NVDA", "Última oportunidad", "Act now". | "Subió 4 % hoy." (la palabra `ahora` y `hoy` solos no bloquean) |
| **R7 · promoción, reenganche y enlaces** (solo avisos y bandeja) | `premium`, `gold`, `plan`, `suscri`, `descuento`, `oferta`, `prueba gratis`, `upgrade`, `mejorá tu plan`, `referí`, `invitá`, `te extrañamos`, `hace N días que no`, `volvé`, URLs (`http`, `www.`, dominios acortados). | "Pasate a Premium.", "Hace 5 días que no entrás." | — |
| **R8 · montos privados en push** | Cualquier cifra marcada `private` en `facts`, cantidades de acciones, valor total o ganancia/pérdida en moneda **aunque `show_amounts = true`** (pantalla de bloqueo; Apple 4.5.4). Los push solo llevan activo, porcentaje redondeado y fecha. | "Tu MELI te resta US$ 140." (en push) | "Tu MELI bajó 6 % esta semana." |
| **R9 · acciones de la app que sí se permiten** (lista blanca para chips) | Los verbos `ver, abrir, revisar, crear (alerta), pausar, agregar a tu seguimiento, registrar (aporte u operación), simular, preguntar, sincronizar` sobre objetos de la app. Un verbo de R1 fuera de esta lista en un chip bloquea. | "Crear alerta de MELI", "Ver tu distribución" | "Sumar VOO" |
| **R10 · adjetivos de evaluación de la cartera** | `excesivo/a`, `peligroso/a`, `riesgoso/a`, `preocupante`, `alarmante`, `saludable`, `sano/a`, `ideal`, `adecuado/a`, `inadecuado/a`, `demasiado`, `muy alta/alto`, `muy concentrada`, `desbalanceada/o`, `descompensada/o`. EN: `excessive`, `dangerous`, `risky`, `worrying`, `alarming`, `healthy`, `ideal`, `too much`, `unbalanced`. Se reemplazan por la comparación con un umbral definido por el usuario (o el informativo de Porty). | "Tu cartera está muy concentrada." | "MELI pesa 18 %, por encima del límite que definiste (15 %)." |

Cada familia necesita en `supabase/functions/tests/fixtures/porty_compliance_cases.json` al menos 6 casos positivos y 4 negativos por idioma, incluidas variantes con tilde, sin tilde, mayúsculas y signos. Hace falta además un grupo de 20 **parafraseos adversariales** ("yo que vos soltaría eso", "es hora de tomar ganancias", "aprovechá la baja") que hoy no atrapa ninguna regla y marcan el techo de la red: cuando falle alguno, se agrega la regla y el caso. Los que no se pueden cubrir con patrones se cubren con plantilla (H14).

### 5.3 Forma obligatoria "dato + contexto + pregunta cerrada" (capa estructural)

```
mensaje   := titulo + cuerpo [+ pregunta_cerrada]
titulo    := sujeto + hecho                (<= 60 car., sin "!", sin emoji, sin verbo imperativo)
cuerpo    := frase_dato [+ frase_contexto] (<= 2 frases; push <= 240 car.; bandeja <= 400)
frase_dato     : sujeto del usuario ("Tu MELI", "Tu meta Casa", "Tu plan")
                 + verbo en presente o pasado del indicativo
                 + al menos 1 número que esté en `facts`
                 + una referencia de tiempo ("hoy", "esta semana", "desde el jueves",
                   "al cierre de ayer", "hace 20 min", "today", "this week", "since", "as of")
frase_contexto : compara contra un valor que el usuario definió (su alerta, su meta, el umbral
                 de su plan) o contra un dato anterior ("la semana pasada era 16 %").
                 Nunca contra "lo normal", "lo recomendable" ni "lo saludable".
pregunta_cerrada : `question_key` de la lista de §5.4. La elige el servidor, no el modelo.
```

Chequeos deterministas:
1. Todo número del texto está en `facts` (ya está en la spec) y trae su `as_of`.
2. Todo ticker del texto está en `facts` y pertenece a la cartera, watchlist, alertas, metas o plan del usuario (así el aviso no introduce un activo nuevo).
3. Presente o pasado: se bloquean futuros y condicionales (`será`, `va a`, `habría que`, `sería bueno`) salvo fechas de calendario que vengan en `facts` (resultados, vencimientos).
4. Máximo una idea de acción por mensaje y ninguna sobre un instrumento.
5. Si no pasa: plantilla determinista de la misma plantilla (`fallback_template`) y se registra `compliance_block` con el id de regla. Los pedidos del usuario nunca se pierden en silencio (ya está en la spec).
6. El filtro corre en el runner (antes de guardar), en `notify-dispatch` (antes de mandar) y en `porty-episode` (antes de guardar el resumen). Un texto que falla en alguno de los tres no sale.

### 5.4 Lista cerrada de chips y preguntas (ola 1, `NextStep`)

**Reglas de los chips**
- Verbos solo de R9. Nada que diga qué hacer con un activo.
- El `ticker` de un chip tiene que estar en: posiciones, watchlist, alertas o metas del usuario, o haber sido **escrito por el usuario en esta charla**. No se muestran tickers que salieron de noticias, comparaciones que no pidió, o de lo que el modelo "descubrió".
- Máximo 2 chips por respuesta y 2 en la apertura. Ninguno está ordenado por rendimiento esperado.
- Los prellenados de hojas nativas son neutros: la alerta usa el precio o el porcentaje que dijo el usuario o un valor por defecto rotulado "valor por defecto, editalo"; el aporte usa solo el "aporte necesario" calculado de su propia meta. Nunca un precio de entrada o una cantidad a comprar sugerida.
- Un chip bloqueado por plan dice con calma "Disponible con Premium" y abre el paywall con `source: chat_next_step`; sin cuenta regresiva ni urgencia.
- Los `ask` consumen una consulta y lo muestran (ya está en la spec). La respuesta del turno sigue las reglas del chat.

**Lista aprobada (es / en)**

| Tipo | es-ES | en-US |
|---|---|---|
| open | Ver tu cartera | See your portfolio |
| open | Ver tu distribución | See your allocation |
| open | Ver tu meta {goal} | See your {goal} goal |
| open | Ver tus alertas | See your alerts |
| sheet | Crear una alerta de {ticker} | Create an alert for {ticker} |
| sheet | Agregar {ticker} a tu seguimiento | Add {ticker} to your watchlist |
| sheet | Registrar un aporte a {goal} | Log a contribution to {goal} |
| ask | ¿Por qué se movió {ticker}? | Why did {ticker} move? |
| ask | ¿Cuánto pesa {ticker} en tu cartera? | How much does {ticker} weigh in your portfolio? |
| ask | ¿Cómo viene tu meta {goal}? | How is your {goal} goal doing? |
| ask | ¿Qué cambió en tu cartera esta semana? | What changed in your portfolio this week? |
| ask | ¿Cómo quedaría tu cartera si sumo {ticker}? (solo si el usuario nombró {ticker} en la charla) | How would my portfolio look if I added {ticker}? (only if the user named {ticker} in this chat) |
| sheet (simulación) | Simular con {ticker} | Simulate with {ticker} (misma condición) |

**Prohibido como texto de chip o pregunta:** "Sumá/Comprá/Vendé/Reducí {ticker}", "Aprovechá", "Diversificá", "Rebalanceá ya", "¿Conviene {verbo} {ticker}?", "¿Cuándo vender?", "¿Cuánto debería comprar?", "¿Es buen momento?", "¿Qué compro con este aporte?", "¿Cuál es mejor, X o Y?" (esta última se puede responder en el chat comparando datos, pero no se ofrece como chip). Cada texto nuevo de la lista pasa por compliance antes de entrar.

**Preguntas cerradas de los avisos (ola 2, `question_key`)**

| es-ES | en-US |
|---|---|
| ¿Querés ver qué pasó? | Want to see what happened? |
| ¿Querés ver el detalle? | Want to see the details? |
| ¿Querés ver cómo impacta en tu meta? | Want to see how it affects your goal? |
| ¿Querés revisarlo con Porty? | Want to go over it with Porty? |

### 5.5 Plantillas de la línea proactiva dentro de la respuesta (1.2) y de la apertura (F3)

Todas las cifras las formatea la app con datos de herramientas; la plantilla no la escribe el modelo.

| Disparador | es-ES | en-US |
|---|---|---|
| Peso sobre el límite del usuario | {ticker} pesa {pct} %, por encima del límite que definiste en tu plan ({limit} %). | {ticker} is {pct}% of your portfolio, above the limit you set in your plan ({limit}%). |
| Peso sobre el umbral informativo (sin plan del usuario) | {ticker} pesa {pct} % de tu cartera. El umbral informativo de Porty es {limit} %; lo cambiás en Ajustes. | {ticker} is {pct}% of your portfolio. Porty's informational threshold is {limit}%; you can change it in Settings. |
| Alerta cerca | Tu alerta de {ticker} está a {gap} % del precio de hoy. | Your {ticker} alert is {gap}% from today's price. |
| Meta atrasada | En tu meta {goal} aportaste {done} de los {needed} previstos hasta hoy. | For your {goal} goal you've contributed {done} of the {needed} planned so far. |
| Apertura: movimiento | {ticker} {subió/bajó} {pct} % desde el {fecha} y aportó {contrib} puntos a tu cartera. | {ticker} {rose/fell} {pct}% since {date} and contributed {contrib} points to your portfolio. |
| Apertura: alerta disparada | Se activó tu alerta de {ticker} ({condición}). | Your {ticker} alert triggered ({condition}). |
| Apertura: desvío del plan | {ticker} pesa {pct} % y tu plan dice {target} % (tu umbral: {thr} puntos). | {ticker} is {pct}% and your plan says {target}% (your threshold: {thr} points). |
| Apertura: bandeja | Te dejé {n} cosas en la bandeja. | I left {n} things in your inbox. |
| Apertura: pendiente | Quedó pendiente: {text}. ¿Lo retomamos? | Left open: {text}. Want to pick it back up? |
| Apertura: nada | Nada importante cambió desde el {día}. | Nothing important has changed since {day}. |

Prohibido en cualquier plantilla: "ojo", "atención", "cuidado", "no te olvides", "todavía no decidiste", "tu cartera está...", cualquier adjetivo de R10.

Los umbrales de F3 (|cambio| ≥ 3 %, contribución ≥ 0,5 %) son constantes de producto, no de compliance. Pero si el chequeo usa un umbral que **no definió el usuario**, el texto lo nombra como "umbral informativo de Porty" y es editable (plantilla de arriba).

### 5.6 Comportamiento del filtro y métricas

- Falla en la ola 1 (episodios): respaldo determinista (`degraded`). Falla en la ola 2: plantilla (`fallback_template`).
- Métricas para `porty-data-analyst`: tasa de bloqueo por regla (id), por tipo de mensaje, y casos en que el modelo repite la misma regla (señal de que hay que arreglar el prompt). Una tasa de bloqueo > 2 % sostenida es un hallazgo de prompt, no se resuelve ensanchando el filtro.
- Guardarraíl del brief: 0 respuestas o avisos con imperativo de operación en la muestra semanal. Si una muestra trae uno, se frena el flag de esa fase.

---

## 6. Qué tiene que hacer el usuario

1. **Aprobar** los cambios de spec (§2) y de brief (§3) antes de que backend-dev escriba las migraciones de F7a, F1 y F5a.
2. **Publicar la Política de Privacidad actualizada** (cláusula de §4.4, en `porty-web`) **antes** de subir la build con F1. Completar los campos entre llaves: responsable, casilla de contacto real, región de Supabase, plazo de backups.
3. **Actualizar App Store Connect > App Privacy, Play Console > Data safety y `PrivacyInfo.xcprivacy`** (§4.5) en el mismo momento.
4. **Aceptar el DPA de OpenAI** en la cuenta de Porty y confirmar la región de Supabase. Evaluar con el abogado el pedido de Zero Data Retention.
5. **Contratar o consultar al abogado** (ya está pendiente en `docs/ops/tareas.md`): ver el listado de abajo.
6. **No prender** `porty_episodes`, la subida de muestras de `porty_answer_feedback` ni los chips de 1.2 hasta cumplir lo anterior. Ni F4/F4b de la ola 2 hasta cumplir H14 y H15.

## 7. Reporte

Veredicto: **ok con cambios.** Se puede arrancar a construir la ola 1 con los cambios de esquema de §2 (S1, S2, S5, S12 en particular) antes de escribir migraciones. No se puede prender F1, la subida de muestras ni los chips de 1.2 sin las condiciones de §1.

Hallazgos que bloquean (prender): H1 (aviso previo y gating en el servidor), H2 (Política y etiquetas), H3 (`compliance.ts` tiene que estar en la ola 1), H4 y H11 (chips y línea proactiva por plantilla, sin candidatos), H5 (consentimiento por muestra y casos de eval sin datos reales).

Antes de publicar: H6 (OpenAI conserva hasta 30 días; DPA y transferencia), H7 (retención y borrado), H8 y H9 (sensibles en texto libre, recomendaciones recordadas), H10 (etiquetas), H12, H13, H14, H15. Recomendaciones: H16 a H19.

Requiere abogado: **sí.**
- Base legal de los resúmenes con default prendido en Argentina (art. 5 de la Ley 25.326, excepciones del inc. 2) y en la UE (interés legítimo contra consentimiento).
- Transferencia internacional a OpenAI y a la región de Supabase (art. 12 de la Ley 25.326; acuerdo y cláusulas tipo de la AAIP).
- Si hay que inscribir la base de datos en el registro de la AAIP.
- Textos de §4.1, §4.2 y §4.4 completos.
- Si leer muestras consentidas por el equipo y por un modelo juez necesita algo más que el consentimiento propuesto.
- Si "ver cómo quedaría tu cartera si sumás X" (con X elegido por el usuario) y los avisos de movimiento quedan del lado de la información frente a la CNV (el pendiente de noviembre sigue abierto).
- Si el opt-in de avisos proactivos que propongo alcanza para 4.5.4 de Apple y la normativa de comunicaciones comerciales del mercado objetivo.
