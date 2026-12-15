// Videos por activo de la cartera (decisión del 15/12/2026): detección de
// empresas en el título (`assignTickers`, `companyNames`), etiquetado en
// `news-warm` y `holding_videos` de `daily-brief`. Corre SIN Supabase: la base
// es un falso hecho a mano (`fakeDb`) con las tablas que cada caso necesita.
//
//   SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test -A tests/news_videos_tickers_test.ts

import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1";
import { handle, holdingVideosFor } from "../daily-brief/handler.ts";
import type { BundleResponse, Entitlement } from "../daily-brief/contract.ts";
import type { Deps } from "../_shared/common.ts";
import { loadCompanies, warmVideos } from "../news-warm/handler.ts";
import { assignTickers, type Company, companyNames, maxTickersPerVideo, videoRows } from "../news-warm/youtube.ts";

// ── base falsa ──────────────────────────────────────────────────────────────

type Row = Record<string, unknown>;
type FakeOpts = {
  tables?: Record<string, Row[]>;
  rpc?: Record<string, unknown>;
  /// Tablas cuya consulta falla.
  failing?: string[];
};
type FakeDb = { db: Deps["db"]; upserts: { table: string; rows: Row[] }[]; queries: { table: string; ops: string[] }[] };

/// Cliente mínimo con la forma de supabase-js que usan las funciones: filtros
/// `eq/in/gte/overlaps`, `order`, `limit`, `maybeSingle` y `upsert`.
function fakeDb(opts: FakeOpts = {}): FakeDb {
  const upserts: FakeDb["upserts"] = [];
  const queries: FakeDb["queries"] = [];
  const from = (table: string) => {
    const filters: ((r: Row) => boolean)[] = [];
    const ops: string[] = [];
    let order: { col: string; asc: boolean } | null = null;
    let max = Infinity;
    let single = false;
    const run = () => {
      queries.push({ table, ops });
      if (opts.failing?.includes(table)) return { data: null, error: { message: "boom" } };
      let rows = (opts.tables?.[table] ?? []).filter((r) => filters.every((f) => f(r)));
      if (order) {
        const { col, asc } = order;
        rows = [...rows].sort((a, b) => String(a[col]).localeCompare(String(b[col])) * (asc ? 1 : -1));
      }
      rows = rows.slice(0, max);
      return { data: single ? rows[0] ?? null : rows, error: null };
    };
    const b: Record<string, unknown> = {
      select: () => b,
      eq: (col: string, v: unknown) => (ops.push(`eq:${col}`), filters.push((r) => r[col] === v), b),
      in: (col: string, vs: unknown[]) => (ops.push(`in:${col}`), filters.push((r) => vs.includes(r[col])), b),
      gte: (col: string, v: string) => (ops.push(`gte:${col}`), filters.push((r) => String(r[col]) >= v), b),
      overlaps: (col: string, vs: string[]) => (
        ops.push(`ov:${col}`), filters.push((r) => ((r[col] as string[]) ?? []).some((x) => vs.includes(x))), b
      ),
      order: (col: string, o?: { ascending?: boolean }) => (order = { col, asc: o?.ascending !== false }, b),
      limit: (n: number) => (max = n, b),
      maybeSingle: () => (single = true, b),
      single: () => (single = true, b),
      upsert: (rows: Row[]) => {
        upserts.push({ table, rows });
        return Promise.resolve(opts.failing?.includes(table) ? { error: { message: "boom" } } : { error: null });
      },
      then: (ok: (v: unknown) => unknown, ko?: (e: unknown) => unknown) => Promise.resolve(run()).then(ok, ko),
    };
    return b;
  };
  const rpc = (name: string) => {
    const v = opts.rpc?.[name];
    if (v instanceof Error) return Promise.resolve({ data: null, error: { message: v.message } });
    return Promise.resolve({ data: v ?? null, error: null });
  };
  return { db: { from, rpc } as unknown as Deps["db"], upserts, queries };
}

