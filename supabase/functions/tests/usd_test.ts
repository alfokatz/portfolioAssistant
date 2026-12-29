// Precios en dólares en el servidor (`_shared/usd.ts`), sin red.
//
//   deno test --allow-env tests/usd_test.ts

import { assertAlmostEquals, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { fetchUsdQuotes, fxHistory, unitsPerUsd } from "../_shared/usd.ts";
import { resetSession, yahooSessionConfig } from "../_shared/yahoo_session.ts";

type Row = { price: number; prev?: number; currency?: string };

const market: Record<string, Row> = {
  AAPL: { price: 300, prev: 290, currency: "USD" },
  "AAPL.BA": { price: 30000, prev: 29000, currency: "ARS" },
  "BP.L": { price: 500, prev: 490, currency: "GBp" },
  "RARO.XX": { price: 5, currency: "XXX" },
  "SINMONEDA.BA": { price: 5 },
  "BRK.B": { price: 500 },
  "^GSPC": { price: 7000, currency: "USD" },
  "^MERV": { price: 3000000, currency: "ARS" },
  "GBP=X": { price: 0.8, currency: "GBP" },
  // Tres dólares MEP implícitos: 1500, 1520 y un disparate; manda la mediana.
  "SPY.BA": { price: 15000, currency: "ARS" },
  "SPYD.BA": { price: 10, currency: "USD" },
  "YPFD.BA": { price: 15200, currency: "ARS" },
  "YPFDD.BA": { price: 10, currency: "USD" },
  "GGAL.BA": { price: 15000, currency: "ARS" },
  "GGALD.BA": { price: 5, currency: "USD" },
};

function deps(rows = market) {
  resetSession();
  return {
    env: () => undefined,
    now: () => Date.parse("2026-12-29T15:00:00Z"),
    fetch: ((input: string) => {
      const url = String(input);
      if (url.startsWith(yahooSessionConfig.cookieUrl)) {
        return Promise.resolve(new Response("", { status: 404, headers: { "set-cookie": "A3=a; Secure" } }));
      }
      if (url.startsWith(yahooSessionConfig.crumbUrl)) return Promise.resolve(new Response("c"));
      const symbols = new URL(url).searchParams.get("symbols")!.split(",");
      return Promise.resolve(Response.json({
        quoteResponse: {
          result: symbols.filter((s) => rows[s]).map((s) => ({
            symbol: s,
            regularMarketPrice: rows[s].price,
            regularMarketPreviousClose: rows[s].prev,
            currency: rows[s].currency,
          })),
        },
      }));
    }) as typeof fetch,
  };
}

Deno.test("pesos y peniques salen en dólares; los índices, tal cual", async () => {
  const q = await fetchUsdQuotes(deps(), ["AAPL", "AAPL.BA", "BP.L", "^GSPC", "^MERV"]);
  assertEquals(q.get("AAPL")?.price, 300);
  assertAlmostEquals(q.get("AAPL.BA")!.price, 30000 / 1520, 1e-9);
  assertAlmostEquals(q.get("AAPL.BA")!.prevClose!, 29000 / 1520, 1e-9);
  assertEquals(q.get("AAPL.BA")?.currency, "USD");
  // La variación del día es la del mercado, no la del tipo de cambio.
  assertAlmostEquals(q.get("AAPL.BA")!.changePct!, 1000 / 29000 * 100, 1e-9);
  assertAlmostEquals(q.get("BP.L")!.price, 6.25, 1e-9);
  assertEquals(q.get("^GSPC")?.price, 7000);
  assertEquals(q.get("^MERV")?.price, 3000000);
});

Deno.test("sin tipo de cambio o sin moneda, no hay cotización (nunca pesos como dólares)", async () => {
  const q = await fetchUsdQuotes(deps(), ["AAPL", "RARO.XX", "SINMONEDA.BA", "BRK.B"]);
  // Finnhub no informa la moneda: una clase de acción de EE. UU. es dólares.
  assertEquals([...q.keys()], ["AAPL", "BRK.B"]);
  const onlyApple = await fetchUsdQuotes(deps({ "AAPL.BA": market["AAPL.BA"] }), ["AAPL.BA"]);
  assertEquals(onlyApple.size, 0);
});

Deno.test("unitsPerUsd: el dólar es 1 y lo desconocido no está", async () => {
  const r = await unitsPerUsd(deps(), ["USD", "GBP", "XXX"]);
  assertEquals([...r.entries()], [["USD", 1], ["GBP", 0.8]]);
});

Deno.test("fxHistory: el último hábil anterior; antes del histórico, null; caído, lanza", async () => {
  const day = (s: string) => Date.parse(`${s}T00:00:00Z`) / 1000;
  const ok = {
    fetch: (() =>
      Promise.resolve(Response.json({
        chart: {
          result: [{
            timestamp: [day("2026-01-02"), day("2026-01-05"), day("2026-01-06")],
            indicators: { quote: [{ close: [0.8, null, 0.9] }] },
          }],
        },
      }))) as unknown as typeof fetch,
  };
  const on = (await fxHistory(ok, "EUR"))!;
  assertEquals([on("2026-01-01"), on("2026-01-02"), on("2026-01-05"), on("2026-02-01")], [null, 0.8, 0.8, 0.9]);
  const status = (n: number) => ({ fetch: (() => Promise.resolve(new Response("", { status: n }))) as unknown as typeof fetch });
  assertEquals(await fxHistory(status(404), "XXX"), null);
  await assertRejects(() => fxHistory(status(429), "EUR"));
});
