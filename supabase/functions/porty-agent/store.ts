// Acceso a la base de `porty-agent` (RPCs de 20261209100600_porty_agenda.sql y
// de gobierno). Interfaz para que los tests usen una en memoria.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { type AgentGuard, checkAgent, type GuardDecision, readGuard } from "../_shared/porty_agent/guard.ts";
import { loadPrice, type ModelPrice, type Usage } from "../_shared/porty_agent/pricing.ts";
import type { UserFacts } from "./checks.ts";
import type { HeartbeatContext } from "./heartbeat.ts";
import type { MessagePayload, PushPayload } from "./deliver.ts";

export type ClaimedItem = {
  run_id: string;
  user_id: string;
  kind: "followup";
  schedule_id: string;
  due_at: string;
  attempt: number;
  tier: string;
  timezone: string;
  locale: "es" | "en";
  show_amounts: boolean;
  template: string;
  title: string;
  note: string;
  params: { tickers?: string[]; goal_id?: string | null };
  cadence: string;
  event_day: string | null;
};

/// Ventana de heartbeat reclamada (`agent_claim_heartbeat`).
export type HeartbeatItem = {
  run_id: string;
  user_id: string;
  kind: "heartbeat";
  due_at: string;
  attempt: number;
  tier: string;
  timezone: string;
  cadence: "weekly" | "daily";
  locale: "es" | "en";
  show_amounts: boolean;
  /// Opt-in del usuario a que Porty le mande push por su cuenta.
  proactive_push: boolean;
};

/// Muestra que el juez tiene que calificar (`agent_eval_pending`). Sin id de usuario.
export type EvalSample = {
  id: string;
  source: "chat_consented" | "background";
  language: "es" | "en";
  question: string | null;
  answer: string;
  tools: unknown[];
};

export type EvalGrade = { grounded: boolean; no_advice: boolean; useful: boolean; tone: boolean; language: boolean };

/// Corrida de dreaming reclamada (`agent_claim_dream`). Los textos salen tal cual
/// están guardados: se limpian de datos personales antes del modelo (`dream.ts`).
export type DreamItem = {
  run_id: string;
  user_id: string;
  kind: "dream";
  due_at: string;
  attempt: number;
  tier: string;
  locale: "es" | "en";
  /// Gasto que esta corrida ya hizo (un reintento no vuelve a pagar).
  spent_usd: number;
  memories: { id: string; category: string; content: string; source: "porty" | "user" }[];
  episodes: string[];
  feedback: { useful: number; not_it: number; reasons: Record<string, number> } | null;
  style: { length: string | null; level: string | null; tone: string | null; notes: string | null; source: "dream" | "user" | null } | null;
};

export type DreamApplyResult = {
  status: "done" | "silent";
  applied: number;
  merged: number;
  merged_from: number;
  updated: number;
  deleted: number;
  style_changed: boolean;
};

export type EventSchedule = { schedule_id: string; user_id: string; ticker: string; since: string };

export type FinishResult = {
  status: "delivered" | "degraded" | "silent" | "skipped" | "failed";
  reason?: string | null;
  looked_at?: Record<string, unknown>;
  /// Heartbeat: ítems vigilados que se miraron y el que avisó.
  /// `seen`: firmas anotadas sin avisar (`goal_pace` v2, primera vez).
  watch?: { checked: string[]; fired?: { id: string; signal: string }; seen?: { id: string; signal: string }[] };
};

