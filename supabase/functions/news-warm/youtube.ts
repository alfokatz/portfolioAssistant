// Videos de canales de medios (spec §3.8, D4). YouTube Data API v3 con
// `playlistItems.list` sobre la lista de subidas de cada canal de la allowlist
// (`video_channel_allowlist`): 1 unidad de cuota por canal y por lectura.
// NUNCA `search.list` (100 unidades por llamada).
//
// - La clave vive solo en el secreto `YOUTUBE_API_KEY` de la función. Sin
//   clave no se hace nada y no es un error (la pieza de videos viene vacía).
// - Los videos se asignan a temas por palabras clave del título, sin LLM, y
//   (desde el 15/12/2026, gratis en todos los planes) a las empresas de las
//   carteras que nombra el título: `assignTickers`, por nombre de empresa
//   (`sec_ticker_cik.title`) o ticker explícito. Sin `search.list` ni cuota
//   extra: son los mismos videos que ya se bajan.
// - Se guarda metadata mínima (id, título, fecha, canal, idioma, temas): se
//   purga a los 7 días (las políticas de YouTube piden refrescar o borrar a
//   los 30).
// - La clave va en la URL de la API: jamás se loguea la URL ni el cuerpo de un
//   error.

import type { Deps } from "../_shared/common.ts";
import { looksLikeInstructions, mentions } from "../_shared/news_attribution.ts";
import { isRecommendation } from "../_shared/recommendation.ts";

export const youtubeConfig = {
  url: "https://www.googleapis.com/youtube/v3/playlistItems",
  videosUrl: "https://www.googleapis.com/youtube/v3/videos",
  /// Ids por `videos.list` (1 unidad por lote; el máximo de la API es 50).
  statusBatch: 50,
  maxResults: 10,
  /// Canales por corrida (30 canales × 48 lecturas = 1.440 unidades de las
  /// 10.000 diarias).
  maxChannels: 40,
  concurrency: 5,
  timeoutMs: 10_000,
  /// Solo se guarda lo publicado en este lapso (se sirve hasta 48 h).
  maxAgeHours: 72,
};

export type VideoChannel = {
  channel_id: string;
  uploads_playlist_id: string;
  lang: "es" | "en";
  region: string;
  /// Canal de noticias generales: un video sin tema se descarta (no es "de
  /// mercado"). Compliance H3.
  require_topic?: boolean;
};

export type TopicKeywords = { id: string; keywords: string[] };

/// Una empresa a detectar: `ticker` del emisor (formato de `sec_ticker_cik`,
/// ej. `BRK.B`) y sus `names` ya limpios (`companyNames`).
export type Company = { ticker: string; names: string[] };

export type PlaylistVideo = { video_id: string; title: string; published_at: string };

export type VideoRow = {
  video_id: string;
  channel_id: string;
  title: string;
  published_at: string;
  lang: "es" | "en";
  topic_ids: string[];
  region: string;
  fetched_at: string;
  /// Símbolos del emisor que nombra el título (`assignTickers`). Ausente si no
  /// se pudieron cargar las empresas: el upsert no pisa lo guardado antes.
  tickers?: string[];
  /// `status.embeddable`; lo completa `applyVideoStatus`.
  embeddable?: boolean;
};

const videoIdPattern = /^[A-Za-z0-9_-]{11}$/;

/// Items de `playlistItems.list` → videos públicos. Descarta los privados o
/// borrados (YouTube los deja en la lista con ese título), los sin fecha y los
/// ids que no son de un video.
export function parsePlaylistItems(body: unknown): PlaylistVideo[] {
  const items = (body as { items?: unknown[] })?.items;
  if (!Array.isArray(items)) return [];
  const out: PlaylistVideo[] = [];
  for (const it of items as Record<string, unknown>[]) {
    const snippet = (it.snippet ?? {}) as Record<string, unknown>;
    const details = (it.contentDetails ?? {}) as Record<string, unknown>;
    const resource = (snippet.resourceId ?? {}) as Record<string, unknown>;
    const id = String(details.videoId ?? resource.videoId ?? "");
    const title = typeof snippet.title === "string" ? snippet.title.replace(/\s+/g, " ").trim() : "";
    // `videoPublishedAt` es cuándo se publicó el video; `publishedAt` del
    // snippet es cuándo se agregó a la lista (igual para subidas).
    const published = String(details.videoPublishedAt ?? snippet.publishedAt ?? "");
    if (!videoIdPattern.test(id) || title === "" || !Number.isFinite(Date.parse(published))) continue;
    if (/^(private|deleted) video$/i.test(title)) continue;
    out.push({ video_id: id, title, published_at: new Date(published).toISOString() });
  }
  return out;
}

