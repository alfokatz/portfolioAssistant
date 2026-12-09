// Chequeos deterministas de `porty-agent` (puros: sin red ni reloj): arman los
// datos de cada plantilla y validan el detalle que redacta el modelo.

import { allocationDrift } from "../daily-jobs/jobs.ts";
import { checkText, type Lang, tickersOutside } from "../_shared/porty_agent/compliance.ts";
import { unbackedNumbers } from "../_shared/porty_agent/numbers.ts";
import type { Inputs, MessageFact, TemplateId, TickerQuote } from "../_shared/porty_agent/templates.ts";

export type QuoteLite = {
  price: number;
  currency: string | null;
  changePct: number | null;
  regularMarketTime?: number;
};

export type UserFacts = {
  holdings?: { ticker: string; quantity: number }[];
  goal?: {
    target_amount: number;
    target_date: string;
    currency: string;
    external_savings: number;
    linked_tickers: string[];
    status: string;
  } | null;
  plan?: { targets: Record<string, number>; drift_threshold: number } | null;
  known_tickers?: string[];
};

/// Qué pide cada plantilla a `agent_user_facts`.
export function scopeFor(template: TemplateId, goalId: string | null): Record<string, unknown> {
  const scope: Record<string, unknown> = { known_tickers: true };
  if (template === "weekly_recap" || template === "goal_check" || template === "plan_check") scope.holdings = true;
  if (template === "goal_check" && goalId) scope.goal_id = goalId;
  if (template === "plan_check") scope.plan = true;
  return scope;
}

/// Símbolos que hay que cotizar para armar la plantilla.
export function symbolsFor(template: TemplateId, tickers: string[], facts: UserFacts): string[] {
  const held = (facts.holdings ?? []).map((h) => h.ticker);
  switch (template) {
    case "ticker_check":
      return tickers;
    case "weekly_recap":
    case "plan_check":
      return held;
    case "goal_check":
      return (facts.goal?.linked_tickers ?? []).map((t) => t.toUpperCase());
    default:
      return [];
  }
}

/// "YYYY-MM-DD" de [ms] en [timeZone].
export function localDay(ms: number, timeZone: string): string {
  try {
    return new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(ms);
  } catch {
    return new Date(ms).toISOString().slice(0, 10);
  }
}

export const usd = (q: QuoteLite | undefined) => q && q.price > 0 && (q.currency === null || q.currency === "USD") ? q : undefined;

export function computeInputs(
  template: TemplateId,
  facts: UserFacts,
  tickers: string[],
  quotes: Map<string, QuoteLite>,
  nowMs: number,
  timeZone: string,
  eventDay: string | null,
): Inputs {
  const today = localDay(nowMs, timeZone);
  const quoteDay = (q: QuoteLite) => q.regularMarketTime ? localDay(q.regularMarketTime * 1000, timeZone) : today;
  const holdings = facts.holdings ?? [];
  const valued = holdings
    .map((h) => ({ ...h, q: usd(quotes.get(h.ticker)) }))
    .filter((h): h is typeof h & { q: QuoteLite } => !!h.q)
    .map((h) => ({ ticker: h.ticker, value: h.quantity * h.q.price, q: h.q }));
  const total = valued.reduce((a, v) => a + v.value, 0);

  switch (template) {
    case "weekly_recap": {
      const top = total > 0 ? [...valued].sort((a, b) => b.value - a.value || a.ticker.localeCompare(b.ticker))[0] : null;
      const withChange = valued.filter((v) => v.q.changePct !== null);
      const dayChange = withChange.length > 0 && total > 0
        ? withChange.reduce((a, v) => a + (v.value / total) * (v.q.changePct as number), 0)
        : null;
      const asOfs = valued.map((v) => quoteDay(v.q)).sort();
      return {
        today,
        weekly: {
          positionsCount: holdings.length,
          top: top ? { ticker: top.ticker, weightPct: (top.value / total) * 100 } : null,
          dayChangePct: dayChange,
          asOf: asOfs.length > 0 ? asOfs[asOfs.length - 1] : today,
        },
      };
    }
    case "ticker_check": {
      const rows: TickerQuote[] = [];
      for (const t of tickers) {
        const q = quotes.get(t);
        if (!q) continue;
        rows.push({ ticker: t, price: q.price, currency: q.currency, changePct: q.changePct, asOf: quoteDay(q) });
      }
      return { today, tickers: rows };
    }
    case "goal_check": {
      const g = facts.goal;
      if (!g || g.currency !== "USD" || !(g.target_amount > 0) || g.status !== "active") return { today };
      const heldQty = new Map(holdings.map((h) => [h.ticker, h.quantity]));
      let saved = g.external_savings;
      for (const t of g.linked_tickers) {
        const q = usd(quotes.get(t.toUpperCase()));
        const qty = heldQty.get(t.toUpperCase()) ?? 0;
        if (q) saved += qty * q.price;
      }
      const end = Date.parse(`${g.target_date}T00:00:00Z`);
      const months = Math.max(0, Math.round((end - Date.parse(`${today}T00:00:00Z`)) / (30.44 * 86_400_000)));
      return {
        today,
        goal: { progressPct: (saved / g.target_amount) * 100, monthsRemaining: months, savedUsd: saved, targetUsd: g.target_amount },
      };
    }
    case "plan_check": {
      const plan = facts.plan;
      if (!plan || Object.keys(plan.targets).length === 0) return { today };
      const drift = allocationDrift({
        user_id: "",
        targets: plan.targets,
        drift_threshold: plan.drift_threshold,
        holdings: holdings.map((h) => ({ symbol: h.ticker, quantity: h.quantity, price: usd(quotes.get(h.ticker))?.price ?? null })),
      });
      if (drift.length === 0) return { today };
      const top = drift[0];
      return {
        today,
        drift: {
          top: { ticker: top.symbol, currentPct: top.current_pct, targetPct: top.target_pct },
          maxDevPts: Math.abs(top.current_pct - top.target_pct),
          thresholdPts: plan.drift_threshold,
        },
      };
    }
    case "earnings_recap":
      return { today, earnings: tickers[0] && eventDay ? { ticker: tickers[0], filedOn: eventDay } : undefined };
    default:
      return { today };
  }
}

export type DetailVerdict =
  | { ok: true; detail: string }
  | { ok: false; reason: "compliance_block" | "numbers_block" | "too_short" };

/// El detalle del modelo: reglas de contenido de la bandeja, números solo de
/// los datos no privados que recibió, tickers solo de esos datos y largo.
export function validateDetail(raw: unknown, lang: Lang, facts: MessageFact[]): DetailVerdict {
  const text = typeof raw === "string" ? raw.trim() : "";
  if (text.length === 0) return { ok: false, reason: "too_short" };
  if (text.length > 400 || /[?¿]/.test(text)) return { ok: false, reason: "compliance_block" };
  const shown = facts.filter((f) => !f.private);
  const r = checkText(text, {
    surface: "inbox",
    lang,
    facts: shown.map((f) => ({ key: f.id, value: f.value, as_of: f.as_of, ticker: f.ticker })),
  });
  if (!r.ok) return { ok: false, reason: "compliance_block" };
  if (tickersOutside(text, shown.flatMap((f) => (f.ticker ? [f.ticker] : []))).length > 0) {
    return { ok: false, reason: "compliance_block" };
  }
  if (unbackedNumbers(text, shown.map((f) => f.value)).length > 0) return { ok: false, reason: "numbers_block" };
  return { ok: true, detail: text };
}
