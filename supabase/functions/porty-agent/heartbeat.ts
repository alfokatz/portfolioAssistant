// Chequeos del heartbeat de Porty (F4b): puros (sin red, sin reloj, sin modelo).
// Cada `check_kind` de `porty_watch_items` se evalúa contra datos reales y
// devuelve una señal con su mensaje de plantilla (compliance §5.3) o nada. Sin
// señal no se manda nada: eso es lo correcto.
//
// Lo que NO hace este archivo: decidir si hay presupuesto, llamar al modelo ni
// entregar. Eso es del handler (`processHeartbeat`).

import type { Lang } from "../_shared/porty_agent/compliance.ts";
import {
  type Built,
  buildGoal,
  buildGoalPace,
  buildPlanCheck,
  buildTickerCheck,
  mf,
  pct,
  round1,
  whenWord,
} from "../_shared/porty_agent/templates.ts";
import { computeInputs, localDay, type QuoteLite, usd, type UserFacts } from "./checks.ts";

export type CheckKind =
  | "concentration"
  | "goal_pace"
  | "alert_near"
  | "topic_move"
  | "plan_drift"
  | "earnings_soon"
  | "big_move";

export type WatchItem = {
  id: string;
  check_kind: CheckKind;
  params: { ticker?: string; threshold?: number; goal_id?: string };
  cooldown_days: number;
  last_fired_at: string | null;
  last_signal: string | null;
};

export type GoalRow = {
  id: string;
  target_amount: number;
  target_date: string;
  created_on: string;
  currency: string;
  external_savings: number;
  linked_tickers: string[];
  /// Ola 3b (B6). Ausentes = base vieja o sin aportes: `goal_pace` sigue como hoy.
  /// Aportes de los últimos 28 días (moneda de la meta; los retiros restan).
  contrib_28d?: number;
  contrib_count_90d?: number;
  /// Aporte mensual del plan guardado; null si no hay.
  monthly_needed?: number | null;
};

export type AlertRow = {
  id: string;
  symbol: string;
  condition: "above" | "below" | "pct_up" | "pct_down";
  target: number;
  reference_price: number | null;
};

export type HeartbeatContext = UserFacts & {
  items: WatchItem[];
  goals: GoalRow[];
  alerts: AlertRow[];
  /// `_rollout_on('porty_why_moved')` del usuario (B1). Ausente = apagado.
  why_moved?: boolean;
  /// `_rollout_on('porty_goal_contributions')` del usuario (B6). Ausente = apagado.
  goal_contributions?: boolean;
};

/// Resultado estimado de un emisor (próximos días hábiles), de la SEC.
export type EarningsSoon = { ticker: string; date: string };

export type Signal = {
  itemId: string;
  kind: CheckKind;
  /// Firma del estado que avisó: el mismo aviso no se repite.
  signature: string;
  /// Más chico = más importante.
  priority: number;
  /// Desempate dentro del mismo `kind` (más grande = más importante).
  magnitude: number;
  built: Built;
  /// Solo `big_move` sobre una tenencia: lo que B1 necesita para juntar titulares.
  move?: { ticker: string; changePct: number; day: string };
  /// `goal_pace` v2, primera vez: se anota la firma pero no se avisa ni se
  /// consume tope ni cooldown (`watch.seen`).
  silent?: boolean;
};

/// Orden de importancia entre chequeos: lo que el usuario puso a mano primero,
/// después lo que pasó hoy, después lo estructural.
export const PRIORITY: Record<CheckKind, number> = {
  alert_near: 1,
  big_move: 2,
  topic_move: 3,
  earnings_soon: 4,
  plan_drift: 5,
  goal_pace: 6,
  concentration: 7,
};

export const heartbeatConfig = {
  /// Cuántas cotizaciones se piden como máximo por corrida.
  maxSymbols: 40,
  /// Distancia (%) a la que una alerta de precio cuenta como "cerca".
  alertNearPct: 3,
  /// Puntos de atraso del avance de una meta contra el tiempo transcurrido.
  goalGapPts: 15,
  /// Una concentración exige al menos tantas posiciones (con una sola, 100 % es trivial).
  minPositions: 2,
};

