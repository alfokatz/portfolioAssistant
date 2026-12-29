// Una sincronización: posiciones de los brókers conectados en SnapTrade →
// posiciones `snaptrade` de Porty.

import { lotsFor, type Trade } from "./lots.ts";
import { major, type RateOn } from "../_shared/usd.ts";
import { activityTicker, type BrokerageSummary, type Holding, mapPositions, selectBrokerages, toUsd } from "./mapping.ts";
import { type RawTaxLot, type SnaptradeClient, SnaptradeError } from "./snaptrade.ts";
import type { ClosedRow, PositionRow, SnaptradeStore } from "./store.ts";

export const syncConfig = {
  /// Si hubo una hace menos, devuelve esa (salvo al volver del portal).
  minIntervalMs: 5 * 60 * 1000,
  lockSeconds: 90,
  /// Tope de cuentas que se leen en una sincronización (una consulta cada
  /// una).
  maxAccounts: 20,
};

export type SyncErrorType =
  | "snaptrade_not_connected"
  | "snaptrade_reconnect_required"
  | "snaptrade_sync_in_progress"
  | "snaptrade_rate_limited"
  | "snaptrade_unavailable";

export type SyncResult = {
  imported: number;
  notImported: { ticker: string; broker: string; reason: string }[];
  /// Tickers sin precio de compra del bróker: precio de compra = el de hoy.
  estimatedCost: string[];
  syncedAt: string;
};

export type SyncOutcome =
  | { ok: true; result: SyncResult; throttled: boolean }
  | { ok: false; error: SyncErrorType };

export async function runSync(opts: {
  userId: string;
  store: SnaptradeStore;
  client: SnaptradeClient;
  now: () => number;
  maxBrokerages: number | null;
  force?: boolean;
  /// Pedirle a SnapTrade que sincronice ya las operaciones (al volver del
  /// portal: recién conectado, el historial puede venir vacío hasta la
  /// sincronización diaria). Lo nuevo entra en una sincronización posterior.
  requestTransactions?: boolean;
  newId?: () => string;
  /// Cambio histórico de una moneda contra el dólar ([fxHistory]). Si no se
  /// puede consultar, falla la sincronización y queda la foto anterior: peor
  /// sería guardar euros como dólares o borrar la posición.
  fx?: (currency: string) => Promise<RateOn | null>;
}): Promise<SyncOutcome> {
  const { userId, store, client, now } = opts;
  const connection = await store.getConnection(userId);
  if (!connection || connection.status === "disconnected") return { ok: false, error: "snaptrade_not_connected" };
  if (connection.status === "reconnect_required") return { ok: false, error: "snaptrade_reconnect_required" };
  if (
    !opts.force && connection.lastSyncAt && connection.lastResult &&
    now() - Date.parse(connection.lastSyncAt) < syncConfig.minIntervalMs
  ) {
    return { ok: true, result: connection.lastResult as SyncResult, throttled: true };
  }

  if (!(await store.tryLock(userId, syncConfig.lockSeconds))) return { ok: false, error: "snaptrade_sync_in_progress" };
  try {
    const user = await store.readUser(userId);
    if (!user) {
      await store.markError(userId, "snaptrade_reconnect_required", true);
      return { ok: false, error: "snaptrade_reconnect_required" };
    }
    const [auths, direct] = await Promise.all([client.authorizations(user), store.directConnections(userId)]);
    const selected = selectBrokerages(auths, opts.maxBrokerages, direct);
    // Lo que ya está conectado directo en Porty (gratis) se quita de
    // SnapTrade: no se duplica ni se paga. Si no queda nada, se borra el
    // usuario de SnapTrade, que es lo que deja de cobrarse.
    const duplicated = selected.filter((b) => b.reason === "direct_connection");
    for (const b of duplicated) await client.deleteAuthorization(user, b.id);
    const brokerages = selected.filter((b) => b.reason !== "direct_connection");
    if (duplicated.length > 0 && brokerages.length === 0) {
      await client.deleteUser(user.userId);
      await store.disconnect(userId, false);
      const syncedAt = new Date(now()).toISOString();
      return { ok: true, result: { imported: 0, notImported: [], estimatedCost: [], syncedAt }, throttled: false };
    }
    if (opts.requestTransactions) {
      for (const b of brokerages.filter((b) => b.imported && !b.disabled)) {
        // Si falla no importa: igual llega con la sincronización diaria.
        await client.syncTransactions(user, b.id).catch(() => {});
      }
    }
    const { positions, closed, result } = await snapshot(client, user, brokerages, now, opts.newId, opts.fx);
    await store.applySync(userId, positions, closed, brokerages, result);
    return { ok: true, result, throttled: false };
  } catch (e) {
    const type: SyncErrorType = !(e instanceof SnaptradeError)
      ? "snaptrade_unavailable"
      : e.type === "auth" || e.type === "not_found"
      ? "snaptrade_reconnect_required"
      : e.type === "rate_limited"
      ? "snaptrade_rate_limited"
      : "snaptrade_unavailable";
    if (!(e instanceof SnaptradeError)) console.error("snaptrade-sync failed", String(e));
    await store.markError(userId, type, type === "snaptrade_reconnect_required").catch(() => {});
    return { ok: false, error: type };
  } finally {
    await store.unlock(userId).catch(() => {});
  }
}

