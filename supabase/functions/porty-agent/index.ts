// Deploy: supabase functions deploy porty-agent   (lo corre el usuario, con su OK)
// Secrets: CRON_SECRET, OPENAI_API_KEY (solo en el entorno de la función).
// Solo cron (x-cron-secret): la app nunca la llama. verify_jwt = false.
import { defaultDeps } from "../_shared/common.ts";
import { fetchQuotes } from "../market-watch/quotes.ts";
import { secEarningsReleases } from "../_shared/sec_data.ts";
import { earningsFor } from "../daily-brief/earnings.ts";
import { headlinesByTicker } from "../_shared/gdelt.ts";
import { handle } from "./handler.ts";

const deps = defaultDeps();
Deno.serve((req) =>
  handle(req, {
    ...deps,
    quotes: (symbols) => fetchQuotes(deps, symbols),
    releases: (symbols, since) => secEarningsReleases(deps, symbols, since),
    // B1: titulares del día por ticker (caché por ticker+día; 1 lote de GDELT como máximo).
    headlines: async (ticker, day) => (await headlinesByTicker(deps, [ticker], day, { maxBatches: 1 })).byTicker[ticker.toUpperCase()] ?? [],
    earnings: async (symbols, day) =>
      (await earningsFor(deps, symbols, day)).filter((e) => e.kind === "estimated").map((e) => ({ ticker: e.ticker, date: e.date })),
  })
);