const dayMs = 86_400_000;
const dayNum = (d: string) => Math.floor(Date.parse(`${d}T00:00:00Z`) / dayMs);
const bucket = (v: number, size: number) => Math.floor(v / size) * size;

// ── Qué cotizar ──────────────────────────────────────────────────────────────

/// Símbolos que necesitan los chequeos habilitados (sin repetir, con tope).
export function symbolsForHeartbeat(ctx: HeartbeatContext): string[] {
  const out = new Set<string>();
  const held = (ctx.holdings ?? []).map((h) => h.ticker.toUpperCase());
  for (const it of ctx.items) {
    const t = it.params.ticker?.toUpperCase();
    switch (it.check_kind) {
      case "concentration":
      case "plan_drift":
        held.forEach((h) => out.add(h));
        break;
      case "big_move":
        if (t) out.add(t);
        else held.forEach((h) => out.add(h));
        break;
      case "topic_move":
        if (t) out.add(t);
        break;
      case "alert_near":
        for (const a of ctx.alerts) if (!t || a.symbol === t) out.add(a.symbol);
        break;
      case "goal_pace": {
        const g = ctx.goals.find((x) => x.id === it.params.goal_id);
        g?.linked_tickers.forEach((l) => out.add(l.toUpperCase()));
        break;
      }
      case "earnings_soon":
        break;
    }
  }
  return [...out].slice(0, heartbeatConfig.maxSymbols);
}

/// Emisores para los que hay que preguntar fechas de resultados.
export function earningsSymbols(ctx: HeartbeatContext): string[] {
  const out = new Set<string>();
  for (const it of ctx.items) {
    if (it.check_kind !== "earnings_soon") continue;
    if (it.params.ticker) out.add(it.params.ticker.toUpperCase());
    else (ctx.holdings ?? []).forEach((h) => out.add(h.ticker.toUpperCase()));
  }
  return [...out].slice(0, 15);
}

// ── Plantillas propias del heartbeat (las demás reutilizan las de F4a) ───────

const TITLE_PORTFOLIO = { es: "Tu cartera, hoy", en: "Your portfolio today" } as const;

export function buildConcentration(
  top: { ticker: string; weightPct: number },
  thresholdPct: number,
  asOf: string,
  today: string,
  lang: Lang,
): Built {
  const w = round1(top.weightPct);
  const thr = round1(thresholdPct);
  const when = whenWord(asOf, today, lang);
  const body = lang === "es"
    ? `Tu ${top.ticker} pesa ${pct(w, lang)} de tu cartera ${when}. Tu umbral de concentración es de ${pct(thr, lang)}.`
    : `Your ${top.ticker} is ${pct(w, lang)} of your portfolio ${when}. Your concentration threshold is ${pct(thr, lang)}.`;
  return {
    title: TITLE_PORTFOLIO[lang],
    body,
    questionKey: "q_see_details",
    facts: [
      mf("f1", lang === "es" ? `Peso de ${top.ticker}` : `${top.ticker} weight`, w, "pct", asOf, "yahoo", { ticker: top.ticker }),
      mf("f2", lang === "es" ? "Tu umbral de concentración" : "Your concentration threshold", thr, "pct", today, "porty"),
    ],
    tickers: [top.ticker],
    pushable: true,
  };
}

export function buildAlertNear(ticker: string, distancePct: number, asOf: string, today: string, lang: Lang): Built {
  const d = round1(distancePct);
  const when = whenWord(asOf, today, lang);
  return {
    title: lang === "es" ? `Tu alerta de ${ticker}` : `Your ${ticker} alert`,
    body: lang === "es"
      ? `Tu ${ticker} cotiza a ${pct(d, lang)} de tu precio de alerta ${when}.`
      : `Your ${ticker} is ${pct(d, lang)} away from your alert price ${when}.`,
    questionKey: "q_see_what_happened",
    facts: [
      mf("f1", lang === "es" ? `Distancia a tu alerta de ${ticker}` : `Distance to your ${ticker} alert`, d, "pct", asOf, "yahoo", {
        ticker,
      }),
    ],
    tickers: [ticker],
    pushable: true,
  };
}

