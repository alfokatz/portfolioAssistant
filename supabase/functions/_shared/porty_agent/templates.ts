// Plantillas deterministas de los pedidos agendados (F4a): el texto del aviso
// (título y cuerpo, el mismo del push y de la bandeja) sale de acá con datos
// reales, no de un modelo (H14 de la revisión legal). El modelo, si se puede,
// solo redacta un "detalle" que se ve dentro de la app.
//
// Cada plantilla se escribe para pasar `checkMessage` (compliance §5.3):
// sujeto del usuario, cifras que están en `facts` con su fecha, referencia de
// tiempo y sin preguntas (la pregunta cerrada la elige el servidor).
//
// También acá: qué plan pide cada plantilla (espejo de `PlanFeature` en
// lib/domain/subscription/plan_matrix.dart y de `_porty_template_min_tier` en
// SQL) y la regla de qué plantillas llaman al modelo.
//
// Todo es puro: sin red, sin reloj (la fecha del usuario entra por parámetro).

import { type Fact, GOAL_PACE_TEXT, GOAL_PACE_TITLE, type Lang, questionText, REMINDER_PREFIX } from "./compliance.ts";

export type TemplateId =
  | "reminder"
  | "weekly_recap"
  | "earnings_recap"
  | "goal_check"
  | "plan_check"
  | "ticker_check";

export const TEMPLATE_IDS: readonly TemplateId[] = [
  "reminder",
  "weekly_recap",
  "earnings_recap",
  "goal_check",
  "plan_check",
  "ticker_check",
];

export const isTemplateId = (v: unknown): v is TemplateId =>
  typeof v === "string" && (TEMPLATE_IDS as readonly string[]).includes(v);

export type Tier = "free" | "premium" | "gold";
const RANK: Record<Tier, number> = { free: 0, premium: 1, gold: 2 };

type TemplateRule = {
  minTier: Tier;
  /// `PlanFeature` de la app que da permiso (documentación; manda `minTier`).
  feature: string;
  /// Puede llamar al modelo para el detalle (el resto es texto fijo).
  model: boolean;
  /// Clave de la pregunta cerrada (compliance §5.4); null = sin pregunta.
  question: string | null;
};

export const TEMPLATE_RULES: Record<TemplateId, TemplateRule> = {
  reminder: { minTier: "free", feature: "ownPortfolio", model: false, question: null },
  weekly_recap: { minTier: "free", feature: "ownPortfolio", model: true, question: "q_see_details" },
  goal_check: { minTier: "premium", feature: "goals", model: true, question: "q_see_goal_impact" },
  plan_check: { minTier: "premium", feature: "allocationPlan", model: true, question: "q_see_details" },
  ticker_check: { minTier: "premium", feature: "marketData", model: true, question: "q_see_what_happened" },
  earnings_recap: { minTier: "gold", feature: "earnings", model: true, question: "q_see_what_happened" },
};

/// ¿El plan alcanza para la plantilla? Un plan desconocido cuenta como free.
export function planAllows(tier: string, template: TemplateId): boolean {
  const rank = RANK[tier as Tier] ?? 0;
  return rank >= RANK[TEMPLATE_RULES[template].minTier];
}

// ── Datos de entrada (los arma checks.ts) ────────────────────────────────────

/// Fecha local "YYYY-MM-DD".
export type Day = string;

export type TickerQuote = {
  ticker: string;
  price: number | null;
  currency: string | null;
  changePct: number | null;
  /// Día (local) de la cotización.
  asOf: Day;
};

export type Inputs = {
  /// Hoy en la zona del pedido.
  today: Day;
  weekly?: {
    positionsCount: number;
    top: { ticker: string; weightPct: number } | null;
    dayChangePct: number | null;
    asOf: Day;
  };
  tickers?: TickerQuote[];
  goal?: { progressPct: number; monthsRemaining: number; savedUsd: number; targetUsd: number };
  drift?: {
    top: { ticker: string; currentPct: number; targetPct: number } | null;
    maxDevPts: number;
    thresholdPts: number;
  };
  earnings?: { ticker: string; filedOn: Day };
};

