// porty-episode: resumen corto de una charla del chat (Porty agente, F1).
// Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F1 + adenda de
// compliance S2/S4) y docs/runbooks/porty-agent.md (contrato, interruptores).
//
//   POST /functions/v1/porty-episode   (JWT del usuario)
//
// Orden de las verificaciones, ANTES de llamar al modelo:
//   1. JWT, límite por minuto, tamaño y forma del pedido
//   2. guardas globales y tope de gasto del usuario (agent_guard / agent_budget_status)
//   3. flag `porty_episodes` (rollout)            → skipped/disabled
//   4. `remember_conversations`                   → skipped/remember_off
//   5. aviso reconocido y vigente (S2)            → skipped/no_notice
//   6. tope de 20 episodios por usuario y día     → skipped/daily_cap
//   7. mínimo de contenido                        → skipped/too_short
//   8. conversación ya guardada con igual o más turnos → skipped/stale
// Después: limpieza de datos personales → modelo (store:false, JSON estricto)
// → validación (compliance, números, tickers) → upsert → porty_runs.
//
// La transcripción no se guarda ni se loguea: solo el resumen validado.

import { bearer, corsHeaders, type Deps, json, typedError } from "../_shared/common.ts";
import type { GuardReason } from "../_shared/porty_agent/guard.ts";
import { callJson, type LlmDeps, LlmError } from "../_shared/porty_agent/llm.ts";
import {
  EPISODE_MAX_TOKENS,
  EPISODE_PROMPT_VERSION,
  EPISODE_SCHEMA,
  episodeSystemPrompt,
  episodeUserPrompt,
} from "../_shared/porty_agent/prompts.ts";
import type { Usage } from "../_shared/porty_agent/pricing.ts";
import {
  appLoop,
  fallbackEpisode,
  knownTickers,
  limits,
  type Loop,
  parseRequest,
  type PreviousLoops,
  scrubTurns,
  tooShort,
  validateModel,
} from "./episode.ts";
import { type EpisodeStore, type Gate, supabaseStore } from "./store.ts";

export const handlerConfig = {
  ratePerMinute: 6,
  /// Episodios por usuario y día (UTC) que llaman al modelo.
  dailyCap: 20,
  /// Versión vigente del aviso de "Recordar mis charlas". Si cambia el texto
  /// del aviso de forma material, se sube acá y la app lo vuelve a mostrar:
  /// hasta que se reconozca, todo da skipped/no_notice.
  noticeVersion: 1,
};

/// Motivos que ve la app. Los internos (breaker_open, error) se unen en
/// `kill_switch`; el real queda en `porty_runs.reason`.
export type SkipReason =
  | "disabled"
  | "remember_off"
  | "no_notice"
  | "too_short"
  | "daily_cap"
  | "budget"
  | "kill_switch"
  | "stale";

function log(fields: Record<string, unknown>) {
  // Nunca ids de usuario ni texto: solo qué pasó.
  console.log(JSON.stringify({ fn: "porty-episode", ...fields }));
}

const guardToSkip = (r: GuardReason | null): SkipReason => (r === "budget" ? "budget" : "kill_switch");