const NOW = Date.parse("2026-12-15T12:00:00Z");
const ago = (h: number) => new Date(NOW - h * 3600_000).toISOString();

function fakeDeps(
  d: Deps["db"], env: Record<string, string> = {}, fetchImpl?: typeof fetch,
): Deps & { logs: string[] } {
  return {
    db: d,
    authenticate: () => Promise.resolve("user-1"),
    fetch: fetchImpl ?? ((() => Promise.resolve(new Response("no", { status: 500 }))) as typeof fetch),
    env: (n) => env[n],
    now: () => NOW,
    background: () => {},
    logs: [],
  };
}

const co = (ticker: string, ...names: string[]): Company => ({ ticker, names });

// ── companyNames ────────────────────────────────────────────────────────────

Deno.test("companyNames: saca sufijos societarios, clases y marcas de EDGAR", () => {
  assertEquals(companyNames("NVIDIA CORP"), ["Nvidia"]);
  assertEquals(companyNames("Apple Inc."), ["Apple"]);
  assertEquals(companyNames("Alphabet Inc."), ["Alphabet"]);
  assertEquals(companyNames("AMAZON COM INC"), ["Amazon"]);
  assertEquals(companyNames("Meta Platforms, Inc."), ["Meta Platforms", "Meta"]);
  assertEquals(companyNames("Palantir Technologies Inc."), ["Palantir Technologies", "Palantir"]);
  assertEquals(companyNames("BERKSHIRE HATHAWAY INC /DE/"), ["Berkshire Hathaway"]);
  assertEquals(companyNames("Coca-Cola Co"), ["Coca Cola"]);
  assertEquals(companyNames("Shell plc"), ["Shell"]);
  assertEquals(companyNames("Taiwan Semiconductor Manufacturing Co Ltd"), ["Taiwan Semiconductor Manufacturing"]);
  assertEquals(companyNames("Liberty Media Corp Class A Common Stock"), ["Liberty Media"]);
  assertEquals(companyNames("The Walt Disney Company"), ["Walt Disney"]);
  // Nunca queda vacío: un nombre que es solo un sufijo se conserva.
  assertEquals(companyNames("Holdings"), ["Holdings"]);
  assertEquals(companyNames(""), []);
});

// ── assignTickers ───────────────────────────────────────────────────────────

const nvda = co("NVDA", "Nvidia");
const aapl = co("AAPL", "Apple");
const tgt = co("TGT", "Target");
const meta = co("META", "Meta Platforms", "Meta");
const ko = co("KO", "Coca Cola");
const v = co("V", "Visa");
const f = co("F", "Ford", "Ford Motor");
const amd = co("AMD", "Advanced Micro Devices");

Deno.test("assignTickers: matchea por nombre de empresa, sin tildes ni mayúsculas y como palabra entera", () => {
  assertEquals(assignTickers("Nvidia supera las estimaciones del trimestre", [nvda, aapl]), ["NVDA"]);
  assertEquals(assignTickers("NVIDIA vs Apple: ¿quién gana?", [nvda, aapl]), ["NVDA", "AAPL"]);
  assertEquals(assignTickers("Por qué cae la acción de Apple's rival", [aapl]), ["AAPL"]);
  assertEquals(assignTickers("Coca-Cola sube dividendos", [ko]), ["KO"]);
  assertEquals(assignTickers("Meta Platforms invierte en IA", [meta]), ["META"], "el nombre completo es fuerte");
  // Palabra entera: "Nvidiano" no es Nvidia; "Pineapple" no es Apple.
  assertEquals(assignTickers("El Nvidiano y el Pineapple", [nvda, aapl]), []);
  assertEquals(assignTickers("Mercados hoy: la Fed y el dólar", [nvda, aapl, tgt]), []);
});

