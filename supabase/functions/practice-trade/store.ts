// Persistencia de practice-trade detrás de una interfaz (tests con un store
// en memoria). Tablas y RPCs: 20261231100000_practice_trading.sql.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import type { EtoroTokens } from "../etoro-sync/etoro.ts";
import type { OAuthState } from "../etoro-sync/store.ts";

export type OrderStatus =
  | "previewed"
  | "cancelled"
  | "expired"
  | "submitting"
  | "accepted"
  | "unknown"
  | "filled"
  | "rejected"
  | "unresolved";

export const inFlight: OrderStatus[] = ["submitting", "accepted", "unknown"];

export type PreviewExtras = {
  estimatedUnits: number;
  estimatedCostUsd: number | null;
  cashAfterUsd: number | null;
  weightAfterPct: number | null;
};

export type PracticeOrder = {
  id: string;
  user_id: string;
  client_request_id: string;
  origin: "screen" | "chat";
  side: "buy" | "sell";
  ticker: string;
  company_name: string | null;
  instrument_id: number;
  amount_usd: number | null;
  position_id: string | null;
  units: number | null;
  units_before: number | null;
  quote_price: number;
  quote_at: string;
  preview: PreviewExtras;
  status: OrderStatus;
  reject_reason: string | null;
  etoro_order_id: string | null;
  etoro_position_id: string | null;
  filled_price: number | null;
  filled_units: number | null;
  expires_at: string;
  created_at: string;
  submitted_at: string | null;
  resolved_at: string | null;
};

export type NewOrder = Pick<
  PracticeOrder,
  | "user_id"
  | "client_request_id"
  | "origin"
  | "side"
  | "ticker"
  | "company_name"
  | "instrument_id"
  | "amount_usd"
  | "position_id"
  | "units"
  | "units_before"
  | "quote_price"
  | "quote_at"
  | "preview"
  | "expires_at"
>;

export type TransitionFields = {
  reject_reason?: string;
  etoro_order_id?: string | null;
  etoro_position_id?: string | null;
  filled_price?: number | null;
  filled_units?: number | null;
};

export type ClaimResult = "claimed" | "in_flight" | "daily_limit" | "not_claimable";

export type PracticeConnection = {
  etoroSub: string | null;
  status: "connected" | "reconnect_required" | "disconnected";
};

export interface PracticeStore {
  enabled(userId: string): Promise<boolean>;
  rateLimitHit(userId: string, perMinute: number): Promise<boolean>;

  saveOAuthState(s: OAuthState): Promise<void>;
  takeOAuthState(state: string): Promise<OAuthState | null>;
  attachCallback(state: string, code: string, completionHash: string): Promise<OAuthState | null>;
  takeCompletion(completionHash: string): Promise<(OAuthState & { code: string }) | null>;

  getConnection(userId: string): Promise<PracticeConnection | null>;
  upsertConnected(userId: string, sub: string, scopes: string[]): Promise<void>;
  markReconnectRequired(userId: string): Promise<void>;
  disconnect(userId: string): Promise<void>;
  saveTokens(userId: string, tokens: EtoroTokens): Promise<void>;
  readTokens(userId: string): Promise<EtoroTokens | null>;
  tryLock(userId: string, seconds: number): Promise<boolean>;
  unlock(userId: string): Promise<void>;

  /// Inserta el borrador, o devuelve el que ya existe con ese
  /// `client_request_id` (doble toque).
  insertOrder(o: NewOrder): Promise<PracticeOrder>;
  orderByRequest(userId: string, clientRequestId: string): Promise<PracticeOrder | null>;
  getOrder(userId: string, orderId: string): Promise<PracticeOrder | null>;
  inFlightOrder(userId: string): Promise<PracticeOrder | null>;
  claim(userId: string, orderId: string, dailyLimit: number): Promise<ClaimResult>;
  transition(userId: string, orderId: string, to: OrderStatus, fields?: TransitionFields): Promise<boolean>;
}

function fail(what: string, error: { message: string } | null): void {
  if (error) throw new Error(`store.${what}: ${error.message}`);
}

const stateColumns = "state, user_id, code_verifier, nonce, created_at";

function toState(d: Record<string, string>): OAuthState {
  return {
    state: d.state,
    userId: d.user_id,
    codeVerifier: d.code_verifier,
    nonce: d.nonce,
    createdAt: d.created_at,
  };
}

