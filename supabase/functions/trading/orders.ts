// La lógica de una orden: cotizar, mandar UNA vez y averiguar
// cómo terminó. Regla de fondo: ante la duda, no se reintenta.

import { type EtoroClient, type EtoroEnvironment, EtoroError, type EtoroTokens } from "../etoro-sync/etoro.ts";
import {
  assetKind,
  classifyOpen,
  currentRate,
  type InstrumentMeta,
  isUsListing,
} from "../etoro-sync/mapping.ts";
import type { EtoroOrdersApi, SendOutcome } from "./etoro_orders.ts";
import { inFlight, type NewOrder, type TradingOrder, type TradingStore } from "./store.ts";

export const tradeConfig = {
  minAmountUsd: 10,
  maxAmountUsd: 1000,
  dailyLimit: 10,
  previewTtlMs: 2 * 60 * 1000,
  /// Si el precio se movió más que esto desde que se mostró, se vuelve a
  /// pedir confirmación.
  maxPriceMove: 0.01,
  /// Una orden `submitting` más vieja que esto: la función murió en el medio.
  submittingTimeoutMs: 60 * 1000,
  /// Sin noticias después de esto, queda "sin confirmar".
  resolveTimeoutMs: 10 * 60 * 1000,
  refreshMarginMs: 60 * 1000,
  refreshLockSeconds: 20,
  refreshWaitMs: 250,
  refreshWaitTries: 24,
};

export type TradeErrorType =
  | "trading_not_connected"
  | "trading_reconnect_required"
  | "order_in_flight"
  | "order_expired"
  | "order_not_found"
  | "price_moved"
  | "instrument_not_allowed"
  | "ticker_ambiguous"
  | "ticker_not_found"
  | "position_not_found"
  | "market_closed"
  | "amount_out_of_range"
  | "insufficient_cash"
  | "daily_limit"
  | "quote_unavailable"
  | "trading_rate_limited"
  | "trading_unavailable";

export class TradeError extends Error {
  constructor(readonly type: TradeErrorType, readonly extra: Record<string, unknown> = {}) {
    super(type);
    this.name = "TradeError";
  }
}

export type TradingPosition = {
  positionId: string;
  instrumentId: number;
  ticker: string;
  name: string | null;
  units: number;
  openPrice: number;
  openedAt: string;
  currentPrice: number | null;
  sellable: boolean;
};

export type PreviewRequest =
  & { clientRequestId: string; origin: "screen" | "chat" }
  & ({ side: "buy"; ticker: string; amountUsd: number } | { side: "sell"; positionId: string; units: number | null });

export type TradeContext = {
  userId: string;
  store: TradingStore;
  client: EtoroClient;
  api: EtoroOrdersApi;
  /// La cuenta que opera este entorno: `api` y `client` son de esta.
  environment: EtoroEnvironment;
  now: () => number;
  sleep: (ms: number) => Promise<void>;
};

const round = (v: number, digits: number) => Math.round(v * 10 ** digits) / 10 ** digits;
const unitsEpsilon = 1e-6;

/// Lo que recibe la app.
export function orderJson(o: TradingOrder) {
  return {
    id: o.id,
    environment: o.environment,
    side: o.side,
    ticker: o.ticker,
    companyName: o.company_name,
    amountUsd: o.amount_usd,
    units: o.units,
    positionId: o.position_id,
    quotePrice: o.quote_price,
    quoteAt: o.quote_at,
    ...o.preview,
    status: o.status,
    rejectReason: o.reject_reason,
    expiresAt: o.expires_at,
    filledPrice: o.filled_price,
    filledUnits: o.filled_units,
  };
}

// ── Tokens ─────────────────────────────────────────────────────────────────

/// Los tokens del usuario, refrescados de a uno por vez: el refresh token
/// rota y dos refrescos simultáneos se invalidan entre sí.
export class Session {
  private constructor(private readonly ctx: TradeContext, private tokens: EtoroTokens) {}

  static async open(ctx: TradeContext): Promise<Session> {
    const c = await ctx.store.getConnection(ctx.userId);
    // Una conexión hecha cuando el entorno era el otro no vale acá.
    if (!c || c.status === "disconnected" || c.environment !== ctx.environment) throw new TradeError("trading_not_connected");
    if (c.status === "reconnect_required") throw new TradeError("trading_reconnect_required");
    const tokens = await ctx.store.readTokens(ctx.userId);
    if (!tokens) return await Session.reconnect(ctx);
    const s = new Session(ctx, tokens);
    if (tokens.expiresAt - ctx.now() < tradeConfig.refreshMarginMs) await s.refresh();
    return s;
  }

