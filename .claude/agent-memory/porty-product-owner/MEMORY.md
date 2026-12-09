# Memoria de porty-product-owner

- Registro de decisiones en `docs/product/decisions.md`; roadmap en `docs/product/roadmap.md`; briefs en `docs/product/briefs/`.
- 2026-10-26 (usuario): aha completo en Free, sin prueba de Gold "por ahora"; primera importación de eToro gratis.
- 2026-11-02: no hay datos de conversión; paywall → compra no se medía (PaywallSourceLog en memoria). Primera línea de base esperada el 23/11.
- 2026-11-02: volumen bajo → sin A/B; interruptores en `app_config` + cohortes + `source` por paywall.
- 2026-11-02: la prueba de Gold se propone al usuario para diciembre, aislada; no prenderla junto con otros cambios.
- 2026-11-02: IOL MCP (27/08) volvió commodity el "chat sobre tu cartera"; diferenciar por multi-bróker, exactitud con fuente y contenido recurrente.
- 2026-11-02: antes de priorizar algo que se publica, chequear los bloqueos de tienda (borrado de cuenta 5.1.1(v), Términos/Privacidad 3.1.2). El borrado faltaba y me lo marcó compliance después del roadmap.
- 2026-11-05: widget de inicio decidido por el usuario (gratis, montos ocultables); brief en `docs/specs/home-widget-product.md`. No hay evento de apertura de app: hoy no se puede medir frecuencia/hábito (propuse `app_opened{source}`).
- 2026-11-05: widget v1 ampliado con noticias/earnings gateados (sección "Ampliación" del mismo brief). Primer aviso de pago fuera de la app; si Free saca el widget, apagar `widget_teasers`.
- 2026-12-09: brief Porty agente (`docs/product/briefs/2026-12-09-porty-agente.md`): norte = % WAU con "semana resuelta"; ola 1 sin pushes; calidad y memoria gratis, se cobra que Porty trabaje por vos. No hay datos de uso del chat por turno (feedback/chips no existían).
- 2026-12-09: ola 3 priorizada (sección al final del brief del agente). Antes de tallar, mirar el repo: rayos X/TER ya en `portfolio_diagnosis`, `get_dividends`/`get_etf_holdings` existen, `goal_contributions` existe sin uso, no hay tabla de operaciones ni de caja. Olas 1–2 sin desplegar: el cuello es la política/DPA/etiquetas del usuario, no código.
- Costo de IA no es el freno (~US$0,006/turno, supuesto); vigilar p99 de Gold pago por búsquedas.
