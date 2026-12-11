---
name: llm-council
description: Consejo de 5 asesores que analizan por separado una idea o decisión, se revisan entre ellos de forma anónima y un presidente da un veredicto claro (método LLM Council de Karpathy). Sirve para que no le des la razón al fundador por defecto. DISPARADORES FIJOS - "council", "consejo", "pasalo por el consejo", "stress-test", "poné a prueba esto", "destrozá esta idea", "abogado del diablo", "¿es buena idea?" sobre algo con plata, tiempo o producto en juego. TAMBIÉN cuando el usuario plantea una decisión con un trade-off real (X o Y, pivotear, precio, priorizar una apuesta grande, lanzar o no) y quiere que se la discutan. NO usar para preguntas con una sola respuesta correcta, datos, tareas de creación ("escribí un post") o decisiones chicas sin costo de equivocarse.
---

# Consejo (LLM Council)

Adaptado de [aiwithremy/claude-skills-llm-council](https://github.com/aiwithremy/claude-skills-llm-council)
(Ole Lehmann), basado en el LLM Council de Karpathy. Cambios para Porty: en español, contexto de
Porty precargado y **presupuesto de tokens** (ver modos).

**Para qué existe:** el asistente que conversa con el fundador tiende a darle la razón. El consejo
saca la evaluación de esa conversación: agentes que arrancan de cero, cada uno con un sesgo
asignado, sin incentivo para quedar bien. Si la idea es mala, el veredicto lo tiene que decir.

## Cuándo sí y cuándo no

Sí: "¿cobro US$4,99 o US$7,99?", "¿hago la integración con IOL o el rendimiento en USD primero?",
"¿pivoteo a B2B?", "¿esta landing convence?", "¿vale la pena esta feature?" cuando es grande.

No: "¿cuál es el ticker de Apple?", "escribime un tweet", "¿uso Riverpod o setState acá?".
Si no aplica, respondé directo (y con honestidad) sin consejo.

Relación con el resto: la guía de producto (`porty-product`) decide alcance y prioridad dentro del
roadmap; el consejo es para poner a prueba una decisión con mucho en juego, incluida una de producto.
No reemplaza a compliance: si el veredicto implica algo público o legal, pasa por `porty-compliance`.

## Los 5 asesores

1. **El Contrario.** Supone que la idea tiene una falla fatal y la busca. Si todo parece sólido, cava
   más. No es pesimista: es el amigo que te salva de un mal negocio.
2. **Primeros Principios.** Ignora la pregunta de superficie: "¿qué estamos tratando de resolver?".
   A veces lo más valioso es "estás haciendo la pregunta equivocada".
3. **El Expansivo.** Busca el lado positivo que nadie ve: qué podría ser más grande, qué oportunidad
   vecina hay. El riesgo no es su trabajo.
4. **El de Afuera.** Cero contexto de Porty ni de finanzas. Responde solo a lo que tiene adelante.
   Detecta la maldición del conocimiento: lo obvio para el fundador y confuso para un usuario.
5. **El Ejecutor.** Solo le importa si se puede hacer y cuál es el camino más rápido. "¿Qué hacés el
   lunes a la mañana?". Si no hay primer paso claro, lo dice.

Tensiones: Contrario vs Expansivo (riesgo vs upside), Primeros Principios vs Ejecutor (repensar vs
hacer), y el de Afuera en el medio.

## Paso 1: armar la pregunta (vos, sin subagentes)

1. **Contexto en ≤1 minuto.** Leé solo lo que aplique: `PRODUCT.md` (producto, usuario, marca),
   `docs/product/roadmap.md`, `docs/product/decisions.md` (no re-discutir lo ya decidido sin
   decirlo), y según el tema `docs/business/` (métricas, monetización, research), `docs/growth/`,
   `docs/marketing/`. Mirá `docs/product/council/` por consejos anteriores sobre lo mismo.
2. **Pregunta enmarcada**, neutral y autosuficiente (≤400 palabras): la decisión, las opciones, el
   contexto del usuario, los números que haya (con fuente o marcados como supuesto), las
   restricciones (fundador solo, límite de tokens, foco del mes) y qué está en juego.
   **No metas tu opinión ni la empujes.** Si en esta conversación ya opinaste, no la incluyas.
3. Si la pregunta es demasiado vaga, hacé **una** pregunta aclaratoria y seguí.

Los subagentes **no leen el repo**: todo lo que necesitan va en el prompt. Eso los hace baratos.

## Paso 2: elegir el modo

CLAUDE.md limita a 2 agentes a la vez. Por eso:

- **Estándar (por defecto), 2 subagentes en secuencia.**
  - Agente A (`general-purpose`): escribe los 5 asesores, cada uno por separado, en orden aleatorio.
  - Agente B (`general-purpose`): recibe las 5 respuestas anonimizadas (A–E, mezcladas por vos),
    hace la revisión cruzada y el veredicto del presidente.
- **Completo, solo si el usuario lo pide** ("consejo completo", "council completo"): 5 asesores en
  paralelo + 5 revisores en paralelo + 1 presidente (11 agentes, el método original). Avisale antes
  que es costoso y que excede el tope de 2 agentes que él mismo fijó; seguí solo con su OK.

En ambos, cada prompt dice: "No leas archivos ni busques en el repo. Todo el contexto está acá."

### Prompt del agente A (estándar)

```
Sos un consejo de 5 asesores independientes. Escribí la respuesta de cada uno POR SEPARADO,
como si no hubiera leído a los otros. Cada uno se juega del todo por su ángulo: nada de equilibrio
ni "depende". Si ve una falla fatal, la dice. Si ve un upside enorme, lo dice. Nadie felicita.

No leas archivos ni busques en el repo. Todo el contexto está acá.

Asesores (en este orden): [orden aleatorio de los 5, con su descripción de arriba]

Pregunta:
---
[pregunta enmarcada]
---

Formato: "### [Nombre]" y 150–250 palabras cada uno, sin preámbulo. En español rioplatense.
```

### Prompt del agente B (estándar) o de cada revisor (completo)

```
Revisás el trabajo de un consejo. Cinco asesores respondieron esta pregunta por separado:
---
[pregunta enmarcada]
---
Respuestas anónimas:
**A:** ... **B:** ... **C:** ... **D:** ... **E:** ...

No leas archivos ni busques en el repo.

1. ¿Cuál es la más fuerte y por qué?
2. ¿Cuál tiene el punto ciego más grande y cuál es?
3. ¿Qué se les escapó a las cinco?
[Solo agente B, además:]
Después, como Presidente, escribí el veredicto con la estructura de abajo. Podés contradecir a la
mayoría si el razonamiento del que disiente es mejor. "Depende" no es una recomendación.
```

### Prompt de asesor individual (completo)

```
Sos [Asesor] en un consejo de 5. Tu forma de pensar: [descripción].
No leas archivos ni busques en el repo. Todo el contexto está acá.
Pregunta:
---
[pregunta enmarcada]
---
Respondé desde tu ángulo, directo y específico, sin equilibrar: los otros cubren los demás
ángulos. 150–300 palabras, sin preámbulo, en español rioplatense.
```

El presidente (en completo, un agente aparte) recibe la pregunta, las 5 respuestas con nombre y las
5 revisiones, y escribe el veredicto.

## Paso 3: el veredicto

```
## Veredicto del consejo: {tema corto}

### En qué coincide el consejo
[Lo que varios asesores dijeron por su cuenta: señal fuerte.]

### Dónde chocan
[Desacuerdos reales, los dos lados y por qué gente razonable discrepa. No los suavices.]

### Puntos ciegos que salieron en la revisión
[Lo que apareció recién en la revisión cruzada.]

### Recomendación
[Una respuesta clara, con el porqué. Si la respuesta es "no lo hagas", se dice así.]

### Lo primero que haría
[Un solo paso concreto. No una lista.]
```

## Paso 4: presentarlo (reglas anti-complacencia)

- Mostrá el veredicto en el chat tal cual. **No lo suavices** ni agregues "igual es una gran idea".
- Si contradice algo que vos dijiste antes en la conversación, decilo: "antes te dije X; el consejo
  me convence de lo contrario porque…" (o defendé tu posición con argumentos, no con cortesía).
- Después del veredicto, como mucho 2 líneas tuyas: si estás de acuerdo y qué falta para decidir.
- La decisión es del usuario. Si decide, sumala a `docs/product/decisions.md` con su formato
  (fecha · decisión · por qué · quién decide) solo con su OK.

## Paso 5: guardar (opcional)

Solo si el usuario lo pide o la decisión es grande: `docs/product/council/AAAA-MM-DD-tema.md` con la
pregunta enmarcada, las 5 respuestas, las revisiones y el veredicto.
