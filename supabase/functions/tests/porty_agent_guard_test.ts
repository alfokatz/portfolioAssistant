// deno-lint-ignore-file no-explicit-any
// Tests puros (sin Supabase ni red) de _shared/porty_agent/{guard,pricing,llm}.ts:
// decisión de guardas (interruptor, cortacircuito, tope por usuario, falla
// cerrado), costo con la tarifa estándar y la llamada JSON al modelo con un
// fetch falso. Los topes y RPCs reales se prueban en
// supabase/tests/porty_agent_core_db_test.sql.
//
//   cd supabase/functions && deno test --allow-net --allow-env --allow-read tests/porty_agent_guard_test.ts

import { assert, assertAlmostEquals, assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  checkAgent,
  CLOSED_GUARD,
  decide,
  parseBudget,
  parseGuard,
  readBudget,
  readGuard,
  type RpcClient,
} from "../_shared/porty_agent/guard.ts";
import { costUsd, FALLBACK_PRICE, loadPrice, priceFromRow, standardPriceKey } from "../_shared/porty_agent/pricing.ts";
import { callJson, LlmError, llmConfig } from "../_shared/porty_agent/llm.ts";

// ── Guardas ──────────────────────────────────────────────────────────────────

const guardRaw = (over: Record<string, unknown> = {}) => ({
  enabled: true,
  model_calls: true,
  push: true,
  episodes: true,
  followups: true,
  heartbeat: true,
  dreaming: true,
  evals: false,
  max_hourly_usd: 2,
  max_daily_usd: 20,
  model: "gpt-6-luna",
  spent_hour_usd: 0.1,
  spent_day_usd: 0.5,
  breaker_open: false,
  breakers: { free: false, premium: false, gold: false },
  ...over,
});
const budgetRaw = (over: Record<string, unknown> = {}) => ({
  spent_month_usd: 0.01,
  ai_consent: true,
  cap_usd: 0.03,
  ok: true,
  tier: "free",
  ...over,
});
const g = (over: Record<string, unknown> = {}) => parseGuard(guardRaw(over));
const b = (over: Record<string, unknown> = {}) => parseBudget(budgetRaw(over));

/// Cliente falso: solo `rpc`.
function fakeDb(handlers: Record<string, (args?: unknown) => { data?: unknown; error?: unknown } | Promise<never>>) {
  const calls: { fn: string; args?: unknown }[] = [];
  const db = {
    rpc: (fn: string, args?: unknown) => {
      calls.push({ fn, args });
      const h = handlers[fn];
      if (!h) return Promise.resolve({ data: null, error: { message: "no handler" } });
      try {
        return Promise.resolve(h(args));
      } catch (e) {
        return Promise.reject(e);
      }
    },
  } as unknown as RpcClient;
  return { db, calls };
}

Deno.test("parseGuard: lee el jsonb de agent_guard y valida tipos", () => {
  const x = g()!;
  assertEquals(x.enabled, true);
  assertEquals(x.modelCalls, true);
  assertEquals(x.features.episodes, true);
  assertEquals(x.features.evals, false);
  assertEquals(x.maxHourlyUsd, 2);
  assertEquals(x.model, "gpt-6-luna");
  assertEquals(x.breakerOpen, false);
});

Deno.test("parseGuard: tipos inválidos caen al valor seguro (apagado)", () => {
  const x = g({ enabled: "si", model_calls: 1, push: null, episodes: "true", max_hourly_usd: "mucho", model: 5, breaker_open: "no" })!;
  assertEquals(x.enabled, false);
  assertEquals(x.modelCalls, false);
  assertEquals(x.push, false);
  assertEquals(x.features.episodes, false);
  assertEquals(x.maxHourlyUsd, 0);
  assertEquals(x.model, "gpt-6-luna");
  // Sin cálculo del cortacircuito: se asume abierto.
  assertEquals(x.breakerOpen, true);
});