/// Temas del catálogo cuyas palabras clave (es+en) aparecen en el título.
/// Sin ninguno, el video es "de mercado" (general).
export function assignTopics(title: string, topics: TopicKeywords[]): string[] {
  return topics.filter((t) => t.keywords.some((k) => k.trim().length >= 2 && mentions(title, k))).map((t) => t.id);
}

// ---------------------------------------------------------------------------
// Empresas nombradas en el título (videos por activo de la cartera)
// ---------------------------------------------------------------------------

/// Más empresas que esto en un título = repaso o ranking ("las 7 magníficas"),
/// no un video "de" ninguna: no se asigna a nadie.
export const maxTickersPerVideo = 3;

/// Sin tildes, en minúscula y con todo lo que no es letra o dígito como un
/// espacio ("Coca-Cola" y "Coca Cola" quedan iguales).
const norm = (s: string) =>
  s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();

/// Sufijos societarios y de clase que `sec_ticker_cik.title` agrega al nombre
/// ("NVIDIA CORP", "Alphabet Inc.", "AMAZON COM INC", "Class A Common Stock").
const legalSuffixes = new Set([
  "inc", "incorporated", "corp", "corporation", "co", "company", "ltd", "limited", "llc", "lp", "plc", "sa", "nv",
  "ag", "se", "ab", "sab", "de", "cv", "holdings", "holding", "group", "com", "ordinary", "shares", "stock",
  "common", "adr", "ads", "bancorp", "bancorporation",
]);

/// Palabras de giro que el título casi nunca repite ("Palantir Technologies" →
/// "Palantir", "Meta Platforms" → "Meta"). Dan la variante corta del nombre.
const descriptorSuffixes = new Set([
  "technologies", "technology", "platforms", "systems", "industries", "international", "global", "worldwide",
  "enterprises", "pharmaceuticals", "therapeutics", "entertainment", "communications", "software",
  "athletica", "motor", "motors",
]);

/// Cómo nombran los títulos a empresas cuyo nombre legal no se usa
/// ("TSMC", "Mercado Libre", "Banco Galicia", "Disney"). Lista curada y corta,
/// de lo que más tienen los usuarios de Porty; se amplía cuando el eval
/// (`tests/video_tickers_eval_test.ts`) muestra un caso que se escapa. Nunca
/// palabras comunes ni nombres de personas: un video sobre el CEO no siempre
/// es sobre la empresa.
export const companyAliases: Record<string, string[]> = {
  "TSM": ["TSMC"],
  "MELI": ["Mercado Libre"],
  "GGAL": ["Banco Galicia", "Grupo Galicia"],
  "BRK.A": ["Berkshire"],
  "BRK.B": ["Berkshire"],
  "XOM": ["Exxon", "Exxon Mobil"],
  "DIS": ["Disney"],
  "GOOGL": ["Google"],
  "GOOG": ["Google"],
  "META": ["Facebook", "Instagram", "WhatsApp"],
  "KO": ["Coca-Cola"],
  "BABA": ["Alibaba"],
  "JPM": ["JPMorgan", "JP Morgan"],
  "BAC": ["Bank of America"],
  "WMT": ["Walmart"],
};

/// Nombres (ya normalizados) que además de ser de una empresa son palabras o
/// nombres comunes en títulos de finanzas, en español o inglés ("price
/// target", "la meta de inflación", "visa", "block"): solo cuentan con el
/// ticker explícito. Lista mínima y a propósito corta: se amplía cuando un
/// falso positivo medido lo pida. Los nombres de menos de 4 letras o dígitos
/// tampoco cuentan solos, sin importar esta lista.
export const ambiguousNames = new Set([
  "target", "block", "visa", "match", "gap", "ford", "meta", "zoom", "delta", "shell", "square", "snap", "ally",
  "lucid", "discover", "marathon", "mosaic", "carrier", "dominion", "cardinal", "sun",
  // Medido con títulos reales (15/12): "What Strategy is…" es la empresa, pero
  // "strategy" sola aparece en cualquier título de inversión.
  "strategy",
  // Genéricas: sobran de nombres compuestos ("General Motors" no es "general").
  "general", "global", "national", "american", "united", "first", "western", "southern", "northern", "royal",
  "bank", "capital", "energy", "health", "home", "best", "live", "one", "next", "prime", "digital", "trust",
]);

