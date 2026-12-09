// Acceso a la base de `porty-episode` (RPCs de 20261209100300_porty_episodes.sql
// y de 20261209100000_porty_agent_core.sql). Es una interfaz para que los tests
// usen una en memoria.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { checkAgent, type GuardDecision } from "../_shared/porty_agent/guard.ts";
import { loadPrice, type ModelPrice } from "../_shared/porty_agent/pricing.ts";
import type { Loop, PreviousLoops } from "./episode.ts";

/// Lo que se lee del usuario antes de gastar en el modelo.
export type Gate = {
  /// Flag `porty_episodes` prendido para este usuario.
  rollout: boolean;
  /// `remember_conversations` (sin fila = true).
  remember: boolean;
  noticeVersion: number | null;
  noticeAt: string | null;
  /// Corridas de episodio de hoy (UTC) que llamaron al modelo.
  runsToday: number;
  /// Turnos ya guardados de esta conversación (null si no hay).
  existingTurnCount: number | null;
};

export type EpisodeRow = {
  conversation_id: string;
  started_at: string;
  ended_at: string;
  turn_count: number;
  language: "es" | "en";
  summary: string;
  open_loops: Loop[];
  tickers: string[];
  actions: unknown[];
  snapshot: unknown | null;
  prompt_version: number;
  resolved: { episode_id: string; loop_id: string }[];
};

export type RunRecord = {
  userId: string;
  sourceId: string | null;
  status: "done" | "degraded" | "skipped" | "failed";
  reason: string | null;
  model: string | null;
  promptTokens: number;
  cachedTokens: number;
  completionTokens: number;
  costUsd: number;
  /// Solo conteos: nada de texto del usuario (S6).
  lookedAt: Record<string, unknown>;
  outcome: Record<string, unknown>;
  visible: boolean;
};

export interface EpisodeStore {
  rateLimitHit(userId: string, perMinute: number): Promise<boolean>;
  /// Guardas globales y tope de gasto del usuario (guard.ts).
  guard(userId: string): Promise<GuardDecision>;
  gate(userId: string, conversationId: string): Promise<Gate>;
  previous(userId: string, conversationId: string): Promise<PreviousLoops | null>;
  price(model: string): Promise<ModelPrice>;
  save(userId: string, row: EpisodeRow): Promise<{ saved: boolean; id: string | null }>;
  recordRun(run: RunRecord): Promise<void>;
}

function fail(what: string, error: { message: string } | null) {
  if (error) throw new Error(`${what}: ${error.message}`);
}

const asInt = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? Math.floor(v) : null);

export function supabaseStore(db: SupabaseClient): EpisodeStore {
  return {
    async rateLimitHit(userId, perMinute) {
      try {
        const { data, error } = await db.rpc("rate_limit_hit", {
          p_user_id: userId,
          p_bucket: "porty_episode",
          p_per_minute: perMinute,
        });
        // Falla cerrado: si el contador no responde, no se llama al modelo (un
        // límite que se abre cuando falla su RPC no limita nada).
        if (error) return false;
        return data === true;
      } catch {
        return false;
      }
    },
    guard: (userId) => checkAgent(db, userId, "episodes"),
    async gate(userId, conversationId) {
      const { data, error } = await db.rpc("porty_episode_gate", {
        p_user_id: userId,
        p_conversation_id: conversationId,
      });
      fail("gate", error);
      const g = (data ?? {}) as Record<string, unknown>;
      return {
        rollout: g.rollout === true,
        // Falla cerrado: si no es true explícito, no se recuerda.
        remember: g.remember === true,
        noticeVersion: asInt(g.notice_version),
        noticeAt: typeof g.notice_at === "string" ? g.notice_at : null,
        runsToday: asInt(g.runs_today) ?? 0,
        existingTurnCount: asInt(g.existing_turn_count),
      };
    },
    async previous(userId, conversationId) {
      const { data, error } = await db.rpc("porty_episode_previous", {
        p_user_id: userId,
        p_conversation_id: conversationId,
      });
      fail("previous", error);
      if (!data || typeof data !== "object") return null;
      const d = data as { episode_id?: unknown; loops?: unknown };
      if (typeof d.episode_id !== "string" || !Array.isArray(d.loops)) return null;
      const loops = d.loops
        .map((l) => l as { id?: unknown; text?: unknown })
        .filter((l) => typeof l.id === "string" && typeof l.text === "string")
        .map((l) => ({ id: l.id as string, text: l.text as string }));
      return loops.length > 0 ? { episodeId: d.episode_id, loops } : null;
    },
    price: (model) => loadPrice(db, model),
    async save(userId, row) {
      const { data, error } = await db.rpc("porty_episode_save", { p_user_id: userId, p: row });
      fail("save", error);
      const d = (data ?? {}) as { saved?: unknown; id?: unknown };
      return { saved: d.saved === true, id: typeof d.id === "string" ? d.id : null };
    },
    async recordRun(run) {
      const { error } = await db.rpc("agent_record_run", {
        p: {
          user_id: run.userId,
          kind: "episode",
          source_id: run.sourceId,
          status: run.status,
          reason: run.reason,
          model: run.model,
          prompt_tokens: run.promptTokens,
          cached_tokens: run.cachedTokens,
          completion_tokens: run.completionTokens,
          cost_usd: run.costUsd,
          looked_at: run.lookedAt,
          outcome: run.outcome,
          visible: run.visible,
        },
      });
      fail("recordRun", error);
    },
  };
}
