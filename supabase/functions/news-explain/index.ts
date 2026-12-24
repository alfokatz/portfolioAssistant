// Deploy: supabase functions deploy news-explain
// Secrets: OPENAI_API_KEY (el mismo de ai-chat), SEC_USER_AGENT (presentaciones
// de la SEC); opcional NEWS_EXPLAIN_MODEL.
import { defaultDeps } from "../_shared/common.ts";
import { handle } from "./handler.ts";

const deps = defaultDeps();
Deno.serve((req) => handle(req, deps));