/// Tickers que son palabras o siglas comunes de títulos ("ALL", "NOW", "CEO",
/// "ETF", "FED"): en mayúscula y solos no alcanzan, solo `$TICKER`.
export const commonWordTickers = new Set([
  "ALL", "ARE", "NOW", "FOR", "ONE", "CAN", "ANY", "HAS", "BIG", "NEW", "OLD", "FUN", "LOW", "TOP", "WELL", "TWO",
  "SEE", "OUT", "MAY", "RUN", "FAST", "GOOD", "REAL", "LIFE", "LOVE", "CASH", "GOLD", "PLAY", "OPEN", "HOME",
  "CEO", "CFO", "ETF", "IPO", "GDP", "CPI", "PCE", "SEC", "FED", "USA", "USD", "EUR", "ESG", "FBI", "NYSE", "FOMC",
  // Siglas de cripto y monedas: un título sobre bitcoin no es de una empresa
  // que cotice con ese símbolo.
  "BTC", "ETH", "SOL", "XRP", "ADA", "DOGE", "BNB", "USDT", "USDC", "GBP", "JPY", "CNY", "ARS", "BRL", "MXN",
  "OPEC", "IMF", "ECB", "BOE", "BOJ", "WTI", "AI",
]);

const titleCase = (s: string) => s.split(" ").map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");

/// Saca de la cola las palabras de [tail] y el "Class A" / "Series B" final.
/// Nunca vacía el nombre.
function stripTail(words: string[], tail: Set<string>): string[] {
  const w = [...words];
  for (;;) {
    const n = w.length;
    if (n <= 1) break;
    if (n > 2 && (w[n - 2] === "class" || w[n - 2] === "series") && w[n - 1].length <= 2) {
      w.length = n - 2;
    } else if (n > 2 && w[n - 2].length === 1 && w[n - 1].length === 1) {
      // "S.A.", "N.V.", "S.E." partidos por la normalización.
      w.length = n - 2;
    } else if (tail.has(w[n - 1])) {
      w.pop();
    } else break;
  }
  return w;
}

/// Nombres con los que un título nombra a la empresa de [secTitle]
/// (`sec_ticker_cik.title`): sin sufijos societarios y, si cambia, también sin
/// palabras de giro. "NVIDIA CORP" → ["Nvidia"]; "Meta Platforms, Inc." →
/// ["Meta Platforms", "Meta"]; "Alphabet Inc." → ["Alphabet"]. Con [ticker],
/// suma sus alias (`companyAliases`). Pura.
export function companyNames(secTitle: string, ticker?: string): string[] {
  // "/DE/", "/NEW/": marca del estado o de reorganización de EDGAR.
  let words = norm(secTitle.replace(/\/[A-Za-z]{2,3}\/?/g, " ")).split(" ").filter(Boolean);
  if (words.length > 1 && words[0] === "the") words = words.slice(1);
  if (words.length === 0) return [];
  const full = stripTail(words, legalSuffixes);
  const core = stripTail(full, new Set([...legalSuffixes, ...descriptorSuffixes]));
  const aliases = ticker ? companyAliases[ticker.trim().toUpperCase().replace("-", ".")] ?? [] : [];
  return [...new Set([full.join(" "), core.join(" ")].filter((n) => n.length > 0).map(titleCase).concat(aliases))];
}

/// Mucho texto en mayúsculas ("NVIDIA STOCK CRASHES"): en un título así una
/// sigla no distingue un ticker de una palabra.
function mostlyUppercase(title: string): boolean {
  const letters = title.replace(/[^A-Za-z]/g, "");
  if (letters.length < 8) return false;
  return letters.replace(/[^A-Z]/g, "").length / letters.length > 0.7;
}

/// Verbos y marcas que, justo DESPUÉS de un nombre ambiguo, muestran que es
/// la empresa la que actúa ("Target recorta", "Shell sells", "Visa's",
/// "Target stock"), en español e inglés. Lo que forma un sustantivo compuesto
/// ("Target price", "Visa rules", "Shell companies", "Meta de") no está.
const companyActionNext = new Set([
  "s", "stock", "shares", "earnings", "reports", "posts", "beats", "misses", "cuts", "raises", "names", "buys",
  "sells", "acquires", "agrees", "plans", "warns", "sues", "wins", "loses", "launches", "announces", "says",
  "faces", "hires", "slashes", "boosts", "closes", "opens", "invests", "sube", "cae", "recorta", "eleva", "vende",
  "compra", "adquiere", "anuncia", "presenta", "nombra", "invierte", "cierra", "abre", "gana", "pierde",
  "enfrenta", "despide", "acciones",
]);

