// `goal_pace` v2 (ola 3b, B6) SIN red ni base: ritmo medido con aportes reales,
// aviso solo si cambió el tramo, primera medición en silencio (`watch.seen`),
// push sin montos ni nombre de meta (O5), sin modelo, y el re-chequeo de
// `notify-dispatch` para el texto fijo.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-net --allow-env --allow-read tests/porty_goal_pace_v2_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import { type AgentDeps, processHeartbeat } from "../porty-agent/handler.ts";
import type { AgentStore, FinishResult, HeartbeatItem } from "../porty-agent/store.ts";
import { type AgentGuard, CLOSED_GUARD, decide } from "../_shared/porty_agent/guard.ts";
import {
  evaluateAll,
  evaluateItem,
  type EvalEnv,
  type GoalRow,
  type HeartbeatContext,
  type WatchItem,
} from "../porty-agent/heartbeat.ts";
import type { QuoteLite } from "../porty-agent/checks.ts";
import { buildDelivery, reviewBuilt } from "../porty-agent/deliver.ts";
import { buildGoalPace } from "../_shared/porty_agent/templates.ts";
import { GOAL_PACE_TEXT, GOAL_PACE_TITLE, type Lang, realReturnNamed } from "../_shared/porty_agent/compliance.ts";
import { recheckPortyPush } from "../notify-dispatch/porty_recheck.ts";

const NOW = Date.parse("2026-12-09T15:00:00Z");
const TZ = "UTC";
const DAY = 86_400_000;
const GOAL = "00000000-0000-0000-0000-00000000a001";
/// Nombre de meta del usuario: no tiene que aparecer en ningún lado del mensaje ni del push.
const LABEL = "Divorcio";

const openGuard: AgentGuard = {
  ...CLOSED_GUARD,
  enabled: true,
  modelCalls: true,
  push: true,
  features: { episodes: true, followups: true, heartbeat: true, dreaming: true, evals: false },
  breakerOpen: false,
  breakers: { free: false, premium: false, gold: false },
};

const q = (price: number, changePct: number | null = 0): QuoteLite => ({ price, currency: "USD", changePct, regularMarketTime: NOW / 1000 });

const goalItem = (over: Partial<WatchItem> = {}): WatchItem => ({
  id: "i-goal",
  check_kind: "goal_pace",
  params: { goal_id: GOAL },
  cooldown_days: 7,
  last_fired_at: null,
  last_signal: null,
  ...over,
});

const goalRow = (over: Partial<GoalRow> = {}): GoalRow => ({
  id: GOAL,
  target_amount: 50000,
  target_date: "2027-12-09",
  created_on: "2026-06-09",
  currency: "USD",
  external_savings: 0,
  linked_tickers: [],
  contrib_28d: 150,
  contrib_count_90d: 2,
  monthly_needed: 400,
  ...over,
});

const ctxOf = (over: Partial<HeartbeatContext> = {}): HeartbeatContext => ({
  items: [goalItem()],
  goals: [goalRow()],
  alerts: [],
  holdings: [{ ticker: "NVDA", quantity: 10 }],
  goal_contributions: true,
  ...over,
});

const envOf = (ctx: HeartbeatContext, over: Partial<EvalEnv> = {}): EvalEnv => ({
  ctx,
  quotes: new Map([["NVDA", q(300, 0)]]),
  earnings: [],
  nowMs: NOW,
  timeZone: TZ,
  lang: "es",
  ...over,
});

// ── Tramos ───────────────────────────────────────────────────────────────────

Deno.test("goal_pace v2: tramos low (<0,5), mid (0,5-1) y met (>=1) sobre lo necesario en 28 días", () => {
  // 400 al mes -> 367,94 en 28 días (400 × 28 / 30,44).
  const sig = (contrib: number) => evaluateItem(goalItem(), envOf(ctxOf({ goals: [goalRow({ contrib_28d: contrib })] })))?.signature;
  assertEquals(sig(150), `goal_pace2:${GOAL}:low`);
  assertEquals(sig(183), `goal_pace2:${GOAL}:low`); // 183 / 367,94 = 0,497
  assertEquals(sig(184), `goal_pace2:${GOAL}:mid`); // 184 / 367,94 = 0,5001
  assertEquals(sig(367), `goal_pace2:${GOAL}:mid`);
  assertEquals(sig(368), `goal_pace2:${GOAL}:met`);
  assertEquals(sig(5000), `goal_pace2:${GOAL}:met`);
  // Retiros netos: el ritmo no baja de cero para el tramo, pero cuenta como low.
  assertEquals(sig(-80), `goal_pace2:${GOAL}:low`);
});

