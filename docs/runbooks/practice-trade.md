# Runbook: operar en práctica (cuenta demo de eToro)

Estado al 2026-12-30: **implementado y probado solo contra un eToro falso. Nada desplegado, ningún secreto cargado y ninguna orden mandada a eToro.**

Spec y decisiones: `docs/superpowers/specs/2026-12-30-operar-en-practica-etoro.md`.

## 1. Antes de prenderla (tarea 0, pendiente)

1. En https://builders.etoro.com/dashboard crear **otra** aplicación OAuth, "Porty Práctica":
   - permisos: `openid`, demo lectura y demo escritura; ninguno de cuenta real;
   - redirect: `https://<ref de develop>.supabase.co/functions/v1/practice-trade/callback`;
   - `allowedGcids`: solo la cuenta de eToro del dueño. Sumar testers necesita la respuesta escrita de eToro.
2. Con autorización explícita, mandar una compra y una venta de US$50 virtuales y comparar cada respuesta con `supabase/functions/practice-trade/etoro_demo.ts`. Es el único archivo que conoce rutas y campos de órdenes. Confirmar:
   - que `demo:write` alcanza para operar o hace falta `trade.demo:write`;
   - la búsqueda por `referenceId` de una compra y la ruta de estado de una venta;
   - los números de `status.id`;
   - `isExchangeOpen` en la búsqueda de instrumentos (sin ese dato no se opera: `quote_unavailable`);
   - si repetir un `x-request-id` crea una orden o dos (hoy no se repite nunca, salvo después de un 401);
   - la ruta del costo estimado (hoy `estimatedCostUsd` es siempre null y la app dice que eToro no lo informó).

## 2. Prenderla en develop

**Nunca en producción.** Secretos (`supabase secrets set --project-ref <ref de develop>`):

| Secreto | Valor |
|---|---|
| `PRACTICE_ETORO_CLIENT_ID`, `PRACTICE_ETORO_CLIENT_SECRET` | los de "Porty Práctica" |
| `PRACTICE_ETORO_REDIRECT_URI` | idéntica a la registrada |
| `PRACTICE_PROJECT_REF` | el ref del proyecto develop. Si no coincide con `SUPABASE_URL`, la función responde 503 |
| `PRACTICE_APP_REDIRECT` | opcional; por defecto `porty-etoro://callback` |

Y sumar al usuario:

```sql
update public.app_config
   set value = '{"percent": 0, "users": ["<uuid>"]}'::jsonb, updated_at = now()
 where key = 'practice_trading';
```

La app además exige un build con `APP_ENV=develop`.

`delete-account` revoca estos tokens con el mismo cliente: se despliega junto con `practice-trade`.

## 3. Apagarla

Para dejar de aceptar órdenes ya, borrar el secreto `PRACTICE_PROJECT_REF` (todo da 503) o vaciar `users` (403; desconectar sigue andando).

## 4. Órdenes que no cierran

| Estado | Qué significa | Qué hacer |
|---|---|---|
| `unknown` | eToro no contestó al mandarla. **Puede existir.** | Nada: cada consulta la busca. A los 10 minutos pasa a `unresolved` |
| `accepted` por mucho tiempo | eToro la recibió y no dice que se ejecutó | Igual que arriba |
| `unresolved` | No se pudo averiguar | Mirar la cuenta demo en eToro. Si después aparece, la próxima consulta la corrige |

Nunca volver a mandar a mano una orden `unknown`.

```sql
select status, reject_reason, count(*) from public.practice_orders
 where created_at > now() - interval '7 days' group by 1, 2 order by 3 desc;
```

Los logs de la función dicen la operación y el resultado, sin tokens, usuarios, tickers ni montos.

## 5. Face ID, huella y código

- La app usa `local_auth`. Cambió `MainActivity` a `FlutterFragmentActivity` (lo exige en Android): en el primer build de develop hay que probar en un Android real que abran bien el login, los widgets y los pagos.
- En Android 8 o anterior el diálogo de huella pide un tema AppCompat; Porty no lo usa, así que ahí puede fallar. Falla cerrado: no se manda la orden.