/// Un nombre ambiguo (`ambiguousNames`) cuenta como empresa solo si está
/// escrito con mayúscula y la palabra siguiente es una acción de empresa
/// (`companyActionNext`). Título casi todo en mayúsculas: nunca. Pura.
/// Medido con el eval: sin la palabra siguiente, "Target price", "Visa
/// rules" o "Shell companies" daban falsos positivos.
export function ambiguousAsCompany(title: string, name: string): boolean {
  if (mostlyUppercase(title)) return false;
  const words = name.split(" ");
  const cap = words.map((w) => w.charAt(0).toUpperCase() + w.slice(1).toLowerCase()).join("\\s+");
  const re = new RegExp(`(?:^|[^\\p{L}\\p{N}])${cap}(?:['’]s)?[^\\p{L}\\p{N}]+(\\p{L}+)`, "gu");
  for (const m of title.matchAll(re)) {
    const next = norm(m[1]);
    if (companyActionNext.has(next)) return true;
    if (/['’]s/.test(m[0])) return true;
  }
  return false;
}

const escapeTicker = (t: string) => t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/// Empresas de [companies] que nombra [title]. Un nombre cuenta si aparece
/// como palabra entera (sin tildes ni mayúsculas), tiene 4 letras o más y no
/// es ambiguo (`ambiguousNames`). Un ticker cuenta como `$TICKER` en cualquier
/// título, o en mayúscula y como palabra suelta si tiene 3 a 5 letras, no es
/// una palabra o sigla común (`commonWordTickers`) y el título no está casi
/// todo en mayúsculas. Más de `maxTickersPerVideo` coincidencias = ninguna.
/// Devuelve los tickers de [companies], en su orden. Pura, sin LLM.
export function assignTickers(title: string, companies: Company[]): string[] {
  const text = norm(title);
  const caps = mostlyUppercase(title);
  const found: string[] = [];
  for (const c of companies) {
    const ticker = c.ticker.trim().toUpperCase();
    if (ticker === "") continue;
    const byName = c.names.some((n) => {
      const k = norm(n);
      if (k.replace(/ /g, "").length < 4 || !mentions(text, k)) return false;
      return !ambiguousNames.has(k) || ambiguousAsCompany(title, n);
    });
    const cashtag = new RegExp(`(^|[^A-Za-z0-9$])\\$${escapeTicker(ticker)}(?![A-Za-z0-9])`, "i").test(title);
    const bare = /^[A-Z]{3,5}$/.test(ticker) && !commonWordTickers.has(ticker) && !caps &&
      new RegExp(`(^|[^A-Za-z0-9$])${ticker}(?![A-Za-z0-9])`).test(title);
    if ((byName || cashtag || bare) && !found.includes(ticker)) found.push(ticker);
  }
  return found.length > maxTickersPerVideo ? [] : found;
}

/// Programas de "picks" que la revisión de compliance (2026-11-21 §2.1, criterio
/// 3) deja afuera aunque el canal entre: en CNBC Television son clips de
/// "Mad Money" y del "Lightning Round" de Jim Cramer.
const tradingShowPattern = /\bmad money\b|\bcramer\b|\blightning round\b/i;

export function isTradingShow(title: string): boolean {
  return tradingShowPattern.test(title);
}

/// De los videos de un canal, las filas a guardar: recientes, sin consejo ni
/// órdenes escondidas en el título, con sus temas y las empresas que nombran
/// ([companies] null = no se cargaron: la fila no lleva `tickers`). En canales
/// `require_topic` también se descartan los que no matchean ningún tema.
export function videoRows(
  channel: VideoChannel,
  videos: PlaylistVideo[],
  topics: TopicKeywords[],
  nowMs: number,
  companies: Company[] | null = null,
): VideoRow[] {
  const fetchedAt = new Date(nowMs).toISOString();
  return videos
    .filter((v) => {
      const age = (nowMs - Date.parse(v.published_at)) / 3600_000;
      return age <= youtubeConfig.maxAgeHours && age >= -0.1 && !isRecommendation(v.title) &&
        !isTradingShow(v.title) &&
        !looksLikeInstructions(v.title) &&
        !(channel.require_topic && assignTopics(v.title, topics).length === 0);
    })
    .map((v) => ({
      video_id: v.video_id,
      channel_id: channel.channel_id,
      title: v.title.slice(0, 300),
      published_at: v.published_at,
      lang: channel.lang,
      topic_ids: assignTopics(v.title, topics),
      region: channel.region,
      fetched_at: fetchedAt,
      ...(companies ? { tickers: assignTickers(v.title, companies) } : {}),
    }));
}

export type VideoStatus = { embeddable: boolean };

/// `videos.list?part=status` → solo los públicos, con su `embeddable`. Un id que
/// no vuelve (borrado) o con otro `privacyStatus` no entra al mapa.
export function parseVideoStatuses(body: unknown): Map<string, VideoStatus> {
  const out = new Map<string, VideoStatus>();
  const items = (body as { items?: unknown[] })?.items;
  if (!Array.isArray(items)) return out;
  for (const it of items as Record<string, unknown>[]) {
    const status = (it.status ?? {}) as Record<string, unknown>;
    if (typeof it.id === "string" && status.privacyStatus === "public") {
      out.set(it.id, { embeddable: status.embeddable === true });
    }
  }
  return out;
}

export type StatusResult =
  | { ok: true; statuses: Map<string, VideoStatus> }
  | { ok: false; quota: boolean; statuses: Map<string, VideoStatus> };

/// Estado de los videos en lotes de 50 ids (1 unidad de cuota por lote). Nunca
/// lanza ni deja la clave en un mensaje. Ante un error devuelve lo que alcanzó
/// a leer: lo que no tiene estado verificado no se guarda.
export async function fetchVideoStatuses(
  deps: Pick<Deps, "fetch">,
  apiKey: string,
  ids: string[],
): Promise<StatusResult> {
  const statuses = new Map<string, VideoStatus>();
  const unique = [...new Set(ids)];
  for (let i = 0; i < unique.length; i += youtubeConfig.statusBatch) {
    const url = new URL(youtubeConfig.videosUrl);
    url.searchParams.set("part", "status");
    url.searchParams.set("id", unique.slice(i, i + youtubeConfig.statusBatch).join(","));
    url.searchParams.set("key", apiKey);
    try {
      const res = await deps.fetch(url.toString(), { signal: AbortSignal.timeout(youtubeConfig.timeoutMs) });
      if (!res.ok) {
        const text = await res.text();
        const quota = res.status === 403 && /quotaExceeded|rateLimitExceeded/.test(text);
        console.error("[news-warm] youtube status", res.status, quota ? "quota" : "");
        if (quota) return { ok: false, quota: true, statuses };
        continue;
      }
      for (const [id, st] of parseVideoStatuses(await res.json())) statuses.set(id, st);
    } catch (e) {
      console.error("[news-warm] youtube status fetch", e instanceof Error ? e.name : "error");
    }
  }
  return { ok: true, statuses };
}

/// Filas con estado verificado: descarta las que no son públicas (o sin
/// respuesta) y completa `embeddable`.
export function applyVideoStatus(rows: VideoRow[], statuses: Map<string, VideoStatus>): VideoRow[] {
  return rows.flatMap((r) => {
    const st = statuses.get(r.video_id);
    return st ? [{ ...r, embeddable: st.embeddable }] : [];
  });
}

export type PlaylistResult =
  | { ok: true; videos: PlaylistVideo[] }
  | { ok: false; quota: boolean };

/// Lee las últimas subidas de un canal. Nunca lanza y nunca deja la clave en un
/// mensaje. `quota` = la cuota diaria se agotó (se corta toda la corrida).
export async function fetchPlaylist(
  deps: Pick<Deps, "fetch">,
  apiKey: string,
  playlistId: string,
): Promise<PlaylistResult> {
  const url = new URL(youtubeConfig.url);
  url.searchParams.set("part", "snippet,contentDetails");
  url.searchParams.set("maxResults", String(youtubeConfig.maxResults));
  url.searchParams.set("playlistId", playlistId);
  url.searchParams.set("key", apiKey);
  try {
    const res = await deps.fetch(url.toString(), { signal: AbortSignal.timeout(youtubeConfig.timeoutMs) });
    if (!res.ok) {
      const text = await res.text();
      const quota = res.status === 403 && /quotaExceeded|rateLimitExceeded/.test(text);
      // Solo el estado: el cuerpo podría repetir la clave.
      console.error("[news-warm] youtube", res.status, quota ? "quota" : "");
      return { ok: false, quota };
    }
    return { ok: true, videos: parsePlaylistItems(await res.json()) };
  } catch (e) {
    console.error("[news-warm] youtube fetch", e instanceof Error ? e.name : "error");
    return { ok: false, quota: false };
  }
}