Deno.test("goal_pace v2: sin aportes en 90 días, sin aporte mensual, flag apagado o meta en otra moneda sigue el goal_pace de siempre", () => {
  // Meta con mucho atraso contra el tiempo (v1 avisa): firma `goal_pace:`.
  const v1 = (goal: Partial<GoalRow>, ctx: Partial<HeartbeatContext> = {}) =>
    evaluateItem(goalItem(), envOf(ctxOf({ goals: [goalRow({ created_on: "2026-01-09", ...goal })], ...ctx })));
  assert(v1({}) !== null && v1({})!.signature.startsWith("goal_pace2:"));
  for (const [name, s] of [
    ["sin aportes", v1({ contrib_count_90d: 0 })],
    ["sin aporte mensual", v1({ monthly_needed: null })],
    ["aporte mensual 0", v1({ monthly_needed: 0 })],
    ["flag apagado", v1({}, { goal_contributions: false })],
    ["flag ausente", v1({}, { goal_contributions: undefined })],
    ["contexto viejo sin campos", v1({ contrib_28d: undefined, contrib_count_90d: undefined, monthly_needed: undefined })],
  ] as const) {
    assert(s !== null, name);
    assert(s!.signature.startsWith(`goal_pace:${GOAL}:`), `${name}: ${s!.signature}`);
    assertEquals(s!.silent, undefined, name);
  }
  // Otra moneda: no hay goal_pace de ningún tipo.
  assertEquals(v1({ currency: "ARS" }), null);
});

// ── Solo avisa si cambió el tramo ────────────────────────────────────────────

Deno.test("evaluateAll: primera medición -> silenciosa (se anota la firma, no cuenta como aviso)", () => {
  for (const last of [null, "goal_pace:" + GOAL + ":15", "goal_pace2:otra-meta:low"]) {
    const ev = evaluateAll(envOf(ctxOf({ items: [goalItem({ last_signal: last })] })));
    assertEquals(ev.signals.length, 0, String(last));
    assertEquals(ev.suppressed, 0, String(last));
    assertEquals(ev.seen, [{ id: "i-goal", signal: `goal_pace2:${GOAL}:low` }], String(last));
  }
  // La primera medición se anota aunque el ítem esté en cooldown (no es un aviso).
  const cd = evaluateAll(envOf(ctxOf({ items: [goalItem({ last_fired_at: new Date(NOW - DAY).toISOString() })] })));
  assertEquals(cd.seen.length, 1);
});

Deno.test("evaluateAll: mismo tramo -> nada; cambió el tramo -> un mensaje goal_pace", () => {
  const same = evaluateAll(envOf(ctxOf({ items: [goalItem({ last_signal: `goal_pace2:${GOAL}:low` })] })));
  assertEquals([same.signals.length, same.seen.length, same.suppressed], [0, 0, 1]);

  const changed = evaluateAll(envOf(ctxOf({ items: [goalItem({ last_signal: `goal_pace2:${GOAL}:mid` })] })));
  assertEquals(changed.signals.length, 1);
  assertEquals(changed.seen.length, 0);
  assertEquals(changed.signals[0].signature, `goal_pace2:${GOAL}:low`);
  assertEquals(changed.signals[0].built.variant, "goal_pace");
  assertEquals(changed.signals[0].built.chips, [{
    kind: "sheet",
    sheet: "goal_contribution",
    prefill: { goal_id: GOAL },
    label_key: "next_step_sheet_goal_contribution",
  }]);

  // Mejoró (low -> met) también cambia el tramo: se avisa con el mismo texto neutro.
  const up = evaluateAll(envOf(ctxOf({
    items: [goalItem({ last_signal: `goal_pace2:${GOAL}:low` })],
    goals: [goalRow({ contrib_28d: 400 })],
  })));
  assertEquals(up.signals[0].signature, `goal_pace2:${GOAL}:met`);

  // En cooldown, el cambio de tramo espera (y no se anota: avisará cuando pase).
  const cd = evaluateAll(envOf(ctxOf({
    items: [goalItem({ last_signal: `goal_pace2:${GOAL}:mid`, last_fired_at: new Date(NOW - 2 * DAY).toISOString() })],
  })));
  assertEquals([cd.signals.length, cd.seen.length, cd.suppressed], [0, 0, 1]);
});

