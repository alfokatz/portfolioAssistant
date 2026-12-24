# Contexto de Porty para paywall-expert

Archivo nuestro, no viene del repo original: si se actualiza la skill, conservarlo (su `.gitignore` lo ignora; agregarlo con `git add -f`). `pw.py` imprime las líneas que empiezan con `- `. Fuente de cada regla: `docs/product/decisions.md`.

- Responder en español rioplatense. Contexto obligatorio: `.claude/skills/porty-product/references/monetization.md` y `docs/business/monetization/`.
- Precios en tiendas, RevenueCat, `app_config` de producción, trials y ofertas: se proponen; los cambia solo el usuario.
- Porty es "premium silencioso": sin urgencia, sin cuenta regresiva, sin botón de cerrar demorado u oculto, sin segunda oferta con descuento al cerrar.
- No recortar lo que Free ya tiene. El primer diagnóstico de cartera es completo y gratis.
- Sin plan semanal ni de por vida: la cartera se sigue durante años y cada consulta de IA tiene costo. El 62 % de ingresos semanales del reporte no aplica a Porty.
- Decidido el 24/12/2026: anual US$89,99 Premium y US$119,99 Gold; prueba de tienda de 7 días en los 4 productos; planes una vez tras el primer diagnóstico; `paywall_annual_first` en 0 %. Detalle: §7 de `docs/business/monetization/2026-12-24-auditoria-paywall-expert.md`.
- Una prueba empezada no es una venta: contar pagos en `subscription_events` (`is_trial = false`, `price_usd > 0`).
- Adapty no tiene categoría Finanzas: usar "All categories", decirlo, y contrastar con los competidores de `docs/business/research/2026-11-02-que-paga-el-inversor-retail.md`. Los datos son solo de App Store.
- Hoy no hay tráfico para A/B de cambios chicos: cambios reversibles con interruptor en `app_config` y lectura por `source`. Correr `pw.py size` antes de prometer un test.
- Margen: restar siempre el costo de IA por plan (tabla 3.3 de `docs/business/metrics/2026-11-02-embudo-a-pago.md`); `pw.py` no lo conoce.
- Nunca prometer rendimientos ni sugerir comprar o vender. Todo texto nuevo pasa por la skill `porty-compliance`.
- El historial de decisiones es `docs/product/decisions.md`, no `pw.py log`: ese log queda en `~` y se pierde al cerrar la sesión en la nube.
