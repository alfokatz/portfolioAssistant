// trading: comprar y vender en la cuenta de eToro del usuario. La cuenta
// (`real` o `demo`) la fija el entorno con `TRADING_ENVIRONMENT`; la app solo
// la muestra. Runbook: docs/runbooks/trading.md
//
// Rutas (bajo /functions/v1/trading; todas con JWT menos /callback):
//   POST /account                  → { environment, status }
//   POST /connect/start            → { authorizeUrl }
//   GET  /callback                 → 302 al deep link con un handle
//   POST /connect/complete {handle}→ { status, reason? }
//   POST /disconnect               → { revoked }
//   POST /portfolio                → { cashUsd, positions, asOf }
//   POST /orders/preview           → { order }
//   POST /orders/confirm {orderId} → { order }
//   POST /orders/cancel  {orderId} → { order }
//   POST /orders/status  {orderId} → { order }
//
// Es otra función y otro cliente OAuth a propósito: `etoro-sync` sigue sin
// tener forma de mandar una orden. La vinculación en dos pasos se explica en
// etoro-sync/handler.ts.

import { bearer, corsHeaders, type Deps, json, sha256Hex, sleep, typedError } from "../_shared/common.ts";
import { codeChallengeS256, EtoroClient, type EtoroEnvironment, EtoroError, projectRef, randomToken } from "../etoro-sync/etoro.ts";
import type { OAuthState } from "../etoro-sync/store.ts";
import { EtoroOrdersApi, scopeProblem, tradingScopes } from "./etoro_orders.ts";
import {
  cancel,
  confirm,
  orderJson,
  portfolio,
  preview,
  type PreviewRequest,
  Session,
  status,
  type TradeContext,
  TradeError,
  type TradeErrorType,
} from "./orders.ts";
import { type TradingStore, supabaseStore } from "./store.ts";

export const handlerConfig = {
  /// La app consulta el estado de una orden cada pocos segundos.
  ratePerMinute: 40,
  stateTtlMs: 10 * 60 * 1000,
  defaultAppRedirect: "porty-etoro://callback",
};

const errorStatus: Record<TradeErrorType, number> = {
  trading_not_connected: 409,
  trading_reconnect_required: 409,
  order_in_flight: 409,
  price_moved: 409,
  order_expired: 410,
  order_not_found: 404,
  instrument_not_allowed: 422,
  ticker_ambiguous: 422,
  ticker_not_found: 422,
  position_not_found: 422,
  market_closed: 422,
  amount_out_of_range: 422,
  insufficient_cash: 422,
  daily_limit: 422,
  quote_unavailable: 503,
  trading_rate_limited: 429,
  trading_unavailable: 503,
};

type Env = {
  environment: EtoroEnvironment;
  scopes: string[];
  clientId: string;
  clientSecret: string;
  redirectUri: string;
  appRedirect: string;
};

/// null = apagada. Exige que `TRADING_PROJECT_REF` sea el proyecto donde
/// corre (unos secretos copiados a otro proyecto no la prenden) y que
/// `TRADING_ENVIRONMENT` diga qué cuenta opera: no hay valor por defecto.
function readEnv(deps: Deps): Env | null {
  const clientId = deps.env("TRADING_ETORO_CLIENT_ID");
  const clientSecret = deps.env("TRADING_ETORO_CLIENT_SECRET");
  const redirectUri = deps.env("TRADING_ETORO_REDIRECT_URI");
  const allowedRef = deps.env("TRADING_PROJECT_REF")?.trim();
  if (!clientId || !clientSecret || !redirectUri || !allowedRef) return null;
  if (projectRef(deps.env("SUPABASE_URL")) !== allowedRef) return null;
  const environment = deps.env("TRADING_ENVIRONMENT")?.trim();
  if (environment !== "real" && environment !== "demo") return null;
  return {
    environment,
    scopes: tradingScopes(environment, deps.env("TRADING_ETORO_SCOPES")),
    clientId,
    clientSecret,
    redirectUri,
    appRedirect: deps.env("TRADING_APP_REDIRECT") ?? handlerConfig.defaultAppRedirect,
  };
}

function log(fields: Record<string, unknown>) {
  // Nunca tokens, ids, tickers ni montos: solo qué pasó.
  console.log(JSON.stringify({ fn: "trading", ...fields }));
}

function appRedirect(env: Env, linkStatus: string, reason?: string, handleToken?: string): Response {
  const url = new URL(env.appRedirect);
  url.searchParams.set("status", linkStatus);
  if (reason) url.searchParams.set("reason", reason);
  if (handleToken) url.searchParams.set("handle", handleToken);
  return new Response(null, { status: 302, headers: { Location: url.toString(), "Cache-Control": "no-store" } });
}