export function buildEarningsSoon(ticker: string, date: string, today: string, lang: Lang): Built {
  return {
    title: lang === "es" ? `Resultados de ${ticker}` : `${ticker} results`,
    body: lang === "es"
      ? `Tu ${ticker} tiene resultados estimados esta semana, según la SEC.`
      : `Your ${ticker} has estimated results this week, according to the SEC.`,
    questionKey: "q_see_what_happened",
    // La fecha estimada es un hecho de calendario (kind date); siempre se rotula "estimada".
    facts: [
      mf("f1", lang === "es" ? `Fecha estimada de ${ticker}` : `${ticker} estimated date`, Math.floor(Date.parse(`${date}T00:00:00Z`) / 1000), "date", today, "sec", {
        ticker,
      }),
    ],
    tickers: [ticker],
    pushable: true,
  };
}

// ── Evaluación ───────────────────────────────────────────────────────────────

export type EvalEnv = {
  ctx: HeartbeatContext;
  quotes: Map<string, QuoteLite>;
  earnings: EarningsSoon[];
  nowMs: number;
  timeZone: string;
  lang: Lang;
};

function valuedHoldings(ctx: HeartbeatContext, quotes: Map<string, QuoteLite>) {
  return (ctx.holdings ?? [])
    .map((h) => ({ ticker: h.ticker.toUpperCase(), q: usd(quotes.get(h.ticker.toUpperCase())), qty: h.quantity }))
    .filter((h): h is { ticker: string; q: QuoteLite; qty: number } => !!h.q)
    .map((h) => ({ ticker: h.ticker, q: h.q, value: h.qty * h.q.price }));
}

const quoteDay = (q: QuoteLite, today: string, tz: string) => q.regularMarketTime ? localDay(q.regularMarketTime * 1000, tz) : today;

