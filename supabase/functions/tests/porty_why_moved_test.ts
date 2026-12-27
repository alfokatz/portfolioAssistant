// B1 · "Lo que se publicó sobre lo que se te movió" SIN red ni base: candidatos
// (ventana, exclusión de analistas/precios objetivo, https), selección con un
// modelo falso (ids ⊆ candidatos, orden determinista de respaldo), el runner
// del heartbeat (flag, plan, presupuesto, cortacircuito, detalle nulo) y la
// forma del mensaje que lee la app. Compliance del texto y del push incluidos.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-net --allow-env --allow-read tests/porty_why_moved_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import type { Headline } from "../_shared/gdelt.ts";
import { type AgentDeps, processHeartbeat } from "../porty-agent/handler.ts";
import type { AgentStore, FinishResult, HeartbeatItem } from "../porty-agent/store.ts";
import { type AgentGuard, CLOSED_GUARD, decide } from "../_shared/porty_agent/guard.ts";
import { FALLBACK_PRICE } from "../_shared/porty_agent/pricing.ts";
import type { HeartbeatContext, WatchItem } from "../porty-agent/heartbeat.ts";
import type { QuoteLite } from "../porty-agent/checks.ts";
import { buildDelivery, reviewBuilt } from "../porty-agent/deliver.ts";
import { buildWhyMoved } from "../_shared/porty_agent/templates.ts";
import { whyMovedSelectSystemPrompt } from "../_shared/porty_agent/prompts.ts";
import { recheckPortyPush } from "../notify-dispatch/porty_recheck.ts";
import { candidateHeadlines, deterministicPick, validateSelection } from "../porty-agent/why_moved.ts";

const NOW = Date.parse("2026-12-09T15:00:00Z");
const TZ = "UTC";

const openGuard: AgentGuard = {
  ...CLOSED_GUARD,
  enabled: true,
  modelCalls: true,
  push: true,
  features: { episodes: true, followups: true, heartbeat: true, dreaming: true, evals: false },
  breakerOpen: false,
  breakers: { free: false, premium: false, gold: false },
};

const hl = (title: string, hoursAgo: number, over: Partial<Headline> = {}): Headline => ({
  title,
  url: `https://www.reuters.com/${encodeURIComponent(title).slice(0, 30)}`,
  source: "Reuters",
  domain: "reuters.com",
  published_at: new Date(NOW - hoursAgo * 3_600_000).toISOString(),
  language: "en",
  ...over,
});

const NEWS = [
  hl("Nvidia unveils new data center chip", 2),
  hl("Nvidia supplier reports record shipments", 5),
  hl("Analyst upgrades Nvidia to buy, raises price target", 1),
  hl("Nvidia faces new export rules", 9),
  hl("Old story from last month", 24 * 40),
  hl("Nvidia chip story over http", 3, { url: "http://www.reuters.com/x" }),
];

// ── Candidatos ───────────────────────────────────────────────────────────────

Deno.test("candidateHeadlines: excluye analistas, http y fuera de ventana; ids h1.. del más nuevo al más viejo", () => {
  const c = candidateHeadlines(NEWS, "2026-12-09", NOW, "en");
  assertEquals(c.map((h) => h.id), ["h1", "h2", "h3"]);
  assertEquals(c.map((h) => h.title), [
    "Nvidia unveils new data center chip",
    "Nvidia supplier reports record shipments",
    "Nvidia faces new export rules",
  ]);
  assert(c.every((h) => h.url.startsWith("https://") && h.source === "Reuters"));
  // Futuro (reloj raro) y duplicados fuera.
  const dup = candidateHeadlines([hl("Same", 1), hl("same", 2), hl("Future", -3)], "2026-12-09", NOW, "en");
  assertEquals(dup.map((h) => h.title), ["Same"]);
});