export async function handle(
  req: Request,
  deps: Deps,
  storeFor: (deps: Deps) => TradingStore = (d) => supabaseStore(d.db),
  wait: (ms: number) => Promise<void> = sleep,
): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const env = readEnv(deps);
  if (!env) return typedError(503, "trading_not_configured", "Trading is not configured here");

  const store = storeFor(deps);
  const client = new EtoroClient(deps.fetch, env, deps.now, env.environment);
  const route = new URL(req.url).pathname.replace(/^.*\/trading/, "") || "/";

  if (route === "/callback" && req.method === "GET") return await callback(req, env, store, deps);
  if (req.method !== "POST") return typedError(405, "method_not_allowed", "POST only");

  const jwt = bearer(req);
  const userId = jwt ? await deps.authenticate(jwt) : null;
  if (!userId) return typedError(401, "unauthorized", "Missing or invalid JWT");
  if (!(await store.rateLimitHit(userId, handlerConfig.ratePerMinute))) {
    return typedError(429, "rate_limited", "Too many requests");
  }

  // Desconectar funciona aunque se haya apagado el interruptor.
  if (route === "/disconnect") return await disconnect(userId, store, client);
  if (!(await store.enabled(userId))) return typedError(403, "trading_disabled", "Trading is off");

  const body = await req.json().catch(() => null) as Record<string, unknown> | null;
  const ctx: TradeContext = {
    userId,
    store,
    client,
    api: new EtoroOrdersApi(deps.fetch, env.environment),
    environment: env.environment,
    now: deps.now,
    sleep: wait,
  };

  try {
    switch (route) {
      case "/account": {
        const c = await store.getConnection(userId);
        const known = c !== null && c.environment === env.environment;
        return json(200, { environment: env.environment, status: known ? c.status : "disconnected" });
      }
      case "/connect/start":
        return await connectStart(userId, env, store, client, deps);
      case "/connect/complete":
        return await connectComplete(body, userId, env, store, client, deps);
      case "/portfolio": {
        const data = await portfolio(ctx, await Session.open(ctx));
        return json(200, { ...data, asOf: new Date(deps.now()).toISOString() });
      }
      case "/orders/preview": {
        const request = parsePreview(body);
        if (!request) return typedError(400, "invalid_request", "Invalid preview request");
        const order = await preview(ctx, request);
        log({ op: "preview", side: order.side, outcome: order.status });
        return json(200, { order: orderJson(order) });
      }
      case "/orders/confirm":
      case "/orders/cancel":
      case "/orders/status": {
        const orderId = body?.orderId;
        if (!isUuid(orderId)) return typedError(400, "invalid_request", "orderId is required");
        const run = route === "/orders/confirm" ? confirm : route === "/orders/cancel" ? cancel : status;
        const order = await run(ctx, orderId);
        log({ op: route.slice("/orders/".length), side: order.side, outcome: order.status });
        return json(200, { order: orderJson(order) });
      }
      default:
        return typedError(404, "not_found", "Route not found");
    }
  } catch (e) {
    const error = toTradeError(e);
    if (!error) {
      console.error(JSON.stringify({ fn: "trading", route, error: (e as Error).message }));
      return typedError(500, "trading_failed", "Trading failed");
    }
    log({ op: route, outcome: error.type });
    return typedError(errorStatus[error.type], error.type, "Trading error", error.extra);
  }
}

function toTradeError(e: unknown): TradeError | null {
  if (e instanceof TradeError) return e;
  if (!(e instanceof EtoroError)) return null;
  switch (e.type) {
    case "rate_limited":
      return new TradeError("trading_rate_limited");
    case "bad_response":
      return new TradeError("quote_unavailable");
    default:
      return new TradeError("trading_unavailable");
  }
}

function isUuid(v: unknown): v is string {
  return typeof v === "string" && /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(v);
}

export function parsePreview(b: Record<string, unknown> | null): PreviewRequest | null {
  if (!b || !isUuid(b.clientRequestId)) return null;
  if (b.origin !== "screen" && b.origin !== "chat") return null;
  const base = { clientRequestId: b.clientRequestId, origin: b.origin } as const;
  if (b.side === "buy") {
    if (typeof b.ticker !== "string" || !/^[A-Za-z0-9.\-]{1,12}$/.test(b.ticker.trim())) return null;
    if (typeof b.amountUsd !== "number" || !Number.isFinite(b.amountUsd)) return null;
    return { ...base, side: "buy", ticker: b.ticker, amountUsd: b.amountUsd };
  }
  if (b.side === "sell") {
    if (typeof b.positionId !== "string" || !/^[A-Za-z0-9-]{1,64}$/.test(b.positionId)) return null;
    const units = b.units ?? null;
    if (units !== null && (typeof units !== "number" || !Number.isFinite(units))) return null;
    return { ...base, side: "sell", positionId: b.positionId, units };
  }
  return null;
}

