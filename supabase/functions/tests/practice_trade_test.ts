// practice-trade sin red ni base: eToro falso por `fetch` y un store en
// memoria con las reglas de 20261231100000_practice_trading.sql (la parte SQL
// la cubre supabase/tests/practice_trading_db_test.sql).
//
//   deno test --allow-env --allow-read tests/practice_trade_test.ts

import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1";
import type { Deps } from "../_shared/common.ts";
import { type EtoroTokens, resetEtoroCaches } from "../etoro-sync/etoro.ts";
import type { OAuthState } from "../etoro-sync/store.ts";
import { demoPaths, parseReport, scopeProblem } from "../practice-trade/etoro_demo.ts";
import { handle, parsePreview } from "../practice-trade/handler.ts";
import { tradeConfig } from "../practice-trade/orders.ts";
import {
  inFlight,
  type NewOrder,
  type OrderStatus,
  type PracticeConnection,
  type PracticeOrder,
  type PracticeStore,
  type TransitionFields,
} from "../practice-trade/store.ts";
import { FakeEtoro } from "./etoro_fakes.ts";

const transitions: Partial<Record<OrderStatus, OrderStatus[]>> = {
  previewed: ["cancelled", "expired"],
  submitting: ["accepted", "rejected", "unknown"],
  accepted: ["filled", "rejected", "unresolved"],
  unknown: ["filled", "rejected", "unresolved"],
  unresolved: ["filled", "rejected"],
};

class MemoryStore implements PracticeStore {
  on = true;
  states = new Map<string, OAuthState & { code?: string; hash?: string }>();
  connections = new Map<string, PracticeConnection>();
  tokens = new Map<string, EtoroTokens>();
  locked = false;
  orders = new Map<string, PracticeOrder>();
  constructor(readonly now: () => number) {}

  enabled = () => Promise.resolve(this.on);
  rateLimitHit = () => Promise.resolve(true);
  saveOAuthState(s: OAuthState) {
    this.states.set(s.state, s);
    return Promise.resolve();
  }
  takeOAuthState(state: string) {
    const s = this.states.get(state) ?? null;
    this.states.delete(state);
    return Promise.resolve(s);
  }
  attachCallback(state: string, code: string, hash: string) {
    const s = this.states.get(state);
    if (!s || s.code) return Promise.resolve(null);
    Object.assign(s, { code, hash });
    return Promise.resolve(s);
  }
  takeCompletion(hash: string) {
    const s = [...this.states.values()].find((x) => x.hash === hash);
    if (!s) return Promise.resolve(null);
    this.states.delete(s.state);
    return Promise.resolve({ ...s, code: s.code! });
  }
  getConnection = (u: string) => Promise.resolve(this.connections.get(u) ?? null);
  upsertConnected(u: string, sub: string) {
    this.connections.set(u, { etoroSub: sub, status: "connected" });
    return Promise.resolve();
  }
  markReconnectRequired(u: string) {
    this.connections.get(u)!.status = "reconnect_required";
    return Promise.resolve();
  }
  disconnect(u: string) {
    this.tokens.delete(u);
    const c = this.connections.get(u);
    if (c) c.status = "disconnected";
    for (const o of this.orders.values()) if (inFlight.includes(o.status)) o.status = "unresolved";
    return Promise.resolve();
  }
  saveTokens(u: string, t: EtoroTokens) {
    this.tokens.set(u, t);
    return Promise.resolve();
  }
  readTokens = (u: string) => Promise.resolve(this.tokens.get(u) ?? null);
  tryLock() {
    if (this.locked) return Promise.resolve(false);
    this.locked = true;
    return Promise.resolve(true);
  }
  unlock() {
    this.locked = false;
    return Promise.resolve();
  }
  async insertOrder(o: NewOrder) {
    const existing = await this.orderByRequest(o.user_id, o.client_request_id);
    if (existing) return existing;
    const row: PracticeOrder = {
      ...o,
      id: crypto.randomUUID(),
      status: "previewed",
      reject_reason: null,
      etoro_order_id: null,
      etoro_position_id: null,
      filled_price: null,
      filled_units: null,
      created_at: new Date(this.now()).toISOString(),
      submitted_at: null,
      resolved_at: null,
    };
    this.orders.set(row.id, row);
    return { ...row };
  }
  find(f: (o: PracticeOrder) => boolean) {
    const o = [...this.orders.values()].find(f);
    return Promise.resolve(o ? { ...o } : null);
  }
  orderByRequest = (u: string, r: string) => this.find((o) => o.user_id === u && o.client_request_id === r);
  getOrder = (u: string, id: string) => this.find((o) => o.user_id === u && o.id === id);
  inFlightOrder = (u: string) => this.find((o) => o.user_id === u && inFlight.includes(o.status));
  claim(u: string, id: string, limit: number) {
    const o = this.orders.get(id);
    if (!o || o.user_id !== u || o.status !== "previewed" || Date.parse(o.expires_at) <= this.now()) {
      return Promise.resolve("not_claimable" as const);
    }
    const mine = [...this.orders.values()].filter((x) => x.user_id === u);
    if (mine.some((x) => inFlight.includes(x.status))) return Promise.resolve("in_flight" as const);
    if (mine.filter((x) => x.submitted_at).length >= limit) return Promise.resolve("daily_limit" as const);
    o.status = "submitting";
    o.submitted_at = new Date(this.now()).toISOString();
    return Promise.resolve("claimed" as const);
  }
  transition(u: string, id: string, to: OrderStatus, fields: TransitionFields = {}) {
    const o = this.orders.get(id);
    if (!o || o.user_id !== u || !transitions[o.status]?.includes(to)) return Promise.resolve(false);
    Object.assign(o, fields, { status: to });
    return Promise.resolve(true);
  }
}