Deno.test("candidateHeadlines: ventana desde 48 h antes del día del movimiento; tope de 8", () => {
  const edge = candidateHeadlines([hl("Edge in", 15 + 47), hl("Edge out", 15 + 49)], "2026-12-09", NOW, "en");
  assertEquals(edge.map((h) => h.title), ["Edge in"]);
  const many = Array.from({ length: 12 }, (_, i) => hl(`Nvidia story number ${i}`, i + 1));
  assertEquals(candidateHeadlines(many, "2026-12-09", NOW, "en").length, 8);
});

Deno.test("candidateHeadlines: calificaciones y precios objetivo en español también", () => {
  const es = [
    hl("Banco mejora a compra a Nvidia con precio objetivo de 200", 1),
    hl("Nvidia presenta un nuevo chip", 2),
    hl("Top 5 acciones para comprar hoy", 3),
  ];
  assertEquals(candidateHeadlines(es, "2026-12-09", NOW, "es").map((h) => h.title), ["Nvidia presenta un nuevo chip"]);
});

// ── Validador ────────────────────────────────────────────────────────────────

Deno.test("validateSelection: ids ⊆ candidatos, sin repetidos, hasta 3; vacío vale", () => {
  const c = candidateHeadlines(NEWS, "2026-12-09", NOW, "en");
  assertEquals(validateSelection({ headline_ids: ["h3", "h1"] }, c)?.map((h) => h.id), ["h3", "h1"]);
  assertEquals(validateSelection({ headline_ids: [] }, c), []);
  assertEquals(validateSelection({ headline_ids: ["h9"] }, c), null);
  assertEquals(validateSelection({ headline_ids: ["h1", "h1"] }, c), null);
  assertEquals(validateSelection({ headline_ids: ["h1", "h2", "h3", "h1"] }, c), null);
  assertEquals(validateSelection({ headline_ids: [1] }, c), null);
  assertEquals(validateSelection({ headline_ids: "h1" }, c), null);
  assertEquals(validateSelection({ text: "porque el chip" }, c), null);
  assertEquals(deterministicPick(c).map((h) => h.id), ["h1", "h2", "h3"]);
});

Deno.test("prompt: el modelo solo elige ids y se excluyen analistas", () => {
  const p = whyMovedSelectSystemPrompt();
  assert(p.includes("headline_ids") && p.includes("price targets") && p.includes("never write text"));
});

// ── Mensaje ──────────────────────────────────────────────────────────────────

Deno.test("buildWhyMoved: forma del mensaje, sin montos, pasa compliance y el push no lleva titulares", () => {
  const c = candidateHeadlines(NEWS, "2026-12-09", NOW, "en");
  for (const lang of ["es", "en"] as const) {
    const b = buildWhyMoved({ ticker: "NVDA", changePct: -6.14, asOf: "2026-12-09" }, "2026-12-09", lang, c, true);
    assertEquals(reviewBuilt(b, lang, "heartbeat"), null, `${lang}: ${b.title} / ${b.body}`);
    const d = buildDelivery(b, lang, "heartbeat", null, true);
    assertEquals(d.message.variant, "why_moved");
    assertEquals(d.message.detail, null);
    assertEquals(d.message.question_key, "q_see_what_happened");
    assertEquals(d.message.ai_ordered, true);
    assertEquals(d.message.headlines?.length, 3);
    assertEquals(d.message.facts.length, 1);
    assertEquals(d.message.chips, [
      { kind: "sheet", sheet: "price_alert", prefill: { ticker: "NVDA" }, label_key: "next_step_sheet_alert" },
      { kind: "open", route: "portfolio", label_key: "next_step_open_portfolio" },
    ]);
    assert(!/\d\s?(usd|us\$|\$)|[$€]/i.test(b.body), b.body);
    // Push: solo el texto de plantilla, sin titulares ni enlaces, y lo acepta notify-dispatch.
    assert(d.push);
    assertEquals(JSON.stringify(d.push).includes("http"), false);
    assertEquals(JSON.stringify(d.push).includes("headline"), false);
    assertEquals(recheckPortyPush(d.push as unknown as Record<string, unknown>), { ok: true, rules: [] });
  }
  const es = buildWhyMoved({ ticker: "NVDA", changePct: -6.14, asOf: "2026-12-09" }, "2026-12-09", "es", [], true);
  assertEquals(es.title, "NVDA hoy");
  assertEquals(es.body, "NVDA bajó 6,1 % hoy.");
  assertEquals(es.aiOrdered, false); // sin titulares no hay nada que el modelo haya ordenado
  // Un mensaje común no trae variante ni marcas.
  const plain = buildDelivery({ ...es, variant: undefined }, "es", "heartbeat", null, false);
  assertEquals("variant" in plain.message, false);
});