  get accessToken() {
    return this.tokens.accessToken;
  }

  async refresh(): Promise<void> {
    const { store, userId, client, sleep } = this.ctx;
    const stale = this.tokens.accessToken;
    for (let i = 0; i < tradeConfig.refreshWaitTries; i++) {
      if (await store.tryLock(userId, tradeConfig.refreshLockSeconds)) {
        try {
          // Otro pedido pudo refrescar mientras esperábamos.
          const latest = await store.readTokens(userId);
          if (latest && latest.accessToken !== stale) {
            this.tokens = latest;
            return;
          }
          const refreshToken = latest?.refreshToken;
          if (!latest || !refreshToken) return await Session.reconnect(this.ctx);
          const next = await client.refresh(refreshToken);
          if (!(await store.replaceTokens(userId, latest.accessToken, next))) {
            // Desconectó o conectó otra cuenta mientras tanto: no se revive.
            if (next.refreshToken) await client.revoke(next.refreshToken, "refresh_token");
            await client.revoke(next.accessToken, "access_token");
            throw new TradeError("trading_not_connected");
          }
          this.tokens = next;
          return;
        } catch (e) {
          if (e instanceof EtoroError && e.type === "invalid_grant") return await Session.reconnect(this.ctx);
          throw e;
        } finally {
          await store.unlock(userId).catch(() => {});
        }
      }
      await sleep(tradeConfig.refreshWaitMs);
    }
    throw new TradeError("trading_unavailable");
  }

  /// Una lectura: ante un 401, un refresco y un reintento.
  async read<T>(fn: (accessToken: string) => Promise<T>): Promise<T> {
    try {
      return await fn(this.accessToken);
    } catch (e) {
      if (!(e instanceof EtoroError) || e.type !== "unauthorized") throw e;
      await this.refresh();
      try {
        return await fn(this.accessToken);
      } catch (again) {
        if (again instanceof EtoroError && again.type === "unauthorized") return await Session.reconnect(this.ctx);
        throw again;
      }
    }
  }

  static async reconnect(ctx: TradeContext): Promise<never> {
    await ctx.store.markReconnectRequired(ctx.userId);
    throw new TradeError("trading_reconnect_required");
  }
}

// ── Cartera de eToro ────────────────────────────────────────────────────

async function metadata(ctx: TradeContext, session: Session, ids: number[]): Promise<Map<number, InstrumentMeta>> {
  const out = new Map<number, InstrumentMeta>();
  if (ids.length === 0) return out;
  // En serie: el token se refresca de a uno.
  const raw = await session.read((t) => ctx.client.instruments(t, ids));
  const types = await session.read((t) => ctx.client.instrumentTypes(t));
  const exchanges = await session.read((t) => ctx.client.exchanges(t));
  for (const r of raw) {
    const id = Number(r.instrumentID ?? r.instrumentId);
    if (!Number.isFinite(id) || typeof r.symbolFull !== "string") continue;
    out.set(id, {
      instrumentId: id,
      symbolFull: r.symbolFull,
      displayName: typeof r.instrumentDisplayName === "string" ? r.instrumentDisplayName : null,
      instrumentType: types.get(Number(r.instrumentTypeID)) ?? null,
      exchange: exchanges.get(Number(r.exchangeID)) ?? null,
    });
  }
  return out;
}

export async function portfolio(ctx: TradeContext, session: Session) {
  const { positions, creditUsd } = await session.read((t) => ctx.client.portfolio(t));
  const idOf = (p: Record<string, unknown>) => Number(p.instrumentID ?? p.instrumentId);
  const ids = [...new Set(positions.map(idOf).filter(Number.isFinite))];
  const meta = await metadata(ctx, session, ids);
  const rows: TradingPosition[] = positions.flatMap((p) => {
    const m = meta.get(idOf(p));
    const decision = classifyOpen(p, m);
    // Solo lo que Porty sabe vender: acciones y ETFs de EE. UU. reales.
    if (decision.kind !== "import" || !m) return [];
    return [{
      positionId: decision.row.externalId,
      instrumentId: m.instrumentId,
      ticker: decision.row.ticker,
      name: m.displayName ?? null,
      units: decision.row.quantity,
      openPrice: decision.row.purchasePrice,
      openedAt: decision.row.purchaseDate,
      currentPrice: currentRate(p),
      sellable: true,
    }];
  });
  return { cashUsd: creditUsd === null ? null : round(creditUsd, 2), positions: rows };
}

// ── Preview ────────────────────────────────────────────────────────────────

