// Heartbeat de porty-agent (F4b) SIN red ni base: checks por `check_kind` (puros)
// y el runner con store, cotizaciones y modelo falsos. Cubre que sin señal no
// se manda nada ni se gasta, el cupo de avisos proactivos, el tope de gasto, el
// re-filtro de compliance y que un solo mensaje sale por corrida.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-net --allow-env --allow-read tests/porty_heartbeat_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import { type AgentDeps, handle, processHeartbeat } from "../porty-agent/handler.ts";
import type { AgentStore, FinishResult, HeartbeatItem } from "../porty-agent/store.ts";
import { type AgentGuard, CLOSED_GUARD, decide } from "../_shared/porty_agent/guard.ts";
import { FALLBACK_PRICE } from "../_shared/porty_agent/pricing.ts";
import {
  type AlertRow,
  buildAlertNear,
  buildConcentration,
  buildEarningsSoon,
  evaluateAll,
  evaluateItem,
  type EvalEnv,
  type GoalRow,
  type HeartbeatContext,
  type WatchItem,
} from "../porty-agent/heartbeat.ts";
import type { QuoteLite } from "../porty-agent/checks.ts";
import { reviewBuilt } from "../porty-agent/deliver.ts";
import type { Lang } from "../_shared/porty_agent/compliance.ts";

const NOW = Date.parse("2026-12-09T15:00:00Z");
const TZ = "UTC";
const DAY = 86_400_000;

const openGuard: AgentGuard = {
  ...CLOSED_GUARD,
  enabled: true,
  modelCalls: true,
  push: true,
  features: { episodes: true, followups: true, heartbeat: true, dreaming: true, evals: false },
  breakerOpen: false,
  breakers: { free: false, premium: false, gold: false },
};

const q = (price: number, changePct: number | null = 0): QuoteLite => ({
  price,
  currency: "USD",
  changePct,
  regularMarketTime: NOW / 1000,
});

const watch = (kind: WatchItem["check_kind"], params: WatchItem["params"] = {}, over: Partial<WatchItem> = {}): WatchItem => ({
  id: `i-${kind}-${JSON.stringify(params)}`,
  check_kind: kind,
  params,
  cooldown_days: 7,
  last_fired_at: null,
  last_signal: null,
  ...over,
});

const ctxOf = (over: Partial<HeartbeatContext> = {}): HeartbeatContext => ({
  items: [],
  goals: [],
  alerts: [],
  holdings: [{ ticker: "NVDA", quantity: 10 }, { ticker: "AAPL", quantity: 10 }],
  ...over,
});

const envOf = (ctx: HeartbeatContext, quotes: Record<string, QuoteLite>, over: Partial<EvalEnv> = {}): EvalEnv => ({
  ctx,
  quotes: new Map(Object.entries(quotes)),
  earnings: [],
  nowMs: NOW,
  timeZone: TZ,
  lang: "es",
  ...over,
});

/// Todo texto que sale pasa el filtro de la bandeja (es y en).
function assertCompliant(built: ReturnType<typeof buildAlertNear>) {
  for (const lang of ["es", "en"] as Lang[]) {
    assertEquals(reviewBuilt(built, lang, "heartbeat"), null, `${lang}: ${built.title} / ${built.body}`);
  }
}

// ── Chequeos por check_kind ──────────────────────────────────────────────────

Deno.test("concentration: dispara con el peso >= umbral y al menos 2 posiciones", () => {
  const ctx = ctxOf();
  const it = watch("concentration", { threshold: 40 });
  // NVDA 10 x 300 = 3000; AAPL 10 x 100 = 1000 -> 75 %
  const s = evaluateItem(it, envOf(ctx, { NVDA: q(300), AAPL: q(100) }));
  assert(s);
  assertEquals(s.kind, "concentration");
  assert(s.built.body.includes("NVDA") && s.built.body.includes("75,0 %"), s.built.body);
  assertEquals(s.signature, "concentration:NVDA:75");
  // Debajo del umbral: nada.
  assertEquals(evaluateItem(watch("concentration", { threshold: 80 }), envOf(ctx, { NVDA: q(300), AAPL: q(100) })), null);
  // Una sola posición: 100 % es trivial.
  assertEquals(
    evaluateItem(it, envOf(ctxOf({ holdings: [{ ticker: "NVDA", quantity: 5 }] }), { NVDA: q(300) })),
    null,
  );
  // Sin cotizaciones: nada (no se adivina).
  assertEquals(evaluateItem(it, envOf(ctx, {})), null);
  const lang = evaluateItem(it, envOf(ctx, { NVDA: q(300), AAPL: q(100) }, { lang: "en" }));
  assert(lang?.built.body.includes("Your NVDA is 75.0%"));
});