// ── Mensaje: sin montos ni nombre en el texto ni en el push ───────────────────

Deno.test("buildGoalPace: texto fijo aprobado, sin dígitos ni nombre; los montos van como hechos privados", () => {
  for (const lang of ["es", "en"] as Lang[]) {
    const b = buildGoalPace({ goalId: GOAL, contributed28: 150, needed28: 367.9369 }, "2026-12-09", lang);
    assertEquals(b.title, GOAL_PACE_TITLE[lang]);
    assertEquals(b.body, GOAL_PACE_TEXT[lang]);
    assertEquals(b.questionKey, "q_see_goal_impact");
    assertEquals(b.facts.map((f) => [f.id, f.value, f.unit, f.private]), [["f1", 150, "usd", true], ["f2", 367.94, "usd", true]]);
    assertEquals(b.tickers, []);
    const text = `${b.title} ${b.body}`;
    assert(!/\d/.test(text) && !text.includes(LABEL) && !/atrasad|behind/i.test(text), text);
    assertEquals(reviewBuilt(b, lang, "heartbeat"), null);
    // El texto es el literal de la revisión (O5).
    assertEquals(
      b.body,
      lang === "es"
        ? "Cambió el ritmo de aportes de tu meta. ¿Querés ver el detalle?"
        : "The pace of contributions to your goal changed. Want to see the details?",
    );
  }
});

Deno.test("reviewBuilt: un texto de goal_pace con montos, nombre o 'atrasado' no sale", () => {
  const base = buildGoalPace({ goalId: GOAL, contributed28: 150, needed28: 400 }, "2026-12-09", "es");
  for (const body of [
    "Tu meta Casa: aportaste US$ 150.",
    `Tu meta ${LABEL}: cambió el ritmo.`,
    "Te atrasaste con tu meta Casa.",
    "Cambió el ritmo de aportes de tu meta. ¿Querés ver el detalle? Aportaste US$ 150.",
  ]) assertEquals(reviewBuilt({ ...base, body }, "es", "heartbeat"), "compliance_block", body);
});

// ── Runner ───────────────────────────────────────────────────────────────────

class Store {
  g: AgentGuard | null = openGuard;
  pushBudgetOk = true;
  ctx: HeartbeatContext = ctxOf();
  delivered: { message: Record<string, unknown>; push: Record<string, unknown> | null }[] = [];
  finished: FinishResult[] = [];
  spent = 0;
  decision(_u: string, feature: "followups" | "heartbeat" = "followups") {
    return Promise.resolve(decide(this.g, { spentMonthUsd: 0, capUsd: 0.1, ok: true, tier: "gold", aiConsent: true }, feature));
  }
  heartbeatContext() {
    return Promise.resolve(this.ctx);
  }
  heartbeatPushOk() {
    return Promise.resolve(this.pushBudgetOk);
  }
  heartbeatModelOk() {
    return Promise.resolve(true);
  }
  spend() {
    this.spent++;
    return Promise.resolve();
  }
  deliver(_r: string, message: Record<string, unknown>, push: Record<string, unknown> | null) {
    this.delivered.push({ message, push });
    return Promise.resolve({ messageId: "m1", pushed: push !== null });
  }
  finish(_r: string, result: FinishResult) {
    this.finished.push(result);
    return Promise.resolve();
  }
}

let llmCalls = 0;
const deps = (): AgentDeps =>
  ({
    db: null as never,
    authenticate: () => Promise.resolve(null),
    fetch: () => {
      llmCalls++;
      return Promise.reject(new Error("goal_pace no usa modelo"));
    },
    env: (n: string) => ({ CRON_SECRET: "s3cret", OPENAI_API_KEY: "sk-test" } as Record<string, string>)[n],
    now: () => NOW,
    background: () => {},
    quotes: () => Promise.resolve(new Map([["NVDA", q(300, 0)]])),
    releases: () => Promise.resolve([]),
  }) as AgentDeps;

