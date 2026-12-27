# Serie "Las funciones de Porty" (HyperFrames)

Ocho videos 9:16 a 60 fps, uno por función, más las imágenes fijas. Cada video abre con una animación propia, sigue con la **app real grabada** y cierra con Porty.

| Video | Dura | Gancho | Qué se ve de la app | Plan |
|---|---|---|---|---|
| `noticias` | 16,9 s | "Demasiadas noticias. ¿Cuáles son tuyas?" | Noticias: explicación de Porty y deslizar a la siguiente | Premium |
| `metas` | 17,2 s aprox. | "Quiero irme de viaje. ¿Cuánto ahorro?" | Metas y detalle de "Viaje" | Premium |
| `alertas` | 17,3 s aprox. | "¿Otra vez mirando el precio?" | Crear una alerta de precio | Free (1 alerta) |
| `proactivo` | 17,9 s | "No hace falta que mires la app todo el día." | Inicio y "También te marco 3 cosas" | Mixto |
| `plan` | 17 s | "Este era tu plan. ¿Sigue igual?" | Mi plan de cartera y "¿Vas a invertir más plata?" | Premium |
| `semanal` | 16,1 s | "¿Cómo te fue esta semana?" | Tu semana | Gold |
| `brief` | 15,7 s aprox. | "Buen día. ¿Qué pasó con lo tuyo?" | Inicio y "Hoy en tu cartera" | Free |
| `cargar` | 26,8 s aprox. | "¿Cargar todo a mano? Solo si querés." | Seis maneras de traer la cartera: eToro, otro bróker, captura, archivo, voz y a mano | Mixto: la conexión con brókers es Premium (eToro trae una importación gratis en Free) |

El de diagnóstico ("6 inversiones distintas. ¿Estás diversificado?") está en `../cien-puntos/`.

## Cómo se arma
1. `./grabar.sh [toma…]` graba las pantallas reales (necesita Flutter y FFmpeg). Corre `test/screenshots/marketing_recordings_test.dart`: los widgets de la app con una cartera inventada de $10.000 y activos que no existen. No es una filmación de un teléfono: la barra de estado, el marco y el círculo del dedo se agregan.
2. `node build.mjs [nombre…] [--lanzada]` arma cada proyecto en `.build/<nombre>/`. `--lanzada` cambia "Próximamente…" por "Descargala gratis…".
3. En `.build/<nombre>/`: `npx --yes hyperframes@0.9.33 check` y `render -q delivery --video-frame-format png`.
4. `node imagenes/build.mjs <carpeta>` hace las imágenes (4:5 y 9:16) con cuadros de las mismas grabaciones.

Salida: `docs/marketing/ads/piezas/2026-12-27/`. Efectos de sonido: Pixabay (`assets/sfx/`).

## Qué está simulado en las grabaciones
- Precios, noticias, cartera y respuestas del servidor son de ejemplo. En `cargar`, el paso del navegador (iniciar sesión en eToro, elegir el archivo o la foto) no se ve, y la lectura del archivo y el dictado responden más rápido que en la vida real.
- En "Escribilo o decilo", el ejemplo de la app (VOO, QQQ, NVDA) se cambió por los activos inventados.

## Antes de publicar
- `cargar` muestra las marcas eToro, Binance, Interactive Brokers, Schwab y Webull tal como están en la app: `porty-compliance` tiene que confirmar que se pueden usar en un anuncio.
- `porty-compliance` tiene que revisar todos los textos: son nuevos.
- `alertas`, `proactivo` y `brief` dicen "te avisa" o muestran una notificación: no publicar hasta que el push funcione en producción (B4).
- Cambiar el cierre con `--lanzada` cuando la app esté en las tiendas.
- Sumar música desde la biblioteca comercial de la red.
