// Órdenes en la cuenta de eToro del usuario: la REAL, o la demo en los
// entornos de prueba. Es el único archivo que conoce rutas y campos de
// órdenes.
//
// Las rutas reales salen de la referencia pública de eToro (2026-12-30) y
// todavía no se llamaron nunca. Todo lo que dependa de la forma exacta de una
// respuesta vive acá y falla cerrado: lo que no se entiende es `unknown` o un
// error, nunca "ejecutada".

import { etoroConfig, type EtoroEnvironment, EtoroError } from "../etoro-sync/etoro.ts";

type Paths = {
  open: string;
  close: (positionId: string) => string;
  lookupOpen: string;
  lookupClose: (orderId: string) => string;
  costs: string;
};

const id = encodeURIComponent;

export const orderPaths: Record<EtoroEnvironment, Paths> = {
  real: {
    open: "/api/v2/trading/execution/orders",
    close: (p) => `/api/v1/trading/execution/market-close-orders/positions/${id(p)}`,
    lookupOpen: "/api/v2/trading/info/orders:lookup",
    lookupClose: (o) => `/api/v1/trading/info/real/close-orders/${id(o)}`,
    costs: "/api/v2/trading/info/costs",
  },
  demo: {
    open: "/api/v2/trading/execution/demo/orders",
    close: (p) => `/api/v1/trading/execution/demo/market-close-orders/positions/${id(p)}`,
    lookupOpen: "/api/v2/trading/info/demo/orders:lookup",
    lookupClose: (o) => `/api/v1/trading/info/demo/close-orders/${id(o)}`,
    // Sin confirmar: si no existe, el costo queda "no informado".
    costs: "/api/v2/trading/info/demo/costs",
  },
};

export const marketPaths = {
  search: "/api/v1/market-data/search",
  rates: "/api/v1/market-data/instruments/rates",
} as const;

/// Permisos que se piden. El catálogo de eToro nombra dos familias
/// (`trade.real:*` y `real:*`); si la app registrada usa la otra, se cambia
/// con el secreto `TRADING_ETORO_SCOPES`.
export function tradingScopes(environment: EtoroEnvironment, override?: string | null): string[] {
  const custom = override?.trim().split(/\s+/).filter(Boolean) ?? [];
  if (custom.length > 0) return custom;
  return ["openid", `etoro-public:trade.${environment}:read`, `etoro-public:trade.${environment}:write`];
}

/// Qué falla en los permisos que concedió eToro, o null si están bien. Los de
/// la OTRA cuenta se rechazan: en demo no se acepta poder operar la real.
export function scopeProblem(
  granted: string[],
  environment: EtoroEnvironment,
): "unexpected_scope" | "missing_scope" | null {
  const allowed = new RegExp(`^(openid|offline_access|etoro-public:(trade\\.)?${environment}:(read|write))$`);
  if (granted.some((s) => !allowed.test(s))) return "unexpected_scope";
  const has = (action: string) =>
    granted.some((s) => new RegExp(`^etoro-public:(trade\\.)?${environment}:${action}$`).test(s));
  return has("read") && has("write") ? null : "missing_scope";
}

export type FoundInstrument = {
  instrumentId: number;
  symbol: string;
  name: string | null;
  /// null: eToro no lo dijo (no se opera sin saberlo).
  exchangeOpen: boolean | null;
  tradable: boolean;
};

export type SendOutcome =
  | { kind: "accepted"; orderId: string | null }
  /// eToro dijo que no: la orden NO existe.
  | { kind: "rejected"; reason: "rate_limited" | "forbidden" | "broker_rejected" }
  /// 401: tampoco entró. Se puede reintentar UNA vez con un token nuevo.
  | { kind: "unauthorized" }
  /// Puede haber entrado. No se reintenta nunca.
  | { kind: "unknown" };

export type OrderReport =
  | { kind: "pending" }
  | { kind: "filled"; price: number | null; units: number | null; positionId: string | null }
  | { kind: "rejected"; reason: "broker_rejected" | "cancelled_by_broker" };

type Json = Record<string, unknown>;

const obj = (v: unknown): Json | null => v && typeof v === "object" && !Array.isArray(v) ? v as Json : null;
const list = (v: unknown): Json[] => Array.isArray(v) ? v.map(obj).filter((x) => x !== null) : [];

function pick(row: Json | null, ...keys: string[]): unknown {
  for (const k of keys) if (row && row[k] !== undefined && row[k] !== null) return row[k];
  return undefined;
}

function positive(v: unknown): number | null {
  return typeof v === "number" && Number.isFinite(v) && v > 0 ? v : null;
}

function idOf(v: unknown): string | null {
  return (typeof v === "string" && v !== "") || typeof v === "number" ? String(v) : null;
}