const hb = (over: Partial<HeartbeatItem> = {}): HeartbeatItem => ({
  run_id: "hb-1",
  user_id: "u1",
  kind: "heartbeat",
  due_at: "2026-12-09T08:30:00Z",
  attempt: 1,
  tier: "gold",
  timezone: TZ,
  cadence: "daily",
  locale: "es",
  show_amounts: false,
  proactive_push: true,
  ...over,
});

const run = (s: Store, item = hb()) => processHeartbeat(s as unknown as AgentStore, deps(), item);

Deno.test("runner: primera medición -> corrida silenciosa con watch.seen, sin mensaje, sin push, sin modelo, sin 'fired'", async () => {
  llmCalls = 0;
  const s = new Store();
  assertEquals(await run(s), "silent");
  assertEquals(s.delivered.length, 0);
  assertEquals([llmCalls, s.spent], [0, 0]);
  const r = s.finished[0];
  assertEquals(r.status, "silent");
  assertEquals(r.watch?.fired, undefined);
  assertEquals(r.watch?.seen, [{ id: "i-goal", signal: `goal_pace2:${GOAL}:low` }]);
});

Deno.test("runner: cambió el tramo -> un mensaje goal_pace, push literal sin montos ni nombre, sin modelo", async () => {
  llmCalls = 0;
  const s = new Store();
  s.ctx = ctxOf({ items: [goalItem({ last_signal: `goal_pace2:${GOAL}:mid` })] });
  assertEquals(await run(s), "delivered");
  assertEquals([llmCalls, s.spent], [0, 0]);
  assertEquals(s.delivered.length, 1);
  const { message, push } = s.delivered[0];
  assertEquals(message.variant, "goal_pace");
  assertEquals(message.body, GOAL_PACE_TEXT.es);
  assertEquals(message.detail, null);
  assertEquals(message.question_key, "q_see_goal_impact");
  // Hechos de montos: privados; el nombre no está en ninguna columna del mensaje.
  const facts = message.facts as { id: string; value: number; private: boolean }[];
  assertEquals(facts.map((f) => [f.id, f.value, f.private]), [["f1", 150, true], ["f2", 367.94, true]]);
  assert(!JSON.stringify(message).includes(LABEL));
  assertEquals(message.headlines, undefined);
  // Push: texto fijo, sin dígitos ni nombre; la plantilla es la que re-chequea notify-dispatch.
  assert(push !== null);
  assertEquals(push.title, GOAL_PACE_TITLE.es);
  assertEquals(push.body, "Cambió el ritmo de aportes de tu meta. ¿Querés ver el detalle?");
  assert(!/\d/.test(`${push.title} ${push.body}`) && !JSON.stringify(push).includes(LABEL));
  assertEquals(push.template, "goal_pace");
  assertEquals(push.tickers, []);
  assert((push.facts as { private?: boolean }[]).every((f) => f.private === true));
  // notify-dispatch lo deja salir tal cual lo armó el runner...
  assertEquals(recheckPortyPush({ ...push, lang: "es" }), { ok: true, rules: [] });
  // ...y la firma queda anotada como aviso.
  assertEquals(s.finished[0].watch?.fired, { id: "i-goal", signal: `goal_pace2:${GOAL}:low` });
});

Deno.test("runner: en inglés sale el texto fijo en inglés", async () => {
  const s = new Store();
  s.ctx = ctxOf({ items: [goalItem({ last_signal: `goal_pace2:${GOAL}:mid` })] });
  await run(s, hb({ locale: "en" }));
  const { message, push } = s.delivered[0];
  assertEquals(message.body, GOAL_PACE_TEXT.en);
  assertEquals(push?.body, GOAL_PACE_TEXT.en);
  assertEquals(recheckPortyPush({ ...push, lang: "en" }), { ok: true, rules: [] });
});

Deno.test("runner: tope semanal agotado -> bandeja sin push (heredado) y sin modelo", async () => {
  llmCalls = 0;
  const s = new Store();
  s.pushBudgetOk = false;
  s.ctx = ctxOf({ items: [goalItem({ last_signal: `goal_pace2:${GOAL}:mid` })] });
  assertEquals(await run(s), "degraded");
  assertEquals(s.delivered.length, 1);
  assertEquals(s.delivered[0].push, null);
  assertEquals(s.finished[0].reason, "push_budget");
  assertEquals(llmCalls, 0);
});

