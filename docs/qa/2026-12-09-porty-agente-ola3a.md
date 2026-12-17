# QA manual: agente persistente, tanda 3a (rayos X, dividendos, simular, importar, "qué se publicó")

Spec: `docs/superpowers/specs/2026-12-09-porty-agente-ola3a.md` (§6). Compliance: `docs/legal/reviews/2026-12-09-porty-agente-ola3.md`.
Flags en `app_config` (todos en 0 % por defecto): `porty_xray`, `porty_dividends`, `porty_simulate`, `porty_chat_import`, `porty_why_moved`. Prender de a uno con `users:[<tu id>]`.
Hacerlo en es-ES y en-US, claro y oscuro, iPhone SE y Pro, y una vez con texto grande + lector de pantalla.

## Automatizado (ya cubierto)
- Flags apagados: sin tools ni tarjetas (`assistant_submit_e2e_test.dart`, grupo "tanda 3a"), orden de tools (`insight_tools_test.dart`).
- O3/O4: `porty_data_card_states_test.dart` (es/en, claro/oscuro), `insight_tools_test.dart`.
- Textos prohibidos y placeholders es/en: `test/branding/ola3a_texts_test.dart`.

## Caminos felices
1. Free con VOO + un fondo: "¿qué tengo adentro de mis fondos?" -> tarjeta de rayos X con cobertura y fecha, costo anual estimado, pie de "no es recomendación".
2. "¿Cuánto cobro de dividendos por año?" -> total estimado, fuente y fecha, pie `div_note`; fila sin dato no desaparece; fila en ARS fuera del total.
3. "¿Y si sumo US$ 500 de VOO?" (escribiendo VOO) -> tarjeta con antes/después, `sim_note`; chips alerta / seguimiento / distribución.
4. "¿Y si sumo Apple?" -> resuelve AAPL y simula.
5. "Quiero importar mi resumen" -> botón "Importar resumen o captura"; aviso de IA (O7) antes del selector, una sola vez; al volver, una línea "Importación terminada: N posiciones".
6. Push de `big_move` (Premium/Gold con flag): "NVDA bajó 6,1 % ayer. ¿Querés ver qué pasó?" -> bandeja -> detalle con intro, fuentes con hora y enlace, pie; si el orden lo puso el modelo, dice "Ordenado por Porty".

## Lo que NUNCA debería pasar (si pasa, es bug)
- Con flags apagados aparece cualquier tarjeta, chip `simulate` o tool nueva (revisar también tras apagar el flag con el chat abierto: recién rige al abrir otra charla).
- Simular un ticker que el usuario no escribió (el modelo propuso SPY y el usuario dice "simulá con ese").
- Una simulación `ok` con botón o chip "Registrar compra", o una propuesta de compra/venta en el mismo turno.
- Verde/rojo, "conviene", "te recomiendo", "mejor diversificada" en cualquier tarjeta o push.
- Impuestos o comisiones estimadas en la simulación; "ingreso pasivo", "vas a cobrar US$ X" como promesa.
- Texto del archivo, filas o montos de la importación en la charla, en el episodio pendiente, en una muestra, o en `product_events`.
- "Mandar esta respuesta" en el turno del botón de importar.
- Evento con ticker, monto o nombre de meta.
- Montos o cantidades en el push o en lo que se manda al modelo de titulares; URL en el push.
- Un titular con "price target", "upgrade", "top 5 stocks" en el detalle; un titular de más de 48 h antes del movimiento.
- Free viendo titulares; push del "paywall" `why_moved_free`; cualquier push sin Premium.
- Un push cuando se agotó el tope semanal.
- `get_news` de un ticker con mensaje `why_moved` de menos de 48 h haciendo búsqueda web.
- Aviso de IA repetido en la misma versión, o "Ahora no" abriendo el selector.
- Pantalla rota, desborde a 375 px o texto cortado con letra grande.

## Estados a forzar
| Caso | Cómo | Esperado |
|---|---|---|
| Sin fondos | Cartera con solo acciones | Porty lo dice en una línea; sin tarjeta de rayos X |
| Sin posiciones | Cuenta nueva | Dividendos y simulación vendiendo: texto de vacío, sin tarjeta |
| Sin red | Modo avión al pedir rayos X / dividendos | Mensaje de error calmo, reintento; sin tarjeta a medias |
| Yahoo caído / timeout | Bloquear el dominio en el proxy | `failed`: Porty explica, no inventa números |
| Ticker inexistente | "¿y si sumo ZZZZZ?" | No simula, pide aclarar |
| Sin monto | "¿y si sumo VOO?" | Pregunta cuánto; la hoja arranca con monto vacío |
| Vender lo que no tiene / de más | "vendo 100 de TSLA" | `not_held` / `exceeds_holding`, texto claro |
| Monto enorme / 0 / negativo | US$ 1e12, 0, -500 | Sin NaN ni infinito; mensaje de monto inválido |
| Fondo sin TER | ETF sin comisión | Baja la cobertura de costos; se dice |
| Ex-dividendo en 5 días | Tenencia con ex-fecha cercana | Línea en la apertura; si solo está en watchlist, ninguna |
| Free en ticker ajeno | Simular algo que no tiene, sin consultas gratis | Paywall `simulate` con explicación (`locked`) |
| Bandeja sin titulares | `big_move` sin noticias | Detalle con `why_moved_none`, sin causas inventadas |
| Bandeja cargando / error | Cortar red al abrir | Skeleton, luego reintento; "mensaje que ya no existe" |
| Importación cancelada | Cerrar el flujo sin guardar | Nada se agrega al chat |
| Importación en tope Free | Free con cupo gastado | Línea `import_chat_done_capped` |

## Por plan
- Free: rayos X, dividendos y simular lo propio funcionan; el ticker ajeno gasta consulta gratis o muestra paywall; `why_moved` sin titulares y con `why_moved_free` que abre paywall.
- Premium / Gold: titulares en el detalle; Gold sin cambios en las tarjetas.

## Prerrequisitos
Ola 1 prendida con 2 semanas de lectura y O9 (licencias) resuelto antes de subir B4/B5 de 0 %. No hay evals pagas pendientes de autorizar.