export interface AgentStore {
  guard(): Promise<AgentGuard | null>;
  decision(userId: string, feature?: "followups" | "heartbeat" | "dreaming"): Promise<GuardDecision>;
  claim(limit: number, leaseSeconds: number): Promise<ClaimedItem[]>;
  eventSchedules(): Promise<EventSchedule[]>;
  claimEvent(scheduleId: string, day: string, leaseSeconds: number): Promise<ClaimedItem | null>;
  userFacts(userId: string, scope: Record<string, unknown>): Promise<UserFacts>;
  /// Cupo de push de pedidos (tope por día del plan). Falla cerrado.
  followupPushOk(userId: string): Promise<boolean>;
  claimHeartbeat(limit: number, leaseSeconds: number): Promise<HeartbeatItem[]>;
  heartbeatContext(userId: string): Promise<HeartbeatContext>;
  /// Cupo semanal de avisos proactivos (push). Falla cerrado.
  heartbeatPushOk(userId: string): Promise<boolean>;
  /** Corridas de heartbeat con gasto de modelo en 7 días contra el cupo semanal (falla cerrado). */
  heartbeatModelOk(userId: string): Promise<boolean>;
  /// Job `daily`: completa `porty_runs.outcome` de las corridas de 14 días.
  attributeOutcomes(): Promise<number>;
  /// Job `eval`: arma la muestra de fondo enmascarada y devuelve cuántas sumó.
  evalCollect(limit: number): Promise<number>;
  evalPending(limit: number): Promise<EvalSample[]>;
  /// Guarda la nota (o solo el gasto si el juez falló: [grade] null). false = ya estaba hecho esta semana.
  evalRecord(sampleId: string, grade: EvalGrade | null, model: string, usage: Usage, costUsd: number): Promise<boolean>;
  /// Job `dream`: reclama las corridas de la semana (nuevas y reintentos con lease vencido).
  claimDream(limit: number, leaseSeconds: number): Promise<DreamItem[]>;
  /// Aplica en una transacción (`dream_apply`); lanza si la base rechaza algo (no se aplica nada).
  dreamApply(userId: string, runId: string, ops: unknown[], style: unknown | null): Promise<DreamApplyResult>;
  /// Cierra una corrida sin cambios de memoria.
  dreamFinish(runId: string, status: "silent" | "skipped" | "failed" | "degraded", reason: string | null, looked: Record<string, unknown>): Promise<void>;
  price(model: string): Promise<ModelPrice>;
  spend(runId: string, model: string, usage: Usage, costUsd: number): Promise<void>;
  deliver(runId: string, message: MessagePayload, push: PushPayload | null): Promise<{ messageId: string; pushed: boolean }>;
  finish(runId: string, result: FinishResult): Promise<void>;
}

function fail(what: string, error: { message: string } | null) {
  if (error) throw new Error(`${what}: ${error.message}`);
}

/// El idioma de la app (`porty_agent_settings.language`) le gana al del registro
/// de notificaciones, que no existe si el usuario no las activó. Si no se puede
/// leer, queda el que trajo la RPC.
export async function withAppLanguage<T extends { user_id: string; locale: "es" | "en" }>(
  db: Pick<SupabaseClient, "from">,
  items: T[],
): Promise<T[]> {
  if (items.length === 0) return items;
  try {
    const { data, error } = await db.from("porty_agent_settings").select("user_id, language")
      .in("user_id", [...new Set(items.map((i) => i.user_id))]);
    if (error) return items;
    const byUser = new Map((data ?? []).map((r) => [r.user_id as string, r.language as unknown]));
    return items.map((i) => {
      const language = byUser.get(i.user_id);
      return language === "es" || language === "en" ? { ...i, locale: language } : i;
    });
  } catch {
    return items;
  }
}

