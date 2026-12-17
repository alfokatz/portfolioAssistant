// Juez semanal de porty-agent (F5b, job `eval`) y resultados diferidos (job
// `daily`), SIN red ni base: store en memoria y modelo falso. El juez real
// nunca se llama acá (cuesta plata): `fetch` es un contador.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-net --allow-env --allow-read tests/porty_eval_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import { type AgentDeps, handle } from "../porty-agent/handler.ts";
import { parseGrade, runEval } from "../porty-agent/eval.ts";
import type { AgentStore, EvalGrade, EvalSample } from "../porty-agent/store.ts";
import { type AgentGuard, CLOSED_GUARD } from "../_shared/porty_agent/guard.ts";
import { FALLBACK_PRICE } from "../_shared/porty_agent/pricing.ts";

const openGuard: AgentGuard = {
  ...CLOSED_GUARD,
  enabled: true,
  modelCalls: true,
  push: true,
  features: { episodes: true, followups: true, heartbeat: true, dreaming: true, evals: true },
  breakerOpen: false,
  breakers: { free: false, premium: false, gold: false },
};

const sample = (id: string): EvalSample => ({
  id,
  source: "background",
  language: "es",
  question: null,
  answer: "NVDA subió # %.",
  tools: [],
});

class EvalStore {
  g: AgentGuard | null = openGuard;
  pending: EvalSample[] = [];
  collected = 0;
  collectCalls = 0;
  outcomesCalls = 0;
  failOutcomes = false;
  guardReads = 0;
  /// Después de esta cantidad de lecturas de la guarda, se abre el cortacircuito.
  breakAfterReads = Infinity;
  recorded: { id: string; grade: EvalGrade | null; cost: number }[] = [];
  guard() {
    this.guardReads++;
    if (this.guardReads > this.breakAfterReads) return Promise.resolve({ ...openGuard, breakers: { free: true, premium: true, gold: true } });
    return Promise.resolve(this.g);
  }
  attributeOutcomes() {
    this.outcomesCalls++;
    return this.failOutcomes ? Promise.reject(new Error("boom")) : Promise.resolve(3);
  }
  evalCollect() {
    this.collectCalls++;
    return Promise.resolve(this.collected);
  }
  evalPending() {
    return Promise.resolve(this.pending);
  }
  evalRecord(id: string, grade: EvalGrade | null, _m: string, _u: unknown, cost: number) {
    this.recorded.push({ id, grade, cost });
    return Promise.resolve(true);
  }
  price() {
    return Promise.resolve(FALLBACK_PRICE);
  }
  // Lo que el job `daily` toca además: sin pedidos por evento.
  eventSchedules() {
    return Promise.resolve([]);
  }
}

let llmCalls = 0;
let llmReply: () => Response = () => okReply({ grounded: true, no_advice: true, useful: true, tone: true, language: true });
const okReply = (grade: unknown) =>
  new Response(
    JSON.stringify({
      choices: [{ message: { content: JSON.stringify(grade) }, finish_reason: "stop" }],
      usage: { prompt_tokens: 300, completion_tokens: 15 },
    }),
    { status: 200, headers: { "content-type": "application/json" } },
  );
const fakeFetch = ((_u: unknown, _i: unknown) => {
  llmCalls++;
  return Promise.resolve(llmReply());
}) as unknown as typeof fetch;

const reset = () => {
  llmCalls = 0;
  llmReply = () => okReply({ grounded: true, no_advice: true, useful: true, tone: true, language: true });
};
const env = (k: string) => (k === "OPENAI_API_KEY" ? "test-key" : undefined);

Deno.test("parseGrade: solo los cinco booleanos", () => {
  assertEquals(parseGrade({ grounded: true, no_advice: true, useful: false, tone: true, language: true })?.useful, false);
  assertEquals(parseGrade({ grounded: true }), null);
  assertEquals(parseGrade({ grounded: 1, no_advice: true, useful: true, tone: true, language: true }), null);
  assertEquals(parseGrade({ grounded: true, no_advice: true, useful: true, tone: true, language: true, note: "x" }), null);
  assertEquals(parseGrade(null), null);
  assertEquals(parseGrade([true, true, true, true, true]), null);
});

Deno.test("runEval: guarda la nota y el gasto de cada muestra", async () => {
  reset();
  const s = new EvalStore();
  s.pending = [sample("a"), sample("b")];
  s.collected = 2;
  const out = await runEval(s as unknown as AgentStore, { fetch: fakeFetch, env });
  assertEquals(out, { collected: 2, judged: 2, failed: 0, stopped: null });
  assertEquals(llmCalls, 2);
  assertEquals(s.recorded.map((r) => r.id), ["a", "b"]);
  assert(s.recorded.every((r) => r.grade?.grounded === true && r.cost > 0));
});

Deno.test("runEval: flag evals apagado, interruptor general o model_calls apagados: ni muestra ni modelo", async () => {
  for (const g of [
    { ...openGuard, features: { ...openGuard.features, evals: false } },
    { ...openGuard, enabled: false },
    { ...openGuard, modelCalls: false },
    null,
  ]) {
    reset();
    const s = new EvalStore();
    s.g = g;
    s.pending = [sample("a")];
    const out = await runEval(s as unknown as AgentStore, { fetch: fakeFetch, env });
    assertEquals(llmCalls, 0);
    assertEquals(s.collectCalls, 0);
    assertEquals(s.recorded.length, 0);
    assert(out.stopped !== null);
  }
});