Deno.test("assignTickers: nombres ambiguos o cortos solo cuentan con el ticker explícito", () => {
  // Palabras comunes: "price target", "la meta de inflación", "visa", "block", "ford" como apellido.
  assertEquals(assignTickers("Price target de Goldman: ¿cuál es el target de la Fed?", [tgt]), []);
  assertEquals(assignTickers("La meta de inflación del banco central", [meta]), []);
  assertEquals(assignTickers("Cómo tramitar la visa para viajar", [v]), []);
  assertEquals(assignTickers("Ford lanza una camioneta nueva", [f]), [], "Ford es ambiguo: solo con ticker");
  assertEquals(assignTickers("TGT earnings: qué esperar", [tgt]), ["TGT"], "ticker en mayúscula de 3 letras");
  assertEquals(assignTickers("Why $TGT is moving", [tgt]), ["TGT"], "cashtag");
  assertEquals(assignTickers("$meta y $v hoy", [meta, v]), ["META", "V"], "el cashtag sirve con cualquier largo");
  assertEquals(assignTickers("Qué pasa con $F este mes", [f]), ["F"]);
  // Un ticker de 1-2 letras en mayúscula suelto NO cuenta ("V", "F", "KO").
  assertEquals(assignTickers("Plan V para el mercado", [v]), []);
  assertEquals(assignTickers("El KO técnico de Vizcaíno", [ko]), []);
  // Menos de 4 letras: el nombre solo no alcanza (AMD tiene nombre largo, pero "Ibm" no).
  assertEquals(assignTickers("Ibm cuenta resultados", [co("IBM", "Ibm")]), []);
  assertEquals(assignTickers("IBM cuenta resultados", [co("IBM", "Ibm")]), ["IBM"], "ticker de 3 letras");
});

Deno.test("assignTickers: siglas comunes, títulos en mayúsculas y roundups no generan falsos positivos", () => {
  // `ALL`, `NOW`, `CEO`, `FED` son tickers reales pero también palabras o siglas.
  const noise = [co("ALL", "Allstate"), co("NOW", "Servicenow"), co("CEO", "Cnooc"), co("FED", "Firstfed")];
  assertEquals(assignTickers("ALL eyes on the CEO: FED decides NOW", noise), []);
  assertEquals(assignTickers("$NOW y Servicenow: resultados", noise), ["NOW"]);
  // Siglas de cripto: un título sobre bitcoin no etiqueta a quien cotice como BTC.
  const crypto = [co("BTC", "Grayscale Bitcoin Mini Trust"), co("ETH", "Ethan Allen Interiors"), co("SOL", "Emeren Group")];
  // "Strategy" (ex MicroStrategy) es una palabra común: solo con el ticker.
  const mstr = [co("MSTR", "Strategy")];
  assertEquals(assignTickers("A smarter investing strategy for 2027", mstr), []);
  assertEquals(assignTickers("MSTR buys more bitcoin", mstr), ["MSTR"]);
  assertEquals(assignTickers("BTC supera los 100k y ETH acompaña; SOL también sube", crypto), []);
  // Título casi todo en mayúsculas: la sigla no distingue un ticker, el nombre sí.
  assertEquals(assignTickers("AMD STOCK EXPLODES AFTER EARNINGS", [amd, co("EXPL", "Explorer")]), []);
  assertEquals(assignTickers("NVIDIA STOCK EXPLODES AFTER EARNINGS", [nvda]), ["NVDA"]);
  assertEquals(assignTickers("AMD sube con fuerza", [amd]), ["AMD"]);
  // Repasos: más de maxTickersPerVideo empresas = de ninguna.
  const many = [co("NVDA", "Nvidia"), co("AAPL", "Apple"), co("MSFT", "Microsoft"), co("AMZN", "Amazon")];
  assertEquals(maxTickersPerVideo, 3);
  assertEquals(assignTickers("Nvidia, Apple y Microsoft: los tres gigantes", many), ["NVDA", "AAPL", "MSFT"]);
  assertEquals(assignTickers("Nvidia, Apple, Microsoft y Amazon: ranking", many), []);
});