/// eToro falso con órdenes: las lecturas las responde `FakeEtoro`.
class FakeDemo extends FakeEtoro {
  ask = 200;
  bid = 199;
  exchangeOpen: boolean | undefined = true;
  cash = 5000;
  /// Qué pasa con cada POST de orden: un status HTTP, "timeout" o "lost"
  /// (entra, pero la respuesta se pierde).
  nextSend: (number | "timeout" | "lost")[] = [];
  sent: { url: string; id: string; body: Record<string, unknown> }[] = [];
  /// x-request-id → status.id que devuelve la consulta.
  known = new Map<string, number>();
  statusId = 3;
  extraSearch: Record<string, unknown>[] = [];

  constructor() {
    super();
    this.grantedScope = "openid etoro-public:demo:read etoro-public:demo:write";
  }

  handler = async (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const u = new URL(String(input));
    if (u.host !== "public-api.etoro.com") return await this.fetch(input, init);
    const headers = new Headers(init?.headers);
    if (!this.validAccess.has(headers.get("authorization")?.replace("Bearer ", "") ?? "")) {
      return new Response("{}", { status: 401 });
    }
    if (init?.method === "POST") {
      const id = headers.get("x-request-id")!;
      const body = JSON.parse(String(init.body));
      this.sent.push({ url: u.pathname, id, body });
      const next = this.nextSend.shift() ?? 200;
      if (next === "timeout") throw new DOMException("timeout", "TimeoutError");
      if (typeof next === "number" && next !== 200) return new Response("{}", { status: next });
      this.known.set(id, this.statusId);
      if (next === "lost") throw new DOMException("timeout", "TimeoutError");
      return u.pathname === demoPaths.open
        ? Response.json({ orderId: 77, referenceId: id })
        : Response.json({ orderForClose: { orderID: 88 } });
    }
    if (u.pathname === demoPaths.search) {
      return Response.json({
        items: [
          { instrumentId: 1001, internalSymbolFull: "AAPL", displayname: "Apple", isExchangeOpen: this.exchangeOpen, isCurrentlyTradable: true, isBuyEnabled: true },
          ...this.extraSearch,
        ],
      });
    }
    if (u.pathname === demoPaths.rates) return Response.json({ rates: [{ instrumentID: 1001, ask: this.ask, bid: this.bid }] });
    if (u.pathname === demoPaths.lookupOpen) {
      const id = this.known.get(u.searchParams.get("referenceId") ?? "");
      if (!id) return new Response("{}", { status: 404 });
      return Response.json({ status: { id }, positionExecutions: [{ positionId: 55, openingData: { units: 0.5, avgPrice: 200.5 } }] });
    }
    if (u.pathname === demoPaths.lookupClose("88")) {
      return Response.json({ status: { id: this.statusId }, positions: [{ positionID: 11, units: 4, rate: 199 }] });
    }
    if (u.pathname === "/api/v1/trading/info/demo/pnl") {
      return Response.json({ clientPortfolio: { credit: this.cash, positions: this.positions } });
    }
    return await this.fetch(input, init);
  };
}