export function supabaseStore(db: SupabaseClient): PracticeStore {
  const now = () => new Date().toISOString();
  const orders = () => db.from("practice_orders");
  const orderOrNull = (d: unknown) => (d as PracticeOrder | null) ?? null;

  const store: PracticeStore = {
    async enabled(userId) {
      const { data, error } = await db.rpc("practice_trading_on", { p_user_id: userId });
      fail("enabled", error);
      return data === true;
    },
    async rateLimitHit(userId, perMinute) {
      const { data, error } = await db.rpc("rate_limit_hit", {
        p_user_id: userId,
        p_bucket: "practice",
        p_per_minute: perMinute,
      });
      fail("rateLimitHit", error);
      return data !== false;
    },

    async saveOAuthState(s) {
      const { error } = await db.from("practice_oauth_states").insert({
        state: s.state,
        user_id: s.userId,
        code_verifier: s.codeVerifier,
        nonce: s.nonce,
        created_at: s.createdAt,
      });
      fail("saveOAuthState", error);
    },
    async takeOAuthState(state) {
      const { data, error } = await db.from("practice_oauth_states").delete().eq("state", state)
        .select(stateColumns).maybeSingle();
      fail("takeOAuthState", error);
      return data ? toState(data) : null;
    },
    async attachCallback(state, code, completionHash) {
      const { data, error } = await db.from("practice_oauth_states")
        .update({ auth_code: code, completion_hash: completionHash })
        .eq("state", state).is("auth_code", null).select(stateColumns).maybeSingle();
      fail("attachCallback", error);
      return data ? toState(data) : null;
    },
    async takeCompletion(completionHash) {
      const { data, error } = await db.from("practice_oauth_states").delete()
        .eq("completion_hash", completionHash).not("auth_code", "is", null)
        .select(`${stateColumns}, auth_code`).maybeSingle();
      fail("takeCompletion", error);
      if (!data) return null;
      const row = data as unknown as Record<string, string>;
      return { ...toState(row), code: row.auth_code };
    },

    async getConnection(userId) {
      const { data, error } = await db.from("practice_connections").select("etoro_sub, status")
        .eq("user_id", userId).maybeSingle();
      fail("getConnection", error);
      return data ? { etoroSub: data.etoro_sub, status: data.status } : null;
    },
    async upsertConnected(userId, sub, scopes) {
      const { error } = await db.from("practice_connections").upsert({
        user_id: userId,
        etoro_sub: sub,
        status: "connected",
        granted_scopes: scopes,
        connected_at: now(),
        updated_at: now(),
      });
      fail("upsertConnected", error);
    },
    async markReconnectRequired(userId) {
      const { error } = await db.from("practice_connections")
        .update({ status: "reconnect_required", updated_at: now() })
        .eq("user_id", userId).eq("status", "connected");
      fail("markReconnectRequired", error);
    },
    async disconnect(userId) {
      const { error } = await db.rpc("practice_disconnect", { p_user_id: userId });
      fail("disconnect", error);
    },
    async saveTokens(userId, tokens) {
      const { error } = await db.rpc("practice_tokens_save", {
        p_user_id: userId,
        p_payload: JSON.stringify(tokens),
      });
      fail("saveTokens", error);
    },
    async readTokens(userId) {
      const { data, error } = await db.rpc("practice_tokens_read", { p_user_id: userId });
      fail("readTokens", error);
      return typeof data === "string" && data !== "" ? JSON.parse(data) as EtoroTokens : null;
    },
    async tryLock(userId, seconds) {
      const { data, error } = await db.rpc("practice_try_lock", { p_user_id: userId, p_seconds: seconds });
      fail("tryLock", error);
      return data === true;
    },
    async unlock(userId) {
      const { error } = await db.rpc("practice_unlock", { p_user_id: userId });
      fail("unlock", error);
    },

    async insertOrder(o) {
      const { data, error } = await orders().insert(o).select().single();
      if (error?.code === "23505") {
        const existing = await store.orderByRequest(o.user_id, o.client_request_id);
        if (existing) return existing;
      }
      fail("insertOrder", error);
      return data as PracticeOrder;
    },
    async orderByRequest(userId, clientRequestId) {
      const { data, error } = await orders().select().eq("user_id", userId)
        .eq("client_request_id", clientRequestId).maybeSingle();
      fail("orderByRequest", error);
      return orderOrNull(data);
    },
    async getOrder(userId, orderId) {
      const { data, error } = await orders().select().eq("user_id", userId).eq("id", orderId).maybeSingle();
      fail("getOrder", error);
      return orderOrNull(data);
    },
    async inFlightOrder(userId) {
      const { data, error } = await orders().select().eq("user_id", userId).in("status", inFlight).maybeSingle();
      fail("inFlightOrder", error);
      return orderOrNull(data);
    },
    async claim(userId, orderId, dailyLimit) {
      const { data, error } = await db.rpc("practice_order_claim", {
        p_user_id: userId,
        p_order_id: orderId,
        p_daily_limit: dailyLimit,
      });
      fail("claim", error);
      return data as ClaimResult;
    },
    async transition(userId, orderId, to, fields = {}) {
      const { data, error } = await db.rpc("practice_order_transition", {
        p_user_id: userId,
        p_order_id: orderId,
        p_to: to,
        p_fields: fields,
      });
      fail("transition", error);
      return data === true;
    },
  };
  return store;
}