Deno.test("assignTickers: ticker con punto y sin repetidos", () => {
  const brk = co("BRK.B", "Berkshire Hathaway");
  assertEquals(assignTickers("Buffett y Berkshire Hathaway: $BRK.B y Berkshire Hathaway", [brk]), ["BRK.B"]);
  assertEquals(assignTickers("Qué pasó con $BRKB", [brk]), []);
});

// ── videoRows ───────────────────────────────────────────────────────────────

Deno.test("videoRows: guarda los tickers del título; sin empresas cargadas, la fila no los lleva", () => {
  const ch = { channel_id: "UCtest", uploads_playlist_id: "UUtest", lang: "es" as const, region: "global" };
  const vids = [
    { video_id: "aaaaaaaaaaa", title: "Nvidia y Apple: resultados", published_at: ago(2) },
    { video_id: "bbbbbbbbbbb", title: "Resumen de la jornada", published_at: ago(3) },
  ];
  const rows = videoRows(ch, vids, [], NOW, [nvda, aapl, tgt]);
  assertEquals(rows.map((r) => [r.video_id, r.tickers]), [["aaaaaaaaaaa", ["NVDA", "AAPL"]], ["bbbbbbbbbbb", []]]);
  // null = no se cargaron: ni la clave (el upsert no pisa lo guardado).
  for (const r of videoRows(ch, vids, [], NOW)) assertFalse("tickers" in r);
  // Una recomendación sigue sin guardarse aunque nombre una empresa.
  const rec = videoRows(ch, [{ video_id: "ccccccccccc", title: "Should you buy Nvidia stock now?", published_at: ago(1) }], [], NOW, [nvda]);
  assertEquals(rec, []);
  // Ni un clip de "Mad Money" (picks de Cramer), aunque nombre empresas.
  const show = videoRows(ch, [
    { video_id: "ddddddddddd", title: "Mad Money: Cramer's exclusive with Nvidia & his take on Apple", published_at: ago(1) },
    { video_id: "eeeeeeeeeee", title: "Cramer's Lightning Round: Nvidia is a buy", published_at: ago(1) },
  ], [], NOW, [nvda, aapl]);
  assertEquals(show, []);
});

// ── news-warm: empresas y etiquetado ────────────────────────────────────────

const secRows = [
  { ticker: "NVDA", title: "NVIDIA CORP" },
  { ticker: "AAPL", title: "Apple Inc." },
  { ticker: "TGT", title: "TARGET CORP" },
  { ticker: "KO", title: "COCA COLA CO" },
];

Deno.test("loadCompanies: símbolos de usuarios activos → emisores de EE. UU. con su nombre (CEDEAR por el subyacente)", async () => {
  const fake = fakeDb({
    rpc: { daily_brief_video_symbols: [{ symbol: "NVDA" }, { symbol: "AAPL.BA" }, { symbol: "GGAL.BA" }, { symbol: "KO" }] },
    // GGAL.BA es local (sin subyacente); AAPL.BA sale por la heurística (AAPL está en sec_ticker_cik).
    tables: { ticker_news_map: [{ ticker: "GGAL.BA", underlying: null, kind: "local" }], sec_ticker_cik: secRows },
  });
  const companies = await loadCompanies(fakeDeps(fake.db));
  assertEquals(companies?.map((c) => c.ticker).sort(), ["AAPL", "KO", "NVDA"]);
  assertEquals(companies?.find((c) => c.ticker === "NVDA")?.names, ["Nvidia"]);
  // Los tickers de la consulta a SEC son los emisores, sin duplicados ni locales.
  const secQuery = fake.queries.filter((q) => q.table === "sec_ticker_cik" && q.ops.includes("in:ticker"));
  assert(secQuery.length >= 1);
});

Deno.test("loadCompanies: sin símbolos = []; un error de base = null (no pisa los tickers guardados)", async () => {
  assertEquals(await loadCompanies(fakeDeps(fakeDb({ rpc: { daily_brief_video_symbols: [] } }).db)), []);
  assertEquals(await loadCompanies(fakeDeps(fakeDb({ rpc: { daily_brief_video_symbols: new Error("boom") } }).db)), null);
  const failing = fakeDb({ rpc: { daily_brief_video_symbols: [{ symbol: "NVDA" }] }, failing: ["sec_ticker_cik"] });
  assertEquals(await loadCompanies(fakeDeps(failing.db)), null);
});