// ── Runner ───────────────────────────────────────────────────────────────────

class Store implements AgentStore {
  budgetOk = true;
  pushBudgetOk = true;
  modelBudgetOk = true;
  ctx: HeartbeatContext;
  delivered: { message: any; push: any }[] = [];
  finished: FinishResult[] = [];
  spent: number[] = [];
  constructor(whyMoved: boolean | undefined, public g: AgentGuard | null = openGuard) {
    this.ctx = {
      items: [{ id: "i1", check_kind: "big_move", params: { threshold: 5 }, cooldown_days: 7, last_fired_at: null, last_signal: null } as WatchItem],
      goals: [],
      alerts: [],
      holdings: [{ ticker: "NVDA", quantity: 10 }, { ticker: "AAPL", quantity: 10 }],
      why_moved: whyMoved,
    };
  }
  guard() {
    return Promise.resolve(this.g);
  }
  decision(_u: string, feature: "followups" | "heartbeat" = "followups") {
    return Promise.resolve(decide(this.g, { spentMonthUsd: 0, capUsd: 0.1, ok: this.budgetOk, tier: "gold", aiConsent: true }, feature));
  }
  claim() { return Promise.resolve([]); }
  eventSchedules() { return Promise.resolve([]); }
  claimEvent() { return Promise.resolve(null); }
  userFacts() { return Promise.resolve({}); }
  followupPushOk() { return Promise.resolve(true); }
  claimHeartbeat() { return Promise.resolve([]); }
  heartbeatContext() { return Promise.resolve(this.ctx); }
  heartbeatPushOk() { return Promise.resolve(this.pushBudgetOk); }
  heartbeatModelOk() { return Promise.resolve(this.modelBudgetOk); }
  attributeOutcomes() { return Promise.resolve(0); }
  claimDream() { return Promise.resolve([]); }
  dreamApply() { return Promise.reject(new Error("no")); }
  dreamFinish() { return Promise.resolve(); }
  evalCollect() { return Promise.resolve(0); }
  evalPending() { return Promise.resolve([]); }
  evalRecord() { return Promise.resolve(true); }
  price() { return Promise.resolve(FALLBACK_PRICE); }
  spend(_r: string, _m: string, _u: any, cost: number) {
    this.spent.push(cost);
    return Promise.resolve();
  }
  deliver(_r: string, message: any, push: any) {
    this.delivered.push({ message, push });
    return Promise.resolve({ messageId: "m1", pushed: push !== null });
  }
  finish(_r: string, result: FinishResult) {
    this.finished.push(result);
    return Promise.resolve();
  }
}

let llmCalls = 0;
let llmBody = '{"headline_ids":["h3","h1"]}';
let llmStatus = 200;
let headlineCalls: [string, string][] = [];
const q = (price: number, changePct: number): QuoteLite => ({ price, currency: "USD", changePct, regularMarketTime: NOW / 1000 });

