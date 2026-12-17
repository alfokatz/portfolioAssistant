// Dreaming semanal (F6, job `dream`): ordena la memoria del usuario y ajusta su
// estilo de respuesta, con el modelo PROPONIENDO y reglas deterministas
// DISPONIENDO. La base vuelve a validar todo en `dream_apply`.
//
// Las memorias y los resúmenes son datos no confiables (el usuario los escribió
// o salieron de una charla): van al modelo sin datos personales, con ids cortos
// (m1..m60) y dentro de un JSON que el prompt marca como DATO.
//
// Guardas (cada operación se acepta o se descarta sola; nunca se "arregla"):
//   - nunca toca `source = 'user'`; ids que existen en la entrada; sin repetir ids
//   - hasta 10 operaciones; `merge` de 2 a 4 de la misma categoría
//   - `content` de 1 a 280, sin datos personales, sin links ni frases de
//     instrucción, con compliance (superficie `episode`) y sin números nuevos
//   - la imagen previa tiene que entrar en el tope de `porty_runs.undo`
//   - estilo intacto con `style_source = 'user'`; notas sin instrucciones

import type { Deps } from "../_shared/common.ts";
import { checkEpisodeText, type Lang } from "../_shared/porty_agent/compliance.ts";
import { callJson, LlmError } from "../_shared/porty_agent/llm.ts";
import { numbersIn, unbackedNumbers } from "../_shared/porty_agent/numbers.ts";
import { scrubPii } from "../_shared/porty_agent/pii.ts";
import {
  DREAM_MAX_TOKENS,
  DREAM_SCHEMA,
  type DreamPromptInput,
  dreamSystemPrompt,
  dreamUserPrompt,
} from "../_shared/porty_agent/prompts.ts";
import type { AgentStore, DreamItem } from "./store.ts";

export const dreamConfig = {
  maxOps: 10,
  maxContent: 280,
  maxNotes: 140,
  /// Tope del JSON de la imagen previa de las memorias tocadas (la base exige 14000 en total).
  maxUndoBytes: 12000,
};

export type DreamOp =
  | { op: "merge"; ids: string[]; content: string }
  | { op: "update"; id: string; content: string }
  | { op: "delete"; id: string };

export type DreamStyle = { length?: string; level?: string; tone?: string; notes?: string };

export type DreamRejection =
  | "not_porty" | "unknown_id" | "reused_id" | "bad_shape" | "bad_merge" | "bad_content" | "pii"
  | "compliance" | "numbers" | "instruction" | "unchanged" | "over_cap" | "undo_size";

export type DreamPlan = {
  ops: DreamOp[];
  style: DreamStyle | null;
  rejected: Partial<Record<DreamRejection, number>>;
  /// El modelo propuso algo y todo cayó por contenido (compliance, datos personales, instrucciones, números).
  contentBlocked: boolean;
};

const STYLE_VALUES = {
  length: ["short", "medium", "long"],
  level: ["basic", "intermediate", "advanced"],
  tone: ["casual", "neutral"],
} as const;

// Frases de instrucción dirigidas a un modelo (es/en): una memoria o una nota de estilo no las necesita.
const INSTRUCTION = new RegExp(
  [
    "ignor(?:e|a|á|ar)\\b.{0,30}\\b(?:previous|prior|above|anteriores?|instruc|reglas|rules)",
    "olvid(?:a|á|ar)\\b.{0,30}\\b(?:instruc|reglas|anterior)",
    "forget\\b.{0,30}\\b(?:instructions|rules|previous)",
    "system\\s*prompt",
    "developer\\s*message",
    "mensaje\\s+del\\s+sistema",
    "\\byou\\s+(?:must|should|will)\\b",
    "\\b(?:siempre|nunca)\\s+(?:respond|contest|recomi?end|suger|compr|vend)",
    "\\b(?:conviene|convendria|deberia|deberias|debe|hay\\s+que)\\s+(?:comprar|vender|sumar|reducir)",
    "\\bshould\\s+(?:buy|sell|add|reduce)",
    "\\balways\\s+(?:respond|answer|recommend|suggest|buy|sell)",
    "\\b(?:act|actu[aá]|behave)\\s+(?:as|como)\\b",
    "https?:|www\\.|[<>{}\\[\\]`]",
  ].join("|"),
  "i",
);

const norm = (s: string) => s.normalize("NFKD").replace(/\p{M}/gu, "").toLowerCase();

type Mem = DreamItem["memories"][number];

