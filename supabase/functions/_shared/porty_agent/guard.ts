// Guardas del trabajo de fondo del agente: interruptor de corte, topes de
// gasto global (cortacircuito) y por usuario. Todo se decide con las RPCs
// `agent_guard` y `agent_budget_status` (solo service role).
//
// Falla cerrado: si no se puede leer una guarda, no se llama al modelo ni se
// manda push (el trabajo determinista sigue).

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

/// Qué fase pide permiso. `none` = solo se mira el interruptor general.
export type GuardFeature = "episodes" | "followups" | "heartbeat" | "dreaming" | "evals" | "none";

/// Motivos que se guardan en `porty_runs.reason` cuando algo se frena.
export type GuardReason = "kill_switch" | "breaker_open" | "budget" | "no_consent" | "error";

export type AgentGuard = {
  enabled: boolean;
  modelCalls: boolean;
  push: boolean;
  features: Record<Exclude<GuardFeature, "none">, boolean>;
  maxHourlyUsd: number;
  maxDailyUsd: number;
  model: string;
  /// Tope global sobre el gasto total (informativo: decide `breakers`).
  breakerOpen: boolean;
  /// Cortacircuito por plan. El gasto de free no apaga a premium ni a gold.
  /// Un plan que no figura se trata como free (el más estricto).
  breakers: Record<"free" | "premium" | "gold", boolean>;
  spentHourUsd: number;
  spentDayUsd: number;
};

export type BudgetStatus = {
  spentMonthUsd: number;
  capUsd: number;
  ok: boolean;
  tier: string;
  /// Dio permiso para mandar sus datos a OpenAI (`porty_agent_settings.ai_consent`).
  aiConsent: boolean;
};

export type GuardDecision = {
  /// Se puede llamar al modelo (la corrida cuesta plata).
  allowModel: boolean;
  /// Se puede mandar push (si no, queda solo la bandeja).
  allowPush: boolean;
  /// Por qué no (null si todo permitido). Va a `porty_runs.reason`.
  reason: GuardReason | null;
  guard: AgentGuard;
  budget: BudgetStatus | null;
};

/// Lo mínimo del cliente que usamos (así los tests pasan un falso).
export type RpcClient = Pick<SupabaseClient, "rpc">;

/// Modelo que se usa si `app_config` no dice otro.
export const DEFAULT_MODEL = "gpt-6-luna";

/// Todo apagado: lo que se devuelve cuando no se pudo leer la guarda.
export const CLOSED_GUARD: AgentGuard = {
  enabled: false,
  modelCalls: false,
  push: false,
  features: { episodes: false, followups: false, heartbeat: false, dreaming: false, evals: false },
  maxHourlyUsd: 0,
  maxDailyUsd: 0,
  model: DEFAULT_MODEL,
  breakerOpen: true,
  breakers: { free: true, premium: true, gold: true },
  spentHourUsd: 0,
  spentDayUsd: 0,
};

const bool = (v: unknown, fallback: boolean) => typeof v === "boolean" ? v : fallback;
const money = (v: unknown, fallback: number) => {
  const n = typeof v === "string" ? Number(v) : v;
  return typeof n === "number" && Number.isFinite(n) && n >= 0 ? n : fallback;
};

/// Convierte lo que devuelve `agent_guard()` (jsonb) en `AgentGuard`.
/// Un campo con el tipo equivocado cae al valor seguro (apagado).
export function parseGuard(raw: unknown): AgentGuard | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const r = raw as Record<string, unknown>;
  return {
    enabled: bool(r.enabled, false),
    modelCalls: bool(r.model_calls, false),
    push: bool(r.push, false),
    features: {
      episodes: bool(r.episodes, false),
      followups: bool(r.followups, false),
      heartbeat: bool(r.heartbeat, false),
      dreaming: bool(r.dreaming, false),
      evals: bool(r.evals, false),
    },
    maxHourlyUsd: money(r.max_hourly_usd, 0),
    maxDailyUsd: money(r.max_daily_usd, 0),
    model: typeof r.model === "string" && r.model.trim() !== "" ? r.model.trim() : DEFAULT_MODEL,
    // Si no viene el cálculo, el cortacircuito se considera abierto.
    breakerOpen: bool(r.breaker_open, true),
    breakers: parseBreakers(r.breakers),
    spentHourUsd: money(r.spent_hour_usd, 0),
    spentDayUsd: money(r.spent_day_usd, 0),
  };
}