function depsFor(over: Partial<AgentDeps> = {}): AgentDeps {
  return {
    db: null as never,
    authenticate: () => Promise.resolve(null),
    fetch: () => {
      llmCalls++;
      return Promise.resolve(
        new Response(
          JSON.stringify({
            choices: [{ message: { content: llmBody }, finish_reason: "stop" }],
            usage: { prompt_tokens: 500, completion_tokens: 20, prompt_tokens_details: { cached_tokens: 0 } },
          }),
          { status: llmStatus },
        ),
      );
    },
    env: (n) => ({ CRON_SECRET: "s", OPENAI_API_KEY: "sk-test" } as Record<string, string>)[n],
    now: () => NOW,
    background: () => {},
    quotes: () => Promise.resolve(new Map([["NVDA", q(300, -6.1)], ["AAPL", q(100, 0)]])),
    releases: () => Promise.resolve([]),
    headlines: (t, d) => {
      headlineCalls.push([t, d]);
      return Promise.resolve(NEWS);
    },
    ...over,
  } as AgentDeps;
}

const item = (over: Partial<HeartbeatItem> = {}): HeartbeatItem => ({
  run_id: "hb-1",
  user_id: "u1",
  kind: "heartbeat",
  due_at: "2026-12-09T08:30:00Z",
  attempt: 1,
  tier: "premium",
  timezone: TZ,
  cadence: "weekly",
  locale: "en",
  show_amounts: false,
  proactive_push: true,
  ...over,
});

function reset() {
  llmCalls = 0;
  llmBody = '{"headline_ids":["h3","h1"]}';
  llmStatus = 200;
  headlineCalls = [];
}

Deno.test("runner: con el flag, el modelo ordena ids y el mensaje sale con los titulares elegidos, detail null", async () => {
  reset();
  const s = new Store(true);
  assertEquals(await processHeartbeat(s, depsFor(), item()), "delivered");
  assertEquals(llmCalls, 1);
  assertEquals(headlineCalls, [["NVDA", "2026-12-09"]]);
  const m = s.delivered[0].message;
  assertEquals(m.variant, "why_moved");
  assertEquals(m.detail, null);
  assertEquals(m.ai_ordered, true);
  assertEquals(m.headlines.map((h: any) => h.title), ["Nvidia faces new export rules", "Nvidia unveils new data center chip"]);
  assertEquals(Object.keys(m.headlines[0]).sort(), ["id", "published_at", "source", "title", "url"]);
  assertEquals(m.body, "NVDA fell 6.1% today.");
  assert(s.delivered[0].push, "push de plantilla");
  assertEquals(s.spent.length, 1);
  assertEquals(s.finished[0].status, "delivered");
});

Deno.test("runner: sin flag, o flag apagado, sale el aviso de siempre (y no se piden titulares)", async () => {
  for (const flag of [undefined, false]) {
    reset();
    const s = new Store(flag);
    await processHeartbeat(s, depsFor(), item());
    assertEquals(headlineCalls.length, 0);
    assertEquals("variant" in s.delivered[0].message, false);
    assertEquals(s.delivered[0].message.headlines, undefined);
    // El modelo, si se llamó, fue por el detalle de siempre.
    assertEquals(llmCalls, 1);
  }
});

Deno.test("runner: modelo con ids inventados o prosa -> orden determinista, degradado, sin marca de modelo", async () => {
  for (const body of ['{"headline_ids":["h9"]}', '{"headline_ids":["h1","h1"]}', "no es json", '{"headline_ids":["h1","h2","h3","h1"]}']) {
    reset();
    llmBody = body;
    const s = new Store(true);
    assertEquals(await processHeartbeat(s, depsFor(), item()), "degraded", body);
    const m = s.delivered[0].message;
    assertEquals(m.ai_ordered, false);
    assertEquals(m.headlines.map((h: any) => h.id), ["h1", "h2", "h3"]);
    assertEquals(m.detail, null);
  }
});

Deno.test("runner: error de red del modelo -> determinista; el aviso igual sale", async () => {
  reset();
  llmStatus = 400;
  const s = new Store(true);
  assertEquals(await processHeartbeat(s, depsFor(), item()), "degraded");
  assertEquals(s.delivered[0].message.headlines.length, 3);
  assertEquals(s.delivered[0].message.ai_ordered, false);
});