/// Cotiza y valida. Lo usan el preview y, otra vez, el confirm.
async function quote(ctx: TradeContext, session: Session, req: PreviewRequest): Promise<NewOrder> {
  const { cashUsd, positions } = await portfolio(ctx, session);

  let ticker: string;
  let held: TradingPosition | null = null;
  if (req.side === "buy") {
    ticker = req.ticker.trim().toUpperCase().replace("-", ".");
  } else {
    held = positions.find((p) => p.positionId === req.positionId) ?? null;
    if (!held) throw new TradeError("position_not_found");
    ticker = held.ticker;
  }

  const matches = await session.read((t) => ctx.api.search(t, ticker));
  const meta = await metadata(ctx, session, matches.map((m) => m.instrumentId));
  const isAllowed = (id: number) => {
    const m = meta.get(id);
    return m !== undefined && assetKind(m) === "stock_or_etf" && isUsListing(m);
  };
  const allowed = matches.filter((m) =>
    isAllowed(m.instrumentId) && (held === null || m.instrumentId === held.instrumentId)
  );
  if (matches.length === 0) throw new TradeError("ticker_not_found");
  if (allowed.length === 0) throw new TradeError("instrument_not_allowed");
  if (allowed.length > 1) throw new TradeError("ticker_ambiguous");
  const instrument = allowed[0];
  if (instrument.exchangeOpen === null) throw new TradeError("quote_unavailable");
  if (!instrument.exchangeOpen) throw new TradeError("market_closed");
  // `tradable` incluye si se puede comprar: a una venta no la frena.
  if (req.side === "buy" && !instrument.tradable) throw new TradeError("instrument_not_allowed");

  const { ask, bid } = await session.read((t) => ctx.api.rate(t, instrument.instrumentId));
  const price = req.side === "buy" ? ask : bid;

  const valueOf = (p: TradingPosition) => p.units * (p.currentPrice ?? p.openPrice);
  const total = positions.reduce((sum, p) => sum + valueOf(p), 0);
  const inTicker = positions.filter((p) => p.ticker === ticker).reduce((sum, p) => sum + valueOf(p), 0);

  let amountUsd: number | null = null;
  let units: number | null = null;
  let delta: number;
  let estimatedUnits: number;
  if (req.side === "buy") {
    amountUsd = round(req.amountUsd, 2);
    if (!(amountUsd >= tradeConfig.minAmountUsd && amountUsd <= tradeConfig.maxAmountUsd)) {
      throw new TradeError("amount_out_of_range", { min: tradeConfig.minAmountUsd, max: tradeConfig.maxAmountUsd });
    }
    if (cashUsd !== null && cashUsd < amountUsd) throw new TradeError("insufficient_cash");
    delta = amountUsd;
    estimatedUnits = amountUsd / price;
  } else {
    if (req.units !== null) {
      if (!(req.units > 0) || req.units > held!.units + unitsEpsilon) {
        throw new TradeError("amount_out_of_range", { max: held!.units });
      }
      // Toda la compra: se pide cerrar entera, sin restos por redondeo.
      units = req.units >= held!.units - unitsEpsilon ? null : req.units;
    }
    estimatedUnits = units ?? held!.units;
    delta = -estimatedUnits * price;
  }

  const estimatedCostUsd = req.side === "buy"
    ? await ctx.api.buyCost(session.accessToken, { instrumentId: instrument.instrumentId, amountUsd: amountUsd! })
    : null;
  const totalAfter = Math.max(total + delta, 0);
  return {
    user_id: ctx.userId,
    environment: ctx.environment,
    client_request_id: req.clientRequestId,
    origin: req.origin,
    side: req.side,
    ticker,
    company_name: meta.get(instrument.instrumentId)?.displayName ?? instrument.name,
    instrument_id: instrument.instrumentId,
    amount_usd: amountUsd,
    position_id: held?.positionId ?? null,
    units,
    units_before: held?.units ?? null,
    quote_price: price,
    quote_at: new Date(ctx.now()).toISOString(),
    preview: {
      estimatedUnits: round(estimatedUnits, 6),
      // null = eToro no lo informó (en ventas no tiene cómo consultarse).
      estimatedCostUsd,
      cashAfterUsd: cashUsd === null ? null : round(cashUsd - delta, 2),
      weightAfterPct: totalAfter > 0 ? round(Math.max(inTicker + delta, 0) / totalAfter * 100, 1) : 0,
    },
    expires_at: new Date(ctx.now() + tradeConfig.previewTtlMs).toISOString(),
  };
}