type Body = Record<string, unknown>;

function setup() {
  resetEtoroCaches();
  let clock = Date.parse("2026-12-30T15:00:00Z");
  const etoro = new FakeDemo();
  const store = new MemoryStore(() => clock);
  const env: Record<string, string> = {
    PRACTICE_ETORO_CLIENT_ID: "porty-client",
    PRACTICE_ETORO_CLIENT_SECRET: "porty-secret",
    PRACTICE_ETORO_REDIRECT_URI: "https://dev.supabase.co/functions/v1/practice-trade/callback",
    PRACTICE_PROJECT_REF: "devref",
    SUPABASE_URL: "https://devref.supabase.co",
  };
  const deps = {
    authenticate: (jwt: string) => Promise.resolve(jwt === "none" ? null : jwt),
    fetch: etoro.handler,
    env: (n: string) => env[n],
    now: () => clock,
    background: () => {},
  } as unknown as Deps;
  // Conectado de entrada.
  const t = etoro.issue();
  store.connections.set("u1", { etoroSub: "s", status: "connected" });
  store.tokens.set("u1", {
    accessToken: String(t.access_token),
    refreshToken: String(t.refresh_token),
    expiresAt: clock + 3_600_000,
    scope: [],
  });
  const call = async (route: string, body: Body = {}, user = "u1") => {
    const r = await handle(
      new Request(`https://devref.supabase.co/functions/v1/practice-trade${route}`, {
        method: "POST",
        headers: { authorization: `Bearer ${user}` },
        body: JSON.stringify(body),
      }),
      deps,
      () => store,
      () => Promise.resolve(),
    );
    return { status: r.status, body: await r.json() };
  };
  const buy = (over: Body = {}) =>
    call("/orders/preview", { clientRequestId: crypto.randomUUID(), origin: "screen", side: "buy", ticker: "aapl", amountUsd: 100, ...over });
  const sell = (over: Body = {}) =>
    call("/orders/preview", { clientRequestId: crypto.randomUUID(), origin: "screen", side: "sell", positionId: "11", ...over });
  return { etoro, store, env, deps, call, buy, sell, advance: (ms: number) => clock += ms };
}

// ── Una sola orden ──────────────────────────────────────────────────────────

Deno.test("buy: preview shows the quote and confirm sends exactly that order", async () => {
  const t = setup();
  const p = await t.buy();
  assertEquals(p.status, 200);
  const o = p.body.order;
  assertEquals([o.status, o.ticker, o.quotePrice, o.estimatedUnits, o.cashAfterUsd], ["previewed", "AAPL", 200, 0.5, 4900]);
  assertEquals(o.estimatedCostUsd, null);
  assertEquals(t.etoro.sent.length, 0);

  const c = await t.call("/orders/confirm", { orderId: o.id });
  assertEquals(c.body.order.status, "accepted");
  assertEquals(t.etoro.sent, [{
    url: "/api/v2/trading/execution/demo/orders",
    id: o.id,
    body: { action: "open", transaction: "buy", instrumentId: 1001, settlementType: "real", orderType: "mkt", leverage: 1, amount: 100, orderCurrency: "usd" },
  }]);

  const s = await t.call("/orders/status", { orderId: o.id });
  assertEquals([s.body.order.status, s.body.order.filledPrice, s.body.order.filledUnits], ["filled", 200.5, 0.5]);
});

Deno.test("20 simultaneous confirms send one order", async () => {
  const t = setup();
  const { body } = await t.buy();
  await Promise.all(Array.from({ length: 20 }, () => t.call("/orders/confirm", { orderId: body.order.id })));
  assertEquals(t.etoro.sent.length, 1);
});