Deno.test("parseGuard / parseBudget: basura → null", () => {
  assertEquals(parseGuard(null), null);
  assertEquals(parseGuard("x"), null);
  assertEquals(parseGuard([1]), null);
  assertEquals(parseBudget(null), null);
  assertEquals(parseBudget({ cap_usd: 1 }), null); // sin `ok`
  assertEquals(parseBudget({ ok: "true" }), null);
  assertEquals(b({ spent_month_usd: "0.02", cap_usd: "0.10" })!.capUsd, 0.1);
});

Deno.test("decide: todo prendido y con presupuesto → modelo y push", () => {
  const d = decide(g(), b(), "episodes");
  assertEquals(d.allowModel, true);
  assertEquals(d.allowPush, true);
  assertEquals(d.reason, null);
});

Deno.test("decide: interruptor general apagado corta modelo y push", () => {
  const d = decide(g({ enabled: false }), b(), "episodes");
  assertEquals(d.allowModel, false);
  assertEquals(d.allowPush, false);
  assertEquals(d.reason, "kill_switch");
});

Deno.test("decide: la fase apagada corta solo esa fase", () => {
  const off = decide(g({ dreaming: false }), b(), "dreaming");
  assertEquals([off.allowModel, off.allowPush, off.reason], [false, false, "kill_switch"]);
  const other = decide(g({ dreaming: false }), b(), "episodes");
  assertEquals(other.allowModel, true);
  // `evals` arranca apagado.
  assertEquals(decide(g(), b(), "evals").allowModel, false);
});

Deno.test("decide: model_calls=false deja solo lo determinista (el push sigue)", () => {
  const d = decide(g({ model_calls: false }), b(), "followups");
  assertEquals([d.allowModel, d.allowPush, d.reason], [false, true, "kill_switch"]);
});

Deno.test("decide: push=false deja solo la bandeja", () => {
  const d = decide(g({ push: false }), b(), "heartbeat");
  assertEquals([d.allowModel, d.allowPush, d.reason], [true, false, null]);
});

Deno.test("decide: cortacircuito abierto se comporta como model_calls=false", () => {
  const open = { free: true, premium: true, gold: true };
  const d = decide(g({ breakers: open }), b(), "episodes");
  assertEquals([d.allowModel, d.allowPush, d.reason], [false, true, "breaker_open"]);
});

Deno.test("decide: el cortacircuito es por plan (free cortado no apaga a premium ni a gold)", () => {
  const freeOnly = g({ breaker_open: true, breakers: { free: true, premium: false, gold: false } });
  assertEquals(decide(freeOnly, b({ tier: "free" }), "episodes").reason, "breaker_open");
  assertEquals(decide(freeOnly, b({ tier: "premium" }), "episodes").allowModel, true);
  assertEquals(decide(freeOnly, b({ tier: "gold" }), "episodes").allowModel, true);
  const premiumOnly = g({ breakers: { free: false, premium: true, gold: false } });
  assertEquals(decide(premiumOnly, b({ tier: "premium" }), "episodes").reason, "breaker_open");
  assertEquals(decide(premiumOnly, b({ tier: "gold" }), "episodes").allowModel, true);
  assertEquals(decide(premiumOnly, b({ tier: "free" }), "episodes").allowModel, true);
});

Deno.test("decide: plan desconocido o sin presupuesto usa el cortacircuito de free (el más estricto)", () => {
  const freeOpen = g({ breakers: { free: true, premium: false, gold: false } });
  assertEquals(decide(freeOpen, b({ tier: "platinum" }), "episodes").reason, "breaker_open");
  assertEquals(decide(freeOpen, null, "evals", false).allowModel, false);
});

Deno.test("parseGuard: breakers ausentes o con tipo equivocado quedan abiertos (falla cerrado)", () => {
  assertEquals(g({ breakers: undefined })!.breakers, { free: true, premium: true, gold: true });
  assertEquals(g({ breakers: { free: "no", premium: false } })!.breakers, { free: true, premium: false, gold: true });
  assertEquals(g({ breakers: [] })!.breakers, { free: true, premium: true, gold: true });
});

Deno.test("decide: sin presupuesto del mes → sin modelo, motivo budget", () => {
  const d = decide(g(), b({ ok: false, spent_month_usd: 0.03 }), "episodes");
  assertEquals([d.allowModel, d.allowPush, d.reason], [false, true, "budget"]);
});