/// Evalúa UN ítem. Devuelve la señal (con su mensaje) o null. No mira el
/// cooldown (eso es de `evaluateAll`).
export function evaluateItem(item: WatchItem, env: EvalEnv): Signal | null {
  const { ctx, quotes, lang } = env;
  const today = localDay(env.nowMs, env.timeZone);
  const base = { itemId: item.id, kind: item.check_kind, priority: PRIORITY[item.check_kind] };

  switch (item.check_kind) {
    case "concentration": {
      const valued = valuedHoldings(ctx, quotes);
      const total = valued.reduce((a, v) => a + v.value, 0);
      if (valued.length < heartbeatConfig.minPositions || !(total > 0)) return null;
      const top = [...valued].sort((a, b) => b.value - a.value || a.ticker.localeCompare(b.ticker))[0];
      const weight = (top.value / total) * 100;
      const thr = item.params.threshold ?? 40;
      if (weight < thr) return null;
      return {
        ...base,
        signature: `concentration:${top.ticker}:${bucket(weight, 5)}`,
        magnitude: weight,
        built: buildConcentration({ ticker: top.ticker, weightPct: weight }, thr, quoteDay(top.q, today, env.timeZone), today, lang),
      };
    }
    case "big_move":
    case "topic_move": {
      const thr = item.params.threshold ?? 5;
      const only = item.params.ticker?.toUpperCase();
      const pool = item.check_kind === "big_move" && !only
        ? valuedHoldings(ctx, quotes).map((v) => ({ ticker: v.ticker, q: v.q }))
        : (only ? [{ ticker: only, q: usd(quotes.get(only)) }] : []).filter((x): x is { ticker: string; q: QuoteLite } => !!x.q);
      // Un big_move con ticker solo mira posiciones; un topic_move mira cualquier ticker.
      const held = new Set((ctx.holdings ?? []).map((h) => h.ticker.toUpperCase()));
      const rows = pool.filter((r) => r.q.changePct !== null && Math.abs(r.q.changePct) >= thr &&
        (item.check_kind === "topic_move" || held.has(r.ticker)));
      if (rows.length === 0) return null;
      const top = rows.sort((a, b) => Math.abs(b.q.changePct as number) - Math.abs(a.q.changePct as number) || a.ticker.localeCompare(b.ticker))[0];
      const day = quoteDay(top.q, today, env.timeZone);
      const change = top.q.changePct as number;
      return {
        ...base,
        signature: `${item.check_kind}:${top.ticker}:${day}:${change > 0 ? "up" : "down"}`,
        magnitude: Math.abs(change),
        move: item.check_kind === "big_move" ? { ticker: top.ticker, changePct: change, day } : undefined,
        built: buildTickerCheck({
          today,
          tickers: [{ ticker: top.ticker, price: top.q.price, currency: top.q.currency, changePct: change, asOf: day }],
        }, lang),
      };
    }
    case "alert_near": {
      const only = item.params.ticker?.toUpperCase();
      let best: { alert: AlertRow; dist: number; asOf: string } | null = null;
      for (const a of ctx.alerts) {
        if (only && a.symbol !== only) continue;
        const q = usd(quotes.get(a.symbol));
        if (!q) continue;
        const target = a.condition === "above" || a.condition === "below"
          ? a.target
          : a.reference_price
          ? a.reference_price * (1 + (a.condition === "pct_up" ? 1 : -1) * (a.target / 100))
          : null;
        if (target === null || !(target > 0)) continue;
        const goingUp = a.condition === "above" || a.condition === "pct_up";
        // Ya cruzó: la alerta misma avisa; acá solo "cerca de cruzar".
        if (goingUp ? q.price >= target : q.price <= target) continue;
        const dist = (Math.abs(target - q.price) / target) * 100;
        if (dist > heartbeatConfig.alertNearPct) continue;
        if (!best || dist < best.dist) best = { alert: a, dist, asOf: quoteDay(q, today, env.timeZone) };
      }
      if (!best) return null;
      return {
        ...base,
        signature: `alert_near:${best.alert.id}`,
        magnitude: heartbeatConfig.alertNearPct - best.dist,
        built: buildAlertNear(best.alert.symbol, best.dist, best.asOf, today, lang),
      };
    }
    case "plan_drift": {
      const inputs = computeInputs("plan_check", ctx, [], quotes, env.nowMs, env.timeZone, null);
      const d = inputs.drift;
      if (!d || !d.top || d.maxDevPts < d.thresholdPts) return null;
      return {
        ...base,
        signature: `plan_drift:${d.top.ticker}:${Math.floor(d.maxDevPts)}`,
        magnitude: d.maxDevPts,
        built: buildPlanCheck(inputs, lang),
      };
    }
    case "goal_pace": {
      const g = ctx.goals.find((x) => x.id === item.params.goal_id);
      if (!g || g.currency !== "USD") return null;
      // B6: con aportes reales y un aporte mensual en el plan, el ritmo se mide con
      // lo aportado (plantilla sin modelo) y avisa solo si cambió el tramo.
      const monthly = g.monthly_needed ?? 0;
      if (ctx.goal_contributions === true && monthly > 0 && (g.contrib_count_90d ?? 0) >= 1) {
        const needed28 = (monthly * 28) / 30.44;
        const contributed28 = g.contrib_28d ?? 0;
        const ratio = contributed28 / needed28;
        const tramo = ratio < 0.5 ? "low" : ratio < 1 ? "mid" : "met";
        const prefix = `goal_pace2:${g.id}:`;
        return {
          ...base,
          signature: `${prefix}${tramo}`,
          magnitude: Math.abs(1 - ratio),
          // Primera vez que se mide con aportes: no hay "cambio" que avisar.
          silent: !(item.last_signal ?? "").startsWith(prefix),
          built: buildGoalPace({ goalId: g.id, contributed28, needed28 }, today, lang),
        };
      }
      const inputs = computeInputs("goal_check", {
        holdings: ctx.holdings,
        goal: {
          target_amount: g.target_amount,
          target_date: g.target_date,
          currency: g.currency,
          external_savings: g.external_savings,
          linked_tickers: g.linked_tickers,
          status: "active",
        },
      }, [], quotes, env.nowMs, env.timeZone, null);
      if (!inputs.goal) return null;
      const span = dayNum(g.target_date) - dayNum(g.created_on);
      const elapsed = dayNum(today) - dayNum(g.created_on);
      // Sin tramo útil (meta de un día, ya vencida o recién creada) no hay "ritmo".
      if (span <= 0 || elapsed <= 0 || elapsed > span || elapsed / span < 0.1) return null;
      const expected = (elapsed / span) * 100;
      const gap = expected - inputs.goal.progressPct;
      if (gap < heartbeatConfig.goalGapPts) return null;
      return {
        ...base,
        signature: `goal_pace:${g.id}:${bucket(gap, 5)}`,
        magnitude: gap,
        built: buildGoal(inputs, lang),
      };
    }
    case "earnings_soon": {
      const only = item.params.ticker?.toUpperCase();
      const held = new Set((ctx.holdings ?? []).map((h) => h.ticker.toUpperCase()));
      const rows = env.earnings
        .filter((e) => (only ? e.ticker.toUpperCase() === only : held.has(e.ticker.toUpperCase())) && e.date >= today)
        .sort((a, b) => a.date.localeCompare(b.date) || a.ticker.localeCompare(b.ticker));
      if (rows.length === 0) return null;
      const e = rows[0];
      return {
        ...base,
        signature: `earnings_soon:${e.ticker.toUpperCase()}:${e.date}`,
        magnitude: -dayNum(e.date),
        built: buildEarningsSoon(e.ticker.toUpperCase(), e.date, today, lang),
      };
    }
  }
}

