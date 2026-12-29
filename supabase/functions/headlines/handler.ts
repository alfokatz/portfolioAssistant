// Titulares por empresa para Porty (card de noticias, informe semanal),
// plan Gold (Premium solo de tickers en cartera): GDELT DOC 2.0 filtrado por los medios permitidos
// (`news_source_allowlist`). Reemplaza a Google News RSS y Finnhub
// `/company-news` cuando `app_config.news_provider = v2`.
//
// La app llama GET /functions/v1/headlines?tickers=NVDA,AAPL
//   [&names=NVIDIA|Apple][&from=YYYY-MM-DD&to=YYYY-MM-DD] con su JWT (hasta
//   10 tickers en UNA consulta a GDELT: el informe semanal pide toda la
//   cartera de una vez). Devuelve solo título, medio,
// fecha, idioma y link (nunca imágenes ni texto del artículo).
//
// GDELT se consulta por NOMBRE de empresa (el de la SEC, limpio, o [name]),
// con un limitador global de 1 pedido cada ~5 s y caché compartida: 30 min
// para lo reciente, 24 h para una semana ya cerrada.
//
// Lo reciente no depende solo de GDELT (suele tardar más de lo que espera la
// app, o responder 429): si a los [config.liveWaitMs] no contestó, falló o no
// trajo nada de un ticker, se responde con lo que ya está guardado para la
// pestaña Noticias (titulares del ticker y búsqueda web de estos días). La
// consulta lenta sigue por atrás y deja la caché lista para la próxima.

import { bearer, corsHeaders, type Deps, json, typedError } from "../_shared/common.ts";
import { allHeld, clientTextTrusted, newsAllowed, readCache, writeCache } from "../_shared/data_cache.ts";
import { assignByName, gdeltFetch, gdeltUrl, type Headline, newsAllowlist, parseArticles, pressName, tickerKey } from "../_shared/gdelt.ts";
import { isRecommendation } from "../_shared/recommendation.ts";
import { normalizeTicker } from "../_shared/sec.ts";
import { resolveCik } from "../_shared/sec_data.ts";
import { resolveUnderlyings } from "../_shared/ticker_map.ts";
import { searchKey } from "../_shared/ticker_search.ts";

export const config = {
  recentTtlSeconds: 30 * 60,
  closedWindowTtlSeconds: 24 * 60 * 60,
  ratePerMinute: 30,
  maxItemsPerTicker: 12,
  maxTickers: 10,
  /// Cuánto se espera a GDELT antes de responder con lo guardado: la tool del
  /// chat corta los titulares a los 10 s.
  liveWaitMs: 6_000,
  /// Días de caché de la pestaña Noticias que sirven de respaldo (hoy incluido).
  storedDays: 3,
};

export type HeadlinesBody = {
  status: "ok" | "empty";
  /// Ticker → nombre con el que se buscó.
  names: Record<string, string>;
  by_ticker: Record<string, Headline[]>;
  as_of: string;
  source: { name: string; url: string };
};

const isoDay = /^\d{4}-\d{2}-\d{2}$/;

/// Nombre con el que la prensa nombra a [ticker], a partir del de la SEC
/// (refresca el mapa ticker → CIK si hace falta). Sin dato: el ticker.
async function companyName(deps: Deps, ticker: string): Promise<string | null> {
  try {
    const row = await resolveCik(deps, ticker);
    return row ? pressName(row.title) : null;
  } catch {
    return null;
  }
}