Deno.test("big_move: solo posiciones, umbral inclusive, el movimiento más grande", () => {
  const ctx = ctxOf();
  const it = watch("big_move", { threshold: 5 });
  assertEquals(evaluateItem(it, envOf(ctx, { NVDA: q(300, 4.9), AAPL: q(100, -4.99) })), null);
  const s = evaluateItem(it, envOf(ctx, { NVDA: q(300, 5), AAPL: q(100, -7.2) }));
  assert(s);
  assertEquals(s.signature, "big_move:AAPL:2026-12-09:down");
  assert(s.built.body.includes("AAPL") && s.built.body.includes("bajó"), s.built.body);
  // Con ticker: solo ese.
  const only = evaluateItem(watch("big_move", { ticker: "NVDA", threshold: 5 }), envOf(ctx, { NVDA: q(300, 5.1), AAPL: q(100, -9) }));
  assertEquals(only?.signature, "big_move:NVDA:2026-12-09:up");
  // Un ticker que no es posición no dispara big_move.
  assertEquals(evaluateItem(watch("big_move", { ticker: "TSLA", threshold: 5 }), envOf(ctx, { TSLA: q(200, 12) })), null);
  // Cotización sin variación: nada.
  assertEquals(evaluateItem(it, envOf(ctx, { NVDA: q(300, null), AAPL: q(100, null) })), null);
});

Deno.test("topic_move: cualquier ticker que sigue, aunque no lo tenga", () => {
  const ctx = ctxOf();
  const it = watch("topic_move", { ticker: "TSLA", threshold: 5 });
  assertEquals(evaluateItem(it, envOf(ctx, { TSLA: q(200, 4) })), null);
  const s = evaluateItem(it, envOf(ctx, { TSLA: q(200, 6.5) }));
  assert(s);
  assertEquals(s.signature, "topic_move:TSLA:2026-12-09:up");
  assertEquals(s.priority > 2, true);
  assertEquals(evaluateItem(watch("topic_move", {}), envOf(ctx, { TSLA: q(200, 20) })), null);
});

Deno.test("alert_near: cerca (<= 3 %) y sin cruzar; pct_up usa el precio de referencia", () => {
  const alerts: AlertRow[] = [
    { id: "a1", symbol: "NVDA", condition: "above", target: 300, reference_price: null },
    { id: "a2", symbol: "AAPL", condition: "pct_down", target: 10, reference_price: 200 }, // objetivo 180
  ];
  const ctx = ctxOf({ alerts });
  const it = watch("alert_near");
  // NVDA 294 -> 2 % del objetivo 300; AAPL 150 -> ya cruzó (no es "cerca").
  const s = evaluateItem(it, envOf(ctx, { NVDA: q(294), AAPL: q(150) }));
  assert(s);
  assertEquals(s.signature, "alert_near:a1");
  assert(s.built.body.includes("2,0 %"), s.built.body);
  // Lejos: nada. Ya cruzó: nada (la alerta misma avisa).
  assertEquals(evaluateItem(it, envOf(ctx, { NVDA: q(250), AAPL: q(150) })), null);
  assertEquals(evaluateItem(it, envOf(ctx, { NVDA: q(310), AAPL: q(150) })), null);
  // pct_down: objetivo 180; AAPL 183 -> 1,7 % arriba del objetivo.
  const p = evaluateItem(watch("alert_near", { ticker: "AAPL" }), envOf(ctx, { NVDA: q(294), AAPL: q(183) }));
  assertEquals(p?.signature, "alert_near:a2");
  assert(p?.built.body.includes("1,7 %"), p?.built.body);
  // Filtro por ticker.
  assertEquals(evaluateItem(watch("alert_near", { ticker: "AAPL" }), envOf(ctx, { NVDA: q(294), AAPL: q(150) })), null);
});