const channel = { channel_id: "UCwarm", uploads_playlist_id: "UUwarm", lang: "es", region: "global", require_topic: false, enabled: true };
const item = (id: string, title: string, at: string) => ({
  snippet: { title, publishedAt: at, resourceId: { videoId: id } }, contentDetails: { videoId: id, videoPublishedAt: at },
});

Deno.test("warmVideos: etiqueta cada video con las empresas que nombra, sin search.list ni cuota extra", async () => {
  const fake = fakeDb({
    rpc: { daily_brief_video_symbols: [{ symbol: "NVDA" }, { symbol: "TGT" }] },
    tables: { video_channel_allowlist: [channel], news_topics: [], sec_ticker_cik: secRows },
  });
  const urls: string[] = [];
  const fetchImpl = ((input: string | URL | Request) => {
    const u = String(input);
    urls.push(u);
    if (u.includes("/videos?")) {
      return Promise.resolve(Response.json({
        items: ["warmvid0001", "warmvid0002", "warmvid0003"].map((id) => ({ id, status: { privacyStatus: "public", embeddable: true } })),
      }));
    }
    return Promise.resolve(Response.json({
      items: [
        item("warmvid0001", "Nvidia supera las estimaciones", ago(2)),
        item("warmvid0002", "Qué pasa con Target esta semana", ago(3)),
        item("warmvid0003", "Qué esperar de TGT esta semana", ago(4)),
      ],
    }));
  }) as typeof fetch;
  // minuto 0 = corrida de videos
  const r = await warmVideos(fakeDeps(fake.db, { YOUTUBE_API_KEY: "yt-key" }, fetchImpl));
  assertEquals(r.status, "ok");
  assertEquals(r.companies, 2);
  assert(!urls.some((u) => u.includes("/search")), "nunca search.list");
  assertEquals(urls.length, 2, "1 playlistItems + 1 videos.list: la detección no suma llamadas a YouTube");
  const saved = fake.upserts.find((u) => u.table === "news_videos")!.rows;
  assertEquals(saved.map((x) => [x.video_id, x.tickers]), [
    ["warmvid0001", ["NVDA"]],
    ["warmvid0002", []], // "Target" solo es ambiguo
    ["warmvid0003", ["TGT"]], // ticker explícito
  ]);
});

Deno.test("warmVideos: si no se pueden cargar las empresas, guarda los videos sin tocar `tickers`", async () => {
  const fake = fakeDb({
    rpc: { daily_brief_video_symbols: new Error("rpc caída") },
    tables: { video_channel_allowlist: [channel], news_topics: [] },
  });
  const fetchImpl = ((input: string | URL | Request) => {
    const u = String(input);
    return Promise.resolve(
      u.includes("/videos?")
        ? Response.json({ items: [{ id: "warmvid0001", status: { privacyStatus: "public", embeddable: true } }] })
        : Response.json({ items: [item("warmvid0001", "Nvidia sube", ago(1))] }),
    );
  }) as typeof fetch;
  const orig = console.error;
  console.error = () => {};
  try {
    const r = await warmVideos(fakeDeps(fake.db, { YOUTUBE_API_KEY: "k" }, fetchImpl));
    assertEquals([r.status, r.companies], ["ok", null]);
  } finally {
    console.error = orig;
  }
  const saved = fake.upserts.find((u) => u.table === "news_videos")!.rows;
  assertEquals(saved.length, 1);
  assertFalse("tickers" in saved[0]);
});

// ── daily-brief: holding_videos ─────────────────────────────────────────────

const chan = { name: "Canal Uno", outlet_domain: null, enabled: true, require_topic: false };
const vrow = (id: string, title: string, hoursAgo: number, tickers: string[], extra: Row = {}): Row => ({
  video_id: id, channel_id: "UCuno", title, published_at: ago(hoursAgo), lang: "es", topic_ids: [], tickers,
  embeddable: true, channel: chan, ...extra,
});