/// Titulares ya guardados de cada símbolo: los del ticker por día
/// (`gdelt:t:`) y los de la búsqueda web (`tsearch:`), que usa la pestaña
/// Noticias. No consulta a nadie. Nunca lanza.
export async function storedHeadlines(
  deps: Pick<Deps, "db" | "now">,
  symbols: string[],
  allow: Map<string, string>,
): Promise<Record<string, Headline[]>> {
  const out: Record<string, Headline[]> = {};
  const now = deps.now();
  const days = Array.from({ length: config.storedDays }, (_, i) => new Date(now - i * 24 * 3600_000).toISOString().slice(0, 10));
  const map = await resolveUnderlyings(deps, symbols).catch(() => new Map());
  await Promise.all(symbols.map(async (s) => {
    const base = map.get(s.toUpperCase())?.underlying ?? s;
    const lists = await Promise.all(days.flatMap((d) => [tickerKey(base, d), searchKey(base, d)]).map((k) =>
      readCache<{ items?: Headline[] }>(deps, k).then((c) => c?.body.items ?? []).catch(() => [])
    ));
    const seen = new Set<string>();
    out[s] = lists.flat()
      .filter((h) => {
        if (seen.has(h.url) || !allow.has(h.domain) || isRecommendation(h.title)) return false;
        seen.add(h.url);
        return true;
      })
      .sort((a, b) => b.published_at.localeCompare(a.published_at))
      .slice(0, config.maxItemsPerTicker);
  }));
  return out;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "GET") return typedError(405, "method_not_allowed", "GET only");

  const jwt = bearer(req);
  const userId = jwt ? await deps.authenticate(jwt) : null;
  if (!userId) return typedError(401, "unauthorized", "Missing or invalid JWT");

  const url = new URL(req.url);
  // Sin ventana del cliente = lo reciente: puede completarse con lo guardado.
  const recent = !url.searchParams.get("from");
  const raw = (url.searchParams.get("tickers") ?? url.searchParams.get("ticker") ?? "").split(",");
  const tickers = [...new Set(raw.map((t) => t.trim()).filter(Boolean))];
  if (
    tickers.length === 0 || tickers.length > config.maxTickers ||
    !tickers.every((t) => /^[A-Za-z0-9.\-]{1,10}$/.test(t))
  ) {
    return typedError(400, "invalid_ticker", `1-${config.maxTickers} tickers expected`);
  }
  const symbols = tickers.map(normalizeTicker).sort();
  const givenNames = (url.searchParams.get("names") ?? url.searchParams.get("name") ?? "").split("|");
  let from = url.searchParams.get("from");
  let to = url.searchParams.get("to");
  if ((from || to) && !(from && to && isoDay.test(from) && isoDay.test(to) && from < to)) {
    return typedError(400, "invalid_window", "from/to must be YYYY-MM-DD with from < to");
  }

  // Conteo (widget): cualquier plan, pero solo de tickers en cartera, y no
  // devuelve titulares. Sin ventana propia usa las últimas 48 h.
  const countOnly = url.searchParams.get("count_only") === "1";
  if (countOnly) {
    if (!(await allHeld(deps, userId, tickers))) {
      return typedError(403, "plan_required", "Gold required", { required_plan: "gold" });
    }
  } else if (!(await newsAllowed(deps, userId, tickers, normalizeTicker))) {
    // Gold, cortesía, o Premium con el ticker en cartera (camino v2). Se
    // chequea con el ticker como vino en el pedido, antes de normalizarlo.
    return typedError(403, "plan_required", "Gold required", { required_plan: "gold" });
  }
  const rate = await deps.db.rpc("rate_limit_hit", {
    p_user_id: userId,
    p_bucket: "headlines",
    p_per_minute: config.ratePerMinute,
  });
  if (rate.data === false) return typedError(429, "rate_limited", "Too many requests");

  const started = Date.now();
  if (countOnly && !(from && to)) {
    const now = deps.now();
    from = new Date(now - 2 * 24 * 3600 * 1000).toISOString().slice(0, 10);
    to = new Date(now + 24 * 3600 * 1000).toISOString().slice(0, 10);
  }
  // Los nombres del cliente se usan solo con permiso Gold y entran en la
  // clave: un nombre armado no puede pisar la entrada compartida.
  const trusted = await clientTextTrusted(deps, userId, tickers);
  const clientNames = tickers.map((_, i) => (trusted ? givenNames[i] ?? "" : "").trim().slice(0, 80));
  const nameTag = tickers
    .map((t, i) => (clientNames[i].length >= 2 ? `${normalizeTicker(t)}=${clientNames[i].toLowerCase()}` : ""))
    .filter(Boolean).sort().join(";");
  const key = `gdelt:${symbols.join(",")}|${from ?? ""}|${to ?? ""}${nameTag ? `|n:${nameTag}` : ""}`;
  const today = new Date(deps.now()).toISOString().slice(0, 10);
  const send = (body: HeadlinesBody, cache: string) =>
    countOnly ? json(200, countBody(body, deps.now()), { "x-cache": cache }) : json(200, body, { "x-cache": cache });
  /// Responde [body] y, si es lo reciente, completa con lo guardado los
  /// tickers que vinieron sin nada (no se escribe en la caché).
  const reply = async (body: HeadlinesBody, cache: string) => {
    const bare = symbols.filter((s) => (body.by_ticker[s] ?? []).length === 0);
    if (!recent || bare.length === 0) return send(body, cache);
    const stored = await storedHeadlines(deps, bare, await newsAllowlist(deps));
    const byTicker = { ...body.by_ticker, ...stored };
    const any = Object.values(byTicker).some((l) => l.length > 0);
    return send({ ...body, by_ticker: byTicker, status: any ? "ok" : "empty" }, cache);
  };
  const ttl = to && to <= today ? config.closedWindowTtlSeconds : config.recentTtlSeconds;
  const hit = await readCache<HeadlinesBody>(deps, key);
  if (hit && hit.ageSeconds < ttl) {
    log("hit", started);
    return reply(hit.body, "hit");
  }

  const names: Record<string, string> = {};
  for (const [i, t] of tickers.entries()) {
    const given = clientNames[i];
    const symbol = normalizeTicker(t);
    names[symbol] = given.length >= 2 ? pressName(given) : await companyName(deps, symbol) ?? symbol;
  }
  const allow = await newsAllowlist(deps);

  const live = async (): Promise<HeadlinesBody> => {
    const window = from && to ? { from: new Date(`${from}T00:00:00Z`), to: new Date(`${to}T00:00:00Z`) } : {};
    const articles = parseArticles(await gdeltFetch(deps, gdeltUrl(Object.values(names), [...allow.keys()], window)), allow);
    const byTicker = assignByName(articles, names);
    for (const t of Object.keys(byTicker)) byTicker[t] = byTicker[t].slice(0, config.maxItemsPerTicker);
    const body = bodyOf(byTicker);
    await writeCache(deps, key, body);
    return body;
  };
  const bodyOf = (byTicker: Record<string, Headline[]>): HeadlinesBody => ({
    status: Object.values(byTicker).some((l) => l.length > 0) ? "ok" : "empty",
    names,
    by_ticker: byTicker,
    as_of: new Date(deps.now()).toISOString(),
    source: { name: "GDELT Project", url: "https://www.gdeltproject.org/" },
  });

  type Outcome = { body: HeadlinesBody } | { error: unknown };
  const task: Promise<Outcome> = live().then((body) => ({ body }), (error) => ({ error }));
  let result: Outcome | null = recent ? await within(task, config.liveWaitMs) : await task;
  if (!result) {
    // GDELT lento: con algo guardado se responde ya y la consulta termina por
    // atrás. Otro pedido pudo haber dejado la caché lista mientras tanto.
    const late = await readCache<HeadlinesBody>(deps, key);
    const quick = late && late.ageSeconds < ttl ? late.body : await withStored(hit?.body ?? null);
    if (quick) {
      deps.background(task);
      log("slow", started);
      return reply(quick, "stale");
    }
    result = await task;
  }
  if ("body" in result) {
    log("miss", started);
    return reply(result.body, "miss");
  }
  console.error("[headlines]", symbols.join(","), result.error);
  const late = await readCache<HeadlinesBody>(deps, key);
  const fallback = (recent ? await withStored(late?.body ?? null) : null) ?? late?.body ?? null;
  if (fallback) {
    log("stale", started);
    return reply(fallback, "stale");
  }
  log("error", started);
  return typedError(502, "upstream_unavailable", "GDELT unavailable");

  /// Lo guardado más lo que hubiera en [old] (vencido), lo más nuevo primero;
  /// null si no hay ningún titular.
  async function withStored(old: HeadlinesBody | null): Promise<HeadlinesBody | null> {
    const byTicker = await storedHeadlines(deps, symbols, allow);
    for (const s of symbols) {
      const urls = new Set(byTicker[s].map((h) => h.url));
      byTicker[s] = [...byTicker[s], ...(old?.by_ticker[s] ?? []).filter((h) => !urls.has(h.url))]
        .sort((a, b) => b.published_at.localeCompare(a.published_at))
        .slice(0, config.maxItemsPerTicker);
    }
    const body = bodyOf(byTicker);
    return body.status === "ok" ? body : null;
  }
}

/// El resultado de [task], o null si tarda más de [ms].
function within<T>(task: Promise<T>, ms: number): Promise<T | null> {
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve(null), ms);
    task.then((v) => {
      clearTimeout(timer);
      resolve(v);
    });
  });
}

/// Solo números: tickers con al menos un titular en las últimas 48 h / 24 h
/// (sin los de recomendación). Nunca titulares, URLs ni tickers.
export function countBody(body: HeadlinesBody, nowMs: number) {
  const within = (hours: number) =>
    Object.values(body.by_ticker).filter((list) =>
      list.some((h) => {
        const t = Date.parse(h.published_at);
        return !isRecommendation(h.title) && t <= nowMs + 5 * 60 * 1000 && t >= nowMs - hours * 3600 * 1000;
      })
    ).length;
  return { tickers_48h: within(48), tickers_24h: within(24), as_of: new Date(nowMs).toISOString() };
}

function log(cache: string, started: number) {
  console.log(JSON.stringify({ fn: "headlines", cache, ms: Date.now() - started }));
}
