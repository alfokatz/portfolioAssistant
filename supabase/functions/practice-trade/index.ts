// Deploy: supabase functions deploy practice-trade --no-verify-jwt
// (el callback de eToro llega sin JWT; las demás rutas lo validan ellas).
// Secrets (SOLO en develop): PRACTICE_ETORO_CLIENT_ID,
// PRACTICE_ETORO_CLIENT_SECRET, PRACTICE_ETORO_REDIRECT_URI y
// PRACTICE_PROJECT_REF. Sin ellos responde 503 practice_not_configured.
// Runbook: docs/runbooks/practice-trade.md
import { defaultDeps } from "../_shared/common.ts";
import { handle } from "./handler.ts";

const deps = defaultDeps();
Deno.serve((req) => handle(req, deps));
