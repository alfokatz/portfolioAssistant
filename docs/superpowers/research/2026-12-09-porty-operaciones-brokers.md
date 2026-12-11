# Discovery: qué trae cada bróker (Paso 0 de la tanda 3b)

**Fecha:** 2026-12-09 · **Autor:** porty-backend-dev · **Alcance:** lectura de código y migraciones del repo (`etoro-sync`, `binance-sync`, `snaptrade-sync`, migraciones de sync). **No se usaron cuentas, datos de usuarios ni producción; no se guardó nada nuevo.** Los términos de cada API (qué se puede guardar y mostrar) **no se leyeron**: queda para revisión humana (S8).

## Resumen

| | eToro | Binance | SnapTrade (IBKR, Schwab, etc.) |
|---|---|---|---|
| Abiertas | **un lote por posición** (`positionID`, `openRate`, `openDateTime`) | **un agregado por activo** (`external_id = asset`), costo promedio y fecha de apertura estimadas de los trades | **un lote por compra** (`account:ticker:lot_id`), de tax lots con fecha o del historial de operaciones |
| Fecha de compra | real (`openDateTime`) | `openedAt` del costo promedio, o la fecha del sync si no hay trades (queda `purchase_date_known = true` por defecto: **no distingue**) | real; `purchase_date_known = false` para lo que el historial no explica (transferencias, compras previas) |
| Cerradas | sí (`closed_positions`, `avg_purchase_price` = `openRate`, `close_price`, `closeTimestamp`; cierre parcial = otra fila) | **no hay** | sí, por FIFO sobre ventas |
| Fecha de compra del lote cerrado | **no se guarda** (solo `close_date`) | n/a | **no se guarda** |
| `realized_pnl` | `netProfit` del bróker (ya con comisiones y dividendos); puede ser null | n/a | calculado por Porty: `(venta − costo medio) × unidades − comisión` |
| Dividendos | no se importan (solo incluidos dentro de `netProfit`) | no | `REI` (reinversión) se trata como compra; dividendos en efectivo no se importan |
| Comisiones | no se importan por separado | descontadas de la cantidad si se pagan en el activo | la comisión de la compra se suma al precio del lote (`price + fee/units`) |
| Moneda | solo listados de EE. UU. (`openRate` en USD); no US, CFD, cripto, apalancadas y copiadas se saltean | cripto como `BTC`, etc.; precio por pares USDT/USDC | la `currency` de la posición viaja en `snaptrade.ts` pero **la fila no la guarda**: las filas de `positions` no tienen moneda |
| Compra nueva llega como | **fila nueva** (`positionID` nuevo) | **cambio de cantidad** de la misma fila (upsert por `asset`) | **fila nueva** si es un lote nuevo; cambio de cantidad si el bróker agrega |
| Id estable de la fila | upsert por `(user_id, source, external_id)`: el `id` **no cambia** entre syncs | ídem | ídem (el `lot.id` `rest` es el único inestable) |

## Confirmaciones pedidas por la spec

- **S1 (confirmada):** `closed_positions` no tiene fecha de compra (`close_date`, `closed_at`, `created_at`; en las tres es la de cierre). La tasa anual no puede incluir cerradas; el acumulado sí.
- **S2 (confirmada con salvedad):** eToro y SnapTrade crean **fila nueva** por compra; Binance **no** (agrega la cantidad). v1 detecta lotes nuevos: la pregunta de B6 sirve con eToro y SnapTrade; con Binance nunca aparece. El hueco es el aceptado en R5 de la spec.
- **Salvedad de B6:** una conexión nueva (primer sync completo) trae lotes viejos con fecha pasada; el candidato exige `purchase_date >= greatest(meta creada, hoy − 45 días)`, así que solo aparecen lotes de las últimas semanas posteriores a la meta. Un primer sync puede traer alguno legítimamente reciente: se pregunta, no se guarda.
- **S3 (moneda, para flutter-dev):** `positions` no guarda moneda. eToro importa solo EE. UU. (USD); SnapTrade puede traer posiciones de otras monedas sin marcarlas en la fila. Cómo decide la app qué cotiza en USD es de `quoteRepository`, no de la base.
- **S4:** no se miró (es del edge `yahoo`).

## Recomendaciones

1. **No hace falta tabla de operaciones para la v1** de B2 y B6. Si se quisiera tasa por posición, dividendos cobrados o aportes en Binance, hace falta guardar operaciones/movimientos: es otra spec y **otra revisión de compliance** (dato financiero más sensible, con retención y borrado propios).
2. Para que Binance entre en la detección de aportes habría que guardar la cantidad vista en el sync anterior (estado nuevo): fuera de alcance.
3. Guardar `purchase_date_known = false` para Binance cuando no hay trades (hoy la fecha es la del sync y cuenta como "conocida", lo que inflaría la cobertura de B2): es un fix chico en `binance-sync` para decidir con el architect; no se tocó.
4. Revisar los términos de cada API (S8) antes de prender B2.
