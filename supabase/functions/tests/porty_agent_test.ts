// porty-agent SIN red ni base: store en memoria, cotizaciones y modelo falsos.
// Cubre el orden del runner (cron, guardas, plan, plantilla, compliance, modelo,
// push, cierre) y que un pedido nunca se pierde en silencio.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-net --allow-env --allow-read tests/porty_agent_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import { type AgentDeps, handle, processItem } from "../porty-agent/handler.ts";
import type { AgentStore, ClaimedItem, EventSchedule, FinishResult } from "../porty-agent/store.ts";
import { type AgentGuard, CLOSED_GUARD, decide } from "../_shared/porty_agent/guard.ts";
import { FALLBACK_PRICE } from "../_shared/porty_agent/pricing.ts";
import { validateDetail } from "../porty-agent/checks.ts";
import type { MessageFact } from "../_shared/porty_agent/templates.ts";

const NOW = Date.parse("2026-12-09T15:00:00Z");
const today = "2026-12-09";

const openGuard: AgentGuard = {
  ...CLOSED_GUARD,
  enabled: true,
  modelCalls: true,
  push: true,
  features: { episodes: true, followups: true, heartbeat: true, dreaming: true, evals: false },
  breakerOpen: false,
  breakers: { free: false, premium: false, gold: false },
};

class FakeStore implements AgentStore {
  g: AgentGuard | null = openGuard;
  budgetOk = true;
  pushOk = true;
  outcomesCalls?: number;
  items: ClaimedItem[] = [];
  events = new Map<string, ClaimedItem>();
  schedules: EventSchedule[] = [];
  facts: Record<string, unknown> = {};
  delivered: { runId: string; message: any; push: any }[] = [];
  finished: { runId: string; result: FinishResult }[] = [];
  spent: number[] = [];
  claimEventCalls: string[] = [];
  failDeliver = false;
  guard() {
    return Promise.resolve(this.g);
  }
  decision(_u: string) {
    return Promise.resolve(decide(this.g, { spentMonthUsd: 0, capUsd: 0.1, ok: this.budgetOk, tier: "premium", aiConsent: true }, "followups"));
  }
  claim() {
    const x = this.items;
    this.items = [];
    return Promise.resolve(x);
  }
  eventSchedules() {
    return Promise.resolve(this.schedules);
  }
  claimEvent(id: string, day: string) {
    this.claimEventCalls.push(`${id}:${day}`);
    return Promise.resolve(this.events.get(`${id}:${day}`) ?? null);
  }
  userFacts() {
    return Promise.resolve(this.facts as any);
  }
  followupPushOk() {
    return Promise.resolve(this.pushOk);
  }
  claimHeartbeat() {
    return Promise.resolve([]);
  }
  heartbeatContext() {
    return Promise.resolve({ items: [], goals: [], alerts: [] });
  }
  heartbeatPushOk() {
    return Promise.resolve(true);
  }
  heartbeatModelOk() {
    return Promise.resolve(true);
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
    if (this.failDeliver) return Promise.reject(new Error("deliver boom"));
    this.delivered.push({ runId, message, push });
    return Promise.resolve({ messageId: "m1", pushed: push !== null });
  }
  finish(runId: string, result: FinishResult) {
    this.finished.push({ runId, result });
    return Promise.resolve();
  }
}

let llmCalls = 0;
let llmBody = '{"detail":"NVDA cotizó en 142,3 hoy."}';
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
    quotes: () => Promise.resolve(new Map([["NVDA", { price: 142.3, currency: "USD", changePct: 1.2, regularMarketTime: NOW / 1000 }]])),
    releases: () => Promise.resolve([]),
    ...over,
  } as AgentDeps;
}

const item = (over: Partial<ClaimedItem> = {}): ClaimedItem => ({
  run_id: "run-1",
  user_id: "u1",
  kind: "followup",
  schedule_id: "s1",
  due_at: "2026-12-09T12:00:00Z",
  attempt: 1,
  tier: "premium",
  timezone: "America/Argentina/Buenos_Aires",
  locale: "es",
  show_amounts: false,
  template: "ticker_check",
  title: "NVDA",
  note: "",
  params: { tickers: ["NVDA"], goal_id: null },
  cadence: "weekly",
  event_day: null,
  ...over,
});

