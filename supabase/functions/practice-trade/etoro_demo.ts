// Órdenes en la cuenta DEMO de eToro (dinero virtual). Este archivo NO conoce
// ninguna ruta de operación de cuentas reales, y un test lo vigila
// (practice_trade_test.ts).
//
// SIN CONFIRMAR CONTRA LA API: los campos salen de la referencia pública de
// eToro leída por el buscador (spec 2026-12-30, tarea 0). Todo lo que dependa
// de la forma exacta de una respuesta vive acá y falla cerrado: lo que no se
// entiende es `unknown` o un error, nunca "ejecutada".

import { EtoroError, etoroConfig } from "../etoro-sync/etoro.ts";

export const demoPaths = {
  open: "/api/v2/trading/execution/demo/orders",
  close: (positionId: string) =>
    `/api/v1/trading/execution/demo/market-close-orders/positions/${encodeURIComponent(positionId)}`,
  lookupOpen: "/api/v2/trading/info/demo/orders:lookup",
  lookupClose: (orderId: string) => `/api/v1/trading/info/demo/close-orders/${encodeURIComponent(orderId)}`,
  search: "/api/v1/market-data/search",
  rates: "/api/v1/market-data/instruments/rates",
} as const;

export const practiceScopes = ["openid", "etoro-public:demo:read", "etoro-public:demo:write"];

/// Qué falla en los permisos que concedió eToro, o null si están bien. Todo
/// lo que no sea de la cuenta demo se rechaza, aunque sea de lectura.
export function scopeProblem(granted: string[]): "unexpected_scope" | "missing_scope" | null {
  const allowed = /^(openid|offline_access|etoro-public:(trade\.)?demo:(read|write))$/;
  if (granted.some((s) => !allowed.test(s))) return "unexpected_scope";
  const has = (action: string) => granted.some((s) => new RegExp(`^etoro-public:(trade\\.)?demo:${action}$`).test(s));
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

export class EtoroDemoApi {
  constructor(private readonly fetchFn: typeof fetch) {}

  /// Los instrumentos cuyo símbolo es exactamente [ticker] (o `TICKER.US`).
  async search(accessToken: string, ticker: string): Promise<FoundInstrument[]> {
    const data = obj(await this.get(accessToken, demoPaths.search, { internalSymbolFull: ticker }));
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
    const data = obj(await this.get(accessToken, demoPaths.rates, { instrumentIds: String(instrumentId) }));
    const row = list(data?.rates).find((r) => Number(pick(r, "instrumentID", "instrumentId")) === instrumentId);
    const ask = positive(row?.ask);
    const bid = positive(row?.bid);
    if (ask === null || bid === null) throw new EtoroError("bad_response", "rates without ask/bid");
    return { ask, bid };
  }

  /// Compra a mercado, sin apalancar y como activo real (nunca CFD): si el
  /// instrumento no lo permite, eToro la rechaza.
  openOrder(accessToken: string, requestId: string, o: { instrumentId: number; amountUsd: number }) {
    return this.send(accessToken, demoPaths.open, requestId, {
      action: "open",
      transaction: "buy",
      instrumentId: o.instrumentId,
      settlementType: "real",
      orderType: "mkt",
      leverage: 1,
      amount: o.amountUsd,
      orderCurrency: "usd",
    });
  }

  /// [units] null = toda la posición.
  closeOrder(
    accessToken: string,
    requestId: string,
    o: { positionId: string; instrumentId: number; units: number | null },
  ) {
    return this.send(accessToken, demoPaths.close(o.positionId), requestId, {
      InstrumentId: o.instrumentId,
      UnitsToDeduct: o.units,
    });
  }

  /// La compra mandada con ese `x-request-id` (sirve aunque se haya perdido
  /// la respuesta). null: eToro no la conoce o no se entiende.
  lookupOpen(accessToken: string, requestId: string) {
    return this.lookup(accessToken, demoPaths.lookupOpen, { referenceId: requestId });
  }

  lookupClose(accessToken: string, orderId: string) {
    return this.lookup(accessToken, demoPaths.lookupClose(orderId), {});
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

  private async get(accessToken: string, path: string, query: Record<string, string>): Promise<unknown> {
    const qs = new URLSearchParams(query).toString();
    let r: Response;
    try {
      r = await this.fetchFn(`${etoroConfig.apiBase}${path}${qs ? `?${qs}` : ""}`, {
        method: "GET",
        headers: this.headers(accessToken, crypto.randomUUID()),
        signal: AbortSignal.timeout(etoroConfig.requestTimeoutMs),
      });
    } catch {
      throw new EtoroError("unavailable", "GET failed");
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
