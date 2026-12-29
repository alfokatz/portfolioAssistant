// Todo en dólares, también en el servidor: mismo criterio que la app
// (`lib/domain/utils/usd_conversion.dart`). Un precio en pesos sumado como si
// fueran dólares infla la cartera miles de veces.

import type { Deps } from "./common.ts";
import { fetchQuotes, type Quote } from "../market-watch/quotes.ts";
import { yahooSessionConfig } from "./yahoo_session.ts";

/// El mismo papel en Buenos Aires en pesos y en dólares: el cociente es el
/// dólar MEP. Se usa la mediana. Son la fuente del tipo de cambio, no una
/// lista de activos.
export const mepPairs: [string, string][] = [["SPY.BA", "SPYD.BA"], ["YPFD.BA", "YPFDD.BA"], ["GGAL.BA", "GGALD.BA"]];

/// Yahoo informa algunas monedas en centavos (`GBp`).
export function major(currency: string): { currency: string; divisor: number } {
  switch (currency.trim()) {
    case "GBp":
    case "GBX":
      return { currency: "GBP", divisor: 100 };
    case "ZAc":
      return { currency: "ZAR", divisor: 100 };
    case "ILA":
      return { currency: "ILS", divisor: 100 };
    default:
      return { currency: currency.trim().toUpperCase(), divisor: 1 };
  }
}

/// Índices y tipos de cambio: son puntos, no plata.
const isNotMoney = (symbol: string) => symbol.startsWith("^") || symbol.includes("=");

/// Una clase de acción de EE. UU. (`BRK.B`), no el sufijo de otra bolsa
/// (`BP.L`). Igual que `PortfolioCalculator.toYahooFinanceSymbol`.
const isShareClass = (symbol: string) => /^[A-Z]{1,5}\.[A-EG-KM-SUW-Z]$/.test(symbol);

/// Sin moneda informada (Finnhub) solo se supone dólar si es de EE. UU.
const looksUs = (symbol: string) => isShareClass(symbol) || !symbol.includes(".") && (!/-[A-Z]{3,}$/.test(symbol) || /-USD[TC]?$/.test(symbol));

function median(values: number[]): number | null {
  if (values.length === 0) return null;
  const v = [...values].sort((a, b) => a - b);
  const mid = v.length >> 1;
  return v.length % 2 ? v[mid] : (v[mid - 1] + v[mid]) / 2;
}

/// Unidades por dólar de cada moneda, ahora. La que no se pudo averiguar no
/// está en el mapa.
export async function unitsPerUsd(
  deps: Pick<Deps, "fetch" | "now" | "env">,
  currencies: Iterable<string>,
): Promise<Map<string, number>> {
  const wanted = [...new Set(currencies)].filter((c) => c !== "USD");
  const out = new Map<string, number>([["USD", 1]]);
  if (wanted.length === 0) return out;
  const symbols = wanted.flatMap((c) => c === "ARS" ? mepPairs.flat() : [`${c}=X`]);
  const quotes = await fetchQuotes(deps, symbols);
  for (const c of wanted) {
    const rate = c === "ARS"
      ? median(mepPairs.flatMap(([pesos, dollars]) => {
        const p = quotes.get(pesos)?.price, d = quotes.get(dollars)?.price;
        return p && d ? [p / d] : [];
      }))
      : quotes.get(`${c}=X`)?.price ?? null;
    if (rate && rate > 0) out.set(c, rate);
  }
  return out;
}

/// [fetchQuotes] con los precios en dólares. La variación del día queda como
/// la informa el mercado. Lo que no se puede pasar a dólares no se devuelve:
/// "sin cotización" es mejor que pesos contados como dólares.
export async function fetchUsdQuotes(
  deps: Pick<Deps, "fetch" | "now" | "env">,
  symbols: string[],
  fallbackFor: Set<string> = new Set(),
): Promise<Map<string, Quote>> {
  const quotes = await fetchQuotes(deps, symbols, fallbackFor);
  const moneyOf = (q: Quote) => q.currency ? major(q.currency) : looksUs(q.symbol) ? { currency: "USD", divisor: 1 } : null;
  const foreign = [...quotes.values()]
    .filter((q) => !isNotMoney(q.symbol))
    .map((q) => moneyOf(q)?.currency)
    .filter((c): c is string => !!c && c !== "USD");
  if (foreign.length === 0 && [...quotes.values()].every((q) => isNotMoney(q.symbol) || moneyOf(q))) return quotes;
  const rates = await unitsPerUsd(deps, foreign);
  const out = new Map<string, Quote>();
  for (const [key, q] of quotes) {
    if (isNotMoney(q.symbol)) {
      out.set(key, q);
      continue;
    }
    const money = moneyOf(q);
    if (money?.currency === "USD") {
      out.set(key, q);
      continue;
    }
    const rate = money ? rates.get(money.currency) : undefined;
    if (!money || !rate) continue;
    const per = money.divisor * rate;
    out.set(key, {
      ...q,
      price: q.price / per,
      prevClose: q.prevClose === null ? null : q.prevClose / per,
      currency: "USD",
    });
  }
  return out;
}

/// Unidades por dólar el día de una fecha ISO (o el último hábil anterior).
/// `null` si es anterior a todo el histórico.
export type RateOn = (isoDate: string) => number | null;

const usdRate: RateOn = () => 1;

/// Histórico diario de [currency] contra el dólar. `null` si Yahoo no la
/// conoce; lanza si no se pudo consultar (para no confundir una caída con
/// "no existe"). El peso argentino no está: no hay brókers argentinos en
/// SnapTrade.
export async function fxHistory(deps: Pick<Deps, "fetch">, currency: string): Promise<RateOn | null> {
  if (currency === "USD") return usdRate;
  if (currency === "ARS" || !/^[A-Z]{3}$/.test(currency)) return null;
  const res = await deps.fetch(
    `https://query2.finance.yahoo.com/v8/finance/chart/${currency}=X?period1=0&period2=9999999999&interval=1d`,
    { headers: { "User-Agent": yahooSessionConfig.userAgent, Accept: "application/json" } },
  );
  if (res.status === 404) {
    await res.body?.cancel();
    return null;
  }
  if (res.status !== 200) {
    await res.body?.cancel();
    throw new Error(`fx ${currency}: ${res.status}`);
  }
  // deno-lint-ignore no-explicit-any
  const r = (await res.json() as any)?.chart?.result?.[0];
  const times: unknown[] = r?.timestamp ?? [];
  const closes: unknown[] = r?.indicators?.quote?.[0]?.close ?? [];
  const days: { day: string; rate: number }[] = [];
  times.forEach((t, i) => {
    const c = closes[i];
    if (typeof t === "number" && typeof c === "number" && c > 0) {
      days.push({ day: new Date(t * 1000).toISOString().slice(0, 10), rate: c });
    }
  });
  if (days.length === 0) throw new Error(`fx ${currency}: empty`);
  days.sort((a, b) => a.day.localeCompare(b.day));
  return (iso) => {
    const day = new Date(iso).toISOString().slice(0, 10);
    let low = 0, high = days.length;
    while (low < high) {
      const mid = (low + high) >> 1;
      if (days[mid].day > day) high = mid;
      else low = mid + 1;
    }
    return low === 0 ? null : days[low - 1].rate;
  };
}