const req = (job: unknown, secret: string | null = "s3cret") =>
  new Request("http://x/porty-agent", {
    method: "POST",
    headers: secret ? { "x-cron-secret": secret } : {},
    body: JSON.stringify({ job }),
  });

Deno.test("cron: sin secreto 401; job desconocido se ignora; método", async () => {
  const s = new FakeStore();
  assertEquals((await handle(req("tick", null), depsFor(), () => s)).status, 401);
  assertEquals((await handle(req("tick", "mal"), depsFor(), () => s)).status, 401);
  assertEquals((await handle(new Request("http://x", { method: "GET" }), depsFor(), () => s)).status, 405);
  const r = await handle(req("nightly"), depsFor(), () => s);
  assertEquals(await r.json(), { status: "ignored", job: "nightly" });
});

Deno.test("guardas: interruptor o fase apagada, o guarda ilegible: no se reclama nada", async () => {
  for (const g of [null, { ...openGuard, enabled: false }, { ...openGuard, features: { ...openGuard.features, followups: false } }]) {
    const s = new FakeStore();
    s.g = g;
    s.items = [item()];
    const r = await (await handle(req("tick"), depsFor(), () => s)).json();
    assertEquals(r, { status: "skipped", reason: "kill_switch" });
    assertEquals(s.items.length, 1, "no reclamó");
    assertEquals(s.delivered.length, 0);
  }
});

Deno.test("tick: ticker_check entrega mensaje con plantilla, detalle del modelo y push", async () => {
  llmCalls = 0;
  const s = new FakeStore();
  s.items = [item()];
  const r = await (await handle(req("tick"), depsFor(), () => s)).json();
  assertEquals(r.delivered, 1);
  const d = s.delivered[0];
  assertEquals(d.message.title, "Revisión de tus tickers");
  assert(d.message.body.includes("NVDA subió 1,2 %"), d.message.body);
  assertEquals(d.message.detail, "NVDA cotizó en 142,3 hoy.");
  assertEquals(d.message.question_key, "q_see_what_happened");
  assertEquals(d.message.language, "es");
  assertEquals(d.push.template, "ticker_check");
  assertEquals(d.push.tickers, ["NVDA"]);
  assertEquals(llmCalls, 1);
  assertEquals(s.spent.length, 1);
  assertEquals(s.finished[0].result.status, "delivered");
});

Deno.test("recordatorio: nunca llama al modelo, sale con prefijo y la nota va al detalle", async () => {
  llmCalls = 0;
  const s = new FakeStore();
  const it = item({ template: "reminder", title: "Cargar el aporte", note: "Son 200", tier: "free", params: {} });
  assertEquals(await processItem(s, depsFor(), it), "delivered");
  assertEquals(llmCalls, 0);
  assertEquals(s.delivered[0].message.body, "Me pediste que te recuerde: Cargar el aporte");
  assertEquals(s.delivered[0].message.detail, "Son 200");
  assertEquals(s.delivered[0].push.template, "reminder");
});

Deno.test("plan: la plantilla ya no corresponde al plan -> skipped/plan, sin entrega ni modelo", async () => {
  llmCalls = 0;
  const s = new FakeStore();
  assertEquals(await processItem(s, depsFor(), item({ tier: "free" })), "skipped");
  assertEquals(s.finished[0].result, { status: "skipped", reason: "plan", looked_at: {} });
  assertEquals(s.delivered.length, 0);
  assertEquals(llmCalls, 0);
});

Deno.test("presupuesto agotado o cortacircuito: mensaje de plantilla sin modelo (degraded), el pedido no se pierde", async () => {
  llmCalls = 0;
  const s = new FakeStore();
  s.budgetOk = false;
  assertEquals(await processItem(s, depsFor(), item()), "degraded");
  assertEquals(s.finished[0].result.reason, "budget");
  assertEquals(s.delivered.length, 1);
  assertEquals(s.delivered[0].message.detail, null);
  assertEquals(llmCalls, 0);

  const s2 = new FakeStore();
  s2.g = { ...openGuard, breakers: { free: true, premium: true, gold: true } };
  await processItem(s2, depsFor(), item({ run_id: "r2" }));
  assertEquals(s2.finished[0].result.reason, "breaker_open");
  assertEquals(s2.delivered.length, 1);
  assertEquals(llmCalls, 0);
});

