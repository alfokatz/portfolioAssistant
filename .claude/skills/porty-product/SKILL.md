---
name: porty-product
description: Guías de producto y negocio de Porty - validar si una feature vale la pena (problema, métrica, alcance mínimo, aceptar lo construido), escribir una spec técnica con contrato de datos antes de una feature de varias capas, métricas y experimentos (KPIs, eventos, embudos, A/B, LTV/CAC, costo de IA), investigación de mercado y competidores, planes/precios/paywalls/RevenueCat, y el plan del día o de la semana del fundador ("¿qué hago hoy?", "terminé X"). Usar al decidir qué construir o priorizar, antes de una feature que cruza capas, al medir algo, al tocar planes o precios, o cuando el fundador pida su plan.
---

# Producto y negocio

Cada tema tiene su guía en `references/` (antes eran agentes separados). Cargá solo la que aplica:

| Tarea | Guía |
|---|---|
| ¿Vale la pena? Problema, métrica de éxito, alcance mínimo, aceptar una feature, priorizar el backlog | `references/product-owner.md` |
| Spec técnica con contrato de datos y tareas por capa, antes de implementar algo que cruza app + Supabase o app + chat | `references/architect.md` |
| KPIs, plan de eventos, embudos, experimentos, unit economics, costo de IA | `references/data-analyst.md` |
| Competidores, reseñas, tamaño de mercado, precios de referencia (con fuentes) | `references/market-researcher.md` |
| Planes Free/Premium/Gold, precios, paywalls, trials, RevenueCat | `references/monetization.md` + skill `paywall-expert` (cuentas, benchmarks, auditoría) |
| Plan del día o de la semana del fundador, lista maestra de tareas | `references/chief-of-staff.md` |

Decisiones y aprendizajes ya guardados: `references/notes.md`. Documentos vivos: `docs/product/`, `docs/backlog/`, `docs/business/`.

Para una decisión con trade-off real o mucho en juego, el consejo (`llm-council`) da una segunda mirada sin el sesgo de quien propuso la idea.
