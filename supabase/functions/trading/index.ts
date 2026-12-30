// Deploy: supabase functions deploy trading --no-verify-jwt
// (el callback de eToro llega sin JWT; las demás rutas lo validan ellas).
// Secrets (SOLO en develop): TRADING_ETORO_CLIENT_ID,
// TRADING_ETORO_CLIENT_SECRET, TRADING_ETORO_REDIRECT_URI y
// TRADING_PROJECT_REF. Sin ellos responde 503 trading_not_configured.
// Runbook: docs/runbooks/trading.md
import { defaultDeps } from "../_shared/common.ts";
import { handle } from "./handler.ts";

const deps = defaultDeps();
Deno.serve((req) => handle(req, deps));