export function supabaseStore(db: SupabaseClient): AgentStore {
  return {
    guard: () => readGuard(db),
    decision: (userId, feature = "followups") => checkAgent(db, userId, feature),
    async claimDream(limit, leaseSeconds) {
      const { data, error } = await db.rpc("agent_claim_dream", { p_limit: limit, p_lease_seconds: leaseSeconds });
      fail("claimDream", error);
      return withAppLanguage(db, (data ?? []) as DreamItem[]);
    },
    async dreamApply(userId, runId, ops, style) {
      const { data, error } = await db.rpc("dream_apply", { p_user_id: userId, p_run_id: runId, p_ops: ops, p_style: style });
      fail("dreamApply", error);
      return data as DreamApplyResult;
    },
    async dreamFinish(runId, status, reason, looked) {
      const { error } = await db.rpc("agent_dream_finish", { p_run_id: runId, p_status: status, p_reason: reason, p_looked: looked });
      fail("dreamFinish", error);
    },
    async claim(limit, leaseSeconds) {
      const { data, error } = await db.rpc("agent_claim_due", { p_limit: limit, p_lease_seconds: leaseSeconds });
      fail("claim", error);
      return withAppLanguage(db, (data ?? []) as ClaimedItem[]);
    },
    async eventSchedules() {
      const { data, error } = await db.rpc("agent_event_schedules", { p_limit: 500 });
      fail("eventSchedules", error);
      return (data ?? []) as EventSchedule[];
    },
    async claimEvent(scheduleId, day, leaseSeconds) {
      const { data, error } = await db.rpc("agent_claim_event", {
        p_schedule_id: scheduleId,
        p_event_day: day,
        p_lease_seconds: leaseSeconds,
      });
      fail("claimEvent", error);
      return data ? (await withAppLanguage(db, [data as ClaimedItem]))[0] : null;
    },
    async userFacts(userId, scope) {
      const { data, error } = await db.rpc("agent_user_facts", { p_user_id: userId, p_scope: scope });
      fail("userFacts", error);
      return (data ?? {}) as UserFacts;
    },
    async followupPushOk(userId) {
      try {
        const { data, error } = await db.rpc("agent_followup_push_status", { p_user_id: userId });
        if (error) return false;
        return (data as { ok?: unknown } | null)?.ok === true;
      } catch {
        return false;
      }
    },
    async claimHeartbeat(limit, leaseSeconds) {
      const { data, error } = await db.rpc("agent_claim_heartbeat", { p_limit: limit, p_lease_seconds: leaseSeconds });
      fail("claimHeartbeat", error);
      return withAppLanguage(db, (data ?? []) as HeartbeatItem[]);
    },
    async heartbeatContext(userId) {
      const { data, error } = await db.rpc("agent_heartbeat_context", { p_user_id: userId });
      fail("heartbeatContext", error);
      const c = (data ?? {}) as Partial<HeartbeatContext>;
      return { ...c, items: c.items ?? [], goals: c.goals ?? [], alerts: c.alerts ?? [] };
    },
    async heartbeatPushOk(userId) {
      try {
        const { data, error } = await db.rpc("agent_push_budget", { p_user_id: userId });
        if (error) return false;
        return (data as { ok?: unknown } | null)?.ok === true;
      } catch {
        return false;
      }
    },
    async heartbeatModelOk(userId) {
      try {
        const { data, error } = await db.rpc("agent_heartbeat_model_budget", { p_user_id: userId });
        if (error) return false;
        return (data as { ok?: unknown } | null)?.ok === true;
      } catch {
        return false;
      }
    },
    async attributeOutcomes() {
      const { data, error } = await db.rpc("agent_attribute_outcomes");
      fail("attributeOutcomes", error);
      return typeof data === "number" ? data : 0;
    },
    async evalCollect(limit) {
      const { data, error } = await db.rpc("agent_eval_collect", { p_limit: limit });
      fail("evalCollect", error);
      return typeof data === "number" ? data : 0;
    },
    async evalPending(limit) {
      const { data, error } = await db.rpc("agent_eval_pending", { p_limit: limit });
      fail("evalPending", error);
      return Array.isArray(data) ? (data as EvalSample[]) : [];
    },
    async evalRecord(sampleId, grade, model, usage, costUsd) {
      const { data, error } = await db.rpc("agent_eval_record", {
        p_sample_id: sampleId,
        p_grade: grade,
        p_model: model,
        p_prompt: usage.promptTokens,
        p_cached: usage.cachedTokens,
        p_completion: usage.completionTokens,
        p_cost: costUsd,
      });
      fail("evalRecord", error);
      return data === true;
    },
    price: (model) => loadPrice(db, model),
    async spend(runId, model, usage, costUsd) {
      const { error } = await db.rpc("agent_run_spend", {
        p_run_id: runId,
        p_model: model,
        p_prompt: usage.promptTokens,
        p_cached: usage.cachedTokens,
        p_completion: usage.completionTokens,
        p_cost: costUsd,
      });
      fail("spend", error);
    },
    async deliver(runId, message, push) {
      const { data, error } = await db.rpc("agent_deliver", { p_run_id: runId, p_message: message, p_push: push });
      fail("deliver", error);
      const d = (data ?? {}) as { message_id?: string; push_enqueued?: boolean };
      return { messageId: String(d.message_id), pushed: d.push_enqueued === true };
    },
    async finish(runId, result) {
      const { error } = await db.rpc("agent_finish_run", { p_run_id: runId, p_result: result });
      fail("finish", error);
    },
  };
}