Deno.test("plan_drift: dispara con el desvío del propio plan; sin plan, nada", () => {
  const plan = { targets: { NVDA: 50, AAPL: 50 }, drift_threshold: 10 };
  const it = watch("plan_drift");
  // NVDA 75 % vs 50 % objetivo -> 25 puntos > 10.
  const s = evaluateItem(it, envOf(ctxOf({ plan }), { NVDA: q(300), AAPL: q(100) }));
  assert(s);
  assertEquals(s.kind, "plan_drift");
  assertEquals(s.signature, "plan_drift:AAPL:25"); // empate de desvío: el primero por ticker
  // Dentro del umbral: nada.
  assertEquals(evaluateItem(it, envOf(ctxOf({ plan }), { NVDA: q(100), AAPL: q(100) })), null);
  assertEquals(evaluateItem(it, envOf(ctxOf({ plan: null }), { NVDA: q(300), AAPL: q(100) })), null);
});

Deno.test("goal_pace: avance 15 puntos o más por debajo del tiempo transcurrido", () => {
  const goal: GoalRow = {
    id: "g1",
    target_amount: 10_000,
    target_date: "2027-12-09",
    created_on: "2026-06-09", // pasaron 183 de 548 días (33,4 %)
    currency: "USD",
    external_savings: 1000, // 10 %
    linked_tickers: ["NVDA"],
  };
  const ctx = ctxOf({ goals: [goal], holdings: [{ ticker: "NVDA", quantity: 1 }] });
  const it = watch("goal_pace", { goal_id: "g1" });
  const s = evaluateItem(it, envOf(ctx, { NVDA: q(500) })); // ahorrado 1500 -> 15 %: brecha 18,4
  assert(s);
  assertEquals(s.signature, "goal_pace:g1:15");
  assert(s.built.body.includes("15,0 %"), s.built.body);
  // Avance al día (30 %): nada.
  assertEquals(evaluateItem(it, envOf(ctx, { NVDA: q(2000) })), null);
  // Meta de otra moneda o inexistente: nada.
  assertEquals(evaluateItem(it, envOf(ctxOf({ goals: [{ ...goal, currency: "ARS" }] }), { NVDA: q(500) })), null);
  assertEquals(evaluateItem(watch("goal_pace", { goal_id: "otra" }), envOf(ctx, { NVDA: q(500) })), null);
  // Recién creada (menos de 10 % del tramo): no hay ritmo que medir.
  const fresh = ctxOf({ goals: [{ ...goal, created_on: "2026-12-01" }], holdings: [] });
  assertEquals(evaluateItem(it, envOf(fresh, {})), null);
});

Deno.test("earnings_soon: solo resultados estimados de la cartera (o del ticker)", () => {
  const ctx = ctxOf();
  const earnings = [{ ticker: "NVDA", date: "2026-12-11" }, { ticker: "TSLA", date: "2026-12-10" }];
  const s = evaluateItem(watch("earnings_soon"), envOf(ctx, {}, { earnings }));
  assert(s);
  assertEquals(s.signature, "earnings_soon:NVDA:2026-12-11");
  assert(s.built.body.includes("estimados") && s.built.body.includes("según la SEC"), s.built.body);
  // TSLA no es posición: solo con ticker explícito.
  assertEquals(evaluateItem(watch("earnings_soon"), envOf(ctx, {}, { earnings: [earnings[1]] })), null);
  assertEquals(evaluateItem(watch("earnings_soon", { ticker: "TSLA" }), envOf(ctx, {}, { earnings: [earnings[1]] }))?.signature, "earnings_soon:TSLA:2026-12-10");
  assertEquals(evaluateItem(watch("earnings_soon"), envOf(ctx, {})), null);
});

Deno.test("los textos de cada chequeo pasan el filtro de compliance (es y en)", () => {
  const ctx = ctxOf({
    plan: { targets: { NVDA: 50, AAPL: 50 }, drift_threshold: 10 },
    alerts: [{ id: "a1", symbol: "NVDA", condition: "above", target: 300, reference_price: null }],
    goals: [{
      id: "g1", target_amount: 100_000, target_date: "2027-12-09", created_on: "2026-06-09",
      currency: "USD", external_savings: 1000, linked_tickers: ["NVDA"],
    }],
  });
  const kinds: WatchItem[] = [
    watch("concentration"), watch("big_move"), watch("topic_move", { ticker: "NVDA" }),
    watch("alert_near"), watch("plan_drift"), watch("goal_pace", { goal_id: "g1" }), watch("earnings_soon"),
  ];
  const quotes = { NVDA: q(294, 6), AAPL: q(100, -6) };
  for (const lang of ["es", "en"] as Lang[]) {
    for (const it of kinds) {
      const s = evaluateItem(it, envOf(ctx, quotes, { lang, earnings: [{ ticker: "NVDA", date: "2026-12-11" }] }));
      assert(s, `${it.check_kind} ${lang} no disparó`);
      assertEquals(reviewBuilt(s.built, lang, "heartbeat"), null, `${it.check_kind} ${lang}: ${s.built.title} / ${s.built.body}`);
    }
  }
  assertCompliant(buildConcentration({ ticker: "NVDA", weightPct: 61.34 }, 40, "2026-12-09", "2026-12-09", "es"));
  assertCompliant(buildEarningsSoon("NVDA", "2026-12-11", "2026-12-09", "en"));
});