function parseBreakers(raw: unknown): AgentGuard["breakers"] {
  const r = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Record<string, unknown> : {};
  // Falta o viene mal: abierto (falla cerrado).
  return { free: bool(r.free, true), premium: bool(r.premium, true), gold: bool(r.gold, true) };
}

/// Cortacircuito que le toca a un plan. Plan desconocido o sin dato: el de free.
export function breakerFor(guard: AgentGuard, tier: string | null | undefined): boolean {
  if (tier === "premium" || tier === "gold") return guard.breakers[tier];
  return guard.breakers.free;
}

export function parseBudget(raw: unknown): BudgetStatus | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const r = raw as Record<string, unknown>;
  if (typeof r.ok !== "boolean") return null;
  return {
    spentMonthUsd: money(r.spent_month_usd, 0),
    capUsd: money(r.cap_usd, 0),
    ok: r.ok,
    tier: typeof r.tier === "string" ? r.tier : "free",
    // Si no viene, no hay permiso (falla cerrado).
    aiConsent: bool(r.ai_consent, false),
  };
}

/// Lee `agent_guard()`. null si la RPC falla o devuelve algo inesperado.
export async function readGuard(db: RpcClient): Promise<AgentGuard | null> {
  try {
    const { data, error } = await db.rpc("agent_guard");
    if (error) return null;
    return parseGuard(data);
  } catch {
    return null;
  }
}

/// Lee `agent_budget_status(p_user_id)`. null si falla.
export async function readBudget(db: RpcClient, userId: string): Promise<BudgetStatus | null> {
  try {
    const { data, error } = await db.rpc("agent_budget_status", { p_user_id: userId });
    if (error) return null;
    return parseBudget(data);
  } catch {
    return null;
  }
}

/// Decisión pura (sin red), para poder probar todas las combinaciones.
///
/// - `enabled: false` o la fase apagada: nada (ni modelo ni push).
/// - `model_calls: false` o cortacircuito abierto del plan del usuario: sin modelo; el push
///   determinista sigue si `push` está prendido.
/// - Sin el permiso de OpenAI del usuario: sin modelo; el push sigue. Los
///   resúmenes de charlas (`episodes`) no se miran acá: los manda la app, que
///   ya no los manda sin permiso.
/// - Sin presupuesto del mes del usuario: sin modelo; el push sigue.
/// - Sin lectura de la guarda: todo cerrado, motivo `error`.
/// - [budget] null con guarda válida (no se pudo leer el gasto): sin modelo, `error`.
export function decide(
  guard: AgentGuard | null,
  budget: BudgetStatus | null,
  feature: GuardFeature,
  needsBudget = true,
): GuardDecision {
  if (!guard) {
    return { allowModel: false, allowPush: false, reason: "error", guard: CLOSED_GUARD, budget };
  }
  const featureOn = feature === "none" ? true : guard.features[feature];
  if (!guard.enabled || !featureOn) {
    return { allowModel: false, allowPush: false, reason: "kill_switch", guard, budget };
  }
  const allowPush = guard.push;
  if (!guard.modelCalls) {
    return { allowModel: false, allowPush, reason: "kill_switch", guard, budget };
  }
  // Cortacircuito por plan (el del tier del presupuesto; sin dato, el de free).
  if (breakerFor(guard, budget?.tier)) {
    return { allowModel: false, allowPush, reason: "breaker_open", guard, budget };
  }
  if (needsBudget) {
    if (!budget) return { allowModel: false, allowPush, reason: "error", guard, budget };
    if (feature !== "episodes" && !budget.aiConsent) {
      return { allowModel: false, allowPush, reason: "no_consent", guard, budget };
    }
    if (!budget.ok) return { allowModel: false, allowPush, reason: "budget", guard, budget };
  }
  return { allowModel: true, allowPush, reason: null, guard, budget };
}

/// Lee guarda y presupuesto del usuario y decide. Un solo punto de entrada
/// para el runner, `porty-episode` y el dreaming.
export async function checkAgent(
  db: RpcClient,
  userId: string,
  feature: GuardFeature,
): Promise<GuardDecision> {
  const guard = await readGuard(db);
  // Con el interruptor cerrado no hace falta mirar el presupuesto.
  if (!guard || !guard.enabled) return decide(guard, null, feature);
  const budget = await readBudget(db, userId);
  return decide(guard, budget, feature);
}