export async function preview(ctx: TradeContext, req: PreviewRequest): Promise<TradingOrder> {
  const existing = await ctx.store.orderByRequest(ctx.userId, req.clientRequestId);
  if (existing) return existing;
  const session = await Session.open(ctx);
  await assertNoneInFlight(ctx, session);
  return await ctx.store.insertOrder(await quote(ctx, session, req));
}

/// Si hay una orden en curso, primero intenta saber cómo terminó.
async function assertNoneInFlight(ctx: TradeContext, session: Session): Promise<void> {
  const pending = await ctx.store.inFlightOrder(ctx.userId);
  if (!pending) return;
  const resolved = await resolve(ctx, session, pending);
  if (inFlight.includes(resolved.status)) throw new TradeError("order_in_flight", { order: orderJson(resolved) });
}

// ── Confirm ────────────────────────────────────────────────────────────────

export async function confirm(ctx: TradeContext, orderId: string): Promise<TradingOrder> {
  const { store, userId } = ctx;
  const order = await mustGet(ctx, orderId);
  // Ya mandada (doble toque): se devuelve como está, no se manda otra.
  if (order.status === "expired") throw new TradeError("order_expired");
  if (order.status !== "previewed") return order;
  // Un precio de demo nunca se confirma con plata real, ni al revés.
  if (order.environment !== ctx.environment || Date.parse(order.expires_at) <= ctx.now()) {
    await store.transition(userId, orderId, "expired");
    throw new TradeError("order_expired");
  }

  const session = await Session.open(ctx);
  await assertNoneInFlight(ctx, session);

  // Todo se valida otra vez, con el precio de ahora.
  const fresh = await quote(ctx, session, {
    clientRequestId: crypto.randomUUID(),
    origin: order.origin,
    ...(order.side === "buy"
      ? { side: "buy", ticker: order.ticker, amountUsd: Number(order.amount_usd) }
      : { side: "sell", positionId: order.position_id!, units: order.units === null ? null : Number(order.units) }),
  });
  const shown = Number(order.quote_price);
  const changed = Math.abs(fresh.quote_price - shown) / shown > tradeConfig.maxPriceMove ||
    fresh.instrument_id !== Number(order.instrument_id) ||
    // Vendió parte por otro lado: "toda la compra" ya no es lo que vio.
    (order.side === "sell" && Math.abs(Number(fresh.units_before) - Number(order.units_before)) > unitsEpsilon);
  if (changed) {
    // Si otro pedido ya la tomó, no se ofrece un borrador nuevo: serían dos
    // órdenes para un solo pedido del usuario.
    if (!await store.transition(userId, orderId, "expired")) return await alreadyTaken(ctx, orderId);
    const next = await store.insertOrder(fresh);
    throw new TradeError("price_moved", { order: orderJson(next) });
  }

  switch (await store.claim(userId, orderId, tradeConfig.dailyLimit)) {
    case "claimed":
      break;
    case "in_flight":
      throw new TradeError("order_in_flight");
    case "daily_limit":
      throw new TradeError("daily_limit", { limit: tradeConfig.dailyLimit });
    case "not_claimable":
      return await alreadyTaken(ctx, orderId);
  }

  // Desde acá la orden puede existir en eToro: nada de lo que sigue lanza
  // sin dejar escrito en qué quedó.
  const send = (): Promise<SendOutcome> =>
    order.side === "buy"
      ? ctx.api.openOrder(session.accessToken, order.id, {
        instrumentId: Number(order.instrument_id),
        amountUsd: Number(order.amount_usd),
      })
      : ctx.api.closeOrder(session.accessToken, order.id, {
        positionId: order.position_id!,
        instrumentId: Number(order.instrument_id),
        units: order.units === null ? null : Number(order.units),
      });

  let sent = await send();
  if (sent.kind === "unauthorized") {
    // Un 401 no llegó a entrar: con un token nuevo se manda una vez más. Si
    // el refresco falla, la orden queda rechazada, no en duda.
    const refreshed = await session.refresh().then(() => true, () => false);
    if (refreshed) sent = await send();
  }
  switch (sent.kind) {
    case "accepted":
      await store.transition(userId, orderId, "accepted", { etoro_order_id: sent.orderId });
      break;
    case "rejected":
      await store.transition(userId, orderId, "rejected", { reject_reason: sent.reason });
      break;
    case "unauthorized":
      // Si hay que reconectar, lo marca el próximo refresco (`Session`).
      await store.transition(userId, orderId, "rejected", { reject_reason: "not_authorized" });
      break;
    case "unknown":
      await store.transition(userId, orderId, "unknown");
      break;
  }
  return await mustGet(ctx, orderId);
}