Deno.test("holdingVideosFor: 1 por ticker, más nuevos primero, sin repetir video, solo embebibles y de canales habilitados", async () => {
  const fake = fakeDb({
    tables: {
      news_videos: [
        vrow("vid00000001", "Nvidia: lo nuevo", 2, ["NVDA"]),
        vrow("vid00000002", "Nvidia: lo viejo", 10, ["NVDA"]),
        vrow("vid00000003", "Apple y Nvidia", 1, ["AAPL", "NVDA"]),
        vrow("vid00000004", "Coca Cola paga más", 5, ["KO"], { embeddable: false }),
        vrow("vid00000005", "Coca Cola: canal apagado", 6, ["KO"], { channel: { ...chan, enabled: false } }),
        vrow("vid00000006", "Compre Coca Cola ya: you should buy", 4, ["KO"]),
        vrow("vid00000007", "Tesla en 3 minutos", 60, ["TSLA"]), // fuera de la ventana de 48 h
        vrow("vid00000008", "Microsoft hoy", 3, ["MSFT"], { channel: { ...chan, require_topic: true } }), // general sin tema
      ],
    },
  });
  const out = await holdingVideosFor(fakeDeps(fake.db), NOW, ["NVDA", "AAPL", "KO", "TSLA", "MSFT"]);
  // NVDA primero en la cartera se queda con el video compartido más nuevo; AAPL, sin otro video propio, queda sin nada.
  assertEquals(out.map((x) => [x.ticker, x.video_id]), [["NVDA", "vid00000003"]]);
  const only = await holdingVideosFor(fakeDeps(fake.db), NOW, ["AAPL", "NVDA"]);
  assertEquals(only.map((x) => [x.ticker, x.video_id]), [["AAPL", "vid00000003"], ["NVDA", "vid00000001"]]);
  const q = fake.queries.find((x) => x.table === "news_videos")!;
  assert(q.ops.includes("gte:published_at") && q.ops.includes("eq:embeddable") && q.ops.includes("ov:tickers"));
  // Forma: un Video + ticker, sin tema.
  const first = only[0];
  assertEquals(first.url, "https://www.youtube.com/watch?v=vid00000003");
  assertEquals(first.embed_url, "https://www.youtube.com/embed/vid00000003?playsinline=1&rel=0");
  assertEquals(first.thumbnail, "https://i.ytimg.com/vi/vid00000003/mqdefault.jpg");
  assertEquals([first.topic_id, first.channel, first.channel_id, first.lang, first.embeddable], [null, "Canal Uno", "UCuno", "es", true]);
});

Deno.test("holdingVideosFor: tope de 6, orden por fecha y el ticker es el del usuario (CEDEAR)", async () => {
  const symbols = ["AAA", "BBB", "CCC", "DDD", "EEE", "FFF", "GGG", "HHH"];
  const fake = fakeDb({
    tables: {
      news_videos: symbols.map((s, i) => vrow(`vid0000000${i}`, `Video de ${s}`, i + 1, [s])),
      // El usuario tiene AAA.BA (CEDEAR): el video está etiquetado con AAA.
      sec_ticker_cik: [{ ticker: "AAA" }],
    },
  });
  const held = ["AAA.BA", ...symbols.slice(1)];
  const out = await holdingVideosFor(fakeDeps(fake.db), NOW, held);
  assertEquals(out.length, 6);
  assertEquals(out.map((x) => x.ticker), ["AAA.BA", "BBB", "CCC", "DDD", "EEE", "FFF"], "el símbolo del usuario, más nuevos primero");
  assertEquals(out.map((x) => x.video_id), ["vid00000000", "vid00000001", "vid00000002", "vid00000003", "vid00000004", "vid00000005"]);
  // Un ticker local sin subyacente (GGAL.BA) no matchea nada.
  assertEquals(await holdingVideosFor(fakeDeps(fakeDb({ tables: { news_videos: [vrow("vid00000009", "Galicia", 1, ["GGAL"])] } }).db), NOW, ["GGAL.BA"]), []);
});

