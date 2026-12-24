// Deploy: supabase functions deploy porty-episode   (lo corre el usuario, con su OK)
// Secrets: OPENAI_API_KEY (solo en el entorno de la función).
// El gateway no verifica el JWT (verify_jwt = false en config.toml): la
// función lo valida ella misma, como finnhub.
import { defaultDeps } from "../_shared/common.ts";
import { handle } from "./handler.ts";

const deps = defaultDeps();
Deno.serve((req) => handle(req, deps));