Deno.test("the same clientRequestId returns the same draft", async () => {
  const t = setup();
  const clientRequestId = crypto.randomUUID();
  const [a, b] = [await t.buy({ clientRequestId }), await t.buy({ clientRequestId })];
  assertEquals(a.body.order.id, b.body.order.id);
});

for (const failure of ["timeout", 500, 502, 409] as const) {
  Deno.test(`send → ${failure}: unknown, never retried, and it blocks a new order`, async () => {
    const t = setup();
    t.etoro.nextSend = [failure];
    const { body } = await t.buy();
    const c = await t.call("/orders/confirm", { orderId: body.order.id });
    assertEquals(c.body.order.status, "unknown");
    // Confirmar otra vez, consultar o pedir otra no la vuelve a mandar.
    await t.call("/orders/confirm", { orderId: body.order.id });
    await t.call("/orders/status", { orderId: body.order.id });
    const other = await t.buy();
    assertEquals([other.status, other.body.error.type], [409, "order_in_flight"]);
    assertEquals(t.etoro.sent.length, 1);
    // Sin noticias en 10 minutos: "sin confirmar", y se puede seguir.
    t.advance(tradeConfig.resolveTimeoutMs + 1000);
    const s = await t.call("/orders/status", { orderId: body.order.id });
    assertEquals(s.body.order.status, "unresolved");
    assertEquals((await t.buy()).status, 200);
  });
}

Deno.test("lost response: the order is found by its request id", async () => {
  const t = setup();
  t.etoro.nextSend = ["lost"];
  const { body } = await t.buy();
  assertEquals((await t.call("/orders/confirm", { orderId: body.order.id })).body.order.status, "unknown");
  assertEquals((await t.call("/orders/status", { orderId: body.order.id })).body.order.status, "filled");
  assertEquals(t.etoro.sent.length, 1);
});

Deno.test("a crash after claiming ends as unknown, not stuck", async () => {
  const t = setup();
  const { body } = await t.buy();
  await t.store.claim("u1", body.order.id, 10);
  assertEquals((await t.call("/orders/status", { orderId: body.order.id })).body.order.status, "submitting");
  t.advance(tradeConfig.submittingTimeoutMs + 1);
  assertEquals((await t.call("/orders/status", { orderId: body.order.id })).body.order.status, "unknown");
  assertEquals(t.etoro.sent.length, 0);
});

for (const [http, reason] of [[400, "broker_rejected"], [403, "forbidden"], [429, "rate_limited"]] as const) {
  Deno.test(`send → ${http}: rejected (${reason}), not retried`, async () => {
    const t = setup();
    t.etoro.nextSend = [http];
    const { body } = await t.buy();
    const c = await t.call("/orders/confirm", { orderId: body.order.id });
    assertEquals([c.body.order.status, c.body.order.rejectReason], ["rejected", reason]);
    assertEquals(t.etoro.sent.length, 1);
  });
}

Deno.test("send → 401: one refresh and one more try; a second 401 is a rejection", async () => {
  const t = setup();
  t.etoro.nextSend = [401];
  const first = await t.buy();
  assertEquals((await t.call("/orders/confirm", { orderId: first.body.order.id })).body.order.status, "accepted");
  assertEquals(t.etoro.sent.length, 2);
  await t.call("/orders/status", { orderId: first.body.order.id });

  t.etoro.nextSend = [401, 401];
  const second = await t.buy();
  const c = await t.call("/orders/confirm", { orderId: second.body.order.id });
  assertEquals([c.body.order.status, c.body.order.rejectReason], ["rejected", "not_authorized"]);
  assertEquals(t.etoro.sent.length, 4);
});

// ── Validaciones ────────────────────────────────────────────────────────────