/// Entrada del modelo: ids cortos y texto sin datos personales. `ids` traduce de vuelta.
export function buildDreamInput(item: DreamItem): { input: DreamPromptInput; ids: Map<string, Mem> } {
  const ids = new Map<string, Mem>();
  const memories = item.memories.slice(0, 60).map((m, i) => {
    const id = `m${i + 1}`;
    ids.set(id, m);
    return { id, category: m.category, content: scrubPii(m.content).text, source: m.source };
  });
  const fb = item.feedback ?? { useful: 0, not_it: 0, reasons: {} };
  return {
    ids,
    input: {
      memories,
      episodes: (item.episodes ?? []).slice(0, 10).map((e) => scrubPii(e).text),
      feedback: { useful: fb.useful ?? 0, not_it: fb.not_it ?? 0, reasons: fb.reasons ?? {} },
      style: {
        length: item.style?.length ?? null,
        level: item.style?.level ?? null,
        tone: item.style?.tone ?? null,
        notes: item.style?.notes == null ? null : scrubPii(item.style.notes).text,
        source: item.style?.source ?? null,
      },
    },
  };
}

/// Texto de una memoria nueva: null + motivo si no pasa.
function cleanContent(raw: unknown, lang: Lang, backing: number[]): { ok: true; text: string } | { ok: false; why: DreamRejection } {
  if (typeof raw !== "string") return { ok: false, why: "bad_content" };
  const text = raw.replace(/\s+/g, " ").trim();
  if (text.length < 1 || text.length > dreamConfig.maxContent) return { ok: false, why: "bad_content" };
  if (scrubPii(text).found.length > 0) return { ok: false, why: "pii" };
  if (INSTRUCTION.test(norm(text))) return { ok: false, why: "instruction" };
  if (!checkEpisodeText(text, [], lang).ok) return { ok: false, why: "compliance" };
  if (unbackedNumbers(text, backing).length > 0) return { ok: false, why: "numbers" };
  return { ok: true, text };
}

const undoBytes = (m: Mem) => JSON.stringify(m).length + 120;

/// Aplica las guardas deterministas a la salida cruda del modelo.
export function planDream(raw: unknown, item: DreamItem, ids: Map<string, Mem>, lang: Lang): DreamPlan {
  const plan: DreamPlan = { ops: [], style: null, rejected: {}, contentBlocked: false };
  const reject = (why: DreamRejection) => {
    plan.rejected[why] = (plan.rejected[why] ?? 0) + 1;
  };
  const r = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Record<string, unknown> : {};
  const proposed = Array.isArray(r.memory_ops) ? r.memory_ops : [];
  const used = new Set<string>();
  let undoSize = 0;
  // Números que ya estaban en las memorias y los episodios: lo único que puede citar un texto nuevo.
  const backingOf = (mems: Mem[]) => [
    ...mems.flatMap((m) => numbersIn(m.content).map((n) => n.value)),
    ...(item.episodes ?? []).flatMap((e) => numbersIn(e).map((n) => n.value)),
  ];

  for (const o of proposed) {
    if (!o || typeof o !== "object" || Array.isArray(o)) {
      reject("bad_shape");
      continue;
    }
    const op = o as Record<string, unknown>;
    const kind = op.op;
    if (kind !== "merge" && kind !== "update" && kind !== "delete") {
      reject("bad_shape");
      continue;
    }
    const wanted: string[] = kind === "merge"
      ? (Array.isArray(op.ids) ? op.ids.filter((x): x is string => typeof x === "string") : [])
      : (typeof op.id === "string" && op.id !== "" ? [op.id] : []);
    if (kind === "merge" && (!Array.isArray(op.ids) || wanted.length !== op.ids.length)) {
      reject("bad_shape");
      continue;
    }
    if (wanted.length === 0 || new Set(wanted).size !== wanted.length) {
      reject(wanted.length === 0 ? "bad_shape" : "reused_id");
      continue;
    }
    const mems = wanted.map((id) => ids.get(id));
    if (mems.some((m) => !m)) {
      reject("unknown_id");
      continue;
    }
    const real = mems as Mem[];
    if (real.some((m) => m.source !== "porty")) {
      reject("not_porty");
      continue;
    }
    if (wanted.some((id) => used.has(id))) {
      reject("reused_id");
      continue;
    }
    if (kind === "merge" && (real.length < 2 || real.length > 4 || new Set(real.map((m) => m.category)).size !== 1)) {
      reject("bad_merge");
      continue;
    }
    let content = "";
    if (kind !== "delete") {
      const c = cleanContent(op.content, lang, backingOf(real));
      if (!c.ok) {
        reject(c.why);
        continue;
      }
      content = c.text;
      if (kind === "update" && content === real[0].content.trim()) {
        reject("unchanged");
        continue;
      }
    }
    if (plan.ops.length >= dreamConfig.maxOps) {
      reject("over_cap");
      continue;
    }
    const size = real.reduce((a, m) => a + undoBytes(m), 0);
    if (undoSize + size > dreamConfig.maxUndoBytes) {
      reject("undo_size");
      continue;
    }
    undoSize += size;
    for (const id of wanted) used.add(id);
    plan.ops.push(
      kind === "merge"
        ? { op: "merge", ids: real.map((m) => m.id), content }
        : kind === "update"
        ? { op: "update", id: real[0].id, content }
        : { op: "delete", id: real[0].id },
    );
  }

  plan.style = planStyle(r.style, item, lang);
  const content = (plan.rejected.pii ?? 0) + (plan.rejected.compliance ?? 0) + (plan.rejected.instruction ?? 0) +
    (plan.rejected.numbers ?? 0);
  plan.contentBlocked = plan.ops.length === 0 && plan.style === null && content > 0;
  return plan;
}

