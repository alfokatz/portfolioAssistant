# Serie "Las funciones de Porty" (HyperFrames)

Diez videos 9:16 a 60 fps: una presentación de Porty para quien no lo conoce, en versión larga y corta, y ocho por función, más las imágenes fijas. Cada video abre con una animación propia, sigue con la **app real grabada** y cierra con Porty.

| Video | Dura | Gancho | Qué se ve de la app | Plan |
|---|---|---|---|---|
| `presentacion` | 99,9 s | "¿Tenés inversiones y no las entendés?" | Qué es Porty, cómo se usa en tres pasos (traés, preguntás, entendés), cuatro preguntas directas en el chat (cartera, noticias, análisis de Microsoft, Apple contra Microsoft), siete funciones y qué ganás | Mixto |
| `presentacion_corta` | 37,2 s | "¿Tenés inversiones y no las entendés?" | Quién es Porty, dos preguntas en el chat (cartera y Apple contra Microsoft), noticias, una meta y una alerta | Mixto |
| `noticias` | 28,7 s | "Demasiadas noticias. ¿Cuáles te importan?" | Las 9 secciones de Noticias, los resúmenes apareciendo y "¿Cómo me afecta?" en el chat, con el anillo de la cartera | Premium |
| `metas` | 25,6 s | "Quiero irme de viaje. ¿Cuánto ahorro?" | Metas, "Viaje" y "¿Y si ahorro $300 por mes?": curva de ahorro y control que recalcula | Premium |
| `alertas` | 19,8 s | "¿Otra vez mirando el precio?" | La alerta pedida y confirmada en el chat | Free (1 alerta) |
| `proactivo` | 21,1 s | "No hace falta que mires la app todo el día." | Inicio, "También te marco 3 cosas" y "¿Cuánto me falta para Notebook?" con el avance de la meta | Mixto |
| `plan` | 21,4 s | "Este era tu plan. ¿Sigue igual?" | Mi plan de cartera y "¿Cómo reparto $500 de aporte?" con el reparto | Premium |
| `semanal` | 19,5 s | "¿Cómo te fue esta semana?" | Tu semana y "Resumime la semana en dos líneas" con la mejor y la peor | Gold |
| `brief` | 18,7 s | "Buen día. ¿Qué pasó con lo tuyo?" | Inicio, "Hoy en tu cartera" y "¿Cómo me afecta?" con el gráfico de NVIDIA | Free |
| `cargar` | 25,8 s | "Traer tu cartera es simple y rápido." | Seis maneras de traer la cartera: eToro, otro bróker, captura, archivo, voz y a mano | Mixto: la conexión con brókers es Premium (eToro trae una importación gratis en Free) |

El de diagnóstico ("6 inversiones distintas. ¿Estás diversificado?") está en `../cien-puntos/`.

## Cómo se arma
1. `./grabar.sh [toma…]` graba las pantallas reales (necesita Flutter y FFmpeg). Corre `test/screenshots/marketing_recordings_test.dart`: los widgets de la app con una cartera de ejemplo de $10.000 en activos reales (VOO, Microsoft, BND, Coca-Cola, NVIDIA y XLK), con los logos que usa la app. Al lado de cada `.mp4` queda un `.json` con el segundo de cada momento: las escenas se sincronizan con eso. No es una filmación de un teléfono: la barra de estado, el marco y el círculo del dedo se agregan.
2. `node build.mjs [nombre…] [--lanzada]` arma cada proyecto en `.build/<nombre>/`. `--lanzada` cambia "Próximamente…" por "Descargala gratis…".
3. En `.build/<nombre>/`: `npx --yes hyperframes@0.9.33 check` y `render -q delivery --video-frame-format png`.
   Las dos presentaciones comparten piezas en `presentacion-partes.mjs`.
4. `node imagenes/build.mjs <carpeta>` hace las imágenes (4:5 y 9:16) con cuadros de las mismas grabaciones.

Salida: `docs/marketing/ads/piezas/2026-12-27/`. Licencias de música y efectos: `assets/CREDITOS.md`.

## Versión en inglés

Las mismas escenas, con textos pensados para un público angloparlante (no son traducciones literales): cada texto va como `LG('español', 'inglés')` en la escena.