// ── Cooldown, firma y prioridad ──────────────────────────────────────────────

Deno.test("cooldown y firma repetida suprimen; vencido el cooldown con otra firma, vuelve", () => {
  const ctx = ctxOf();
  const quotes = { NVDA: q(300, 6), AAPL: q(100, 0) };
  const base = watch("big_move", { threshold: 5 });
  const run = (it: WatchItem) => evaluateAll(envOf({ ...ctx, items: [it] }, quotes));

  assertEquals(run(base).signals.length, 1);
  // Avisó hace 2 días (cooldown 7): suprimido.
  const recent = run({ ...base, last_fired_at: new Date(NOW - 2 * DAY).toISOString() });
  assertEquals([recent.signals.length, recent.suppressed], [0, 1]);
  // Venció el cooldown pero es la misma firma: suprimido.
  const same = run({ ...base, last_fired_at: new Date(NOW - 9 * DAY).toISOString(), last_signal: "big_move:NVDA:2026-12-09:up" });
  assertEquals([same.signals.length, same.suppressed], [0, 1]);
  // Venció y la firma cambió: avisa.
  const changed = run({ ...base, last_fired_at: new Date(NOW - 9 * DAY).toISOString(), last_signal: "big_move:NVDA:2026-12-02:up" });
  assertEquals(changed.signals.length, 1);
  // Con cooldown de 1 día, avisó hace 25 h y otra firma: avisa.
  assertEquals(run({ ...base, cooldown_days: 1, last_fired_at: new Date(NOW - 25 * 3600_000).toISOString() }).signals.length, 1);
});

Deno.test("evaluateAll: la señal más importante va primero y un ítem roto no frena a los demás", () => {
  const ctx = ctxOf({
    items: [
      watch("concentration", { threshold: 40 }),
      watch("big_move", { threshold: 5 }),
      watch("alert_near"),
    ],
    alerts: [{ id: "a1", symbol: "NVDA", condition: "above", target: 305, reference_price: null }],
  });
  const ev = evaluateAll(envOf(ctx, { NVDA: q(300, 6), AAPL: q(100, 0) }));
  assertEquals(ev.signals.map((s) => s.kind), ["alert_near", "big_move", "concentration"]);
  assertEquals(ev.checked.length, 3);
  // Un ítem que lanza (params rotos) se ignora.
  const broken = { ...watch("goal_pace", { goal_id: "g" }), params: null as never };
  const ev2 = evaluateAll(envOf({ ...ctx, items: [broken, ...ctx.items] }, { NVDA: q(300, 6), AAPL: q(100, 0) }));
  assertEquals(ev2.signals.length, 3);
});

// ── Runner ───────────────────────────────────────────────────────────────────

