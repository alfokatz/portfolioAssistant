// Costo de una llamada al modelo de fondo (episodios, agenda, dreaming).
// La tarifa sale de `model_prices` con la clave `<modelo>:standard` (sin
// `service_tier: fast`: en el fondo no hay un usuario esperando). Es la misma
// cuenta que hace `record_ai_round` para el chat.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

/// Precios por 1M de tokens.
export type ModelPrice = {
  inputPerMtok: number;
  cachedInputPerMtok: number;
  outputPerMtok: number;
  /// true si no vino de `model_prices` (se usó la tarifa de respaldo).
  estimated: boolean;
};

/// Uso de una llamada. `promptTokens` incluye los cacheados (como lo informa
/// OpenAI): lo no cacheado es `promptTokens - cachedTokens`.
export type Usage = { promptTokens: number; cachedTokens: number; completionTokens: number };

/// Tarifa estándar de gpt-6-luna al 9/12/2026. Es un respaldo conservador
/// para que un fallo al leer `model_prices` no deje el gasto en cero (el
/// cortacircuito y el tope por usuario dependen de que el costo sea real).
export const FALLBACK_PRICE: ModelPrice = {
  inputPerMtok: 0.10,
  cachedInputPerMtok: 0.01,
  outputPerMtok: 0.50,
  estimated: true,
};

/// Clave de `model_prices` para la tarifa estándar de [model].
export const standardPriceKey = (model: string) => `${model}:standard`;

const num = (v: unknown): number | null => {
  const n = typeof v === "string" ? Number(v) : v;
  return typeof n === "number" && Number.isFinite(n) && n >= 0 ? n : null;
};

/// Convierte una fila de `model_prices` en tarifa; null si algún precio no sirve.
export function priceFromRow(row: unknown): ModelPrice | null {
  if (!row || typeof row !== "object") return null;
  const r = row as Record<string, unknown>;
  const input = num(r.input_per_mtok);
  const cached = num(r.cached_input_per_mtok);
  const output = num(r.output_per_mtok);
  if (input === null || cached === null || output === null) return null;
  return { inputPerMtok: input, cachedInputPerMtok: cached, outputPerMtok: output, estimated: false };
}

/// Costo en USD (6 decimales, como `porty_runs.cost_usd`). Valores negativos
/// o no numéricos cuentan como 0; los cacheados no pueden superar al prompt.
export function costUsd(price: ModelPrice, usage: Usage): number {
  const prompt = Math.max(0, num(usage.promptTokens) ?? 0);
  const cached = Math.min(prompt, Math.max(0, num(usage.cachedTokens) ?? 0));
  const completion = Math.max(0, num(usage.completionTokens) ?? 0);
  const usd = ((prompt - cached) * price.inputPerMtok +
    cached * price.cachedInputPerMtok +
    completion * price.outputPerMtok) / 1_000_000;
  return Math.round(usd * 1_000_000) / 1_000_000;
}

/// Lee la tarifa estándar de [model]; si no está o falla la lectura, el
/// respaldo conservador (marcado `estimated`).
export async function loadPrice(db: Pick<SupabaseClient, "from">, model: string): Promise<ModelPrice> {
  try {
    const { data, error } = await db
      .from("model_prices")
      .select("input_per_mtok, cached_input_per_mtok, output_per_mtok")
      .eq("model", standardPriceKey(model))
      .maybeSingle();
    if (error) return FALLBACK_PRICE;
    return priceFromRow(data) ?? FALLBACK_PRICE;
  } catch {
    return FALLBACK_PRICE;
  }
}