Deno.test("an expired, cancelled or someone else's draft is never sent", async () => {
  const t = setup();
  const a = (await t.buy()).body.order.id;
  assertEquals((await t.call("/orders/confirm", { orderId: a }, "u2")).status, 404);
  await t.call("/orders/cancel", { orderId: a });
  assertEquals((await t.call("/orders/confirm", { orderId: a })).body.order.status, "cancelled");
  const b = (await t.buy()).body.order.id;
  t.advance(tradeConfig.previewTtlMs + 1);
  assertEquals((await t.call("/orders/confirm", { orderId: b })).status, 410);
  assertEquals(t.etoro.sent.length, 0);
});

Deno.test("price moved more than 1%: a new draft to confirm, nothing sent", async () => {
  const t = setup();
  const { body } = await t.buy();
  t.etoro.ask = 203;
  const c = await t.call("/orders/confirm", { orderId: body.order.id });
  assertEquals([c.status, c.body.error.type, c.body.error.order.quotePrice], [409, "price_moved", 203]);
  assertEquals(t.etoro.sent.length, 0);
  assertEquals((await t.call("/orders/confirm", { orderId: c.body.error.order.id })).body.order.status, "accepted");
});

Deno.test("price moved while another confirm took the order: no second draft", async () => {
  const t = setup();
  const { body } = await t.buy();
  t.etoro.ask = 203;
  // El otro confirm la toma justo antes de darla por vencida.
  const transition = t.store.transition.bind(t.store);
  t.store.transition = async (u, id, to, fields) => {
    if (to === "expired") await t.store.claim(u, id, 10);
    return await transition(u, id, to, fields);
  };
  const c = await t.call("/orders/confirm", { orderId: body.order.id });
  assertEquals([c.status, c.body.order.id, c.body.order.status], [200, body.order.id, "submitting"]);
  assertEquals(t.store.orders.size, 1);
});

for (const status of ["disconnected", "reconnect_required"] as const) {
  Deno.test(`account ${status} with an order in doubt: it still closes`, async () => {
    const t = setup();
    t.etoro.nextSend = ["timeout"];
    const { body } = await t.buy();
    const { id } = body.order;
    await t.call("/orders/confirm", { orderId: id });
    t.store.connections.get("u1")!.status = status;
    assertEquals((await t.call("/orders/status", { orderId: id })).body.order.status, "unknown");
    t.advance(tradeConfig.resolveTimeoutMs + 1);
    assertEquals((await t.call("/orders/status", { orderId: id })).body.order.status, "unresolved");
  });
}

Deno.test("cancel voids the draft for a confirm that arrives later; once taken, it tells the truth", async () => {
  const t = setup();
  const a = (await t.buy()).body.order.id;
  assertEquals((await t.call("/orders/cancel", { orderId: a })).body.order.status, "cancelled");
  await t.call("/orders/confirm", { orderId: a });
  assertEquals(t.etoro.sent.length, 0);
  const b = (await t.buy()).body.order.id;
  await t.call("/orders/confirm", { orderId: b });
  assertEquals((await t.call("/orders/cancel", { orderId: b })).body.order.status, "accepted");
});

Deno.test("the market closing between preview and confirm stops the order", async () => {
  const t = setup();
  const { body } = await t.buy();
  t.etoro.exchangeOpen = false;
  assertEquals((await t.call("/orders/confirm", { orderId: body.order.id })).body.error.type, "market_closed");
  assertEquals(t.etoro.sent.length, 0);
});

Deno.test("rejects what is out of range or not allowed", async () => {
  const t = setup();
  const type = async (r: Promise<{ body: Body }>) => ((await r).body.error as Body).type;
  assertEquals(await type(t.buy({ amountUsd: 9.99 })), "amount_out_of_range");
  assertEquals(await type(t.buy({ amountUsd: 1000.01 })), "amount_out_of_range");
  assertEquals(await type(t.buy({ amountUsd: -5 })), "amount_out_of_range");
  assertEquals(await type(t.buy({ ticker: "ZZZZ" })), "ticker_not_found");
  t.etoro.cash = 50;
  assertEquals(await type(t.buy()), "insufficient_cash");
  t.etoro.exchangeOpen = undefined;
  assertEquals(await type(t.buy()), "quote_unavailable");
});