class HbStore implements AgentStore {
  g: AgentGuard | null = openGuard;
  budgetOk = true;
  pushBudgetOk = true;
  modelBudgetOk = true;
  outcomesCalls?: number;
  ctx: HeartbeatContext = ctxOf();
  claimed: HeartbeatItem[] = [];
  delivered: { runId: string; message: any; push: any }[] = [];
  finished: { runId: string; result: FinishResult }[] = [];
  spent: number[] = [];
  contextCalls = 0;
  guard() {
    return Promise.resolve(this.g);
  }
  decision(_u: string, feature: "followups" | "heartbeat" = "followups") {
    return Promise.resolve(decide(this.g, { spentMonthUsd: 0, capUsd: 0.1, ok: this.budgetOk, tier: "gold", aiConsent: true }, feature));
  }
  claim() {
    return Promise.resolve([]);
  }
  eventSchedules() {
    return Promise.resolve([]);
  }
  claimEvent() {
    return Promise.resolve(null);
  }
  userFacts() {
    return Promise.resolve({});
  }
  followupPushOk() {
    return Promise.resolve(true);
  }
  claimHeartbeat() {
    const x = this.claimed;
    this.claimed = [];
    return Promise.resolve(x);
  }
  heartbeatContext() {
    this.contextCalls++;
    return Promise.resolve(this.ctx);
  }
  heartbeatPushOk() {
    return Promise.resolve(this.pushBudgetOk);
  }
  heartbeatModelOk() {
    return Promise.resolve(this.modelBudgetOk);
  }
  attributeOutcomes() {
    this.outcomesCalls = (this.outcomesCalls ?? 0) + 1;
    return Promise.resolve(0);
  }
  claimDream() {
    return Promise.resolve([]);
  }
  dreamApply() {
    return Promise.reject(new Error("no dream here"));
  }
  dreamFinish() {
    return Promise.resolve();
  }
  evalCollect() {
    return Promise.resolve(0);
  }
  evalPending() {
    return Promise.resolve([]);
  }
  evalRecord() {
    return Promise.resolve(true);
  }
  price() {
    return Promise.resolve(FALLBACK_PRICE);
  }
  spend(_r: string, _m: string, _u: any, cost: number) {
    this.spent.push(cost);
    return Promise.resolve();
  }
  deliver(runId: string, message: any, push: any) {
    this.delivered.push({ runId, message, push });
    return Promise.resolve({ messageId: "m1", pushed: push !== null });
  }
  finish(runId: string, result: FinishResult) {
    this.finished.push({ runId, result });
    return Promise.resolve();
  }
}

let llmCalls = 0;
let quoteCalls = 0;
let llmBody = '{"detail":"NVDA cotizó en 300 y subió 6 % hoy."}';
function depsFor(over: Partial<AgentDeps> = {}): AgentDeps {
  return {
    db: null as never,
    authenticate: () => Promise.resolve(null),
    fetch: () => {
      llmCalls++;
      return Promise.resolve(
        new Response(JSON.stringify({
          choices: [{ message: { content: llmBody }, finish_reason: "stop" }],
          usage: { prompt_tokens: 500, completion_tokens: 40, prompt_tokens_details: { cached_tokens: 0 } },
        }), { status: 200 }),
      );
    },
    env: (n) => ({ CRON_SECRET: "s3cret", OPENAI_API_KEY: "sk-test" } as Record<string, string>)[n],
    now: () => NOW,
    background: () => {},
    quotes: () => {
      quoteCalls++;
      return Promise.resolve(new Map([["NVDA", q(300, 6)], ["AAPL", q(100, 0)]]));
    },
    releases: () => Promise.resolve([]),
    ...over,
  } as AgentDeps;
}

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

const withBigMove = (s: HbStore) => {
  s.ctx = ctxOf({ items: [watch("big_move", { threshold: 5 })] });
};

beforeEachReset();
function beforeEachReset() {
  llmCalls = 0;
  quoteCalls = 0;
  llmBody = '{"detail":"NVDA cotizó en 300 y subió 6 % hoy."}';
}

Deno.test("runner: sin señal no manda nada, no llama al modelo y anota lo que miró", async () => {
  beforeEachReset();
  const s = new HbStore();
  s.ctx = ctxOf({ items: [watch("big_move", { threshold: 20 }), watch("concentration", { threshold: 90 })] });
  const out = await processHeartbeat(s, depsFor(), hb());
  assertEquals(out, "silent");
  assertEquals(s.delivered.length, 0);
  assertEquals(llmCalls, 0);
  assertEquals(s.spent.length, 0);
  assertEquals(s.finished[0].result.status, "silent");
  assertEquals(s.finished[0].result.reason, "no_signal");
  assertEquals(s.finished[0].result.watch?.checked.length, 2);
  assertEquals(s.finished[0].result.watch?.fired, undefined);
});

Deno.test("runner: sin ítems no cotiza ni gasta", async () => {
  beforeEachReset();
  const s = new HbStore();
  s.ctx = ctxOf({ items: [] });
  assertEquals(await processHeartbeat(s, depsFor(), hb()), "silent");
  assertEquals([quoteCalls, llmCalls, s.delivered.length], [0, 0, 0]);
});

