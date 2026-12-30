# Runbook: comprar y vender en eToro desde Porty

Estado al 2026-12-30: **implementado para la cuenta real y probado solo contra un eToro falso. Está apagado: no hay secretos cargados y nunca se mandó una orden a eToro.**

La cuenta que se opera la decide el servidor con `TRADING_ENVIRONMENT`:

- `real`: la plata del usuario.
- `demo`: dinero virtual. Es el mismo código con otras rutas; sirve para probar antes de usar plata.

Sin ese secreto, no funciona. Una conexión o un precio de una cuenta nunca valen en la otra.

Decisiones de diseño: `docs/superpowers/specs/2026-12-30-operar-en-practica-etoro.md` (la sección 0 dice qué cambió).

## 1. Guía: qué hacer en eToro

Tiempo de espera desconocido: si eToro revisa la app, depende de ellos.

### Paso 1. Preparar tu cuenta

1. Entrar a eToro con la cuenta de Porty y confirmar que esté **verificada** (documento y domicilio).
2. Tener algo de saldo en la cuenta real para la prueba (alcanza con US$50).
3. Anotar el **GCID**, el número de usuario de eToro. No es el nombre de usuario; el portal de builders lo pide para las cuentas de prueba.

### Paso 2. Crear la aplicación

En https://builders.etoro.com/dashboard, "OAuth applications", crear una **nueva**. No tocar la que ya existe para sincronizar: esa sigue siendo de solo lectura.

| Campo | Valor |
|---|---|
| Nombre | `Porty Trading` (lo ve el usuario al autorizar) |
| Ícono | la misma URL pública que la app actual |
| Redirect URI | `https://<ref de develop>.supabase.co/functions/v1/trading/callback` |
| Permisos obligatorios | `openid` |
| Permisos opcionales | `etoro-public:trade.real:read`, `etoro-public:trade.real:write`, `etoro-public:trade.demo:read`, `etoro-public:trade.demo:write` |
| Cuentas permitidas (`allowedGcids`) | solo tu GCID |

- **No marcar** nada de retiros, transferencias ni datos personales. Porty rechaza la conexión si recibe permisos de más.
- Si el catálogo los llama `etoro-public:real:read` y `real:write`, usar esos y cargar también el secreto `TRADING_ETORO_SCOPES` (paso 4).
- Si **no aparece ningún permiso de escritura**, o al crear da 403, la cuenta no está habilitada. Pedirlo en https://builders.etoro.com/app-registration con el texto del paso 3. Sin eso no se puede seguir.

El **client secret se muestra una sola vez**. Guardarlo en un gestor de contraseñas. Nunca en un chat, un mail o el repo.

### Paso 3. Pedirle permiso escrito a eToro

Hace falta antes de dárselo a **cualquier otra persona**. Los términos públicos limitan el uso a la propia cuenta y excluyen usarlo en nombre de terceros sin autorización. Para probar con tu cuenta no hay que esperar la respuesta.

> **Subject:** Porty: permission to place orders on behalf of consenting eToro users
>
> Hello eToro Builders team,
>
> I'm the founder of Porty (https://portfolioai.app), a portfolio app with an AI assistant. We'd like our users to buy and sell US stocks and ETFs in their own eToro account from Porty, through your OAuth flow.
>
> - Every order is requested by the user, shown with its price, and confirmed by them with Face ID, fingerprint or passcode. The assistant never picks an asset or an amount, and never sends an order by itself.
> - Unleveraged market orders only, up to US$1,000 per purchase and 10 orders a day.
> - We don't request withdrawal, transfer or personal-data permissions.
>
> Could you confirm:
>
> 1. Can we offer this to Porty users? Porty is a paid subscription app, outside the eToro App Store. Is a partner agreement needed?
> 2. How do we move the application from "InDev" to "Approved" with trading write scopes?
> 3. In which countries can this be offered, and what disclosures must we show?
>
> Happy to share a demo.

El borrador de `docs/superpowers/research/2026-10-08-etoro-contact-email.md` dice que Porty nunca opera. Si todavía no se mandó, no mandarlo así.

### Paso 4. Cargar los secretos

En el panel de Supabase, proyecto **develop**: Edge Functions → Secrets.

| Secreto | Valor |
|---|---|
| `TRADING_ENVIRONMENT` | `demo` para la primera prueba; después `real` |
| `TRADING_ETORO_CLIENT_ID`, `TRADING_ETORO_CLIENT_SECRET` | los de "Porty Trading" |
| `TRADING_ETORO_REDIRECT_URI` | idéntica a la registrada |
| `TRADING_PROJECT_REF` | el ref de develop. Si no coincide con el proyecto, la función responde 503 |
| `TRADING_ETORO_SCOPES` | opcional: los permisos separados por espacios, si el catálogo usa otros nombres |
| `TRADING_APP_REDIRECT` | opcional; por defecto `porty-etoro://callback` |

`delete-account` revoca estos permisos con el mismo cliente: se despliega junto con `trading`.

### Paso 5. Prenderlo para tu usuario

```sql
update public.app_config
   set value = '{"percent": 0, "users": ["<tu uuid de Porty>"]}'::jsonb, updated_at = now()
 where key = 'trading';
```

La app además exige un build con `APP_ENV=develop`.

### Paso 6. Probar

1. **Primero en demo:** una compra y una venta de US$50 virtuales. Es la primera vez que este código habla con la API de órdenes, y ahí un error no cuesta plata.
2. Comparar lo que muestra Porty con lo que muestra eToro.
3. Cambiar `TRADING_ENVIRONMENT` a `real`, reconectar en la app y repetir con US$10 o US$20 reales, con el mercado abierto (10:30 a 17 h de Argentina en verano del norte, 11:30 a 18 h en invierno).
4. Hacer la lista de la sección 6.

