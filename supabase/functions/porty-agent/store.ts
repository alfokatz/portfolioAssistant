// Acceso a la base de `porty-agent` (RPCs de 20261209100600_porty_agenda.sql y
// de gobierno). Interfaz para que los tests usen una en memoria.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { type AgentGuard, checkAgent, type GuardDecision, readGuard } from "../_shared/porty_agent/guard.ts";
import { loadPrice, type ModelPrice, type Usage } from "../_shared/porty_agent/pricing.ts";
import type { UserFacts } from "./checks.ts";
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

export type EventSchedule = { schedule_id: string; user_id: string; ticker: string; since: string };

export type FinishResult = {
  status: "delivered" | "degraded" | "silent" | "skipped" | "failed";
  reason?: string | null;
  looked_at?: Record<string, unknown>;
};

export interface AgentStore {
  guard(): Promise<AgentGuard | null>;
  decision(userId: string): Promise<GuardDecision>;
  claim(limit: number, leaseSeconds: number): Promise<ClaimedItem[]>;
  eventSchedules(): Promise<EventSchedule[]>;
  claimEvent(scheduleId: string, day: string, leaseSeconds: number): Promise<ClaimedItem | null>;
  userFacts(userId: string, scope: Record<string, unknown>): Promise<UserFacts>;
  /// Cupo de push de pedidos (tope por día del plan). Falla cerrado.
  followupPushOk(userId: string): Promise<boolean>;
  price(model: string): Promise<ModelPrice>;
  spend(runId: string, model: string, usage: Usage, costUsd: number): Promise<void>;
  deliver(runId: string, message: MessagePayload, push: PushPayload | null): Promise<{ messageId: string; pushed: boolean }>;
  finish(runId: string, result: FinishResult): Promise<void>;
}

function fail(what: string, error: { message: string } | null) {
  if (error) throw new Error(`${what}: ${error.message}`);
}

export function supabaseStore(db: SupabaseClient): AgentStore {
  return {
    guard: () => readGuard(db),
    decision: (userId) => checkAgent(db, userId, "followups"),
    async claim(limit, leaseSeconds) {
      const { data, error } = await db.rpc("agent_claim_due", { p_limit: limit, p_lease_seconds: leaseSeconds });
      fail("claim", error);
      return (data ?? []) as ClaimedItem[];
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
      return (data ?? null) as ClaimedItem | null;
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
