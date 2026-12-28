// Corte de GDELT: con fallas seguidas, los pedidos de los usuarios dejan de
// esperarlo; news-warm (`background`) lo sigue probando y la primera respuesta
// buena lo reabre.
import { assertEquals } from "jsr:@std/assert@1";
import { gdeltBreakerKey, gdeltSkipped, headlinesByTicker } from "../_shared/gdelt.ts";
import { readCache, writeCache } from "../_shared/data_cache.ts";
import { db, deps, fakeFetch } from "./helpers.ts";

const b = (fails: number | undefined, ageSeconds: number) => ({ body: { at: "", fails }, ageSeconds });

Deno.test("gdeltSkipped: 90 s para todos; con 3 fallas seguidas, 2 h para los usuarios y no para news-warm", () => {
  assertEquals(gdeltSkipped(null, false), false);
  assertEquals(gdeltSkipped(b(1, 60), true), true);
  assertEquals(gdeltSkipped(b(1, 120), false), false);
  assertEquals(gdeltSkipped(b(3, 120), false), true);
  assertEquals(gdeltSkipped(b(3, 120), true), false);
  assertEquals(gdeltSkipped(b(3, 3 * 3600), false), false);
  assertEquals(gdeltSkipped(b(0, 10), false), false);
  // Marcas viejas, sin contador: solo los 90 s de siempre.
  assertEquals(gdeltSkipped(b(undefined, 60), false), true);
  assertEquals(gdeltSkipped(b(undefined, 120), false), false);
});

Deno.test("GDELT caído: el usuario no lo espera, news-warm lo prueba y al volver queda abierto", async () => {
  const sym = "QB" + Array.from({ length: 3 }, () => String.fromCharCode(65 + Math.floor(Math.random() * 26))).join("");
  const day = `2${100 + Math.floor(Math.random() * 900)}-01-11`;
  await db.from("sec_ticker_cik").upsert({ ticker: sym, cik: "0009999011", title: `${sym} CORP`, refreshed_at: new Date().toISOString() });
  const gate = () => db.from("upstream_rate_gate").upsert({ source: "gdelt", next_allowed_at: new Date(Date.now() - 1000).toISOString() });
  let up = false;
  const f = fakeFetch((url) =>
    url.includes("gdeltproject")
      ? (up ? Response.json({}) : new Response("limit", { status: 429 }))
      : new Response("x", { status: 404 })
  );
  const calls = () => f.calls.filter((c) => c.url.includes("gdeltproject")).length;
  const fails = async () => (await readCache<{ fails: number }>(deps(f.fetch), gdeltBreakerKey))?.body.fails;
  const at = (ms: number) => deps(f.fetch, {}, () => Date.now() + ms);
  try {
    await db.from("data_source_cache").delete().eq("cache_key", gdeltBreakerKey);
    // Dos fallas ya contadas, hace 5 minutos.
    await writeCache(at(-300_000), gdeltBreakerKey, { at: "", fails: 2 });
    await gate();
    await headlinesByTicker(at(0), [sym], day);
    assertEquals([calls(), await fails()], [1, 3]);

    // Pasados los 90 s un usuario ya no lo prueba; news-warm sí.
    await headlinesByTicker(at(300_000), [sym], day);
    assertEquals(calls(), 1);
    await gate();
    up = true;
    await headlinesByTicker(at(600_000), [sym], day, { background: true });
    assertEquals([calls(), await fails()], [2, 0]);

    // Volvió: el próximo usuario con la caché vencida lo consulta.
    await gate();
    await headlinesByTicker(at(4 * 3600_000), [sym], day);
    assertEquals(calls(), 3);
  } finally {
    await db.from("data_source_cache").delete().eq("cache_key", gdeltBreakerKey);
    await db.from("data_source_cache").delete().like("cache_key", `gdelt:t:${sym}:%`);
    await db.from("sec_ticker_cik").delete().eq("ticker", sym);
  }
});