/// Compra a mercado, sin apalancar y como activo real (nunca CFD): si el
/// instrumento no lo permite, eToro la rechaza.
const buyBody = (o: { instrumentId: number; amountUsd: number }) => ({
  action: "open",
  transaction: "buy",
  instrumentId: o.instrumentId,
  settlementType: "real",
  orderType: "mkt",
  leverage: 1,
  amount: o.amountUsd,
  orderCurrency: "usd",
});

/// `status.id` de una orden, según la referencia de eToro.
const filledIds = new Set([3, 5, 9, 10]); // total, parcial, y parcial con el resto cancelado o rechazado
const rejectedIds = new Set([4]);
const cancelledIds = new Set([7]);

/// Lee el estado de una orden. null si no se entiende.
export function parseReport(data: unknown): OrderReport | null {
  const root = obj(data);
  const body = root && (obj(root.order) ?? root);
  const id = pick(obj(body?.status), "id") ?? pick(body, "statusID", "statusId");
  if (!body || typeof id !== "number") return null;
  if (rejectedIds.has(id)) return { kind: "rejected", reason: "broker_rejected" };
  if (cancelledIds.has(id)) return { kind: "rejected", reason: "cancelled_by_broker" };
  if (!filledIds.has(id)) return { kind: "pending" };

  // Compra: positionExecutions[].openingData {units, avgPrice}.
  // Venta: positions[] {units, rate}.
  const rows = [...list(body.positionExecutions), ...list(body.positions)];
  let units = 0;
  let cost = 0;
  let complete = rows.length > 0;
  for (const r of rows) {
    const d = obj(r.openingData) ?? r;
    const u = positive(pick(d, "units"));
    const p = positive(pick(d, "avgPrice", "rate"));
    if (u === null || p === null) complete = false;
    else {
      units += u;
      cost += u * p;
    }
  }
  return {
    kind: "filled",
    price: complete ? cost / units : null,
    units: complete ? units : null,
    positionId: rows.length === 1 ? idOf(pick(rows[0], "positionId", "positionID")) : null,
  };
}

/// Costos de una sola vez, en dólares. Los de mantener la posición
/// (`overnightFee`, `overWeekendFee`) no corren para acciones sin apalancar.
/// null si hay algo que no se entiende: un costo a medias engaña.
export function parseCosts(data: unknown): number | null {
  const costs = obj(data)?.costs;
  if (!Array.isArray(costs) || costs.length === 0) return null;
  const once = ["markup", "marketSpread", "transactionFee", "sdrt"];
  const holding = ["overnightFee", "overWeekendFee"];
  let total = 0;
  for (const c of costs.map(obj)) {
    const type = c?.costType;
    if (typeof type !== "string") return null;
    if (holding.includes(type)) continue;
    const value = c?.value;
    if (!once.includes(type) || typeof value !== "number" || !Number.isFinite(value) || value < 0) return null;
    if (typeof c?.currency !== "string" || c.currency.toUpperCase() !== "USD") return null;
    total += value;
  }
  return Math.round(total * 100) / 100;
}

export class EtoroOrdersApi {
  private readonly paths: Paths;

  constructor(private readonly fetchFn: typeof fetch, readonly environment: EtoroEnvironment) {
    this.paths = orderPaths[environment];
  }

  /// Cuánto cobraría eToro por esa compra; null si no lo dice.
  async buyCost(accessToken: string, o: { instrumentId: number; amountUsd: number }): Promise<number | null> {
    try {
      // Es una consulta: no crea ninguna orden.
      return parseCosts(await this.request(accessToken, "POST", this.paths.costs, buyBody(o)));
    } catch (e) {
      if (e instanceof EtoroError) return null;
      throw e;
    }
  }

  /// Los instrumentos cuyo símbolo es exactamente [ticker] (o `TICKER.US`).
  async search(accessToken: string, ticker: string): Promise<FoundInstrument[]> {
    const data = obj(await this.get(accessToken, marketPaths.search, { internalSymbolFull: ticker }));
    if (!data || !Array.isArray(data.items)) throw new EtoroError("bad_response", "search without items");
    return list(data.items).flatMap((i) => {
      const id = pick(i, "instrumentId", "instrumentID");
      const symbol = pick(i, "internalSymbolFull", "symbolFull");
      if (typeof id !== "number" || typeof symbol !== "string") return [];
      const s = symbol.toUpperCase();
      if (s !== ticker && s !== `${ticker}.US`) return [];
      const open = i.isExchangeOpen;
      const name = pick(i, "displayname", "displayName", "internalInstrumentDisplayName");
      return [{
        instrumentId: id,
        symbol: s,
        name: typeof name === "string" ? name : null,
        exchangeOpen: typeof open === "boolean" ? open : null,
        tradable: i.isCurrentlyTradable !== false && i.isBuyEnabled !== false,
      }];
    });
  }