/// La foto de las cuentas de los brókers que se importan: cada compra que
/// sigue abierta es una fila (con su fecha y su precio, del historial de
/// operaciones) y cada venta, una cerrada. Si SnapTrade no da el historial,
/// una fila por ticker con el costo promedio del bróker, como antes.
export async function snapshot(
  client: SnaptradeClient,
  user: { userId: string; userSecret: string },
  brokerages: BrokerageSummary[],
  now: () => number,
  newId: () => string = () => crypto.randomUUID(),
  fx: (currency: string) => Promise<RateOn | null> = (c) => Promise.resolve(c === "USD" ? () => 1 : null),
): Promise<{ positions: PositionRow[]; closed: ClosedRow[]; result: SyncResult }> {
  const imported = new Map(brokerages.filter((b) => b.imported).map((b) => [b.id, b.name]));
  const nowIso = new Date(now()).toISOString();
  const rates = new Map<string, Promise<RateOn | null>>();
  const ratesOf = (currency: string) => {
    if (!rates.has(currency)) rates.set(currency, fx(currency));
    return rates.get(currency)!;
  };
  const positions: PositionRow[] = [];
  const closed: ClosedRow[] = [];
  const tickers = new Set<string>();
  const estimated = new Set<string>();
  const notImported: SyncResult["notImported"] = [];

  if (imported.size > 0) {
    const accounts = (await client.accounts(user))
      .filter((a) => imported.has(a.authorizationId))
      .slice(0, syncConfig.maxAccounts);
    for (const account of accounts) {
      const broker = imported.get(account.authorizationId) || account.institution;
      let raw;
      try {
        raw = await client.positions(user, account.id);
      } catch (e) {
        // Una cuenta que se cerró entre una consulta y otra no corta todo.
        if (e instanceof SnaptradeError && e.type === "not_found") continue;
        throw e;
      }
      const { holdings, skipped } = mapPositions(raw);
      for (const s of skipped) notImported.push({ ...s, broker });
      // El mismo ticker dos veces en una cuenta: se suman, con el costo
      // promedio ponderado.
      const held = new Map<string, Holding>();
      // La moneda en la que el bróker informa cada ticker: la usan las
      // operaciones que no la traen.
      const currencyOf = new Map(holdings.map((h) => [h.ticker, h.currency]));
      for (const native of holdings) {
        const rateOn = await ratesOf(native.currency);
        const h = rateOn && toUsd(native, rateOn, nowIso);
        if (!h) {
          notImported.push({ ticker: native.ticker, reason: "no_price", broker });
          continue;
        }
        const prev = held.get(h.ticker);
        held.set(h.ticker, prev ? merge(prev, h) : h);
      }

      const trades = await tradesOf(client, user, account.id, currencyOf, ratesOf);
      const byTicker = new Map<string, Trade[]>();
      for (const t of trades) byTicker.set(t.ticker, [...(byTicker.get(t.ticker) ?? []), t]);

      for (const [ticker, h] of held) {
        tickers.add(ticker);
        if (h.cost === null) estimated.add(ticker);
        // Las compras abiertas: primero las que da el bróker con fecha (tax
        // lots); si no, las que salen del historial de operaciones.
        const source = h.taxLots.length > 0 ? taxLotTrades(h.taxLots, ticker) : byTicker.get(ticker) ?? [];
        const { lots } = lotsFor(source, h.quantity, h.cost, h.price, nowIso);
        for (const lot of lots) {
          positions.push({
            id: newId(),
            external_id: `${account.id}:${ticker}:${lot.id}`,
            ticker,
            quantity: round(lot.units, 8),
            purchase_price: round(lot.price, 8),
            purchase_date: new Date(lot.date).toISOString(),
            purchase_date_known: !lot.estimated,
            broker_price: round(h.price, 8),
          });
        }
      }
      // Las ventas, también de lo que ya no tiene.
      for (const [ticker, list] of byTicker) {
        const h = held.get(ticker);
        const { closed: sales } = lotsFor(list, h?.quantity ?? 0, h?.cost ?? null, h?.price ?? 0, nowIso);
        for (const c of sales) {
          closed.push({
            id: newId(),
            external_id: `${account.id}:${c.id}`,
            ticker,
            quantity: round(c.units, 8),
            avg_purchase_price: round(c.avgPurchasePrice, 8),
            close_price: round(c.closePrice, 8),
            close_date: new Date(c.closeDate).toISOString(),
            realized_pnl: round(c.realizedPnl, 2),
          });
        }
      }
    }
  }

  return {
    positions,
    closed,
    result: {
      imported: tickers.size,
      notImported,
      estimatedCost: [...estimated].sort(),
      syncedAt: nowIso,
    },
  };
}

