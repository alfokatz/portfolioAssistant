// Juez semanal (F5b, job `eval`): califica con el modelo una muestra de las
// respuestas de Porty con la rúbrica {grounded, no_advice, useful, tone,
// language} y guarda la nota en `porty_eval_samples.grade`.
//
// Es un gasto de la plataforma: solo corre con el interruptor general, el flag
// `evals` y `model_calls` prendidos y los cortacircuitos cerrados (se vuelve a
// leer la guarda antes de CADA muestra). Cada llamada anota su costo en una
// corrida `eval` invisible, así `agent_guard` la suma al tope horario/diario.
// Los tests usan un modelo falso (`deps.fetch`); nunca se llama al real.

import type { Deps } from "../_shared/common.ts";
import { decide, type GuardReason } from "../_shared/porty_agent/guard.ts";
import { callJson, LlmError } from "../_shared/porty_agent/llm.ts";
import { scrubPii } from "../_shared/porty_agent/pii.ts";
import { JUDGE_MAX_TOKENS, JUDGE_SCHEMA, judgeSystemPrompt, judgeUserPrompt } from "../_shared/porty_agent/prompts.ts";
import type { AgentStore, EvalGrade, EvalSample } from "./store.ts";

export const evalConfig = { backgroundSample: 50, maxSamples: 250 };

export type EvalSummary = {
  collected: number;
  judged: number;
  failed: number;
  stopped: GuardReason | null;
};

const KEYS = ["grounded", "no_advice", "useful", "tone", "language"] as const;

/// Nota válida: exactamente los cinco booleanos. Cualquier otra cosa es una falla del juez.
export function parseGrade(raw: unknown): EvalGrade | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const r = raw as Record<string, unknown>;
  if (Object.keys(r).length !== KEYS.length) return null;
  for (const k of KEYS) if (typeof r[k] !== "boolean") return null;
  return r as unknown as EvalGrade;
}

export async function runEval(store: AgentStore, deps: Pick<Deps, "fetch" | "env">): Promise<EvalSummary> {
  const out: EvalSummary = { collected: 0, judged: 0, failed: 0, stopped: null };
  const gate = async () => {
    const d = decide(await store.guard(), null, "evals", false);
    return d.allowModel ? d : null;
  };
  const first = decide(await store.guard(), null, "evals", false);
  if (!first.allowModel) {
    out.stopped = first.reason ?? "kill_switch";
    return out;
  }

  out.collected = await store.evalCollect(evalConfig.backgroundSample);
  const pending = (await store.evalPending(evalConfig.backgroundSample)).slice(0, evalConfig.maxSamples);

  for (const s of pending) {
    const d = await gate(); // la guarda se relee antes de cada llamada
    if (!d) {
      out.stopped = "breaker_open";
      break;
    }
    const ok = await judgeOne(store, deps, s, d.guard.model);
    if (ok) out.judged++;
    else out.failed++;
  }
  return out;
}

async function judgeOne(store: AgentStore, deps: Pick<Deps, "fetch" | "env">, s: EvalSample, model: string): Promise<boolean> {
  try {
    const price = await store.price(model);
    const res = await callJson({
      system: judgeSystemPrompt(),
      user: judgeUserPrompt({
        language: s.language,
        // Defensa en profundidad: aunque la muestra ya venga tapada, el juez (OpenAI) no ve datos personales (H5.3).
        question: s.question == null ? s.question : scrubPii(s.question).text,
        answer: scrubPii(s.answer).text,
        tools: s.tools ?? [],
      }),
      schema: JUDGE_SCHEMA,
      maxTokens: JUDGE_MAX_TOKENS,
    }, { fetch: deps.fetch, env: deps.env, price, model });
    const grade = parseGrade(res.json);
    await store.evalRecord(s.id, grade, res.model, res.usage, res.costUsd);
    return grade !== null;
  } catch (e) {
    if (e instanceof LlmError && e.spent) {
      await store.evalRecord(s.id, null, model, e.spent.usage, e.spent.costUsd).catch(() => {});
    }
    return false;
  }
}