/// La orden dejó de ser un borrador mientras se confirmaba.
async function alreadyTaken(ctx: TradeContext, orderId: string): Promise<TradingOrder> {
  const now = await mustGet(ctx, orderId);
  if (now.status === "previewed" || now.status === "expired") throw new TradeError("order_expired");
  return now;
}

// ── Estado ─────────────────────────────────────────────────────────────────

const lostConnection = ["trading_not_connected", "trading_reconnect_required"];

export async function status(ctx: TradeContext, orderId: string): Promise<TradingOrder> {
  const order = await mustGet(ctx, orderId);
  if (order.status === "previewed" && Date.parse(order.expires_at) <= ctx.now()) {
    await ctx.store.transition(ctx.userId, orderId, "expired");
    return await mustGet(ctx, orderId);
  }
  if (!inFlight.includes(order.status) && order.status !== "unresolved") return order;
  let session: Session;
  try {
    session = await Session.open(ctx);
  } catch (e) {
    // Sin conexión con la cuenta no hay a quién preguntarle: la orden
    // queda como está y, pasado el plazo, sin confirmar.
    if (!(e instanceof TradeError) || !lostConnection.includes(e.type)) throw e;
    const age = ctx.now() - Date.parse(order.submitted_at ?? order.created_at);
    if (age > tradeConfig.resolveTimeoutMs) {
      if (order.status === "submitting") await ctx.store.transition(ctx.userId, orderId, "unknown");
      await ctx.store.transition(ctx.userId, orderId, "unresolved");
    }
    return await mustGet(ctx, orderId);
  }
  return await resolve(ctx, session, order);
}

export async function cancel(ctx: TradeContext, orderId: string): Promise<TradingOrder> {
  await mustGet(ctx, orderId);
  // Solo un borrador: si ya se mandó, la transición no existe y se devuelve
  // como está.
  await ctx.store.transition(ctx.userId, orderId, "cancelled");
  return await mustGet(ctx, orderId);
}

/// Averigua cómo terminó una orden mandada. Nunca la vuelve a mandar.
async function resolve(ctx: TradeContext, session: Session, order: TradingOrder): Promise<TradingOrder> {
  const { store, userId } = ctx;
  // La otra cuenta no sabe nada de esta orden.
  if (order.environment !== ctx.environment) return order;
  const age = ctx.now() - Date.parse(order.submitted_at ?? order.created_at);
  if (order.status === "submitting") {
    // Otro pedido la está mandando ahora mismo.
    if (age < tradeConfig.submittingTimeoutMs) return order;
    await store.transition(userId, order.id, "unknown");
  }

  let report = null;
  try {
    if (order.side === "buy") {
      report = await session.read((t) => ctx.api.lookupOpen(t, order.id));
    } else {
      if (order.etoro_order_id) {
        report = await session.read((t) => ctx.api.lookupClose(t, order.etoro_order_id!));
      }
      // Si se desconectó en el medio (`unresolved`), la cuenta de ahora puede
      // ser otra: que la compra no esté no prueba que se haya vendido.
      if (order.status !== "unresolved") report ??= await closedInPortfolio(ctx, session, order);
    }
  } catch (e) {
    // eToro caído: sigue sin saberse. Que haya que reconectar sí se avisa.
    if (!(e instanceof EtoroError)) throw e;
  }

  if (report?.kind === "filled") {
    await store.transition(userId, order.id, "filled", {
      filled_price: report.price,
      filled_units: report.units,
      etoro_position_id: report.positionId,
    });
  } else if (report?.kind === "rejected") {
    await store.transition(userId, order.id, "rejected", { reject_reason: report.reason });
  } else if (age > tradeConfig.resolveTimeoutMs) {
    await store.transition(userId, order.id, "unresolved");
  }
  return await mustGet(ctx, order.id);
}

/// Una venta sin número de orden: se ejecutó si la posición ya no está o
/// tiene las unidades de menos que se pidieron.
async function closedInPortfolio(ctx: TradeContext, session: Session, order: TradingOrder) {
  const { positions } = await session.read((t) => ctx.client.portfolio(t));
  const row = positions.find((p) => String(p.positionID ?? p.positionId) === order.position_id);
  const before = Number(order.units_before);
  const asked = order.units === null ? before : Number(order.units);
  const left = row ? Number(row.units) : 0;
  if (!Number.isFinite(left) || before - left < asked - unitsEpsilon) return null;
  return { kind: "filled" as const, price: null, units: round(before - left, 6), positionId: null };
}

async function mustGet(ctx: TradeContext, orderId: string): Promise<TradingOrder> {
  const order = await ctx.store.getOrder(ctx.userId, orderId);
  if (!order) throw new TradeError("order_not_found");
  return order;
}