  /// Precio al que se compra (`ask`) y se vende (`bid`).
  async rate(accessToken: string, instrumentId: number): Promise<{ ask: number; bid: number }> {
    const data = obj(await this.get(accessToken, marketPaths.rates, { instrumentIds: String(instrumentId) }));
    const row = list(data?.rates).find((r) => Number(pick(r, "instrumentID", "instrumentId")) === instrumentId);
    const ask = positive(row?.ask);
    const bid = positive(row?.bid);
    if (ask === null || bid === null) throw new EtoroError("bad_response", "rates without ask/bid");
    return { ask, bid };
  }

  openOrder(accessToken: string, requestId: string, o: { instrumentId: number; amountUsd: number }) {
    return this.send(accessToken, this.paths.open, requestId, buyBody(o));
  }

  /// [units] null = toda la posición.
  closeOrder(
    accessToken: string,
    requestId: string,
    o: { positionId: string; instrumentId: number; units: number | null },
  ) {
    return this.send(accessToken, this.paths.close(o.positionId), requestId, {
      InstrumentId: o.instrumentId,
      UnitsToDeduct: o.units,
    });
  }

  /// La compra mandada con ese `x-request-id` (sirve aunque se haya perdido
  /// la respuesta). null: eToro no la conoce o no se entiende.
  lookupOpen(accessToken: string, requestId: string) {
    return this.lookup(accessToken, this.paths.lookupOpen, { referenceId: requestId });
  }

  lookupClose(accessToken: string, orderId: string) {
    return this.lookup(accessToken, this.paths.lookupClose(orderId), {});
  }

  private async lookup(accessToken: string, path: string, query: Record<string, string>): Promise<OrderReport | null> {
    try {
      return parseReport(await this.get(accessToken, path, query));
    } catch (e) {
      if (e instanceof EtoroError && e.type === "bad_response") return null;
      throw e;
    }
  }

  /// Manda una orden UNA vez y clasifica la respuesta. No lanza.
  private async send(accessToken: string, path: string, requestId: string, body: Json): Promise<SendOutcome> {
    let r: Response;
    try {
      r = await this.fetchFn(`${etoroConfig.apiBase}${path}`, {
        method: "POST",
        headers: { ...this.headers(accessToken, requestId), "Content-Type": "application/json" },
        body: JSON.stringify(body),
        // Un redirect reenviaría la orden.
        redirect: "manual",
        signal: AbortSignal.timeout(etoroConfig.requestTimeoutMs),
      });
    } catch {
      return { kind: "unknown" };
    }
    if (r.ok) {
      try {
        const data = obj(await r.json());
        const close = obj(data?.orderForClose);
        const id = idOf(pick(data, "orderId", "orderID") ?? pick(close, "orderId", "orderID"));
        return id ? { kind: "accepted", orderId: id } : { kind: "unknown" };
      } catch {
        return { kind: "unknown" };
      }
    }
    await r.body?.cancel();
    switch (r.status) {
      case 401:
        return { kind: "unauthorized" };
      case 403:
        return { kind: "rejected", reason: "forbidden" };
      case 429:
        return { kind: "rejected", reason: "rate_limited" };
      case 400:
      case 404:
      case 422:
        return { kind: "rejected", reason: "broker_rejected" };
      default:
        // 5xx, 408, 409, redirects: no sabemos si entró.
        return { kind: "unknown" };
    }
  }

  private get(accessToken: string, path: string, query: Record<string, string>): Promise<unknown> {
    const qs = new URLSearchParams(query).toString();
    return this.request(accessToken, "GET", `${path}${qs ? `?${qs}` : ""}`);
  }

  /// Una consulta. Las órdenes van por `send`.
  private async request(accessToken: string, method: "GET" | "POST", path: string, body?: Json): Promise<unknown> {
    let r: Response;
    try {
      r = await this.fetchFn(`${etoroConfig.apiBase}${path}`, {
        method,
        headers: {
          ...this.headers(accessToken, crypto.randomUUID()),
          ...(body ? { "Content-Type": "application/json" } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
        signal: AbortSignal.timeout(etoroConfig.requestTimeoutMs),
      });
    } catch {
      throw new EtoroError("unavailable", `${method} failed`);
    }
    if (r.ok) {
      try {
        return await r.json();
      } catch {
        throw new EtoroError("bad_response", "non-JSON", r.status);
      }
    }
    await r.body?.cancel();
    if (r.status === 401) throw new EtoroError("unauthorized", "401", 401);
    if (r.status === 403) throw new EtoroError("forbidden", "403", 403);
    if (r.status === 429) throw new EtoroError("rate_limited", "429", 429);
    if (r.status >= 500) throw new EtoroError("unavailable", String(r.status), r.status);
    throw new EtoroError("bad_response", String(r.status), r.status);
  }

  private headers(accessToken: string, requestId: string): Record<string, string> {
    return { Authorization: `Bearer ${accessToken}`, "x-request-id": requestId, Accept: "application/json" };
  }
}