- `IDIOMA=en ./grabar.sh [toma…]` graba la app en inglés en `grabaciones/en/`. Los textos de ejemplo están en `test/screenshots/marketing_english.dart`; si falta uno, la toma falla en vez de salir en español.
- `IDIOMA=en node build.mjs [nombre…]` arma en `.build/en/`; `IDIOMA=en node imagenes/build.mjs <carpeta>` e `IDIOMA=en node sonido.mjs [nombre…]` hacen lo suyo.
- El de diagnóstico: en `../cien-puntos/`, `node ingles.mjs` arma `.build/en/` con la grabación en inglés; después de renderizarlo ahí, `IDIOMA=en node sonido.mjs diagnostico`.
- Salida: `docs/marketing/ads/piezas/2026-12-27/en/`.
- Si cambiás un título, mirá un cuadro: tiene que entrar en dos líneas.

## Sonido

`sonido.mjs` arma una sola mezcla por video: un tema de fondo distinto para cada uno (tabla `MUSICA`) y los efectos de cada escena (`sfx: [nombre, segundo, dB, grado]`, nombres en la tabla `FX`). Los efectos rotan de archivo para no repetirse y las `nota` suenan en la tonalidad del tema.

- Cambiar solo el sonido, sin volver a renderizar: `node sonido.mjs [nombre…]`. Reemplaza el audio de los mp4.
- Cambiar un tema: poné el completo en una carpeta (guiones bajos en el nombre), editá `MUSICA` y corré `node sonido.mjs --eventos <video> > ev.json && python3 alinear.py <carpeta> ev.json`. Elige el tramo para que un golpe de la música caiga cuando aterriza Porty.
- `cien-puntos` también se mezcla acá: después de renderizarlo, `node sonido.mjs diagnostico`.

## Qué está simulado en las grabaciones
- Precios, noticias, cartera y respuestas del servidor son de ejemplo. En `cargar`, el paso del navegador (iniciar sesión en eToro, elegir el archivo o la foto) no se ve, y la lectura del archivo y el dictado responden más rápido que en la vida real.
- Las curvas de precios salen de `test/screenshots/marketing_prices.dart`: pasos al azar, siempre los mismos, que terminan en los números que muestra cada pantalla.
- Las empresas y los fondos son reales; precios, variaciones y noticias no. Los pesos de tecnología y de NVIDIA dentro de VOO y XLK son aproximados.
- En el chat, la pantalla, las tarjetas y el chequeo de la respuesta son de la app; el texto de Porty está escrito en `test/screenshots/marketing_chat_fakes.dart` (no lo generó el modelo) y llega más rápido que en la vida real.

## Textos legales
Por pedido del usuario (29/12/2026), ni los videos ni las imágenes llevan avisos en pantalla: distraen del anuncio. Si `porty-compliance` o la plataforma los piden, van en el texto del anuncio:
- Todos: "Pantallas de ejemplo. No es asesoramiento financiero."
- Con rendimientos (`presentacion`, `presentacion_corta`, `brief`, `semanal`, `proactivo`): "Rendimientos pasados no garantizan resultados futuros."
- Con funciones pagas: el plan de cada pieza está en la tabla de arriba.

## Antes de publicar
- Hay activos reales con nombre, logo, variaciones y noticias inventadas. El manual de anuncios (`docs/marketing/ads/prompt-claude-code-videos.md`) pide no nombrar tickers; el usuario pidió mostrarlos. `porty-compliance` tiene que decidir si se puede publicar así, ahora sin el aviso "datos de ejemplo" en pantalla, o si hay que usar datos y titulares verdaderos.
- `cargar` muestra las marcas eToro, Binance, Interactive Brokers, Schwab y Webull tal como están en la app: `porty-compliance` tiene que confirmar que se pueden usar en un anuncio.
- `porty-compliance` tiene que revisar todos los textos: son nuevos.
- `presentacion`, `presentacion_corta`, `alertas`, `proactivo` y `brief` dicen "te avisa" o muestran una notificación: no publicar hasta que el push funcione en producción (B4).
- Cambiar el cierre con `--lanzada` cuando la app esté en las tiendas.
