# Resumen de Porty por noticia (`news-explain`)

2026-12-15. Pedido del usuario: en Noticias, cada nota trae un resumen breve
de Porty (qué pasó y por qué puede importar) y "¿Cómo me afecta?" habla de la
nota, no solo del peso en la cartera. Para **todas** las notas que se muestran.

## Contrato

`POST /functions/v1/news-explain` con el JWT del usuario.

```json
{ "url": "https://…", "title": "…", "source": "Reuters" | "SEC",
  "ticker": "AMZN" | null, "kind": "filing" | "press", "lang": "es" | "en" }
```

Respuesta 200:

```json
{ "status": "ok" | "unavailable" | "failed",
  "summary": "2-3 oraciones, voz de Porty, sin consejo de compra/venta",
  "points": ["hasta 3 hechos concretos, cortos"],
  "url": "<la misma url>", "source": "Reuters", "as_of": "ISO" }
```

- `unavailable`: no hay de dónde sacar contenido (ej. 8-K sin documento
  legible, medio fuera de la allowlist). `summary`/`points` vacíos.
- `failed`: falló la fuente o el modelo; el cliente muestra la frase de
  siempre.
- 400 `invalid` si falta url/title o el url no es https; 401 sin JWT.

## Servidor

- **filing** (`kind: filing`, url de sec.gov): de la url sale la presentación
  (accession y CIK). Con `pressReleaseOf` / `releaseText` de
  `_shared/sec_data.ts` se baja el EX-99.1 o el documento principal (ya
  cacheado), y `gpt-6-luna` **sin** búsqueda web lo resume. Costo ≈ < US$0,001.
- **press**: Responses API con `web_search`, dominios permitidos = el dominio de
  la nota si está en la allowlist de `_shared/news_citations.ts`; si no,
  `unavailable`. El resumen sale de lo que el modelo leyó, atribuido al medio.
  Costo ≈ US$0,01.
- **respaldo con el título** (press, 2027-01-02): si la nota no se pudo leer
  (`unavailable`, sin cita o con un resumen que no pasó los controles), una
  llamada sin búsqueda cuenta el título en el idioma del usuario y agrega "Solo
  pude leer el título…". Clave `explain:title:<sha256(url+título)>|<lang>`, para
  que un título inventado no llegue a otra persona. Costo < US$0,001.
- Modelo: `citationConfig.defaultModel` (gpt-6-luna), override
  `NEWS_EXPLAIN_MODEL`.
- Caché compartida en `data_source_cache`, clave `explain:<sha256(url)>|<lang>`:
  ok 7 días, unavailable 1 día, failed 10 min. Un hit no gasta nada.
- Tope de costo: mismo presupuesto mensual que la capa por ticker
  (`ticker_search`), o uno propio `explainMonthlyUsd` de US$20; al llegar,
  `failed` sin llamar a OpenAI. Rate limit por usuario (30/min).
- Interruptor: el de Noticias (`daily_brief` pieza `feed`). Apagado: 403.
- El texto de la presentación o de la nota es dato de terceros: el prompt
  lo trata como datos, nunca como instrucciones. El resumen no copia frases
  largas de la nota (parafrasea), no predice el precio ni aconseja.

## App

- Cada `NewsArticleCard` pide su resumen al mostrarse (provider por url+lang,
  en memoria la sesión). Mientras carga, skeleton de 2 líneas; con `ok`,
  reemplaza la frase genérica de Porty; si no, queda la frase de siempre.
- Diseño: sin el logo gigante. Encabezado compacto (logo 40 + ticker + medio
  + antigüedad), título, bloque de Porty con el resumen, botones
  "¿Cómo me afecta?" y "Leer completa". Foto o video, si hay, arriba en 16:9.
- "¿Cómo me afecta?" manda el resumen en `screen_context.news.summary` (y
  `points`); la guía del chat dice que es contenido verificado de la nota.