/// Un dato con su evidencia ("de dónde sale"). Es lo que se guarda en
/// `porty_messages.facts`; para compliance se usa como `Fact` (key, value...).
export type MessageFact = {
  id: string;
  label: string;
  value: number;
  unit: "pct" | "usd" | "count" | "months" | "date" | "price";
  as_of: Day;
  source: "porty" | "yahoo" | "sec";
  private: boolean;
  ticker?: string;
};

export type Built = {
  title: string;
  body: string;
  /// Clave de la pregunta cerrada (null = sin pregunta).
  questionKey: string | null;
  facts: MessageFact[];
  /// Tickers que el texto menciona (todos están en `facts`).
  tickers: string[];
  /// El texto tiene la forma completa (dato + tiempo + cifra): puede ir por
  /// push. Falso en los textos de "no hay datos": solo bandeja.
  pushable: boolean;
  /// Ola 3a (B1): variante del mensaje, titulares textuales y chips. Solo la
  /// arma `buildWhyMoved`; el resto de las plantillas no los usa.
  variant?: "why_moved" | "goal_pace";
  headlines?: WhyHeadline[];
  /// true = el modelo eligió y ordenó los titulares (la app decide el rótulo).
  aiOrdered?: boolean;
  chips?: MessageChip[];
};

/// Titular textual de un tercero (tal como se publicó), con su medio y enlace.
export type WhyHeadline = { id: string; title: string; source: string; url: string; published_at: string };

export type MessageChip =
  | { kind: "sheet"; sheet: "price_alert"; prefill: { ticker: string }; label_key: string }
  | { kind: "open"; route: "portfolio"; label_key: string }
  | { kind: "sheet"; sheet: "goal_contribution"; prefill: { goal_id: string }; label_key: string };

export function toComplianceFacts(facts: MessageFact[]): Fact[] {
  return facts.map((f) => ({
    key: f.id,
    value: f.value,
    as_of: f.as_of,
    private: f.private,
    ticker: f.ticker,
    kind: f.unit === "date"
      ? "date"
      : f.unit === "pct"
      ? "pct"
      : f.unit === "usd"
      ? "money"
      : f.unit === "price"
      ? "price"
      : "other",
  }));
}

// ── Formato ──────────────────────────────────────────────────────────────────

export const round1 = (v: number) => Math.round(v * 10) / 10;

/// "18,2 %" (es) / "18.2%" (en). El valor ya viene redondeado a 1 decimal.
export function pct(v: number, lang: Lang): string {
  const s = Math.abs(v).toFixed(1);
  return lang === "es" ? `${s.replace(".", ",")} %` : `${s}%`;
}

const WEEKDAYS: Record<Lang, string[]> = {
  es: ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"],
  en: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"],
};

const dayMs = 86_400_000;
const dayNum = (d: Day) => Math.floor(Date.parse(`${d}T00:00:00Z`) / dayMs);

/// Referencia de tiempo sin números: "hoy", "ayer", "al cierre del viernes".
export function whenWord(asOf: Day, today: Day, lang: Lang): string {
  const diff = dayNum(today) - dayNum(asOf);
  if (diff <= 0) return lang === "es" ? "hoy" : "today";
  if (diff === 1) return lang === "es" ? "ayer" : "yesterday";
  if (diff <= 7) {
    const wd = WEEKDAYS[lang][new Date(`${asOf}T00:00:00Z`).getUTCDay()];
    return lang === "es" ? `al cierre del ${wd}` : `as of ${wd}'s close`;
  }
  return lang === "es" ? "este mes" : "this month";
}

export const plural = (n: number, one: string, many: string) => (n === 1 ? one : many);

export const mf = (
  id: string,
  label: string,
  value: number,
  unit: MessageFact["unit"],
  as_of: Day,
  source: MessageFact["source"],
  extra: { ticker?: string; private?: boolean } = {},
): MessageFact => ({ id, label, value, unit, as_of, source, private: extra.private === true, ticker: extra.ticker });