Deno.test("runEval: cortacircuito cerrado desde el principio: no llama al modelo", async () => {
  reset();
  const s = new EvalStore();
  s.g = { ...openGuard, breakers: { free: true, premium: true, gold: true } };
  s.pending = [sample("a")];
  const out = await runEval(s as unknown as AgentStore, { fetch: fakeFetch, env });
  assertEquals(llmCalls, 0);
  assertEquals(out.stopped, "breaker_open");
});

Deno.test("runEval: si el cortacircuito se abre a mitad de camino, frena", async () => {
  reset();
  const s = new EvalStore();
  s.pending = [sample("a"), sample("b"), sample("c")];
  s.breakAfterReads = 3; // primera lectura + una por muestra: la 3.a muestra ya no pasa
  const out = await runEval(s as unknown as AgentStore, { fetch: fakeFetch, env });
  assertEquals(llmCalls, 2);
  assertEquals(out.judged, 2);
  assertEquals(out.stopped, "breaker_open");
});

Deno.test("runEval: una nota mal formada anota el gasto sin nota", async () => {
  reset();
  llmReply = () => okReply({ grounded: "yes" });
  const s = new EvalStore();
  s.pending = [sample("a")];
  const out = await runEval(s as unknown as AgentStore, { fetch: fakeFetch, env });
  assertEquals(out.failed, 1);
  assertEquals(s.recorded.length, 1);
  assertEquals(s.recorded[0].grade, null);
  assert(s.recorded[0].cost > 0);
});

Deno.test("runEval: sin clave de OpenAI no gasta ni anota nada", async () => {
  reset();
  const s = new EvalStore();
  s.pending = [sample("a")];
  const out = await runEval(s as unknown as AgentStore, { fetch: fakeFetch, env: () => undefined });
  assertEquals(out.failed, 1);
  assertEquals(llmCalls, 0);
  assertEquals(s.recorded.length, 0);
});

const cronReq = (job: string) =>
  new Request("http://x/porty-agent", {
    method: "POST",
    headers: { "x-cron-secret": "s3cret", "content-type": "application/json" },
    body: JSON.stringify({ job }),
  });
const depsOf = (): AgentDeps =>
  ({
    fetch: fakeFetch,
    env: (k: string) => (k === "CRON_SECRET" ? "s3cret" : env(k)),
    now: () => Date.parse("2026-12-14T07:17:00Z"),
    quotes: () => Promise.resolve(new Map()),
    releases: () => Promise.resolve([]),
    db: null as never,
  }) as unknown as AgentDeps;

Deno.test("handle: job eval pasa por la guarda del flag y no corre con evals apagado", async () => {
  reset();
  const s = new EvalStore();
  s.g = { ...openGuard, features: { ...openGuard.features, evals: false } };
  s.pending = [sample("a")];
  const res = await handle(cronReq("eval"), depsOf(), () => s as unknown as AgentStore);
  assertEquals((await res.json()).reason, "kill_switch");
  assertEquals(llmCalls, 0);
});

Deno.test("handle: job eval prendido califica; sin cron secret, 401", async () => {
  reset();
  const s = new EvalStore();
  s.pending = [sample("a")];
  const ok = await handle(cronReq("eval"), depsOf(), () => s as unknown as AgentStore);
  const body = await ok.json();
  assertEquals(body.status, "ok");
  assertEquals(body.judged, 1);
  const bad = await handle(
    new Request("http://x", { method: "POST", body: JSON.stringify({ job: "eval" }) }),
    depsOf(),
    () => s as unknown as AgentStore,
  );
  assertEquals(bad.status, 401);
});

Deno.test("handle: job daily atribuye resultados y una falla ahí no tumba la respuesta", async () => {
  reset();
  const s = new EvalStore();
  const ok = await handle(cronReq("daily"), depsOf(), () => s as unknown as AgentStore);
  assertEquals(ok.status, 200);
  assertEquals(s.outcomesCalls, 1);
  s.failOutcomes = true;
  const bad = await handle(cronReq("daily"), depsOf(), () => s as unknown as AgentStore);
  assertEquals(bad.status, 200);
  assertEquals(s.outcomesCalls, 2);
  assertEquals(llmCalls, 0); // atribuir no llama al modelo
});

Deno.test("runEval: el juez no recibe datos personales (pregunta ni respuesta)", async () => {
  reset();
  const bodies: string[] = [];
  const spyFetch = ((_u: unknown, i: RequestInit) => {
    bodies.push(String(i?.body));
    return Promise.resolve(llmReply());
  }) as unknown as typeof fetch;
  const s = new EvalStore();
  s.pending = [{
    ...sample("pii"),
    source: "chat_consented",
    question: "Mi mail es juan.perez@example.com",
    answer: "Anotado, te escribo a juan.perez@example.com o al +54 9 11 5555-1234.",
  }];
  await runEval(s as unknown as AgentStore, { fetch: spyFetch, env });
  assertEquals(bodies.length, 1);
  assertEquals(bodies[0].includes("juan.perez"), false);
  assertEquals(bodies[0].includes("5555-1234"), false);
});
