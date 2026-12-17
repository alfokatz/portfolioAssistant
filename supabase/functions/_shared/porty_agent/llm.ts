// Llamada al modelo de fondo (episodios, agenda, dreaming): Chat Completions
// con salida JSON, sin tools, tarifa estándar (sin `service_tier: fast`: no
// hay un usuario esperando) y `store: false`.
//
// No decide si se puede llamar (eso es `guard.ts`) ni valida el contenido
// (eso lo hace cada fase con `compliance.ts` y sus propios chequeos). No
// escribe en logs el texto del usuario ni la clave.

import { costUsd, FALLBACK_PRICE, type ModelPrice, type Usage } from "./pricing.ts";

export const llmConfig = {
  url: "https://api.openai.com/v1/chat/completions",
  defaultModel: "gpt-6-luna",
  /// Techo duro de salida, pase lo que pase con `maxTokens`.
  maxOutputTokensCap: 2000,
  timeoutMs: 30_000,
};

/// Por qué falló (la fase decide qué hacer: respaldo determinista o reintento).
export type LlmErrorKind =
  | "no_key" // falta OPENAI_API_KEY en el entorno de la función
  | "http" // OpenAI respondió con error (ver `status`)
  | "network" // no hubo respuesta (corte, DNS)
  | "timeout"
  | "incomplete" // se cortó por el tope de tokens
  | "refusal" // el modelo se negó
  | "invalid_json"; // la respuesta no es un JSON objeto

export class LlmError extends Error {
  /// Lo gastado antes de fallar (la llamada llegó al modelo pero la respuesta
  /// no sirvió): quien llama lo registra en `porty_runs` para que el tope no
  /// subestime el gasto.
  spent?: { usage: Usage; costUsd: number };

  constructor(readonly kind: LlmErrorKind, readonly status?: number) {
    // Nunca se pone en el mensaje contenido del pedido ni de la respuesta.
    super(status ? `llm_${kind}_${status}` : `llm_${kind}`);
    this.name = "LlmError";
  }
  /// Vale la pena reintentar (límite de tasa o falla del servidor).
  get retryable(): boolean {
    return this.kind === "timeout" || this.kind === "network" ||
      (this.kind === "http" && (this.status === 429 || (this.status ?? 0) >= 500));
  }
}

export type LlmDeps = {
  fetch: typeof fetch;
  env: (name: string) => string | undefined;
  /// Tarifa para calcular el costo (de `loadPrice`). Sin ella, el respaldo.
  price?: ModelPrice;
  /// Modelo (de `agent_guard().model`). Sin él, `gpt-6-luna`.
  model?: string;
};

export type JsonSchemaSpec = {
  /// Nombre del esquema (a-z, 0-9, _).
  name: string;
  /// JSON Schema con `additionalProperties: false` y todos los campos `required`.
  schema: Record<string, unknown>;
};

export type CallJsonArgs = {
  system: string;
  user: string;
  schema: JsonSchemaSpec;
  maxTokens: number;
};

export type CallJsonResult = {
  json: Record<string, unknown>;
  usage: Usage;
  costUsd: number;
  model: string;
  /// El costo se calculó con la tarifa de respaldo (no se pudo leer `model_prices`).
  priceEstimated: boolean;
  /// Salió por el modo `json_object` (el modelo no aceptó `json_schema` estricto).
  usedJsonObjectFallback: boolean;
};

type Mode = "json_schema" | "json_object";

function buildBody(model: string, args: CallJsonArgs, mode: Mode): Record<string, unknown> {
  const maxTokens = Math.max(1, Math.min(Math.floor(args.maxTokens), llmConfig.maxOutputTokensCap));
  const system = mode === "json_object"
    // json_object exige que el prompt diga "JSON".
    ? `${args.system}\n\nRespond with a single JSON object that follows this JSON Schema:\n${JSON.stringify(args.schema.schema)}`
    : args.system;
  return {
    model,
    messages: [
      { role: "system", content: system },
      { role: "user", content: args.user },
    ],
    response_format: mode === "json_schema"
      ? { type: "json_schema", json_schema: { name: args.schema.name, strict: true, schema: args.schema.schema } }
      : { type: "json_object" },
    max_completion_tokens: maxTokens,
    reasoning_effort: "none",
    n: 1,
    store: false,
  };
}

// deno-lint-ignore no-explicit-any
function readUsage(body: any): Usage {
  const n = (v: unknown) => typeof v === "number" && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0;
  return {
    promptTokens: n(body?.usage?.prompt_tokens),
    cachedTokens: n(body?.usage?.prompt_tokens_details?.cached_tokens),
    completionTokens: n(body?.usage?.completion_tokens),
  };
}

/// ¿El 400 es porque el modelo no acepta `json_schema` estricto? (riesgo R3 de
/// la spec: se reintenta una vez con `json_object`.)
async function rejectsJsonSchema(res: Response): Promise<boolean> {
  try {
    const text = (await res.text()).toLowerCase();
    return text.includes("response_format") || text.includes("json_schema") || text.includes("structured");
  } catch {
    return false;
  }
}

async function post(deps: LlmDeps, key: string, body: Record<string, unknown>): Promise<Response> {
  try {
    return await deps.fetch(llmConfig.url, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(llmConfig.timeoutMs),
    });
  } catch (e) {
    if (e instanceof DOMException && (e.name === "TimeoutError" || e.name === "AbortError")) {
      throw new LlmError("timeout");
    }
    throw new LlmError("network");
  }
}

/// Pide una respuesta JSON y devuelve el objeto, el uso y el costo.
/// Lanza `LlmError` si no hay un objeto utilizable.
export async function callJson(args: CallJsonArgs, deps: LlmDeps): Promise<CallJsonResult> {
  const key = deps.env("OPENAI_API_KEY");
  if (!key) throw new LlmError("no_key");
  const model = deps.model?.trim() || llmConfig.defaultModel;

  let mode: Mode = "json_schema";
  let res = await post(deps, key, buildBody(model, args, mode));
  if (res.status === 400 && await rejectsJsonSchema(res.clone())) {
    mode = "json_object";
    res = await post(deps, key, buildBody(model, args, mode));
  }
  if (!res.ok) throw new LlmError("http", res.status);

  // deno-lint-ignore no-explicit-any
  let body: any;
  try {
    body = await res.json();
  } catch {
    throw new LlmError("invalid_json");
  }
  const usage = readUsage(body);
  const price = deps.price ?? FALLBACK_PRICE;
  const choice = body?.choices?.[0];
  const fail = (kind: LlmErrorKind) => {
    const e = new LlmError(kind);
    e.spent = { usage, costUsd: costUsd(price, usage) };
    return e;
  };
  if (choice?.finish_reason === "length") throw fail("incomplete");
  if (typeof choice?.message?.refusal === "string" && choice.message.refusal !== "") {
    throw fail("refusal");
  }
  const content = choice?.message?.content;
  if (typeof content !== "string") throw fail("invalid_json");
  let parsed: unknown;
  try {
    parsed = JSON.parse(content);
  } catch {
    throw fail("invalid_json");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw fail("invalid_json");

  return {
    json: parsed as Record<string, unknown>,
    usage,
    costUsd: costUsd(price, usage),
    model,
    priceEstimated: price.estimated,
    usedJsonObjectFallback: mode === "json_object",
  };
}