Deno.test("daily limit", async () => {
  const t = setup();
  for (let i = 0; i < tradeConfig.dailyLimit; i++) {
    const { body } = await t.buy();
    await t.call("/orders/confirm", { orderId: body.order.id });
    await t.call("/orders/status", { orderId: body.order.id });
  }
  const { body } = await t.buy();
  assertEquals((await t.call("/orders/confirm", { orderId: body.order.id })).body.error.type, "daily_limit");
  assertEquals(t.etoro.sent.length, tradeConfig.dailyLimit);
});

// ── Venta ───────────────────────────────────────────────────────────────────

Deno.test("sell: part of one purchase, and all of it sends null units", async () => {
  const t = setup();
  const part = (await t.sell({ units: 4 })).body.order;
  assertEquals([part.side, part.units, part.quotePrice, part.cashAfterUsd], ["sell", 4, 199, 5796]);
  await t.call("/orders/confirm", { orderId: part.id });
  assertEquals(t.etoro.sent[0].url, "/api/v1/trading/execution/demo/market-close-orders/positions/11");
  assertEquals(t.etoro.sent[0].body, { InstrumentId: 1001, UnitsToDeduct: 4 });
  assertEquals((await t.call("/orders/status", { orderId: part.id })).body.order.status, "filled");

  const all = (await t.sell()).body.order;
  assertEquals([all.units, all.estimatedUnits], [null, 10]);
  await t.call("/orders/confirm", { orderId: all.id });
  assertEquals(t.etoro.sent[1].body.UnitsToDeduct, null);
});

Deno.test("sell with a lost response is resolved from the portfolio", async () => {
  const t = setup();
  t.etoro.nextSend = ["lost"];
  const o = (await t.sell({ units: 4 })).body.order;
  assertEquals((await t.call("/orders/confirm", { orderId: o.id })).body.order.status, "unknown");
  assertEquals((await t.call("/orders/status", { orderId: o.id })).body.order.status, "unknown");
  t.etoro.positions[0].units = 6;
  const s = await t.call("/orders/status", { orderId: o.id });
  assertEquals([s.body.order.status, s.body.order.filledUnits, s.body.order.filledPrice], ["filled", 4, null]);
  assertEquals(t.etoro.sent.length, 1);
});

Deno.test("cannot sell more than held, nor a CFD or copied position", async () => {
  const t = setup();
  assertEquals((await t.sell({ units: 10.5 })).body.error.type, "amount_out_of_range");
  assertEquals((await t.sell({ positionId: "14" })).body.error.type, "position_not_found");
  assertEquals((await t.sell({ positionId: "15" })).body.error.type, "position_not_found");
});

// ── Acceso ──────────────────────────────────────────────────────────────────

Deno.test("off unless configured for THIS project and the user is included", async () => {
  const t = setup();
  t.store.on = false;
  assertEquals((await t.buy()).body.error.type, "practice_disabled");
  assertEquals((await t.call("/disconnect")).status, 200);
  t.env.PRACTICE_PROJECT_REF = "otherref";
  for (const r of ["/connect/start", "/portfolio", "/orders/preview", "/orders/confirm", "/disconnect"]) {
    assertEquals((await t.call(r)).status, 503);
  }
  assertEquals((await setup().call("/portfolio", {}, "none")).status, 401);
});

async function connect(t: ReturnType<typeof setup>, user = "u3", completeAs = user) {
  const start = await t.call("/connect/start", {}, user);
  const url = new URL(start.body.authorizeUrl);
  t.etoro.nonce = url.searchParams.get("nonce")!;
  const back = await handle(
    new Request(`https://x/functions/v1/practice-trade/callback?state=${url.searchParams.get("state")}&code=good-code`),
    t.deps,
    () => t.store,
  );
  const handleToken = new URL(back.headers.get("location")!).searchParams.get("handle");
  return { url, result: await t.call("/connect/complete", { handle: handleToken }, completeAs) };
}

Deno.test("connect asks only for demo scopes and saves the connection", async () => {
  const t = setup();
  const { url, result } = await connect(t);
  assertEquals(url.searchParams.get("scope"), "openid etoro-public:demo:read etoro-public:demo:write");
  assertEquals(result.body, { status: "ok" });
  assertEquals(t.store.connections.get("u3")?.status, "connected");
});