/// Las compras y ventas de la cuenta con el ticker de Porty. Si SnapTrade
/// no las da (cuenta sin historial, error), sin historial: no corta la
/// sincronización.
async function tradesOf(
  client: SnaptradeClient,
  user: { userId: string; userSecret: string },
  accountId: string,
  currencyOf: Map<string, string>,
  ratesOf: (currency: string) => Promise<RateOn | null>,
): Promise<Trade[]> {
  let raw;
  try {
    raw = await client.activities(user, accountId);
  } catch (e) {
    if (e instanceof SnaptradeError && (e.type === "not_found" || e.type === "unavailable")) {
      log({ op: "activities", outcome: e.type });
      return [];
    }
    throw e;
  }
  // En dólares, cada una con el cambio de su día. Sin cambio para ese día no
  // entra: lo que falte explicar va con el costo que informa el bróker.
  const trades: Trade[] = [];
  for (const a of raw) {
    const ticker = activityTicker(a.symbol, a.securityType);
    if (!ticker || Number.isNaN(Date.parse(a.tradeDate))) continue;
    const { currency, divisor } = major(a.currency ?? currencyOf.get(ticker) ?? "USD");
    const rate = (await ratesOf(currency))?.(a.tradeDate) ?? null;
    if (rate === null) continue;
    trades.push({
      id: a.id,
      type: a.type,
      ticker,
      units: a.units,
      price: a.price / divisor / rate,
      fee: a.fee / divisor / rate,
      date: a.tradeDate,
    });
  }
  // Cuántas operaciones da el bróker (sin ids): si da 0, las compras quedan
  // sin fecha (algunos brókers no las informan por SnapTrade).
  log({ op: "activities", raw: raw.length, trades: trades.length });
  return trades;
}

function log(fields: Record<string, unknown>) {
  console.log(JSON.stringify({ fn: "snaptrade-sync", ...fields }));
}

function merge(a: Holding, b: Holding): Holding {
  const quantity = a.quantity + b.quantity;
  const cost = a.cost !== null && b.cost !== null ? (a.cost * a.quantity + b.cost * b.quantity) / quantity : null;
  return { ticker: a.ticker, quantity, cost, price: b.price, taxLots: [...a.taxLots, ...b.taxLots], currency: a.currency };
}

/// Los tax lots como compras: ya son lo que sigue abierto, así que
/// [lotsFor] solo completa o recorta contra lo que el bróker dice que hay.
function taxLotTrades(lots: RawTaxLot[], ticker: string): Trade[] {
  return lots.map((l) => ({
    id: `lot-${l.id}`,
    type: "BUY",
    ticker,
    units: l.units,
    price: l.price,
    fee: 0,
    date: l.date,
  }));
}

function round(v: number, decimals: number): number {
  const f = 10 ** decimals;
  return Math.round(v * f) / f;
}