Deno.test("runner: sin presupuesto, tope de gasto, cortacircuito o reintento no se llama al modelo", async () => {
  const cases: [string, (s: Store) => void, Partial<HeartbeatItem>][] = [
    ["cupo semanal de avisos", (s) => (s.pushBudgetOk = false), {}],
    ["cupo semanal de corridas con modelo", (s) => (s.modelBudgetOk = false), {}],
    ["tope de gasto", (s) => (s.budgetOk = false), {}],
    ["cortacircuito", (s) => (s.g = { ...openGuard, modelCalls: false }), {}],
    ["reintento", () => {}, { attempt: 2 }],
  ];
  for (const [name, mutate, over] of cases) {
    reset();
    const s = new Store(true);
    mutate(s);
    const out = await processHeartbeat(s, depsFor(), item(over));
    assertEquals(llmCalls, 0, name);
    assertEquals(out, "degraded", name);
    const m = s.delivered[0].message;
    assertEquals(m.variant, "why_moved", name);
    assertEquals(m.ai_ordered, false, name);
    assertEquals(m.headlines.map((h: any) => h.id), ["h1", "h2", "h3"], name);
  }
  // Sin cupo de avisos no hay push, pero la bandeja sí.
  reset();
  const s = new Store(true);
  s.pushBudgetOk = false;
  await processHeartbeat(s, depsFor(), item());
  assertEquals(s.delivered[0].push, null);
});

Deno.test("runner: un solo titular o ninguno no gasta modelo; la fuente caída da why_moved_none", async () => {
  reset();
  const s1 = new Store(true);
  const out1 = await processHeartbeat(s1, depsFor({ headlines: () => Promise.resolve([NEWS[0]]) }), item());
  assertEquals(out1, "delivered");
  assertEquals(llmCalls, 0);
  assertEquals(s1.delivered[0].message.headlines.length, 1);
  assertEquals(s1.delivered[0].message.ai_ordered, false);

  for (const h of [() => Promise.reject(new Error("gdelt")), () => Promise.resolve([NEWS[2]]), undefined]) {
    reset();
    const s = new Store(true);
    const out = await processHeartbeat(s, depsFor({ headlines: h as AgentDeps["headlines"] }), item());
    assertEquals(out, "delivered");
    assertEquals(llmCalls, 0);
    assertEquals(s.delivered[0].message.variant, "why_moved");
    assertEquals(s.delivered[0].message.headlines, []);
    assertEquals(s.delivered[0].message.ai_ordered, false);
  }
});

Deno.test("runner: Free no tiene heartbeat (sin porqué ni titulares) y topic_move no es B1", async () => {
  reset();
  const s = new Store(true);
  assertEquals(await processHeartbeat(s, depsFor(), item({ tier: "free" })), "skipped");
  assertEquals(headlineCalls.length, 0);
  assertEquals(s.delivered.length, 0);
  assertEquals(s.finished[0].reason, "plan");

  const t = new Store(true);
  t.ctx.items = [{ id: "i2", check_kind: "topic_move", params: { ticker: "NVDA", threshold: 5 }, cooldown_days: 7, last_fired_at: null, last_signal: null } as WatchItem];
  await processHeartbeat(t, depsFor(), item());
  assertEquals(headlineCalls.length, 0);
  assertEquals("variant" in t.delivered[0].message, false);
});

Deno.test("runner: el re-filtro de compliance corta antes de pedir titulares o gastar", async () => {
  reset();
  const s = new Store(true);
  const out = await processHeartbeat(s, depsFor({ review: () => "compliance_block" }), item());
  assertEquals(out, "silent");
  assertEquals(headlineCalls.length, 0);
  assertEquals(llmCalls, 0);
  assertEquals(s.delivered.length, 0);
});