## 2. Qué falta confirmar contra la API

`supabase/functions/trading/etoro_orders.ts` es el único archivo que conoce rutas y campos de órdenes. Todo falla cerrado, pero hay que mirar:

- qué familia de permisos usa la app (`trade.real:*` o `real:*`), y si alcanza para leer precios e instrumentos;
- la búsqueda por `referenceId` de una compra y la ruta de estado de una venta;
- los números de `status.id`;
- `isExchangeOpen` en la búsqueda de instrumentos (sin ese dato no se opera: `quote_unavailable`);
- los nombres de los costos. En demo la ruta es una suposición; si no existe, la tarjeta dice "No informado". En ventas eToro no lo informa nunca;
- si repetir un `x-request-id` crea una orden o dos (hoy no se repite nunca, salvo después de un 401).

La documentación también menciona `/api/v3/trading/execution/orders`, asíncrona. Se usa la v2, que es la que recomienda su guía.

## 2b. Antes de abrirlo a otros usuarios

El freno está en la app: `tradingEnabledProvider` y `TradingRouter` devuelven apagado en un build de producción. No sacarlo sin:

- la autorización escrita de eToro (paso 3);
- **una segunda verificación en el servidor.** Hoy Face ID se pide solo en la app: con una sesión de Porty robada se podría operar sin él (hasta US$1.000 por compra y 10 órdenes por día; las ventas no tienen tope). No se puede retirar plata. Falta confirmar la identidad del lado del servidor y ponerle tope a las ventas;
- una revisión de un abogado: transmitir órdenes de terceros puede requerir licencia según el país;
- Términos, Privacidad, disclaimers y fichas de las tiendas nuevos: hoy dicen que Porty no ejecuta órdenes. También los textos de la app que dicen "nunca opero" (paywall, Conectar bróker);
- resolver la regla 3.2.1(viii) de Apple: las apps para operar las tiene que publicar la institución financiera que da el servicio.

## 3. Apagarla

Para dejar de aceptar órdenes ya, borrar el secreto `TRADING_PROJECT_REF` (todo da 503) o vaciar `users` (403; desconectar sigue andando).

## 4. Órdenes que no cierran

| Estado | Qué significa | Qué hacer |
|---|---|---|
| `unknown` | eToro no contestó al mandarla. **Puede existir.** | Nada: cada consulta la busca. A los 10 minutos pasa a `unresolved` |
| `accepted` por mucho tiempo | eToro la recibió y no dice que se ejecutó | Igual que arriba |
| `unresolved` | No se pudo averiguar | Mirar la cuenta en eToro. Si después aparece, la próxima consulta la corrige |

Nunca volver a mandar a mano una orden `unknown`.

```sql
select status, reject_reason, count(*) from public.trading_orders
 where created_at > now() - interval '7 days' group by 1, 2 order by 3 desc;
```

Los logs de la función dicen la operación y el resultado, sin tokens, usuarios, tickers ni montos.

## 5. Face ID, huella y código

- La app usa `local_auth`. Cambió `MainActivity` a `FlutterFragmentActivity` (lo exige en Android): en el primer build de develop hay que probar en un Android real que abran bien el login, los widgets y los pagos.
- En Android 8 o anterior el diálogo de huella pide un tema AppCompat; Porty no lo usa, así que ahí puede fallar. Falla cerrado: no se manda la orden.

## 6. Prueba manual antes de dar la fase por buena

En un iPhone y un Android reales, build de develop, primero en demo y después en real:

1. Conectar desde Ajustes y desde el chat. Repetir cancelando en eToro (vuelve sin error) y con otra cuenta de Porty.
2. Comprar US$50 desde la pantalla y desde el chat. El precio, las acciones y el estado coinciden con eToro. En real, si tiene sincronizado eToro, Inicio se actualiza solo; en demo no cambia.
3. Deslizar hasta la mitad y soltar: vuelve y no pide nada. Deslizar hasta el final: pide Face ID, huella o código. Cancelar ahí: vuelve al inicio y no se manda nada. Deslizar dos veces seguidas: una sola orden en eToro. En el chat, deslizar no cambia de pestaña.
4. Cortar la red justo después de Face ID, tres veces: la app dice que no sabe, y al volver la red muestra lo mismo que eToro. Nunca hay dos órdenes.
5. Cerrar la app con una orden en curso y volver a abrirla: la orden sigue en "Órdenes recientes" con su estado.
6. Dejar pasar 2 minutos en la tarjeta: el precio vence y pide otro.
7. Vender una parte y después toda una compra; con dos compras del mismo activo, elegir la segunda.
8. Con el mercado cerrado: lo dice y no manda nada.
9. Chat en español e inglés: "comprá Apple" pregunta el monto; "comprá 100 de Apple" muestra la tarjeta; "comprá 100 de Apple en práctica" con la cuenta real no ofrece la orden; "compré 10 de Apple ayer" registra la compra como siempre; "sí, confirmo" no manda la orden.
10. Sin bloqueo en el teléfono: en real no deja operar y dice por qué; en demo pide confirmar en una hoja.
11. Con VoiceOver y TalkBack, y con el texto al máximo: se leen el monto, el activo y si la cuenta es real.
12. Desconectar con una orden en curso: queda "Sin confirmar", no "En curso" para siempre.
13. Borrar la cuenta: no quedan filas ni secreto.
14. Build de prod: no aparece nada para operar.