export const moveVerb = (v: number, lang: Lang): string => {
  if (Math.abs(v) < 0.05) return lang === "es" ? "varió" : "changed";
  if (v > 0) return lang === "es" ? "subió" : "rose";
  return lang === "es" ? "bajó" : "fell";
};

// ── Plantillas ───────────────────────────────────────────────────────────────

/// El recordatorio es texto del propio usuario (exento del filtro de
/// contenido, H14) y sale siempre con el prefijo. La nota va al detalle.
export function buildReminder(title: string, note: string, lang: Lang): Built & { detail: string | null } {
  return {
    title: lang === "es" ? "Tu recordatorio" : "Your reminder",
    body: `${REMINDER_PREFIX[lang]} ${title.trim()}`,
    questionKey: null,
    facts: [],
    tickers: [],
    pushable: true,
    detail: note.trim() === "" ? null : note.trim(),
  };
}

export function buildWeekly(i: Inputs, lang: Lang): Built {
  const w = i.weekly;
  const title = lang === "es" ? "Tu resumen de la semana" : "Your weekly recap";
  const question = TEMPLATE_RULES.weekly_recap.question;
  if (!w || w.positionsCount <= 0) {
    return {
      title,
      body: lang === "es"
        ? "Tu cartera todavía no tiene posiciones cargadas."
        : "Your portfolio doesn't have any positions yet.",
      questionKey: null,
      facts: [],
      tickers: [],
      pushable: false,
    };
  }
  const when = whenWord(w.asOf, i.today, lang);
  const facts: MessageFact[] = [
    mf("f1", lang === "es" ? "Posiciones" : "Positions", w.positionsCount, "count", i.today, "porty"),
  ];
  const tickers: string[] = [];
  const n = w.positionsCount;
  let first: string;
  if (w.top) {
    const wt = round1(w.top.weightPct);
    facts.push(mf("f2", lang === "es" ? `Peso de ${w.top.ticker}` : `${w.top.ticker} weight`, wt, "pct", w.asOf, "yahoo", {
      ticker: w.top.ticker,
    }));
    tickers.push(w.top.ticker);
    first = lang === "es"
      ? `Tu cartera tiene ${n} ${plural(n, "posición", "posiciones")}; ${w.top.ticker} es la que más pesa, con ${pct(wt, lang)} ${when}.`
      : `Your portfolio has ${n} ${plural(n, "position", "positions")}; ${w.top.ticker} weighs the most, at ${
        pct(wt, lang)
      } ${when}.`;
  } else {
    first = lang === "es"
      ? `Tu cartera tiene ${n} ${plural(n, "posición", "posiciones")} ${when}.`
      : `Your portfolio has ${n} ${plural(n, "position", "positions")} ${when}.`;
  }
  let body = first;
  if (w.dayChangePct !== null && Number.isFinite(w.dayChangePct)) {
    const c = round1(w.dayChangePct);
    facts.push(mf("f3", lang === "es" ? "Cambio de la cartera" : "Portfolio change", Math.abs(c), "pct", w.asOf, "yahoo"));
    body += lang === "es"
      ? ` Tu cartera ${moveVerb(c, lang)} ${pct(c, lang)} ${when}.`
      : ` Your portfolio ${moveVerb(c, lang)} ${pct(c, lang)} ${when}.`;
  }
  // Sin pesos, la única cifra de la primera frase es un conteo chico (no cuenta
  // como dato para la forma §5.3): va solo a la bandeja.
  return { title, body, questionKey: question, facts, tickers, pushable: w.top !== null };
}