Deno.test("runner: con señal y cupo, un mensaje con detalle del modelo y push", async () => {
  beforeEachReset();
  const s = new HbStore();
  withBigMove(s);
  const out = await processHeartbeat(s, depsFor(), hb());
  assertEquals(out, "delivered");
  assertEquals(llmCalls, 1);
  assertEquals(s.delivered.length, 1);
  const d = s.delivered[0];
  assert(d.message.body.includes("NVDA") && d.message.body.includes("subió"), d.message.body);
  assertEquals(d.message.detail, "NVDA cotizó en 300 y subió 6 % hoy.");
  assert(d.push !== null && d.push.template === "heartbeat");
  const r = s.finished[0].result;
  assertEquals(r.status, "delivered");
  assertEquals(r.watch?.fired?.signal, "big_move:NVDA:2026-12-09:up");
  assertEquals(r.watch?.fired?.id, s.ctx.items[0].id);
  assertEquals(s.spent.length, 1);
});

Deno.test("runner: sin cupo semanal de avisos proactivos, bandeja con plantilla y sin modelo ni push (push_budget)", async () => {
  beforeEachReset();
  const s = new HbStore();
  withBigMove(s);
  s.pushBudgetOk = false;
  const out = await processHeartbeat(s, depsFor(), hb());
  assertEquals(out, "degraded");
  assertEquals(llmCalls, 0);
  assertEquals(s.delivered.length, 1);
  assertEquals(s.delivered[0].push, null);
  assertEquals(s.delivered[0].message.detail, null);
  assertEquals(s.finished[0].result.reason, "push_budget");
  // Igual cuenta como aviso (anota el ítem).
  assert(s.finished[0].result.watch?.fired);
});

Deno.test("runner: cupo semanal de corridas con modelo agotado (push apagado): plantilla sin modelo (push_budget)", async () => {
  beforeEachReset();
  const s = new HbStore();
  withBigMove(s);
  s.modelBudgetOk = false; // el cupo de push sigue libre: proactive_push=false nunca lo descuenta
  const out = await processHeartbeat(s, depsFor(), { ...hb(), proactive_push: false });
  assertEquals(out, "degraded");
  assertEquals(llmCalls, 0);
  assertEquals(s.delivered[0].push, null);
  assertEquals(s.delivered[0].message.detail, null);
  assertEquals(s.finished[0].result.reason, "push_budget");
});

Deno.test("runner: sin presupuesto de gasto (o cortacircuito): plantilla sin modelo, push si hay cupo", async () => {
  beforeEachReset();
  const s = new HbStore();
  withBigMove(s);
  s.budgetOk = false;
  assertEquals(await processHeartbeat(s, depsFor(), hb()), "degraded");
  assertEquals(llmCalls, 0);
  assertEquals(s.finished[0].result.reason, "budget");
  assert(s.delivered[0].push !== null);

  const s2 = new HbStore();
  withBigMove(s2);
  s2.g = { ...openGuard, breakers: { free: false, premium: false, gold: true } } as AgentGuard;
  assertEquals(await processHeartbeat(s2, depsFor(), hb()), "degraded");
  assertEquals(s2.finished[0].result.reason, "breaker_open");
  assertEquals(llmCalls, 0);
});

Deno.test("runner: sin opt-in de push (proactive_push) o con push apagado, solo bandeja", async () => {
  beforeEachReset();
  const s = new HbStore();
  withBigMove(s);
  await processHeartbeat(s, depsFor(), hb({ proactive_push: false }));
  assertEquals(s.delivered[0].push, null);
  assertEquals(s.finished[0].result.status, "delivered");

  const s2 = new HbStore();
  withBigMove(s2);
  s2.g = { ...openGuard, push: false };
  await processHeartbeat(s2, depsFor(), hb());
  assertEquals(s2.delivered[0].push, null);
});

Deno.test("runner: el detalle que no pasa compliance o números se descarta y el mensaje sale igual", async () => {
  beforeEachReset();
  llmBody = '{"detail":"Comprá NVDA ya, va a subir."}';
  const s = new HbStore();
  withBigMove(s);
  assertEquals(await processHeartbeat(s, depsFor(), hb()), "degraded");
  assertEquals(s.delivered.length, 1);
  assertEquals(s.delivered[0].message.detail, null);
  assertEquals(s.finished[0].result.reason, "compliance_block");
  assertEquals(llmCalls, 1);
});

