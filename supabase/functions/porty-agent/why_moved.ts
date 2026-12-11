// B1 · "Lo que se publicó sobre lo que se te movió" (ola 3a).
//
// El servidor NO explica el movimiento (revisión legal O6): junta titulares
// textuales de la tenencia que se movió (título, medio, hora, enlace) y, a lo
// sumo, un modelo ELIGE Y ORDENA ids de esa lista. El texto del mensaje sale de
// plantilla (`buildWhyMoved`); el modelo nunca escribe prosa para el usuario.
//
// Este archivo es puro salvo `selectHeadlines` (llama al modelo con las
// dependencias que le pasa el handler). Sin red propia: los titulares los trae
// `deps.headlines` (en producción, `headlinesByTicker` de `_shared/gdelt.ts`).

import type { Headline } from "../_shared/gdelt.ts";
import { checkText, headlineExcluded, type Lang } from "../_shared/porty_agent/compliance.ts";
import { callJson, LlmError } from "../_shared/porty_agent/llm.ts";
import {
  WHY_MOVED_MAX_TOKENS,
  WHY_MOVED_SCHEMA,
  whyMovedSelectSystemPrompt,
  whyMovedSelectUserPrompt,
} from "../_shared/porty_agent/prompts.ts";
import type { WhyHeadline } from "../_shared/porty_agent/templates.ts";
import type { AgentStore } from "./store.ts";

export const whyMovedConfig = {
  /// Candidatos que ven el modelo y el desempate determinista.
  maxCandidates: 8,
  /// Titulares que llegan al mensaje.
  maxShown: 3,
  /// Largo máximo de un título (el mismo tope que la columna).
  maxTitle: 300,
  /// Ventana: desde tantas horas antes del día del movimiento hasta la corrida.
  windowHoursBefore: 48,
};

const dayStartMs = (day: string) => Date.parse(`${day}T00:00:00Z`);

/// Candidatos con id corto `h1..h8`: del medio permitido, https, dentro de la
/// ventana, sin calificaciones ni precios objetivo, sin repetidos, el más
/// reciente primero. Un titular que dispara una regla de contenido de la
/// bandeja (R1-R16) se descarta: lado seguro, no se muestra.
export function candidateHeadlines(raw: Headline[], moveDay: string, nowMs: number, lang: Lang): WhyHeadline[] {
  const from = dayStartMs(moveDay) - whyMovedConfig.windowHoursBefore * 3_600_000;
  const seen = new Set<string>();
  const out: Omit<WhyHeadline, "id">[] = [];
  for (const h of raw) {
    const title = typeof h.title === "string" ? h.title.replace(/\s+/g, " ").trim() : "";
    const t = Date.parse(h.published_at);
    if (!title || title.length > whyMovedConfig.maxTitle) continue;
    if (typeof h.url !== "string" || !/^https:\/\/[^\s]{3,255}$/.test(h.url)) continue;
    if (!h.source || !Number.isFinite(t) || t < from || t > nowMs) continue;
    if (headlineExcluded(title, lang)) continue;
    if (!checkText(title, { surface: "inbox", lang }).ok) continue;
    const key = title.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({ title, source: h.source, url: h.url, published_at: new Date(t).toISOString() });
  }
  out.sort((a, b) => b.published_at.localeCompare(a.published_at));
  return out.slice(0, whyMovedConfig.maxCandidates).map((h, i) => ({ id: `h${i + 1}`, ...h }));
}

/// Orden determinista (los más recientes primero, hasta 3): la red de seguridad.
export const deterministicPick = (candidates: WhyHeadline[]): WhyHeadline[] => candidates.slice(0, whyMovedConfig.maxShown);

/// Ids ⊆ candidatos, sin repetidos, hasta 3. Vacío es válido. Otra cosa: null.
export function validateSelection(json: unknown, candidates: WhyHeadline[]): WhyHeadline[] | null {
  const ids = (json as { headline_ids?: unknown } | null)?.headline_ids;
  if (!Array.isArray(ids) || ids.length > whyMovedConfig.maxShown) return null;
  const byId = new Map(candidates.map((c) => [c.id, c]));
  const picked: WhyHeadline[] = [];
  for (const id of ids) {
    const c = typeof id === "string" ? byId.get(id) : undefined;
    if (!c || picked.includes(c)) return null;
    picked.push(c);
  }
  return picked;
}

export type Selection = {
  headlines: WhyHeadline[];
  /// El orden lo eligió el modelo (la app lo rotula).
  aiOrdered: boolean;
  /// Motivo si se quiso usar el modelo y se cayó al orden determinista.
  degraded: string | null;
};

type LlmDeps = Parameters<typeof callJson>[1];

/// Elige los titulares que se muestran. Con 0 o 1 candidato no hace falta
/// modelo. Sin permiso de gasto (`modelOk` false, con su motivo en
/// `whyNot`) o ante cualquier falla: orden determinista, sin romper el aviso.
export async function selectHeadlines(
  store: Pick<AgentStore, "price" | "spend">,
  llm: Pick<LlmDeps, "fetch" | "env">,
  run: { run_id: string },
  move: { ticker: string; changePct: number; day: string },
  candidates: WhyHeadline[],
  model: string,
  gate: { modelOk: boolean; whyNot: string | null },
): Promise<Selection> {
  if (candidates.length <= 1) return { headlines: candidates, aiOrdered: false, degraded: null };
  const fallback = (reason: string): Selection => ({ headlines: deterministicPick(candidates), aiOrdered: false, degraded: reason });
  if (!gate.modelOk) return fallback(gate.whyNot ?? "kill_switch");
  try {
    const price = await store.price(model);
    const res = await callJson({
      system: whyMovedSelectSystemPrompt(),
      user: whyMovedSelectUserPrompt({
        ticker: move.ticker,
        move_pct: Math.round(Math.abs(move.changePct) * 10) / 10,
        move_day: move.day,
        headlines: candidates.map((c) => ({ id: c.id, title: c.title, source: c.source, published_at: c.published_at })),
      }),
      schema: WHY_MOVED_SCHEMA,
      maxTokens: WHY_MOVED_MAX_TOKENS,
    }, { fetch: llm.fetch, env: llm.env, price, model });
    // El gasto se anota apenas se llama.
    await store.spend(run.run_id, res.model, res.usage, res.costUsd);
    const picked = validateSelection(res.json, candidates);
    if (!picked) return fallback("fallback_template");
    return { headlines: picked, aiOrdered: picked.length > 0, degraded: null };
  } catch (e) {
    if (e instanceof LlmError && e.spent) {
      await store.spend(run.run_id, model, e.spent.usage, e.spent.costUsd).catch(() => {});
    }
    return fallback("error");
  }
}
