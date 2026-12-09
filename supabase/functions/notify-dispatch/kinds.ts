// Los tipos de notificación y las reglas de cada uno. Agregar un tipo:
// el check de `notification_outbox.kind`, una entrada acá y su plantilla en
// templates.ts.

export type Tier = "free" | "premium" | "gold";

export type Kind =
  | "test"
  | "price_alert"
  | "big_move"
  | "big_move_digest"
  | "portfolio_move"
  | "weekly_report"
  | "etoro_reconnect"
  | "earnings_tomorrow"
  | "earnings_result"
  | "allocation_drift"
  | "watchlist_move"
  | "morning_brief"
  | "contribution_reminder"
  | "daily_brief"
  | "porty_followup"
  | "porty_heartbeat";

/// Los kinds que escribe el agente de fondo (`porty-agent`). Su texto lo
/// redactó el servidor (o un modelo) y `notify-dispatch` lo vuelve a pasar por
/// el filtro de compliance antes de mandarlo.
export const portyKinds: readonly Kind[] = ["porty_followup", "porty_heartbeat"];

/// Preferencia del usuario que la controla (columna de
/// `notification_preferences`).
export type PrefKey =
  | "price_alerts"
  | "big_moves"
  | "portfolio_moves"
  | "weekly_report"
  | "earnings"
  | "service"
  | "morning_brief"
  | "porty_followup"
  | "porty_heartbeat";

export type KindMeta = {
  pref: PrefKey | null;
  /// Opt-in: solo se manda si la preferencia es `true` (un dato que falta
  /// cuenta como que no). Para lo que Porty decide solo (H15).
  optIn?: boolean;
  /// automatic: cuenta para el tope diario. requested: la pidió el usuario
  /// (alerta). service: algo de su cuenta que no puede esperar.
  category: "automatic" | "requested" | "service" | "test";
  minTier: Tier;
  /// Qué pasa si cae en el horario de silencio: `drop` (de mercado: a la
  /// mañana ya es viejo) o `defer` (se manda al terminar el silencio).
  quiet: "drop" | "defer" | "ignore";
  /// Pasado este tiempo desde que se generó, ya no se manda.
  maxAgeMinutes: number;
  /// Canal de Android (se crean en la app con estos ids).
  androidChannel: "price_alerts" | "portfolio" | "reports" | "account";
  /// iOS: `time-sensitive` atraviesa el modo concentración (solo lo que el
  /// usuario pidió).
  interruption: "time-sensitive" | "active";
};

export const kinds: Record<Kind, KindMeta> = {
  test: {
    pref: null,
    category: "test",
    minTier: "free",
    quiet: "ignore",
    maxAgeMinutes: 60,
    androidChannel: "account",
    interruption: "active",
  },
  price_alert: {
    pref: "price_alerts",
    category: "requested",
    minTier: "free", // el tope por plan lo controla la base (plan_limits)
    quiet: "defer",
    maxAgeMinutes: 24 * 60,
    androidChannel: "price_alerts",
    interruption: "time-sensitive",
  },
  big_move: {
    pref: "big_moves",
    category: "automatic",
    minTier: "free",
    quiet: "drop",
    maxAgeMinutes: 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  big_move_digest: {
    pref: "big_moves",
    category: "automatic",
    minTier: "free",
    quiet: "drop",
    maxAgeMinutes: 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  portfolio_move: {
    pref: "portfolio_moves",
    category: "automatic",
    minTier: "free",
    quiet: "drop",
    maxAgeMinutes: 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  weekly_report: {
    pref: "weekly_report",
    category: "automatic",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 2 * 24 * 60,
    androidChannel: "reports",
    interruption: "active",
  },
  etoro_reconnect: {
    pref: "service",
    category: "service",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 3 * 24 * 60,
    androidChannel: "account",
    interruption: "active",
  },
  earnings_tomorrow: {
    pref: "earnings",
    category: "automatic",
    minTier: "gold",
    quiet: "defer",
    maxAgeMinutes: 12 * 60,
    androidChannel: "reports",
    interruption: "active",
  },
  earnings_result: {
    pref: "earnings",
    category: "automatic",
    minTier: "gold",
    quiet: "defer",
    maxAgeMinutes: 24 * 60,
    androidChannel: "reports",
    interruption: "active",
  },
  // Sin preferencia propia: se apaga en la pantalla del plan de cartera
  // (`allocation_plans.notify`), que es donde el usuario lo ve.
  allocation_drift: {
    pref: null,
    category: "automatic",
    minTier: "premium",
    quiet: "defer",
    maxAgeMinutes: 24 * 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  watchlist_move: {
    pref: "big_moves",
    category: "automatic",
    minTier: "premium",
    quiet: "drop",
    maxAgeMinutes: 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  // A las 8 locales; si cae en el silencio, sale al terminar (sigue
  // valiendo esa mañana, después ya no).
  morning_brief: {
    pref: "morning_brief",
    category: "automatic",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 6 * 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  // Brief diario (spec §3.7): reemplaza a `morning_brief` para quien tiene el
  // interruptor prendido. Misma preferencia (`morning_brief`) y mismo horario;
  // si cae en el silencio, sale al terminar (sigue valiendo esa mañana). Es el
  // primero del día, así que entra en el tope de 3 automáticos antes que el resto.
  daily_brief: {
    pref: "morning_brief",
    category: "automatic",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 6 * 60,
    androidChannel: "reports",
    interruption: "active",
  },
  // Lo pidió el usuario en su plan (y se apaga ahí): no cuenta para el
  // tope diario ni tiene preferencia propia.
  contribution_reminder: {
    pref: null,
    category: "requested",
    minTier: "premium",
    quiet: "defer",
    maxAgeMinutes: 18 * 60,
    androidChannel: "portfolio",
    interruption: "active",
  },
  // Lo que el usuario le pidió a Porty (un pedido agendado): transaccional, no
  // cuenta para el tope diario de automáticas; tiene su propio tope por día
  // (`plan_limits.agent_followup_push_per_day`) que aplica el runner. El filtro
  // de compliance corre otra vez en `decide()`.
  porty_followup: {
    pref: "porty_followup",
    category: "requested",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 12 * 60,
    androidChannel: "reports",
    interruption: "active",
  },
  // Lo que Porty decide solo (F4b): opt-in, automática (entra en el tope de 3
  // por día) y con su tope semanal por plan (`weekly_budget`).
  porty_heartbeat: {
    pref: "porty_heartbeat",
    optIn: true,
    category: "automatic",
    minTier: "premium",
    quiet: "defer",
    maxAgeMinutes: 12 * 60,
    androidChannel: "reports",
    interruption: "active",
  },
};

export function isPortyKind(value: string): boolean {
  return (portyKinds as readonly string[]).includes(value);
}

export function isKind(value: string): value is Kind {
  return Object.hasOwn(kinds, value);
}

const tierRank: Record<Tier, number> = { free: 0, premium: 1, gold: 2 };

export function tierAllows(tier: string, min: Tier): boolean {
  const rank = tierRank[tier as Tier] ?? 0;
  return rank >= tierRank[min];
}

/// Tope de notificaciones automáticas por usuario en 24 h.
export const dailyAutomaticCap = 3;