Deno.test("holdingVideosFor: sin cartera o ante un error de la consulta, [] sin lanzar", async () => {
  const quiet = console.error;
  console.error = () => {};
  try {
    assertEquals(await holdingVideosFor(fakeDeps(fakeDb().db), NOW, []), []);
    const failing = fakeDb({ failing: ["news_videos"], tables: { news_videos: [vrow("vid00000001", "Nvidia", 1, ["NVDA"])] } });
    assertEquals(await holdingVideosFor(fakeDeps(failing.db), NOW, ["NVDA"]), []);
    const throwing = { from: () => { throw new Error("boom"); }, rpc: () => Promise.resolve({ data: null }) } as unknown as Deps["db"];
    assertEquals(await holdingVideosFor(fakeDeps(throwing), NOW, ["NVDA"]), []);
  } finally {
    console.error = quiet;
  }
});

// ── daily-brief: el handler, por plan ───────────────────────────────────────

function entitlement(tier: Entitlement["tier"], pieces: Partial<Entitlement["pieces"]> = {}): Entitlement {
  return {
    tier, variant: tier === "free" ? "numbers" : "full", courtesy: false,
    held: [{ symbol: "NVDA", weight_pct: 60 }, { symbol: "AAPL.BA", weight_pct: 40 }],
    watchlist: [], topics: [], prefer: [], mute: [], markets: ["us"], asset_classes: ["equity"], enabled: true,
    pieces: { push: true, feed: true, topics: true, sources: true, market: true, compare: true, videos: true, ...pieces },
  };
}

async function feedAs(ent: Entitlement, scope = "feed"): Promise<{ status: number; body: BundleResponse }> {
  const fake = fakeDb({
    rpc: { daily_brief_entitlement: ent, rate_limit_hit: true, _daily_brief_piece: true },
    tables: {
      news_videos: [
        vrow("vid00000001", "Nvidia: lo nuevo", 2, ["NVDA"]),
        vrow("vid00000002", "Apple sube", 3, ["AAPL"]),
        vrow("vid00000003", "Apple: lo viejo", 9, ["AAPL"]),
      ],
      sec_ticker_cik: [{ ticker: "AAPL" }, { ticker: "NVDA" }],
    },
  });
  const day = new Date(NOW).toISOString().slice(0, 10);
  const res = await handle(
    new Request(`http://local/functions/v1/daily-brief?scope=${scope}&lang=es&day=${day}`, { headers: { Authorization: "Bearer jwt" } }),
    fakeDeps(fake.db),
  );
  return { status: res.status, body: await res.json() };
}

Deno.test("daily-brief feed: holding_videos en TODOS los planes, con el ticker del usuario", async () => {
  for (const tier of ["free", "premium", "gold"] as const) {
    const { status, body } = await feedAs(entitlement(tier));
    assertEquals(status, 200, tier);
    assertEquals(body.holding_videos?.map((x) => [x.ticker, x.video_id]), [["NVDA", "vid00000001"], ["AAPL.BA", "vid00000002"]], tier);
    assertEquals(body.attribution, { videos: "YouTube" });
  }
  // Free sigue sin titulares ni tickers en `mine`/`locked`: lo que se abre es solo el video.
  const free = await feedAs(entitlement("free"));
  assertEquals(free.body.mine, []);
  assertEquals(free.body.locked, { mine_tickers_48h: 0 });
});

Deno.test("daily-brief feed: con la pieza videos apagada, holding_videos es [] (y fuera del feed no viaja)", async () => {
  const off = await feedAs(entitlement("free", { videos: false }));
  assertEquals(off.body.holding_videos, []);
  assertEquals(off.body.videos, []);
  const market = await feedAs(entitlement("premium"), "market");
  assertFalse("holding_videos" in market.body);
});