Deno.test("connect: another account cannot complete it", async () => {
  const t = setup();
  const { result } = await connect(t, "u3", "u4");
  assertEquals(result.status, 403);
  assertFalse(t.store.tokens.has("u4"));
});

Deno.test("connect: a real-account scope is revoked and nothing is saved", async () => {
  const t = setup();
  t.etoro.grantedScope += " etoro-public:real:read";
  const { result } = await connect(t);
  assertEquals(result.body, { status: "error", reason: "unexpected_scope" });
  assertFalse(t.store.tokens.has("u3"));
  assertEquals(t.etoro.validAccess.size, 1); // el de u1; el nuevo se revocó
});

Deno.test("scopeProblem fails closed", () => {
  assertEquals(scopeProblem([]), "missing_scope");
  assertEquals(scopeProblem(["openid", "etoro-public:demo:read"]), "missing_scope");
  assertEquals(scopeProblem(["etoro-public:trade.demo:read", "etoro-public:trade.demo:write"]), null);
  for (const s of ["etoro-public:real:write", "etoro-public:trade.real:write", "etoro-public:demo:write:x", "otro"]) {
    assertEquals(scopeProblem(["etoro-public:demo:read", "etoro-public:demo:write", s]), "unexpected_scope");
  }
});

Deno.test("concurrent reads with an expired token refresh it once", async () => {
  const t = setup();
  t.store.tokens.get("u1")!.expiresAt = 0;
  const rs = await Promise.all([1, 2, 3].map(() => t.call("/portfolio")));
  assertEquals(rs.map((r) => r.status), [200, 200, 200]);
  assertEquals(t.etoro.refreshCounter, 2); // el inicial y UN refresco
});

Deno.test("a revoked refresh token asks to reconnect", async () => {
  const t = setup();
  t.store.tokens.get("u1")!.expiresAt = 0;
  t.etoro.refreshInvalid = true;
  assertEquals((await t.call("/portfolio")).body.error.type, "practice_reconnect_required");
  assertEquals(t.store.connections.get("u1")?.status, "reconnect_required");
});

// ── Formas y guardias ───────────────────────────────────────────────────────

Deno.test("parseReport never guesses", () => {
  assertEquals(parseReport(null), null);
  assertEquals(parseReport({ orderId: 1 }), null);
  assertEquals(parseReport({ status: { id: 999 } }), { kind: "pending" });
  assertEquals(parseReport({ status: { id: 11 } }), { kind: "pending" });
  assertEquals(parseReport({ status: { id: 4 } }), { kind: "rejected", reason: "broker_rejected" });
  assertEquals(parseReport({ status: { id: 3 } }), { kind: "filled", price: null, units: null, positionId: null });
});

Deno.test("parsePreview rejects malformed input", () => {
  const base = { clientRequestId: crypto.randomUUID(), origin: "screen" };
  assert(parsePreview({ ...base, side: "buy", ticker: "BRK.B", amountUsd: 10 }));
  for (const bad of [
    null,
    { ...base, side: "buy", ticker: "AAPL", amountUsd: "100" },
    { ...base, side: "buy", ticker: "A/../B", amountUsd: 10 },
    { ...base, side: "short", ticker: "AAPL", amountUsd: 10 },
    { ...base, side: "sell", positionId: "../x" },
    { ...base, clientRequestId: "x", side: "buy", ticker: "AAPL", amountUsd: 10 },
  ]) assertEquals(parsePreview(bad as Body | null), null);
});

Deno.test("GUARD: practice-trade has no real-account trading route", async () => {
  const dir = new URL("../practice-trade/", import.meta.url);
  for await (const f of Deno.readDir(dir)) {
    const code = await Deno.readTextFile(new URL(f.name, dir));
    for (const m of code.matchAll(/["'`](\/api\/[^"'`]*)/g)) {
      const path = m[1];
      if (path.startsWith("/api/v1/market-data/")) continue;
      assert(path.includes("/demo/"), `${f.name}: ${path}`);
    }
    assertFalse(/real:(read|write)/.test(code), `${f.name} names a real-account scope`);
  }
});
