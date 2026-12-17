// Plantillas deterministas de los pedidos agendados (F4a): cada texto tiene que
// pasar el filtro de compliance (forma "dato + contexto", números en facts con
// fecha, sin privados en el push) en español e inglés, y el plan que pide cada
// plantilla tiene que coincidir con la matriz de la app.
//
//   deno test --allow-env --allow-read tests/porty_agent_templates_test.ts

import { assert, assertEquals, assertMatch, assertNotMatch } from "jsr:@std/assert@1";
import { checkMessage, checkText, type Lang } from "../_shared/porty_agent/compliance.ts";
import {
  buildEarnings,
  buildGeneric,
  buildGoal,
  buildPlanCheck,
  buildReminder,
  buildTemplate,
  buildTickerCheck,
  buildWeekly,
  type Built,
  type Inputs,
  planAllows,
  TEMPLATE_IDS,
  TEMPLATE_RULES,
  toComplianceFacts,
  whenWord,
} from "../_shared/porty_agent/templates.ts";

const TODAY = "2026-12-09"; // miércoles

const inputs: Inputs = {
  today: TODAY,
  weekly: { positionsCount: 5, top: { ticker: "MELI", weightPct: 18.24 }, dayChangePct: 0.83, asOf: TODAY },
  tickers: [
    { ticker: "NVDA", price: 142.3, currency: "USD", changePct: 1.24, asOf: TODAY },
    { ticker: "AAPL", price: 210.1, currency: "USD", changePct: -0.4, asOf: "2026-12-08" },
    { ticker: "VOO", price: 520, currency: "USD", changePct: 0, asOf: "2026-12-04" },
  ],
  goal: { progressPct: 42.46, monthsRemaining: 18, savedUsd: 4246, targetUsd: 10000 },
  drift: { top: { ticker: "NVDA", currentPct: 22.14, targetPct: 18 }, maxDevPts: 4.14, thresholdPts: 3 },
  earnings: { ticker: "NVDA", filedOn: TODAY },
};

const langs: Lang[] = ["es", "en"];

function pushCheck(b: Built, lang: Lang) {
  return checkMessage({ title: b.title, body: b.body, questionKey: b.questionKey }, {
    surface: "push",
    lang,
    facts: toComplianceFacts(b.facts),
    userTickers: b.tickers,
  });
}

Deno.test("plantillas: cada texto con datos pasa compliance como push y como bandeja, en es y en", () => {
  for (const lang of langs) {
    for (const t of TEMPLATE_IDS) {
      if (t === "reminder") continue;
      const b = buildTemplate(t, inputs, lang);
      assert(b.pushable, `${t}/${lang} tendría que poder ir por push`);
      for (const surface of ["push", "inbox"] as const) {
        const r = checkMessage({ title: b.title, body: b.body, questionKey: b.questionKey }, {
          surface,
          lang,
          facts: toComplianceFacts(b.facts),
          userTickers: b.tickers,
        });
        assertEquals(r, { ok: true, rules: [] }, `${t}/${lang}/${surface}: "${b.title}" · "${b.body}"`);
      }
      assert(b.body.length <= 240, `${t}/${lang} pasa el tope del push`);
    }
  }
});

Deno.test("plantillas: variantes (sin pesos, meta vencida, desvío dentro del umbral, un solo ticker)", () => {
  const variants: [string, Inputs][] = [
    ["sin pesos", { ...inputs, weekly: { positionsCount: 1, top: null, dayChangePct: null, asOf: TODAY } }],
    ["meta sin meses", { ...inputs, goal: { progressPct: 100, monthsRemaining: 0, savedUsd: 1, targetUsd: 1 } }],
    ["una sola", { ...inputs, goal: { progressPct: 3.1, monthsRemaining: 1, savedUsd: 1, targetUsd: 1 } }],
    ["desvío chico", { ...inputs, drift: { top: { ticker: "NVDA", currentPct: 18.5, targetPct: 18 }, maxDevPts: 0.5, thresholdPts: 3 } }],
    ["un ticker", { ...inputs, tickers: [inputs.tickers![0]] }],
    ["sin precio", { ...inputs, tickers: [{ ticker: "NVDA", price: null, currency: null, changePct: 2, asOf: TODAY }] }],
    ["resultado de ayer", { ...inputs, earnings: { ticker: "NVDA", filedOn: "2026-12-08" } }],
    ["resultado viejo", { ...inputs, earnings: { ticker: "NVDA", filedOn: "2026-12-03" } }],
  ];
  for (const lang of langs) {
    for (const [name, i] of variants) {
      for (const t of TEMPLATE_IDS) {
        if (t === "reminder") continue;
        const b = buildTemplate(t, i, lang);
        if (!b.pushable) continue;
        assertEquals(pushCheck(b, lang), { ok: true, rules: [] }, `${name}/${t}/${lang}: ${b.body}`);
      }
    }
  }
});