export function buildTickerCheck(i: Inputs, lang: Lang): Built {
  const title = lang === "es" ? "Revisión de tus tickers" : "Your tickers check";
  const rows = (i.tickers ?? []).filter((t) => t.changePct !== null && Number.isFinite(t.changePct)).slice(0, 5);
  if (rows.length === 0) {
    return {
      title,
      body: lang === "es"
        ? "No pude traer los precios de tus tickers ahora."
        : "I couldn't get the prices for your tickers right now.",
      questionKey: null,
      facts: [],
      tickers: [],
      pushable: false,
    };
  }
  const facts: MessageFact[] = [];
  const parts: string[] = [];
  rows.forEach((r, idx) => {
    const c = round1(r.changePct as number);
    const when = whenWord(r.asOf, i.today, lang);
    facts.push(mf(`f${idx * 2 + 1}`, lang === "es" ? `Cambio de ${r.ticker}` : `${r.ticker} change`, Math.abs(c), "pct", r.asOf, "yahoo", {
      ticker: r.ticker,
    }));
    if (r.price !== null && Number.isFinite(r.price)) {
      facts.push(mf(`f${idx * 2 + 2}`, lang === "es" ? `Precio de ${r.ticker}` : `${r.ticker} price`, r.price, "price", r.asOf, "yahoo", {
        ticker: r.ticker,
      }));
    }
    parts.push(
      lang === "es"
        ? `${idx === 0 ? "Tu" : "tu"} ${r.ticker} ${moveVerb(c, lang)} ${pct(c, lang)} ${when}`
        : `${idx === 0 ? "Your" : "your"} ${r.ticker} ${moveVerb(c, lang)} ${pct(c, lang)} ${when}`,
    );
  });
  return {
    title,
    body: `${parts.join("; ")}.`,
    questionKey: TEMPLATE_RULES.ticker_check.question,
    facts,
    tickers: rows.map((r) => r.ticker),
    pushable: true,
  };
}

export function buildGoal(i: Inputs, lang: Lang): Built {
  const g = i.goal;
  const title = lang === "es" ? "Tu meta, hoy" : "Your goal today";
  if (!g) {
    return {
      title,
      body: lang === "es"
        ? "Todavía no puedo calcular el avance de tu meta."
        : "I can't work out the progress of your goal yet.",
      questionKey: null,
      facts: [],
      tickers: [],
      pushable: false,
    };
  }
  const p = round1(g.progressPct);
  const facts: MessageFact[] = [
    mf("f1", lang === "es" ? "Avance de la meta" : "Goal progress", p, "pct", i.today, "porty"),
    // Montos del usuario: privados (no van a la pantalla de bloqueo).
    mf("f2", lang === "es" ? "Ahorrado para la meta" : "Saved for the goal", g.savedUsd, "usd", i.today, "porty", { private: true }),
    mf("f3", lang === "es" ? "Monto objetivo" : "Target amount", g.targetUsd, "usd", i.today, "porty", { private: true }),
  ];
  let body = lang === "es"
    ? `Tu meta lleva ${pct(p, lang)} de su monto objetivo hoy.`
    : `Your goal is at ${pct(p, lang)} of its target amount today.`;
  const m = Math.max(0, Math.trunc(g.monthsRemaining));
  if (m > 0) {
    facts.push(mf("f4", lang === "es" ? "Meses hasta la fecha objetivo" : "Months until the target date", m, "months", i.today, "porty"));
    body += lang === "es"
      ? ` Quedan ${m} ${plural(m, "mes", "meses")} hasta tu fecha objetivo.`
      : ` There ${m === 1 ? "is" : "are"} ${m} ${plural(m, "month", "months")} left until your target date.`;
  } else {
    body += lang === "es" ? " Tu fecha objetivo ya llegó." : " Your target date has arrived.";
  }
  return { title, body, questionKey: TEMPLATE_RULES.goal_check.question, facts, tickers: [], pushable: true };
}