// ── Conexión ───────────────────────────────────────────────────────────────

async function connectStart(userId: string, env: Env, store: TradingStore, client: EtoroClient, deps: Deps) {
  const state = randomToken(24);
  const nonce = randomToken(24);
  const codeVerifier = randomToken(48);
  await store.saveOAuthState({ state, userId, codeVerifier, nonce, createdAt: new Date(deps.now()).toISOString() });
  const authorizeUrl = await client.authorizeUrl({
    state,
    nonce,
    codeChallenge: await codeChallengeS256(codeVerifier),
    scopes: env.scopes,
  });
  log({ op: "connect_start" });
  return json(200, { authorizeUrl });
}

const expired = (s: { createdAt: string }, deps: Deps) =>
  deps.now() - Date.parse(s.createdAt) > handlerConfig.stateTtlMs;

/// La vuelta de eToro, sin JWT: solo guarda el código. No vincula nada.
async function callback(req: Request, env: Env, store: TradingStore, deps: Deps) {
  const params = new URL(req.url).searchParams;
  const stateParam = params.get("state");
  if (!stateParam) return appRedirect(env, "error", "invalid_state");
  const code = params.get("code");
  if (params.get("error") || !code) {
    const state = await store.takeOAuthState(stateParam);
    if (!state || expired(state, deps)) return appRedirect(env, "error", "expired");
    return params.get("error") ? appRedirect(env, "cancelled") : appRedirect(env, "error", "invalid_response");
  }
  const handleToken = randomToken(32);
  const state = await store.attachCallback(stateParam, code, await sha256Hex(handleToken));
  if (!state || expired(state, deps)) {
    if (state) await store.takeOAuthState(stateParam);
    return appRedirect(env, "error", "expired");
  }
  return appRedirect(env, "pending", undefined, handleToken);
}

async function connectComplete(
  body: Record<string, unknown> | null,
  userId: string,
  env: Env,
  store: TradingStore,
  client: EtoroClient,
  deps: Deps,
) {
  const handleToken = body?.handle;
  if (typeof handleToken !== "string" || !/^[A-Za-z0-9_-]{20,128}$/.test(handleToken)) {
    return typedError(400, "invalid_request", "handle is required");
  }
  const pending = await store.takeCompletion(await sha256Hex(handleToken));
  if (!pending || expired(pending, deps)) {
    return typedError(410, "trading_link_expired", "This connection attempt expired");
  }
  if (pending.userId !== userId) {
    return typedError(403, "trading_link_mismatch", "This connection was started by another account");
  }
  const outcome = await link(pending, env.environment, store, client);
  log({ op: "complete", outcome: outcome.reason ?? outcome.status });
  return json(200, outcome);
}

async function link(
  pending: OAuthState & { code: string },
  environment: EtoroEnvironment,
  store: TradingStore,
  client: EtoroClient,
): Promise<{ status: string; reason?: string }> {
  try {
    const { tokens, idToken } = await client.exchangeCode(pending.code, pending.codeVerifier);
    // Sin la lista de permisos no se sabe qué se concedió: falla cerrado.
    const problem = scopeProblem(tokens.scope, environment);
    let sub: string | null = null;
    if (!problem && idToken) sub = await client.verifyIdToken(idToken, pending.nonce).catch(() => null);
    if (problem || !sub) {
      if (tokens.refreshToken) await client.revoke(tokens.refreshToken, "refresh_token");
      await client.revoke(tokens.accessToken, "access_token");
      return { status: "error", reason: problem ?? "invalid_response" };
    }
    // Lo de la conexión anterior (tokens, una orden en curso) se cierra.
    await store.disconnect(pending.userId);
    await store.saveTokens(pending.userId, tokens);
    await store.upsertConnected(pending.userId, environment, sub, tokens.scope);
    return { status: "ok" };
  } catch (e) {
    if (!(e instanceof EtoroError)) throw e;
    return { status: "error", reason: e.type === "config" ? "unavailable" : "failed" };
  }
}

async function disconnect(userId: string, store: TradingStore, client: EtoroClient) {
  const tokens = await store.readTokens(userId).catch(() => null);
  let revoked = false;
  if (tokens?.refreshToken) revoked = await client.revoke(tokens.refreshToken, "refresh_token");
  if (tokens?.accessToken) await client.revoke(tokens.accessToken, "access_token");
  await store.disconnect(userId);
  log({ op: "disconnect", revoked });
  return json(200, { revoked });
}