export type Evaluation = {
  /// Ítems que se miraron (para `last_checked_at`).
  checked: string[];
  /// Firmas que se anotan sin avisar (`goal_pace` v2, primera vez).
  seen: { id: string; signal: string }[];
  /// Señales que pasan cooldown y firma, de la más importante a la menos.
  signals: Signal[];
  /// Señales que había pero no se repiten (cooldown o misma firma).
  suppressed: number;
};

/// ¿El ítem avisó hace menos de `cooldown_days`?
export function inCooldown(item: WatchItem, nowMs: number): boolean {
  if (!item.last_fired_at) return false;
  const t = Date.parse(item.last_fired_at);
  return Number.isFinite(t) && nowMs - t < item.cooldown_days * dayMs;
}

export function evaluateAll(env: EvalEnv): Evaluation {
  const signals: Signal[] = [];
  const seen: { id: string; signal: string }[] = [];
  let suppressed = 0;
  for (const item of env.ctx.items) {
    let s: Signal | null = null;
    try {
      s = evaluateItem(item, env);
    } catch {
      s = null; // un ítem roto no frena a los demás
    }
    if (!s) continue;
    if (s.silent) {
      // No cuenta como aviso: ni cooldown ni tope. Solo deja la firma para comparar la próxima vez.
      seen.push({ id: item.id, signal: s.signature });
      continue;
    }
    if (inCooldown(item, env.nowMs) || s.signature === item.last_signal) {
      suppressed++;
      continue;
    }
    signals.push(s);
  }
  signals.sort((a, b) => a.priority - b.priority || b.magnitude - a.magnitude || a.itemId.localeCompare(b.itemId));
  return { checked: env.ctx.items.map((i) => i.id), seen, signals, suppressed };
}

/// Nombre de "plantilla" del heartbeat en los avisos (push y mensaje).
export const HEARTBEAT_TEMPLATE = "heartbeat";