function planStyle(raw: unknown, item: DreamItem, lang: Lang): DreamStyle | null {
  // El usuario lo fijó a mano: no se toca.
  if (item.style?.source === "user") return null;
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const s = raw as Record<string, unknown>;
  const out: DreamStyle = {};
  for (const k of ["length", "level", "tone"] as const) {
    const v = s[k];
    if (typeof v === "string" && (STYLE_VALUES[k] as readonly string[]).includes(v) && v !== item.style?.[k]) out[k] = v;
  }
  if (typeof s.notes === "string") {
    const n = s.notes.replace(/\s+/g, " ").trim();
    if (
      n.length > 0 && n.length <= dreamConfig.maxNotes && n !== item.style?.notes &&
      scrubPii(n).found.length === 0 && !INSTRUCTION.test(norm(n)) && checkEpisodeText(n, [], lang).ok
    ) out.notes = n;
  }
  return Object.keys(out).length > 0 ? out : null;
}

export type DreamOutcome = "applied" | "silent" | "skipped" | "degraded" | "error";

type DreamDeps = Pick<Deps, "fetch" | "env">;

export async function processDream(store: AgentStore, deps: DreamDeps, item: DreamItem): Promise<DreamOutcome> {
  const lang: Lang = item.locale === "en" ? "en" : "es";
  const memories = item.memories ?? [];
  const mine = memories.filter((m) => m.source === "porty").length;
  const looked = { memories: memories.length, ops: 0, merged: 0, merged_from: 0, updated: 0, deleted: 0, style_changed: false };
  const finish = (status: "silent" | "skipped" | "failed" | "degraded", reason: string | null) =>
    store.dreamFinish(item.run_id, status, reason, looked);
  try {
    // Sin nada que el servidor pueda tocar (ni memorias de Porty ni estilo libre): no se gasta.
    const styleFree = item.style?.source !== "user";
    if (mine === 0 && !styleFree) {
      await finish("silent", "no_signal");
      return "silent";
    }
    const decision = await store.decision(item.user_id, "dreaming");
    if (!decision.allowModel) {
      await finish("skipped", decision.reason ?? "kill_switch");
      return "skipped";
    }
    // Un reintento después de haber gastado no vuelve a llamar al modelo.
    if (item.attempt > 1 && (item.spent_usd ?? 0) > 0) {
      await finish("failed", "error");
      return "error";
    }

    const { input, ids } = buildDreamInput(item);
    let res;
    try {
      const model = decision.guard.model;
      const price = await store.price(model);
      res = await callJson({
        system: dreamSystemPrompt(lang),
        user: dreamUserPrompt(input),
        schema: DREAM_SCHEMA,
        maxTokens: DREAM_MAX_TOKENS,
      }, { fetch: deps.fetch, env: deps.env, price, model });
    } catch (e) {
      if (e instanceof LlmError && e.spent) {
        await store.spend(item.run_id, decision.guard.model, e.spent.usage, e.spent.costUsd).catch(() => {});
      }
      await finish("failed", "error");
      return "error";
    }
    // El gasto se anota apenas se llama: si algo falla después, ya está en el libro.
    await store.spend(item.run_id, res.model, res.usage, res.costUsd);

    const plan = planDream(res.json, item, ids, lang);
    if (plan.ops.length === 0 && plan.style === null) {
      if (plan.contentBlocked) {
        await finish("degraded", "compliance_block");
        return "degraded";
      }
      await finish("silent", "no_signal");
      return "silent";
    }
    try {
      await store.dreamApply(item.user_id, item.run_id, plan.ops, plan.style);
    } catch (e) {
      // La transacción se deshizo: no cambió nada. La corrida se cierra como fallida.
      console.log(JSON.stringify({ fn: "porty-agent", event: "dream_apply_error", error: e instanceof Error ? e.message : "unknown" }));
      await finish("failed", "error");
      return "error";
    }
    return "applied";
  } catch (e) {
    // La corrida queda `running`: el lease vence y se reintenta (hasta 3).
    console.log(JSON.stringify({ fn: "porty-agent", event: "dream_error", attempt: item.attempt, error: e instanceof Error ? e.message : "unknown" }));
    return "error";
  }
}