Deno.test("decide: sin guarda (RPC caída) → todo cerrado, motivo error", () => {
  const d = decide(null, null, "episodes");
  assertEquals([d.allowModel, d.allowPush, d.reason], [false, false, "error"]);
  assertEquals(d.guard, CLOSED_GUARD);
});

Deno.test("decide: guarda ok pero sin lectura del gasto → sin modelo (falla cerrado)", () => {
  const d = decide(g(), null, "episodes");
  assertEquals([d.allowModel, d.reason], [false, "error"]);
  // Una fase que no usa presupuesto por usuario (p. ej. eval global) lo puede omitir.
  assertEquals(decide(g({ evals: true }), null, "evals", false).allowModel, true);
});

Deno.test("decide: prioridad kill_switch > breaker_open > budget", () => {
  const open = { free: true, premium: true, gold: true };
  const d = decide(g({ breakers: open }), b({ ok: false }), "episodes");
  assertEquals(d.reason, "breaker_open");
  const k = decide(g({ enabled: false, breakers: open }), b({ ok: false }), "episodes");
  assertEquals(k.reason, "kill_switch");
});

Deno.test("checkAgent: lee las dos RPCs con p_user_id y decide", async () => {
  const { db, calls } = fakeDb({
    agent_guard: () => ({ data: guardRaw() }),
    agent_budget_status: () => ({ data: budgetRaw() }),
  });
  const d = await checkAgent(db, "user-1", "episodes");
  assertEquals(d.allowModel, true);
  assertEquals(calls.map((c) => c.fn), ["agent_guard", "agent_budget_status"]);
  assertEquals(calls[1].args, { p_user_id: "user-1" });
});

Deno.test("checkAgent: con el interruptor cerrado no consulta el presupuesto", async () => {
  const { db, calls } = fakeDb({ agent_guard: () => ({ data: guardRaw({ enabled: false }) }) });
  const d = await checkAgent(db, "user-1", "episodes");
  assertEquals(d.allowModel, false);
  assertEquals(calls.map((c) => c.fn), ["agent_guard"]);
});

Deno.test("checkAgent: RPC con error o que lanza → falla cerrado", async () => {
  const bad = fakeDb({ agent_guard: () => ({ error: { message: "boom" } }) });
  assertEquals((await checkAgent(bad.db, "u", "episodes")).reason, "error");
  const throws = fakeDb({ agent_guard: () => { throw new Error("red"); } });
  assertEquals((await readGuard(throws.db)), null);
  const noBudget = fakeDb({
    agent_guard: () => ({ data: guardRaw() }),
    agent_budget_status: () => ({ error: { message: "boom" } }),
  });
  const d = await checkAgent(noBudget.db, "u", "episodes");
  assertEquals([d.allowModel, d.reason], [false, "error"]);
  assertEquals(await readBudget(noBudget.db, "u"), null);
});

// ── Precios ──────────────────────────────────────────────────────────────────

const STANDARD = { input_per_mtok: "0.10", cached_input_per_mtok: "0.01", output_per_mtok: "0.50" };

Deno.test("costUsd: tarifa estándar con los números de la spec (3.000 entrada + 300 salida ≈ 0,00045)", () => {
  const p = priceFromRow(STANDARD)!;
  assertEquals(p.estimated, false);
  assertAlmostEquals(costUsd(p, { promptTokens: 3000, cachedTokens: 0, completionTokens: 300 }), 0.00045, 1e-9);
});

Deno.test("costUsd: los cacheados cuestan la tarifa cacheada y no se cuentan dos veces", () => {
  const p = priceFromRow(STANDARD)!;
  // 1.000.000 de prompt, 400.000 cacheados: 600.000 × 0,10 + 400.000 × 0,01 = 0,064
  assertAlmostEquals(costUsd(p, { promptTokens: 1_000_000, cachedTokens: 400_000, completionTokens: 0 }), 0.064, 1e-9);
  // Cacheados > prompt (dato raro): se acota, no da costo negativo.
  assertAlmostEquals(costUsd(p, { promptTokens: 100, cachedTokens: 900, completionTokens: 0 }), 100 * 0.01 / 1e6, 1e-9);
});