Deno.test("runner: sin opt-in de push, solo bandeja", async () => {
  const s = new Store();
  s.ctx = ctxOf({ items: [goalItem({ last_signal: `goal_pace2:${GOAL}:mid` })] });
  await run(s, hb({ proactive_push: false }));
  assertEquals(s.delivered.length, 1);
  assertEquals(s.delivered[0].push, null);
});

Deno.test("runner: la firma silenciosa de una meta viaja junto al aviso de otra señal", async () => {
  const s = new Store();
  s.ctx = ctxOf({
    items: [
      goalItem(),
      { id: "i-move", check_kind: "big_move", params: { threshold: 5 }, cooldown_days: 7, last_fired_at: null, last_signal: null },
    ],
  });
  // Un movimiento fuerte de NVDA: sale ese aviso y la meta queda anotada.
  const d = deps();
  d.quotes = () => Promise.resolve(new Map([["NVDA", q(300, 6)]]));
  const out = await processHeartbeat(s as unknown as AgentStore, d, hb({ proactive_push: false }));
  assert(out === "delivered" || out === "degraded", out);
  assertEquals(s.delivered.length, 1);
  assertEquals(s.finished[0].watch?.fired?.id, "i-move");
  assertEquals(s.finished[0].watch?.seen, [{ id: "i-goal", signal: `goal_pace2:${GOAL}:low` }]);
});

// ── notify-dispatch: re-chequeo del texto fijo ───────────────────────────────

Deno.test("recheckPortyPush goal_pace: solo el texto aprobado, sin tickers", () => {
  const ok = { template: "goal_pace", title: GOAL_PACE_TITLE.es, body: GOAL_PACE_TEXT.es, lang: "es", facts: [], tickers: [] };
  assertEquals(recheckPortyPush(ok), { ok: true, rules: [] });
  // Montos o nombre en el cuerpo.
  assertEquals(recheckPortyPush({ ...ok, body: "Tu meta Casa: aportaste US$ 150." }).ok, false);
  assertEquals(recheckPortyPush({ ...ok, body: `Tu meta ${LABEL}: cambió el ritmo.` }).ok, false);
  assertEquals(recheckPortyPush({ ...ok, title: `Tu meta ${LABEL}` }).ok, false);
  assertEquals(recheckPortyPush({ ...ok, body: "Te atrasaste con tu meta Casa." }).ok, false);
  assertEquals(recheckPortyPush({ ...ok, tickers: ["VOO"] }).ok, false);
  // La misma frase con otra plantilla no pasa por el camino fijo (forma de dato).
  assertEquals(recheckPortyPush({ ...ok, template: "heartbeat" }).ok, false);
});

// ── Chequeo de nombre (O1/T5) ────────────────────────────────────────────────

Deno.test("realReturnNamed: 'real' y 'de verdad' no se usan para el rendimiento por precio", () => {
  for (const t of ["Tu rendimiento real es 9 %.", "¿Cuánto ganaste de verdad?", "Your real return is 9%.", "How much you really made.", "Tus RENDIMIENTOS REALES"]) {
    assert(realReturnNamed(t), t);
  }
  for (const t of [
    "Tu cartera ganó 9 % por precio entre 03/2025 y hoy (calculado sobre el 85 % de tu cartera).",
    "Rendimiento por precio: 9 %.",
    "Your price-only performance is 9%.",
    "Aportaste 150 de los 400 previstos.",
  ]) assert(!realReturnNamed(t), t);
  // El "retorno real esperado" de la simulación de metas queda exento.
  const note = "Simulación con un retorno real esperado de 5 %. No es una garantía.";
  assert(!realReturnNamed(`Tu meta lleva 40 %. ${note}`, "es", { goalPlanNote: note }));
});

Deno.test("reviewBuilt: un aviso que llama 'real' al rendimiento no sale", () => {
  const b = { title: "Tu rendimiento, hoy", body: "Tu rendimiento real es 9 % hoy.", questionKey: null, facts: [], tickers: [], pushable: false };
  assertEquals(reviewBuilt(b, "es", "heartbeat"), "compliance_block");
  const e = buildDelivery(buildGoalPace({ goalId: GOAL, contributed28: 1, needed28: 2 }, "2026-12-09", "es"), "es", "goal_pace", null, true);
  assertEquals(e.push?.template, "goal_pace");
});