Deno.test("plantillas: los números del texto salen de facts y el texto no trae montos privados", () => {
  const b = buildGoal(inputs, "es");
  // El ahorro y el objetivo son privados y no están en el texto.
  assertNotMatch(b.body, /4\.?246|10\.?000/);
  assert(b.facts.filter((f) => f.private).length === 2);
  assertMatch(b.body, /42,5 %/);
  const en = buildGoal(inputs, "en");
  assertMatch(en.body, /42\.5%/);
  // Un monto privado metido en el texto lo ataja R8 aunque el resto esté bien.
  const bad = { ...b, body: `Tu meta lleva 4.246 de su objetivo hoy.` };
  assert(!pushCheck(bad, "es").ok);
});

Deno.test("plantillas: sin datos, el texto es de bandeja (sin push) y pasa las reglas de contenido", () => {
  const empties: Built[] = [];
  for (const lang of langs) {
    empties.push(
      buildWeekly({ today: TODAY }, lang),
      buildTickerCheck({ today: TODAY, tickers: [] }, lang),
      buildGoal({ today: TODAY }, lang),
      buildPlanCheck({ today: TODAY }, lang),
      buildGeneric(lang),
    );
    for (const b of empties.slice(-5)) {
      assertEquals(b.pushable, false);
      assertEquals(b.questionKey, null);
      assertEquals(checkText(`${b.title}. ${b.body}`, { surface: "inbox", lang }), { ok: true, rules: [] }, b.body);
    }
  }
});

Deno.test("plantillas: el recordatorio sale con el prefijo y la nota va al detalle", () => {
  const r = buildReminder("Cargar el aporte de diciembre", "Son 200 dólares", "es");
  assertEquals(r.body, "Me pediste que te recuerde: Cargar el aporte de diciembre");
  assertEquals(r.detail, "Son 200 dólares");
  assertEquals(r.questionKey, null);
  assertEquals(buildReminder("x", "  ", "en").detail, null);
  assertEquals(buildReminder("Pay the fee", "", "en").body, "You asked me to remind you: Pay the fee");
});

Deno.test("plantillas: referencia de tiempo sin números", () => {
  assertEquals(whenWord(TODAY, TODAY, "es"), "hoy");
  assertEquals(whenWord("2026-12-08", TODAY, "en"), "yesterday");
  assertEquals(whenWord("2026-12-04", TODAY, "es"), "al cierre del viernes");
  assertEquals(whenWord("2026-12-04", TODAY, "en"), "as of Friday's close");
  assertEquals(whenWord("2026-10-01", TODAY, "es"), "este mes");
  assertEquals(buildEarnings(inputs, "es").facts[0].unit, "date");
});

Deno.test("plan: cada plantilla pide el plan de la matriz de la app", () => {
  // Espejo de lib/domain/subscription/plan_matrix.dart: goals y allocationPlan y
  // marketData en Premium, earnings en Gold, lo demás en Free.
  const expected = {
    reminder: "free",
    weekly_recap: "free",
    goal_check: "premium",
    plan_check: "premium",
    ticker_check: "premium",
    earnings_recap: "gold",
  } as const;
  for (const t of TEMPLATE_IDS) assertEquals(TEMPLATE_RULES[t].minTier, expected[t], t);
  assert(planAllows("free", "reminder") && planAllows("free", "weekly_recap"));
  assert(!planAllows("free", "goal_check") && !planAllows("free", "ticker_check"));
  assert(planAllows("premium", "plan_check") && !planAllows("premium", "earnings_recap"));
  assert(planAllows("gold", "earnings_recap"));
  // Plan desconocido: el más estricto.
  assert(!planAllows("vip", "goal_check") && planAllows("vip", "reminder"));
  // El recordatorio nunca usa modelo.
  assertEquals(TEMPLATE_RULES.reminder.model, false);
});