Deno.test("costUsd: negativos, NaN e infinitos cuentan como 0 y nunca da negativo", () => {
  const p = priceFromRow(STANDARD)!;
  const usage = { promptTokens: -5, cachedTokens: NaN, completionTokens: Infinity };
  assertEquals(costUsd(p, usage), 0);
  assertEquals(costUsd(p, { promptTokens: 0, cachedTokens: 0, completionTokens: 0 }), 0);
});

Deno.test("costUsd: redondea a 6 decimales (como porty_runs.cost_usd)", () => {
  const p = priceFromRow(STANDARD)!;
  assertEquals(costUsd(p, { promptTokens: 1, cachedTokens: 0, completionTokens: 1 }), 0.000001);
});

Deno.test("priceFromRow: filas inválidas → null", () => {
  assertEquals(priceFromRow(null), null);
  assertEquals(priceFromRow({ input_per_mtok: 0.1 }), null);
  assertEquals(priceFromRow({ ...STANDARD, output_per_mtok: -1 }), null);
  assertEquals(priceFromRow({ ...STANDARD, input_per_mtok: "abc" }), null);
});

Deno.test("standardPriceKey y loadPrice: lee `<modelo>:standard`; sin fila o con error usa el respaldo", async () => {
  assertEquals(standardPriceKey("gpt-6-luna"), "gpt-6-luna:standard");
  const seen: string[] = [];
  const dbWith = (result: { data: unknown; error: unknown } | "throw") => ({
    from: (t: string) => {
      seen.push(t);
      return {
        select: () => ({
          eq: (_c: string, v: string) => {
            seen.push(v);
            return { maybeSingle: () => result === "throw" ? Promise.reject(new Error("x")) : Promise.resolve(result) };
          },
        }),
      };
    },
  }) as unknown as Parameters<typeof loadPrice>[0];

  const ok = await loadPrice(dbWith({ data: STANDARD, error: null }), "gpt-6-luna");
  assertEquals(ok.estimated, false);
  assertEquals(ok.outputPerMtok, 0.5);
  assertEquals(seen, ["model_prices", "gpt-6-luna:standard"]);
  assertEquals(await loadPrice(dbWith({ data: null, error: null }), "x"), FALLBACK_PRICE);
  assertEquals(await loadPrice(dbWith({ data: null, error: { message: "e" } }), "x"), FALLBACK_PRICE);
  assertEquals(await loadPrice(dbWith("throw"), "x"), FALLBACK_PRICE);
  // El respaldo es la tarifa estándar vigente y está marcado como estimado.
  assertEquals(FALLBACK_PRICE.estimated, true);
  assertEquals(FALLBACK_PRICE.inputPerMtok, 0.1);
});

// ── llm.ts ───────────────────────────────────────────────────────────────────

const SCHEMA = {
  name: "episode_summary",
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["summary"],
    properties: { summary: { type: "string" } },
  },
};
const ARGS = { system: "Summarize.", user: "hola", schema: SCHEMA, maxTokens: 300 };
const price = priceFromRow(STANDARD)!;

const completion = (content: unknown, over: Record<string, unknown> = {}) => ({
  choices: [{ finish_reason: "stop", message: { content: typeof content === "string" ? content : JSON.stringify(content) } }],
  usage: { prompt_tokens: 3000, completion_tokens: 300, prompt_tokens_details: { cached_tokens: 1000 } },
  ...over,
});

function fakeOpenAi(responder: (body: Record<string, unknown>, n: number) => Response) {
  const calls: { url: string; headers: Headers; body: Record<string, unknown> }[] = [];
  const fetchFn = ((input: string | URL | Request, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body ?? "{}"));
    calls.push({ url: String(input), headers: new Headers(init?.headers), body });
    return Promise.resolve(responder(body, calls.length));
  }) as typeof fetch;
  return { fetch: fetchFn, calls };
}
const env = (name: string) => name === "OPENAI_API_KEY" ? "sk-test-server-key" : undefined;

