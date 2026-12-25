# Consolidación de agentes: de 22 a 5 + skills (11/12/2026)

## Por qué

El artículo de Anthropic "Unhobbling agent harnesses" (claude.dev, 08/12/2026) mide en un benchmark interno que, con modelos actuales, varias estructuras que antes ayudaban hoy suben el costo sin mejorar el resultado. Las que aplicaban a Porty:

| Antipatrón del artículo | Cómo estaba en Porty | Medición del artículo |
|---|---|---|
| Roles fijos que copian un organigrama | 22 agentes (PO, growth, ads, ASO, chief of staff…) | Un agente con skills solía superar a un equipo de especialistas |
| Delegación obligatoria | `CLAUDE.md`: "encadená sin que te lo pidan", "PO siempre primero" | +55 % de costo; el especialista repetía búsquedas |
| Presupuestos chicos | `maxTurns` de 15 a 60 | Con poco presupuesto la calidad cae fuerte |
| Énfasis ("SIEMPRE", "NUNCA", "IMPORTANTE") | ~51 apariciones | +11 % de costo sin beneficio |

Los números del artículo son de un benchmark de juguete (44 tickets de soporte): orientativos, no una ley.

## Lo que se vio en Porty (ola 3b, 09–10/12)

- Cinco agentes se cortaron en el turno 60 sin terminar; cada reanudación recargó todo su contexto.
- Cada subagente gastó entre 77 mil y 272 mil tokens, más de 1,1 millones en la tanda, en buena parte releyendo lo que el hilo principal ya tenía.
- Lo que sí pagó: backend y app en paralelo contra un contrato escrito (contexto independiente), QA (encontró el bug grande de la tanda) y revisores de solo lectura (ojos frescos).
- La deuda chica posterior (monedas, test inestable, casos de compliance) la hizo el hilo principal directo, con mucho menos gasto, y encontró dos huecos reales del filtro.

## Qué cambió

- **Quedan 5 subagentes**, cada uno por una razón que el hilo principal no cubre: `porty-dev` (paralelo o tarea larga), `porty-code-reviewer` y `porty-security-reviewer` (ojos frescos, solo lectura), `porty-qa-engineer` (mirada del usuario), `porty-test-runner` (salida larga, modelo barato).
- **Los otros 17 pasan a skills** que se cargan sin perder contexto: `porty-product`, `porty-growth-marketing`, `porty-compliance`, `porty-release`, y notas por capa dentro de `porty-architecture`, `porty-assistant` y `porty-ui-design`. Su contenido se conservó entero en `references/`.
- **`CLAUDE.md` sin cadenas obligatorias:** se delega cuando aporta (paralelo, ojos frescos, salida larga).
- **Topes de turnos como respaldo, no como presupuesto:** `porty-dev` 200, revisores 80, QA 120, test-runner 40.
- **Se mantienen** los límites duros (lo que solo autoriza el usuario, hooks, dos agentes no editan el mismo archivo).

## Cómo saber si funcionó

Comparar la próxima feature mediana contra la ola 3b: tokens totales, reanudaciones de agentes, bugs encontrados por revisión y QA. Si sale más caro o con más bugs, se revierte este PR.