Deno.test("runner: re-filtro de compliance sobre el texto de plantilla: si no pasa, no se manda nada", async () => {
  beforeEachReset();
  for (const reason of ["compliance_block", "numbers_block"] as const) {
    const s = new HbStore();
    withBigMove(s);
    const out = await processHeartbeat(s, depsFor({ review: () => reason }), hb());
    assertEquals(out, "silent");
    assertEquals(s.delivered.length, 0);
    assertEquals(llmCalls, 0);
    assertEquals(s.finished[0].result.reason, reason);
    // No cuenta como aviso: el ítem queda sin `fired` (no entra en cooldown).
    assertEquals(s.finished[0].result.watch?.fired, undefined);
  }
});

Deno.test("runner: Free (sin cadencia) se saltea con plan; reintento no vuelve a gastar", async () => {
  beforeEachReset();
  const s = new HbStore();
  withBigMove(s);
  assertEquals(await processHeartbeat(s, depsFor(), hb({ tier: "free" })), "skipped");
  assertEquals(s.finished[0].result.reason, "plan");
  assertEquals(s.contextCalls, 0);

  const s2 = new HbStore();
  withBigMove(s2);
  assertEquals(await processHeartbeat(s2, depsFor(), hb({ attempt: 2 })), "degraded");
  assertEquals(llmCalls, 0);
  assertEquals(s2.finished[0].result.reason, "fallback_template");
  assertEquals(s2.delivered.length, 1);
});

Deno.test("runner: un solo mensaje aunque haya varias señales (la más importante)", async () => {
  beforeEachReset();
  const s = new HbStore();
  s.ctx = ctxOf({
    items: [watch("concentration", { threshold: 40 }), watch("big_move", { threshold: 5 })],
  });
  await processHeartbeat(s, depsFor(), hb());
  assertEquals(s.delivered.length, 1);
  assertEquals(s.finished[0].result.watch?.fired?.signal.startsWith("big_move:"), true);
  assertEquals(s.finished[0].result.watch?.checked.length, 2);
});

Deno.test("runner: cooldown: todas las señales suprimidas es silencio con motivo cooldown", async () => {
  beforeEachReset();
  const s = new HbStore();
  s.ctx = ctxOf({
    items: [watch("big_move", { threshold: 5 }, { last_fired_at: new Date(NOW - DAY).toISOString(), last_signal: "otra" })],
  });
  assertEquals(await processHeartbeat(s, depsFor(), hb()), "silent");
  assertEquals(s.finished[0].result.reason, "cooldown");
  assertEquals(s.delivered.length, 0);
  assertEquals(llmCalls, 0);
});

Deno.test("runner: error de la base deja la corrida abierta (reintento) y no entrega", async () => {
  beforeEachReset();
  const s = new HbStore();
  s.heartbeatContext = () => Promise.reject(new Error("db caída"));
  assertEquals(await processHeartbeat(s, depsFor(), hb()), "error");
  assertEquals(s.finished.length, 0);
});

Deno.test("job heartbeat: respeta la fase heartbeat de la guarda y reclama solo con ella", async () => {
  beforeEachReset();
  const req = (job: string) => new Request("http://x/porty-agent", { method: "POST", headers: { "x-cron-secret": "s3cret" }, body: JSON.stringify({ job }) });
  const off = new HbStore();
  off.g = { ...openGuard, features: { ...openGuard.features, heartbeat: false } };
  off.claimed = [hb()];
  withBigMove(off);
  const r1 = await (await handle(req("heartbeat"), depsFor(), () => off)).json();
  assertEquals(r1.status, "skipped");
  assertEquals(off.claimed.length, 1, "no reclamó con la fase apagada");

  // La fase de pedidos apagada no frena al heartbeat (flags independientes).
  const on = new HbStore();
  on.g = { ...openGuard, features: { ...openGuard.features, followups: false } };
  on.claimed = [hb()];
  withBigMove(on);
  const r2 = await (await handle(req("heartbeat"), depsFor(), () => on)).json();
  assertEquals([r2.status, r2.claimed, r2.delivered], ["ok", 1, 1]);
  // Y `tick` con la fase de pedidos apagada sigue sin reclamar.
  const r3 = await (await handle(req("tick"), depsFor(), () => on)).json();
  assertEquals(r3.status, "skipped");
});