Deno.test("push: sin tope diario o con push=false queda solo la bandeja", async () => {
  const s = new FakeStore();
  s.pushOk = false;
  await processItem(s, depsFor(), item());
  assertEquals(s.delivered[0].push, null);
  const s2 = new FakeStore();
  s2.g = { ...openGuard, push: false };
  await processItem(s2, depsFor(), item());
  assertEquals(s2.delivered[0].push, null);
  assertEquals(s2.delivered.length, 1);
});

Deno.test("detalle del modelo: lo que falla compliance o números se descarta (degraded) y el mensaje sale igual", async () => {
  for (const [body, reason] of [
    ['{"detail":"Comprá NVDA ya, va a subir."}', "compliance_block"],
    ['{"detail":"NVDA cotizó en 999 hoy."}', "numbers_block"],
    ['{"detail":"TSLA también subió."}', "compliance_block"],
    ['{"detail":"¿Querés ver más?"}', "compliance_block"],
    ["no es json", "error"],
  ] as const) {
    llmBody = body;
    const s = new FakeStore();
    assertEquals(await processItem(s, depsFor(), item()), "degraded", body);
    assertEquals(s.finished[0].result.reason, reason, body);
    assertEquals(s.delivered[0].message.detail, null);
    assert(s.delivered[0].message.body.includes("NVDA"));
  }
  llmBody = '{"detail":"NVDA cotizó en 142,3 hoy."}';
});

Deno.test("reintento (attempt > 1): no vuelve a gastar en el modelo", async () => {
  llmCalls = 0;
  const s = new FakeStore();
  assertEquals(await processItem(s, depsFor(), item({ attempt: 2 })), "degraded");
  assertEquals(llmCalls, 0);
  assertEquals(s.delivered.length, 1);
});

Deno.test("si la entrega falla, la corrida no se cierra (queda para el reintento)", async () => {
  const s = new FakeStore();
  s.failDeliver = true;
  assertEquals(await processItem(s, depsFor(), item({ template: "reminder", title: "x", params: {} })), "error");
  assertEquals(s.finished.length, 0);
});

Deno.test("sin datos (cotizaciones caídas): texto de bandeja sin push", async () => {
  const s = new FakeStore();
  const d = depsFor({ quotes: () => Promise.resolve(new Map()) });
  assertEquals(await processItem(s, d, item()), "delivered");
  assertEquals(s.delivered[0].push, null);
  assertEquals(s.delivered[0].message.question_key, null);
  assertEquals(s.delivered[0].message.body, "No pude traer los precios de tus tickers ahora.");
});

Deno.test("daily: resultados nuevos de la SEC reclaman el evento una vez por día y corren", async () => {
  const s = new FakeStore();
  s.schedules = [{ schedule_id: "s9", user_id: "u1", ticker: "NVDA", since: "2026-12-07" }];
  s.events.set("s9:2026-12-09", item({ run_id: "ev1", template: "earnings_recap", tier: "gold", cadence: "on_event", event_day: today, schedule_id: "s9" }));
  const d = depsFor({
    releases: () => Promise.resolve([{ symbol: "NVDA", date: "2026-12-09" }, { symbol: "NVDA", date: "2026-11-01" }, { symbol: "AAPL", date: "2026-12-09" }]),
  });
  const r = await (await handle(req("daily"), d, () => s)).json();
  assertEquals(r.claimed, 1);
  assertEquals(s.claimEventCalls, ["s9:2026-12-09"]);
  assertEquals(s.delivered[0].message.title, "Resultados de NVDA");
  assert(s.delivered[0].message.body.includes("hoy, según la SEC"));
});

Deno.test("validateDetail: números y tickers solo de los datos no privados", () => {
  const facts: MessageFact[] = [
    { id: "f1", label: "x", value: 1.2, unit: "pct", as_of: today, source: "yahoo", private: false, ticker: "NVDA" },
    { id: "f2", label: "ahorro", value: 4246, unit: "usd", as_of: today, source: "porty", private: true },
  ];
  assertEquals(validateDetail("Tu NVDA subió 1,2 % hoy.", "es", facts).ok, true);
  assertEquals(validateDetail("Ahorraste 4246 hoy.", "es", facts).ok, false, "un monto privado no sale");
  assertEquals(validateDetail("", "es", facts).ok, false);
  assertEquals(validateDetail("x".repeat(401), "es", facts).ok, false);
});