export function buildPlanCheck(i: Inputs, lang: Lang): Built {
  const d = i.drift;
  const title = lang === "es" ? "Tu plan de cartera, hoy" : "Your portfolio plan today";
  if (!d) {
    return {
      title,
      body: lang === "es"
        ? "Todavía no tenés un plan de cartera para revisar."
        : "You don't have a portfolio plan to review yet.",
      questionKey: null,
      facts: [],
      tickers: [],
      pushable: false,
    };
  }
  const thr = round1(d.thresholdPts);
  const dev = round1(d.maxDevPts);
  const facts: MessageFact[] = [
    mf("f1", lang === "es" ? "Tu umbral de desvío" : "Your drift threshold", thr, "pct", i.today, "porty"),
  ];
  const tickers: string[] = [];
  let body: string;
  if (d.top && dev >= thr) {
    const cur = round1(d.top.currentPct);
    const tgt = round1(d.top.targetPct);
    facts.push(
      mf("f2", lang === "es" ? `Peso de ${d.top.ticker}` : `${d.top.ticker} weight`, cur, "pct", i.today, "porty", { ticker: d.top.ticker }),
      mf("f3", lang === "es" ? `Objetivo de ${d.top.ticker}` : `${d.top.ticker} target`, tgt, "pct", i.today, "porty", { ticker: d.top.ticker }),
    );
    tickers.push(d.top.ticker);
    body = lang === "es"
      ? `Tu ${d.top.ticker} pesa ${pct(cur, lang)} hoy y tu plan de cartera dice ${pct(tgt, lang)}.`
      : `Your ${d.top.ticker} is ${pct(cur, lang)} of your portfolio today, and your plan says ${pct(tgt, lang)}.`;
  } else {
    facts.push(mf("f2", lang === "es" ? "Mayor desvío" : "Largest drift", dev, "pct", i.today, "porty"));
    body = lang === "es"
      ? `Tu mayor desvío contra tu plan de cartera es de ${pct(dev, lang)} hoy.`
      : `Your largest drift against your portfolio plan is ${pct(dev, lang)} today.`;
  }
  body += lang === "es"
    ? ` Tu umbral de desvío es de ${pct(thr, lang)}.`
    : ` Your drift threshold is ${pct(thr, lang)}.`;
  return { title, body, questionKey: TEMPLATE_RULES.plan_check.question, facts, tickers, pushable: true };
}

export function buildEarnings(i: Inputs, lang: Lang): Built {
  const e = i.earnings;
  if (!e) throw new Error("earnings_inputs_missing");
  const when = whenWordLoose(e.filedOn, i.today, lang);
  return {
    title: lang === "es" ? `Resultados de ${e.ticker}` : `${e.ticker} results`,
    body: lang === "es"
      ? `Tu ${e.ticker} presentó sus resultados trimestrales ${when}, según la SEC.`
      : `Your ${e.ticker} reported its quarterly results ${when}, according to the SEC.`,
    questionKey: TEMPLATE_RULES.earnings_recap.question,
    // La fecha de presentación es un hecho de calendario (kind date).
    facts: [
      mf("f1", lang === "es" ? `Presentación de ${e.ticker}` : `${e.ticker} filing`, Math.floor(Date.parse(`${e.filedOn}T00:00:00Z`) / 1000), "date", e.filedOn, "sec", {
        ticker: e.ticker,
      }),
    ],
    tickers: [e.ticker],
    pushable: true,
  };
}

/// Como `whenWord`, pero para un hecho viejo dice "esta semana" (la fecha
/// exacta no se escribe: sus números tendrían que estar en `facts`).
function whenWordLoose(day: Day, today: Day, lang: Lang): string {
  const diff = dayNum(today) - dayNum(day);
  if (diff <= 0) return lang === "es" ? "hoy" : "today";
  if (diff === 1) return lang === "es" ? "ayer" : "yesterday";
  if (diff <= 7) return lang === "es" ? "esta semana" : "this week";
  return lang === "es" ? "este mes" : "this month";
}

/// Texto de último recurso (si ni la plantilla pasó el filtro): no menciona
/// nada del usuario. Va solo a la bandeja.
export function buildGeneric(lang: Lang): Built {
  return {
    title: lang === "es" ? "Tu pedido de Porty" : "Your Porty request",
    body: lang === "es"
      ? "Se ejecutó uno de tus pedidos agendados. Abrí Porty para ver los datos."
      : "One of your scheduled requests ran. Open Porty to see the data.",
    questionKey: null,
    facts: [],
    tickers: [],
    pushable: false,
  };
}

