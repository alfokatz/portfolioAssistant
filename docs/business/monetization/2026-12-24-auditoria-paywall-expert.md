# Auditoría de paywall, precios y retención con `paywall-expert`

**Fecha:** 2026-12-24 · **Estado:** §1 implementado; §3 a §6 son propuestas que decide el usuario
**Fuente de los benchmarks:** Adapty, State of Paywalls 2026 (App Store, oct 2025 a sep 2026), vía la skill `paywall-expert`.

> **Límites.** Este repo no tiene datos medidos de conversión de Porty. Adapty no tiene categoría Finanzas: todo es "All categories", solo App Store, y la conversión es por región. Un benchmark dice dónde mirar, no qué va a pasar en Porty. US$10 y US$15 son los precios de referencia de los documentos, no precios confirmados en las tiendas.

## Veredicto: FIX FIRST (corregido en §1), 74/100

Puntaje a criterio, sobre las capturas renderizadas, antes de los cambios. Sirve para comparar versiones, no predice conversión.

| Área | Puntos | Por qué |
|---|---|---|
| Valor | 17/25 | Buenos títulos por motivo, salvo cuota y datos de mercado, que hablaban de lo que falta |
| Oferta | 17/25 | Dos planes, anual con ahorro real. Abre en Mensual aunque la cartera se sigue por años |
| Claridad | 16/20 | Precio, período y renovación a la vista. Sin precio, el botón seguía activo |
| Confianza | 12/15 | Cerrar visible, restaurar, términos y privacidad. Faltaba cómo cancelar desde Ajustes |
| Acción | 8/10 | El botón nombra el plan. En iPhone SE queda al borde del pliegue |
| Terminación | 4/5 | Claro, oscuro y 375 px sin desbordes |

## 1. Implementado

| Cambio | Tipo | Por qué |
|---|---|---|
| Sin precio, el botón de compra se apaga y aparece "Volver a cargar los precios" | Riesgo de rechazo | Apple pide el precio completo en pantalla; ya era sugerencia de compliance del 02/11 |
| "Gestionar suscripción" en Ajustes para planes pagos; abre la tienda donde se compró | Requisito | Google Play pide acceso en la app a un método de cancelación en línea. Solo estaba al borrar la cuenta |
| Cuota: "Consultas agotadas" → "Seguí con Porty este mes"; el subtítulo nombra el plan siguiente y su cupo | Copy | Dice qué se gana. A quien ya es Premium le nombra Gold |
| Mercado: "Datos de mercado no incluidos en tu plan" → "Mirá más allá de tu cartera" | Copy | Ídem |
| Interruptor `paywall_annual_first`: el selector abre en Anual. **Sale apagado (0 %)** | Experimento | §3 |
| `default_period` en `paywall_plan_tapped` y `paywall_dismissed` | Medición | Sin esto no se puede leer el experimento |