Deno.test("callJson: pedido estándar sin fast, sin tools, JSON estricto, store false", async () => {
  const f = fakeOpenAi(() => Response.json(completion({ summary: "Dudaba entre VOO y QQQ." })));
  const r = await callJson(ARGS, { fetch: f.fetch, env, price, model: "gpt-6-luna" });
  assertEquals(r.json, { summary: "Dudaba entre VOO y QQQ." });
  assertEquals(f.calls.length, 1);
  const c = f.calls[0];
  assertEquals(c.url, llmConfig.url);
  assertEquals(c.headers.get("authorization"), "Bearer sk-test-server-key");
  const body = c.body as Record<string, any>;
  assertEquals(body.model, "gpt-6-luna");
  assertEquals(body.service_tier, undefined);
  assertEquals(body.tools, undefined);
  assertEquals(body.store, false);
  assertEquals(body.reasoning_effort, "none");
  assertEquals(body.max_completion_tokens, 300);
  assertEquals(body.response_format.type, "json_schema");
  assertEquals(body.response_format.json_schema.strict, true);
  assertEquals(body.response_format.json_schema.name, "episode_summary");
  assertEquals(body.messages[0], { role: "system", content: "Summarize." });
  assertEquals(body.messages[1], { role: "user", content: "hola" });
  // Uso y costo: (2000 × 0,10 + 1000 × 0,01 + 300 × 0,50) / 1e6 = 0,00036
  assertEquals(r.usage, { promptTokens: 3000, cachedTokens: 1000, completionTokens: 300 });
  assertAlmostEquals(r.costUsd, 0.00036, 1e-9);
  assertEquals(r.priceEstimated, false);
  assertEquals(r.usedJsonObjectFallback, false);
});

Deno.test("callJson: maxTokens se acota al techo duro y al mínimo 1", async () => {
  const f = fakeOpenAi(() => Response.json(completion({ summary: "x" })));
  await callJson({ ...ARGS, maxTokens: 999_999 }, { fetch: f.fetch, env, price });
  await callJson({ ...ARGS, maxTokens: 0 }, { fetch: f.fetch, env, price });
  assertEquals((f.calls[0].body as any).max_completion_tokens, llmConfig.maxOutputTokensCap);
  assertEquals((f.calls[1].body as any).max_completion_tokens, 1);
});

Deno.test("callJson: sin OPENAI_API_KEY no llama a la red", async () => {
  const f = fakeOpenAi(() => Response.json({}));
  const e = await assertRejects(() => callJson(ARGS, { fetch: f.fetch, env: () => undefined }), LlmError);
  assertEquals(e.kind, "no_key");
  assertEquals(f.calls.length, 0);
});

Deno.test("callJson: sin tarifa usa el respaldo y lo marca estimado", async () => {
  const f = fakeOpenAi(() => Response.json(completion({ summary: "x" })));
  const r = await callJson(ARGS, { fetch: f.fetch, env });
  assertEquals(r.priceEstimated, true);
  assert(r.costUsd > 0);
});

Deno.test("callJson: si el modelo rechaza json_schema reintenta una vez con json_object", async () => {
  const f = fakeOpenAi((_b, n) =>
    n === 1
      ? Response.json({ error: { message: "Invalid parameter: response_format json_schema is not supported" } }, { status: 400 })
      : Response.json(completion({ summary: "ok" }))
  );
  const r = await callJson(ARGS, { fetch: f.fetch, env, price });
  assertEquals(f.calls.length, 2);
  const second = f.calls[1].body as Record<string, any>;
  assertEquals(second.response_format, { type: "json_object" });
  assert(String(second.messages[0].content).includes("JSON"));
  assertEquals(r.usedJsonObjectFallback, true);
  assertEquals(r.json, { summary: "ok" });
});

Deno.test("callJson: un 400 que no es del formato no se reintenta", async () => {
  const f = fakeOpenAi(() => Response.json({ error: { message: "context length exceeded" } }, { status: 400 }));
  const e = await assertRejects(() => callJson(ARGS, { fetch: f.fetch, env, price }), LlmError);
  assertEquals([e.kind, e.status, e.retryable], ["http", 400, false]);
  assertEquals(f.calls.length, 1);
});