export function questionFor(key: string | null, lang: Lang): string | null {
  return key ? questionText(key, lang) : null;
}

/// Arma el mensaje de una plantilla (menos `reminder`, que usa
/// `buildReminder`).
export function buildTemplate(template: Exclude<TemplateId, "reminder">, i: Inputs, lang: Lang): Built {
  switch (template) {
    case "weekly_recap":
      return buildWeekly(i, lang);
    case "ticker_check":
      return buildTickerCheck(i, lang);
    case "goal_check":
      return buildGoal(i, lang);
    case "plan_check":
      return buildPlanCheck(i, lang);
    case "earnings_recap":
      return buildEarnings(i, lang);
  }
}


// ── B1 · "Lo que se publicó sobre lo que se te movió" ────────────────────────

/// Mensaje de un movimiento grande de una tenencia. El texto es la plantilla
/// `push_big_move` de la app (sin montos, sin "fuerte", sin causa); los
/// titulares van aparte, textuales. Nunca hay prosa de un modelo acá.
export function buildWhyMoved(
  m: { ticker: string; changePct: number; asOf: Day },
  today: Day,
  lang: Lang,
  headlines: WhyHeadline[],
  aiOrdered: boolean,
): Built {
  const c = round1(m.changePct);
  const when = whenWord(m.asOf, today, lang);
  return {
    title: lang === "es" ? `${m.ticker} hoy` : `${m.ticker} today`,
    body: `${m.ticker} ${moveVerb(c, lang)} ${pct(c, lang)} ${when}.`,
    questionKey: "q_see_what_happened",
    facts: [
      mf("f1", lang === "es" ? `Cambio de ${m.ticker}` : `${m.ticker} change`, Math.abs(c), "pct", m.asOf, "yahoo", { ticker: m.ticker }),
    ],
    tickers: [m.ticker],
    pushable: true,
    variant: "why_moved",
    headlines: headlines.slice(0, 3),
    aiOrdered: headlines.length > 0 && aiOrdered,
    chips: [
      { kind: "sheet", sheet: "price_alert", prefill: { ticker: m.ticker }, label_key: "next_step_sheet_alert" },
      { kind: "open", route: "portfolio", label_key: "next_step_open_portfolio" },
    ],
  };
}


// ── B6 · ritmo de aportes a una meta (ola 3b) ────────────────────────────────

/// Aviso de que cambió el tramo de ritmo de una meta. Plantilla pura, sin
/// modelo. El texto es fijo (`push_goal_pace`): ni montos ni el nombre de la meta
/// (O5). Los montos de las últimas 4 semanas van como hechos `private` para que
/// la app arme `goal_pace_inbox`; el nombre lo pone la app buscándolo por el
/// `goal_id` del chip (nunca viaja en el mensaje).
export function buildGoalPace(
  g: { goalId: string; contributed28: number; needed28: number },
  today: Day,
  lang: Lang,
): Built {
  const r2 = (n: number) => Math.round(n * 100) / 100;
  return {
    title: GOAL_PACE_TITLE[lang],
    body: GOAL_PACE_TEXT[lang],
    questionKey: "q_see_goal_impact",
    facts: [
      mf("f1", lang === "es" ? "Aportado en las últimas 4 semanas" : "Contributed, last 4 weeks", r2(g.contributed28), "usd", today, "porty", { private: true }),
      mf("f2", lang === "es" ? "Necesario en el mismo período" : "Needed, same period", r2(g.needed28), "usd", today, "porty", { private: true }),
    ],
    tickers: [],
    pushable: true,
    variant: "goal_pace",
    chips: [{ kind: "sheet", sheet: "goal_contribution", prefill: { goal_id: g.goalId }, label_key: "next_step_sheet_goal_contribution" }],
  };
}
