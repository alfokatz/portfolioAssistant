// Deploy: supabase functions deploy porty-agent   (lo corre el usuario, con su OK)
// Secrets: CRON_SECRET, OPENAI_API_KEY (solo en el entorno de la función).
// Solo cron (x-cron-secret): la app nunca la llama. verify_jwt = false.
import { defaultDeps } from "../_shared/common.ts";
import { fetchQuotes } from "../market-watch/quotes.ts";
import { secEarningsReleases } from "../_shared/sec_data.ts";
import { handle } from "./handler.ts";

const deps = defaultDeps();
Deno.serve((req) =>
  handle(req, {
    ...deps,
    quotes: (symbols) => fetchQuotes(deps, symbols),
    releases: (symbols, since) => secEarningsReleases(deps, symbols, since),
  })
);