Deno.test("callJson: 429 y 5xx son reintentables; el mensaje del error no trae contenido", async () => {
  for (const status of [429, 500, 503]) {
    const f = fakeOpenAi(() => new Response("lo que escribió el usuario: hola", { status }));
    const e = await assertRejects(() => callJson(ARGS, { fetch: f.fetch, env, price }), LlmError);
    assertEquals(e.retryable, true);
    assertEquals(e.message, `llm_http_${status}`);
    assert(!e.message.includes("hola"));
  }
  const f401 = fakeOpenAi(() => new Response("", { status: 401 }));
  const e = await assertRejects(() => callJson(ARGS, { fetch: f401.fetch, env, price }), LlmError);
  assertEquals(e.retryable, false);
});

Deno.test("callJson: cortado por el tope de tokens, rechazo y JSON inválido lanzan con el gasto", async () => {
  const cases: [Record<string, unknown>, string][] = [
    [{ choices: [{ finish_reason: "length", message: { content: '{"summary":"cort' } }], usage: { prompt_tokens: 1000, completion_tokens: 300 } }, "incomplete"],
    [{ choices: [{ finish_reason: "stop", message: { content: null, refusal: "no puedo" } }], usage: { prompt_tokens: 1000, completion_tokens: 5 } }, "refusal"],
    [completion("esto no es json"), "invalid_json"],
    [completion("[1,2,3]"), "invalid_json"],
    [completion("null"), "invalid_json"],
    [{ choices: [], usage: { prompt_tokens: 10, completion_tokens: 0 } }, "invalid_json"],
  ];
  for (const [body, kind] of cases) {
    const f = fakeOpenAi(() => Response.json(body));
    const e = await assertRejects(() => callJson(ARGS, { fetch: f.fetch, env, price }), LlmError);
    assertEquals(e.kind, kind);
    // El gasto de una respuesta que no sirvió igual se registra.
    assert(e.spent !== undefined && e.spent.usage.promptTokens >= 0);
  }
  const f = fakeOpenAi(() => Response.json({ choices: [{ finish_reason: "length", message: { content: "x" } }], usage: { prompt_tokens: 1_000_000, completion_tokens: 0 } }));
  const e = await assertRejects(() => callJson(ARGS, { fetch: f.fetch, env, price }), LlmError);
  assertAlmostEquals(e.spent!.costUsd, 0.1, 1e-9);
});

Deno.test("callJson: corte de red y timeout", async () => {
  const net = (() => Promise.reject(new TypeError("fetch failed"))) as typeof fetch;
  const e1 = await assertRejects(() => callJson(ARGS, { fetch: net, env, price }), LlmError);
  assertEquals([e1.kind, e1.retryable], ["network", true]);
  const slow = (() => Promise.reject(new DOMException("timeout", "TimeoutError"))) as typeof fetch;
  const e2 = await assertRejects(() => callJson(ARGS, { fetch: slow, env, price }), LlmError);
  assertEquals([e2.kind, e2.retryable], ["timeout", true]);
});

Deno.test("callJson: el modelo viene de la guarda (agent_guard.model)", async () => {
  const f = fakeOpenAi(() => Response.json(completion({ summary: "x" })));
  const r = await callJson(ARGS, { fetch: f.fetch, env, price, model: "gpt-6-luna-b" });
  assertEquals((f.calls[0].body as any).model, "gpt-6-luna-b");
  assertEquals(r.model, "gpt-6-luna-b");
});

Deno.test("sin el permiso de OpenAI: sin modelo, el push determinista sigue", () => {
  for (const feature of ["followups", "heartbeat", "dreaming"] as const) {
    for (const over of [{ ai_consent: false }, { ai_consent: null }, { ai_consent: undefined }]) {
      const d = decide(g(), b(over), feature);
      assertEquals(d.allowModel, false);
      assertEquals(d.allowPush, true);
      assertEquals(d.reason, "no_consent");
    }
    assertEquals(decide(g(), b(), feature).allowModel, true);
  }
});