Fuentes: [Apple, suscripciones](https://developer.apple.com/app-store/subscriptions/) y [Google Play, suscripciones](https://support.google.com/googleplay/android-developer/answer/9900533), consultadas el 2026-12-24. Textos revisados contra las reglas de `porty-compliance` (sin rendimientos, sin recomendaciones, sin claims absolutos).

## 2. Lo que la skill sugiere y NO conviene a Porty

- **Plan semanal.** Es el 62 % de los ingresos del reporte, pero sirve para necesidades puntuales. La cartera se sigue durante años.
- **Cerrar demorado u oculto, y descuento al cerrar.** Chocan con "premium silencioso"; el descuento además enseña a cerrar primero.
- **Plan de por vida.** Cobro único contra un costo de IA que no termina.
- **Más tests de textos y visuales.** Subieron el LTV en 35 % de los tests; primero la oferta.

## 3. Precio anual: revisar antes de crear los productos

La propuesta vigente es 10× el mensual (US$99,99 y US$149,99).

| | Dato |
|---|---|
| Mensual US$10 | Está en la mediana de EE. UU. (US$9,99). **No tocar** |
| Anual US$99,99 | 2,5× la mediana de EE. UU. (US$39,99) y arriba del percentil 90 (US$69,99). En LATAM la mediana es US$30,11 y el p90 US$59,40 |
| Competidores de finanzas | Robinhood Gold US$50, Delta US$59 a 100, Snowball US$79,99, getquin ~90 €, Copilot US$95 |

Los competidores justifican estar arriba de la mediana general, pero US$99,99 queda en el techo de los dos grupos, para una marca nueva.

**Recomendación: Premium anual US$69,99 y Gold anual US$119,99** (ahorro de 41 % y 33 % frente a US$10 y US$15 por mes).

Margen mensual después de IA, con comisión de 15 % y turnos típicos (costos **supuestos**, tabla 3.3 de `docs/business/metrics/2026-11-02-embudo-a-pago.md`):

| Anual | Neto por mes | Uso 50 % | Uso 100 % |
|---|---|---|---|
| Premium 99,99 | 7,08 | 5,18 | 3,38 |
| **Premium 69,99** | 4,96 | 3,06 | 1,26 |
| Premium 59,99 | 4,25 | 2,35 | 0,55 |
| Gold 149,99 | 10,62 | 6,17 | 1,77 |
| **Gold 119,99** | 8,50 | 4,05 | −0,35 |
| Gold 99,99 | 7,08 | 2,63 | −1,77 |

- **Qué la haría fallar:** en primer pago, US$69,99 necesita 43 % más compradores que US$99,99 para empatar, y US$119,99 necesita 25 % más que US$149,99. Nadie sabe hoy si eso pasa. Con comisión de 30 % el margen es menor (Premium 69,99 al 100 % de uso: US$0,38).
- **Gold no debería bajar de US$119,99** hasta medir el p99 de su costo de IA.
- **LATAM:** usar precio por país en la tienda, no la conversión directa del dólar. Los tests de localización son los de mejor resultado del reporte (LTV arriba en 62 %).

### Experimento: abrir en Anual

A favor: es la preselección más común (43 % de los paywalls) y va con un hábito largo. En contra: el "+25 a 40 % de ingreso por usuario" sale solo de tests ganadores y combinado con prueba gratis; no es un pronóstico. El precio anual completo es el que se ve y Mensual queda a un toque.

- **Cuándo:** con los anuales aprobados y vendiéndose. **Cómo:** `percent: 50` en `app_config`.
- **Métrica:** ingreso neto por persona que vio el selector. **Guardarraíl:** reembolsos.
- **Apagar si:** el ingreso neto por persona es claramente menor. Con menos de 25 compradores por grupo no se decide nada.
- **Tamaño:** desde 1,5 % de conversión (la mediana general es 1,51 %), ver +20 % pide 28.301 personas por grupo y ver +50 %, 5.131. Con poco tráfico queda en HOLD y se decide por criterio.

```sql
with visto as (
  select user_id, min(props->>'default_period') as abrio_en
  from public.product_events
  where name in ('paywall_plan_tapped', 'paywall_dismissed')
    and props ? 'default_period'
  group by user_id
  having count(distinct props->>'default_period') = 1
), compra as (
  select distinct on (user_id) user_id, props->>'tier' as tier, props->>'period' as period
  from public.product_events
  where name = 'purchase_result'
    and props->>'action' = 'purchase' and props->>'result' = 'success'
  order by user_id, created_at
)
select v.abrio_en, c.tier, c.period, count(*) as personas
from visto v left join compra c using (user_id)
group by 1, 2, 3 order by 1, 2, 3;
```

Las personas y compradores van a `pw.py compare`, con el neto por comprador de cada grupo.

## 4. Conversión: el primer día es el hueco más grande

En el reporte, 93 % de las primeras compras ocurre el día 0 y la vista en la primera sesión convierte 0,85 % contra 0,23 % después (parte es que esos usuarios ya venían más decididos). En Porty, quien termina el diagnóstico solo ve los planes si toca una fila o choca con un límite.

1. **Primero, medir:** `product_funnel` y paywall visto → compra por `source` (consultas en `docs/business/metrics/2026-11-02-embudo-a-pago.md`). Decide todo lo demás.
2. **Propuesta: mostrar los planes una vez, después del primer diagnóstico**, con el cierre visible y el diagnóstico completo gratis. Cambia la decisión del 02/11 ("una fila tranquila, sin modal"): la decide el usuario.
3. **Prueba de 7 días en el anual.** Los tests de prueba gratis subieron el LTV en 60 % de los casos y la conversión en 40 %; en anual, 4 a 7 días convierte 21,3 % contra 18,9 % con 1 a 3. Requiere levantar la decisión del 26/10 y que el paywall muestre duración, fecha de cobro y precio posterior. **No configurarla en las tiendas antes de ese cambio.** Una a la vez con el punto 2.

## 5. Adquisición: sin anual, los ads no cierran

Costo por instalación máximo para empatar, por cada 1 % de instalaciones que paga (primer pago, comisión 15 %, sin IA, impuestos ni reembolsos):

| Plan comprado | Neto | CPI máximo por cada 1 % |
|---|---|---|
| Premium mensual US$10 | 8,50 | US$0,085 |
| Premium anual US$69,99 | 59,49 | US$0,595 |

El mensual suma renovaciones después, pero la plata del anuncio sale hoy. **No escalar ads hasta tener el anual vendiéndose y una conversión instalación → pago propia.** La conversión "vio el paywall → pagó" de Adapty no sirve para esta cuenta.

Los mensajes de planes en redes y Google Play ya distinguen qué es gratis, Premium y Gold: no hacen falta cambios.

## 6. Retención, en orden

1. **Anual** (§3): evita once decisiones de renovar.
2. **Período de gracia de cobro** en App Store Connect y Play Console: recupera pagos fallidos sin cortar el plan. Solo configuración; probar en sandbox que el webhook mantiene el plan.
3. **Informe del sábado y brief diario**: ya son el gancho recurrente; falta confirmar que el push llega (`docs/ops/tareas.md`).
4. **Oferta de regreso** para quien canceló, cuando haya bajas suficientes. Hasta 30 % de descuento: a seis meses conserva 90 % del ingreso por suscriptor, contra 70 % con 31 a 60 %. Los que vuelven con oferta son el mejor uso del descuento (56 % sigue pagando a los tres meses).

## 7. Decisiones del usuario

1. Precio anual: US$69,99 / US$119,99, o mantener 10×.
2. Planes una vez después del primer diagnóstico: sí o no.
3. Prueba gratis de 7 días en el anual: sí o no, y después del punto 2.
4. Cuándo prender `paywall_annual_first`.

Pendiente para mirar con datos: en motivos de Premium, Premium va primero pero "Recomendado" queda en Gold. Puede funcionar como ancla o confundir; es una decisión vigente y no se tocó.