export async function handle(
  req: Request,
  deps: Deps,
  storeFor: (deps: Deps) => EpisodeStore = (d) => supabaseStore(d.db),
): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return typedError(405, "method_not_allowed", "POST only");

  const jwt = bearer(req);
  const userId = jwt ? await deps.authenticate(jwt) : null;
  if (!userId) return typedError(401, "unauthorized", "Missing or invalid JWT");

  const store = storeFor(deps);
  if (!(await store.rateLimitHit(userId, handlerConfig.ratePerMinute))) {
    return typedError(429, "rate_limited", "Too many requests");
  }

  // Tamaño: primero el header (sin leer el cuerpo), después el real.
  const declared = Number(req.headers.get("content-length") ?? "0");
  if (Number.isFinite(declared) && declared > limits.maxBodyBytes) {
    return typedError(413, "body_too_large", `Body over ${limits.maxBodyBytes} bytes`);
  }
  const raw = await req.text();
  if (new TextEncoder().encode(raw).length > limits.maxBodyBytes) {
    return typedError(413, "body_too_large", `Body over ${limits.maxBodyBytes} bytes`);
  }
  let body: unknown;
  try {
    body = JSON.parse(raw);
  } catch {
    return typedError(400, "invalid_body", "Body is not valid JSON");
  }
  const parsed = parseRequest(body, deps.now());
  if (!parsed.ok) return typedError(400, "invalid_body", parsed.message);
  const ep = parsed.value;

  const skipped = (reason: SkipReason) => json(200, { status: "skipped", reason });
  // Un skip que decidió el servidor deja una corrida (sin costo, no visible).
  // disabled, remember_off y stale no: son la elección del usuario o un reenvío.
  const recordSkip = async (reason: SkipReason, runReason: string) => {
    try {
      await store.recordRun({
        userId,
        sourceId: null,
        status: "skipped",
        reason: runReason,
        model: null,
        promptTokens: 0,
        cachedTokens: 0,
        completionTokens: 0,
        costUsd: 0,
        lookedAt: { turns: ep.turns.length },
        outcome: { skip: reason },
        visible: false,
      });
    } catch {
      log({ event: "record_run_failed" });
    }
  };

  // 2. Guardas globales y tope de gasto.
  const decision = await store.guard(userId);
  if (!decision.allowModel) {
    const reason = guardToSkip(decision.reason);
    await recordSkip(reason, decision.reason ?? "error");
    log({ event: "skipped", reason, guard: decision.reason });
    return skipped(reason);
  }

  // 3 a 8. Puerta del usuario: en este orden.
  let gate: Gate;
  try {
    gate = await store.gate(userId, ep.conversationId);
  } catch {
    log({ event: "gate_failed" });
    return typedError(500, "internal_error", "Could not read settings");
  }
  if (!gate.rollout) return skipped("disabled");
  if (!gate.remember) return skipped("remember_off");
  if (gate.noticeAt === null || gate.noticeVersion === null || gate.noticeVersion < handlerConfig.noticeVersion) {
    await recordSkip("no_notice", "no_notice");
    return skipped("no_notice");
  }
  if (gate.runsToday >= handlerConfig.dailyCap) {
    await recordSkip("daily_cap", "daily_cap");
    return skipped("daily_cap");
  }
  if (tooShort(ep.turns)) {
    await recordSkip("too_short", "too_short");
    return skipped("too_short");
  }
  if (gate.existingTurnCount !== null && gate.existingTurnCount >= ep.turnCount) return skipped("stale");

  // Datos personales conocidos tapados antes de salir hacia OpenAI. Todo lo
  // que sigue (modelo, validación, respaldo, guardado) usa el texto limpio.
  const { turns, replaced } = scrubTurns(ep.turns);
  const known = knownTickers(ep);

  let previous: PreviousLoops | null = null;
  try {
    previous = await store.previous(userId, ep.conversationId);
  } catch {
    log({ event: "previous_failed" });
  }

  const model = decision.guard.model;
  const price = await store.price(model);
  const llm: LlmDeps = { fetch: deps.fetch, env: deps.env, price, model };

  let usage: Usage = { promptTokens: 0, cachedTokens: 0, completionTokens: 0 };
  let costUsd = 0;
  let modelUsed: string | null = null;
  let degradedReason: string | null = null;
  let rules: string[] = [];
  let summary = "";
  let loops: Loop[] = [];
  let tickers: string[] = [];
  let resolved: { episode_id: string; loop_id: string }[] = [];

  try {
    const result = await callJson({
      system: episodeSystemPrompt(ep.language),
      user: episodeUserPrompt({
        turns,
        actions: ep.actions,
        previous: previous ? previous.loops.map((l, i) => ({ id: `p${i + 1}`, text: l.text })) : [],
      }),
      schema: EPISODE_SCHEMA,
      maxTokens: EPISODE_MAX_TOKENS,
    }, llm);
    usage = result.usage;
    costUsd = result.costUsd;
    modelUsed = result.model;

    const valid = validateModel(result.json, { lang: ep.language, turns, known, previous });
    if (valid.ok) {
      summary = valid.summary;
      tickers = valid.tickers;
      resolved = valid.resolved;
      const app = appLoop(ep.actions, ep.language);
      loops = [...valid.loops, ...(app ? [app] : [])];
    } else {
      degradedReason = valid.reason;
      rules = valid.rules;
    }
  } catch (e) {
    degradedReason = "error";
    if (e instanceof LlmError) {
      if (e.spent) {
        // La llamada llegó al modelo pero la respuesta no sirvió: se cobra igual.
        usage = e.spent.usage;
        costUsd = e.spent.costUsd;
        modelUsed = model;
      }
      log({ event: "llm_error", kind: e.kind, status: e.status });
    } else {
      log({ event: "llm_error", kind: "unexpected" });
    }
  }

  if (degradedReason !== null) {
    const fb = fallbackEpisode({ lang: ep.language, turns, actions: ep.actions, known });
    summary = fb.summary;
    loops = fb.loops;
    tickers = fb.tickers;
    resolved = [];
  }

  const run = {
    userId,
    model: modelUsed,
    promptTokens: usage.promptTokens,
    cachedTokens: usage.cachedTokens,
    completionTokens: usage.completionTokens,
    costUsd,
    lookedAt: { turns: ep.turns.length, pii_replaced: replaced },
  };

  let saved: { saved: boolean; id: string | null };
  try {
    saved = await store.save(userId, {
      conversation_id: ep.conversationId,
      started_at: ep.startedAt,
      ended_at: ep.endedAt,
      turn_count: ep.turnCount,
      language: ep.language,
      summary,
      open_loops: loops,
      tickers,
      actions: ep.actions,
      snapshot: ep.snapshot,
      prompt_version: EPISODE_PROMPT_VERSION,
      resolved,
    });
  } catch {
    log({ event: "save_failed" });
    await store.recordRun({
      ...run,
      sourceId: null,
      status: "failed",
      reason: "error",
      outcome: { rules },
      visible: false,
    }).catch(() => log({ event: "record_run_failed" }));
    return typedError(500, "internal_error", "Could not save the episode");
  }

  const status = saved.saved ? (degradedReason === null ? "done" : "degraded") : "skipped";
  try {
    await store.recordRun({
      ...run,
      sourceId: saved.id,
      status,
      reason: saved.saved ? degradedReason : "stale",
      outcome: saved.saved
        ? { loops: loops.length, tickers: tickers.length, resolved: resolved.length, rules }
        : { skip: "stale" },
      visible: saved.saved,
    });
  } catch {
    log({ event: "record_run_failed" });
  }
  log({ event: status, reason: degradedReason, cost_usd: costUsd });

  // Otro pedido de la misma charla ganó la carrera con más turnos.
  if (!saved.saved) return skipped("stale");

  return json(200, {
    status: "ok",
    degraded: degradedReason !== null,
    episode: { id: saved.id, summary, open_loops: loops, tickers },
  });
}
