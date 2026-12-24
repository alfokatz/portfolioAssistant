// Lógica pura de `porty-episode` (sin red ni base): validar el pedido, armar
// lo que se le manda al modelo, validar lo que devuelve y el respaldo
// determinista. Las reglas de contenido (S4, H8, H9) viven en
// `_shared/porty_agent/compliance.ts`; acá solo se las aplica.

import { checkEpisodeText, type Lang, normalize, reasonFor } from "../_shared/porty_agent/compliance.ts";
import { numbersIn, unbackedNumbers } from "../_shared/porty_agent/numbers.ts";
import { scrubPii } from "../_shared/porty_agent/pii.ts";

export const limits = {
  /// Tamaño máximo del cuerpo (bytes).
  maxBodyBytes: 48 * 1024,
  maxTurns: 30,
  userChars: 500,
  portyChars: 1200,
  maxActions: 10,
  maxHoldings: 15,
  /// Menos que esto entre todos los mensajes del usuario: no hay nada que recordar.
  minUserChars: 20,
  summaryMax: 600,
  loopTextMax: 160,
  /// Pendientes que puede dar el modelo; +1 de la app = 4 (tope de la tabla).
  modelLoops: 3,
  maxTickers: 10,
  maxTurnCount: 200,
  /// Margen para relojes de teléfono adelantados.
  futureSkewMs: 10 * 60 * 1000,
};

export type Turn = { user: string; porty: string };
export type ActionIn = { kind: string; op: string | null; ticker: string; status: string };
export type Holding = { ticker: string; price: number; weight_pct: number };
export type Snapshot = { as_of: string; total_value_usd: number; holdings: Holding[] };

export type EpisodeRequest = {
  conversationId: string;
  startedAt: string;
  endedAt: string;
  language: Lang;
  turnCount: number;
  turns: Turn[];
  actions: ActionIn[];
  snapshot: Snapshot | null;
};

export type LoopKind = "question" | "decision" | "task";
export type Loop = {
  id: string;
  text: string;
  kind: LoopKind;
  status: "open";
  source: "model" | "app";
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SLUG = /^[a-z_]{1,30}$/;
const TICKER = /^[A-Z0-9][A-Z0-9.\-]{0,11}$/;

type Parsed<T> = { ok: true; value: T } | { ok: false; message: string };
const bad = (message: string): { ok: false; message: string } => ({ ok: false, message });

const isObj = (v: unknown): v is Record<string, unknown> => !!v && typeof v === "object" && !Array.isArray(v);

function isoDate(v: unknown): string | null {
  if (typeof v !== "string") return null;
  const t = Date.parse(v);
  return Number.isFinite(t) ? new Date(t).toISOString() : null;
}

function clean(s: string, max: number): string {
  return s.replace(/\s+/g, " ").trim().slice(0, max);
}

const round = (n: number, d: number) => Math.round(n * 10 ** d) / 10 ** d;

/// Valida y normaliza el cuerpo. Los textos largos se recortan (la app ya los
/// recorta; una app vieja o distinta no debería fallar por eso); los tipos
/// equivocados son 400. [nowMs] = reloj del servidor.
export function parseRequest(body: unknown, nowMs: number): Parsed<EpisodeRequest> {
  if (!isObj(body)) return bad("body must be an object");

  const conversationId = body.conversation_id;
  if (typeof conversationId !== "string" || !UUID.test(conversationId)) return bad("conversation_id must be a uuid");
  const startedAt = isoDate(body.started_at);
  const endedAt = isoDate(body.ended_at);
  if (!startedAt || !endedAt) return bad("started_at and ended_at must be ISO dates");
  if (Date.parse(startedAt) > Date.parse(endedAt)) return bad("started_at is after ended_at");
  if (Date.parse(endedAt) > nowMs + limits.futureSkewMs) return bad("ended_at is in the future");
  const language = body.language;
  if (language !== "es" && language !== "en") return bad("language must be es or en");

  if (!Array.isArray(body.turns)) return bad("turns must be an array");
  const turns: Turn[] = [];
  for (const raw of body.turns.slice(-limits.maxTurns)) {
    if (!isObj(raw)) return bad("each turn must be an object");
    if (typeof raw.user !== "string") return bad("turn.user must be a string");
    if (raw.porty !== undefined && typeof raw.porty !== "string") return bad("turn.porty must be a string");
    const user = clean(raw.user, limits.userChars);
    const porty = clean(typeof raw.porty === "string" ? raw.porty : "", limits.portyChars);
    if (user !== "" || porty !== "") turns.push({ user, porty });
  }
  if (turns.length === 0) return bad("turns must have at least one message");

  let turnCount = turns.length;
  if (body.turn_count !== undefined && body.turn_count !== null) {
    const n = body.turn_count;
    if (typeof n !== "number" || !Number.isInteger(n) || n < 1) return bad("turn_count must be a positive integer");
    turnCount = Math.max(turns.length, n);
  }
  turnCount = Math.min(turnCount, limits.maxTurnCount);

  const actions: ActionIn[] = [];
  if (body.actions !== undefined && body.actions !== null) {
    if (!Array.isArray(body.actions)) return bad("actions must be an array");
    for (const raw of body.actions.slice(0, limits.maxActions)) {
      if (!isObj(raw)) return bad("each action must be an object");
      const { kind, op, ticker, status } = raw;
      if (typeof kind !== "string" || !SLUG.test(kind)) return bad("action.kind is invalid");
      if (typeof status !== "string" || !SLUG.test(status)) return bad("action.status is invalid");
      if (op !== null && op !== undefined && (typeof op !== "string" || !SLUG.test(op))) return bad("action.op is invalid");
      let t = "";
      if (typeof ticker === "string" && ticker.trim() !== "") {
        t = ticker.trim().toUpperCase();
        if (!TICKER.test(t)) return bad("action.ticker is invalid");
      }
      actions.push({ kind, op: typeof op === "string" ? op : null, ticker: t, status });
    }
  }

  let snapshot: Snapshot | null = null;
  if (body.snapshot !== undefined && body.snapshot !== null) {
    const s = body.snapshot;
    if (!isObj(s)) return bad("snapshot must be an object");
    const asOf = isoDate(s.as_of);
    if (!asOf) return bad("snapshot.as_of must be an ISO date");
    if (typeof s.total_value_usd !== "number" || !Number.isFinite(s.total_value_usd) || s.total_value_usd < 0) {
      return bad("snapshot.total_value_usd must be a non-negative number");
    }
    if (!Array.isArray(s.holdings)) return bad("snapshot.holdings must be an array");
    const holdings: Holding[] = [];
    for (const raw of s.holdings.slice(0, limits.maxHoldings)) {
      if (!isObj(raw)) return bad("each holding must be an object");
      const ticker = typeof raw.ticker === "string" ? raw.ticker.trim().toUpperCase() : "";
      if (!TICKER.test(ticker)) return bad("holding.ticker is invalid");
      const { price, weight_pct: weight } = raw;
      if (typeof price !== "number" || !Number.isFinite(price) || price < 0) return bad("holding.price is invalid");
      if (typeof weight !== "number" || !Number.isFinite(weight) || weight < 0 || weight > 100) {
        return bad("holding.weight_pct is invalid");
      }
      holdings.push({ ticker, price: round(price, 4), weight_pct: round(weight, 2) });
    }
    snapshot = { as_of: asOf, total_value_usd: round(s.total_value_usd, 2), holdings };
  }

  return {
    ok: true,
    value: {
      conversationId: conversationId.toLowerCase(),
      startedAt,
      endedAt,
      language,
      turnCount,
      turns,
      actions,
      snapshot,
    },
  };
}

/// Todo lo que escribió el usuario, junto (para el mínimo y para los números).
export const userText = (turns: Turn[]) => turns.map((t) => t.user).filter((s) => s !== "").join("\n");
export const allText = (turns: Turn[]) => turns.flatMap((t) => [t.user, t.porty]).filter((s) => s !== "").join("\n");

export const tooShort = (turns: Turn[]) => userText(turns).length < limits.minUserChars;

/// Tapa datos personales conocidos en lo que va al modelo. Devuelve los turnos
/// limpios y la cantidad de reemplazos (para el log, nunca el contenido).
export function scrubTurns(turns: Turn[]): { turns: Turn[]; replaced: number } {
  let replaced = 0;
  const one = (s: string) => {
    const r = scrubPii(s);
    replaced += r.found.length;
    return r.text;
  };
  return { turns: turns.map((t) => ({ user: one(t.user), porty: one(t.porty) })), replaced };
}

/// Tickers que el pedido ya trae (acciones y foto de cartera): son datos de la
/// app, no del modelo.
export function knownTickers(req: Pick<EpisodeRequest, "actions" | "snapshot">): Set<string> {
  const out = new Set<string>();
  for (const a of req.actions) if (a.ticker) out.add(a.ticker);
  for (const h of req.snapshot?.holdings ?? []) out.add(h.ticker);
  return out;
}

const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\\-]/g, "\\$&");

/// ¿El ticker aparece como palabra suelta (sin importar mayúsculas)?
export function mentions(text: string, ticker: string): boolean {
  return new RegExp(`(?<![A-Za-z0-9.])${escapeRe(ticker)}(?![A-Za-z0-9])`, "i").test(text);
}

/// Tickers del modelo ⊆ los de la charla, las acciones o la foto. Los que no
/// están se descartan (no se guardan).
export function filterTickers(raw: unknown[], text: string, known: Set<string>): string[] {
  const out: string[] = [];
  for (const r of raw) {
    if (typeof r !== "string") continue;
    const t = r.trim().toUpperCase();
    if (!TICKER.test(t) || out.includes(t)) continue;
    if (known.has(t) || mentions(text, t)) out.push(t);
    if (out.length >= limits.maxTickers) break;
  }
  return out;
}

export type PreviousLoops = { episodeId: string; loops: { id: string; text: string }[] };

export type ValidationFailure = {
  ok: false;
  /// Va a `porty_runs.reason`.
  reason: "compliance_block" | "numbers_block" | "fallback_template";
  /// Ids de reglas que fallaron (nunca el texto).
  rules: string[];
};

export type ValidModel = {
  ok: true;
  summary: string;
  loops: Loop[];
  tickers: string[];
  /// Pendientes del episodio anterior que el modelo dio por resueltos.
  resolved: { episode_id: string; loop_id: string }[];
};

const LOOP_KINDS: LoopKind[] = ["question", "decision", "task"];

/// Ola 3a (B3): un pendiente sobre simular, sumar, comprar o vender una
/// tenencia no se guarda nunca (T7: nada que empuje a operar vuelve al prompt).
/// Se descarta el pendiente, no el episodio. Sobre texto normalizado (sin tildes).
const TRADE_LOOP = new RegExp(
  "(?<![a-z0-9])(?:simul\\w*|sum(?:ar|ando|arlo|arla|a|ame|e|emos)|compr(?:a|ar|ando|arlo|arla|e|es|o|amos)|" +
    "vend(?:er|iendo|erlo|erla|e|o|amos)|vent(?:a|as)|buy\\w*|sell\\w*|add|adding|purchas\\w*|trim\\w*)(?![a-z0-9])",
  "u",
);
export const isTradeLoop = (text: string): boolean => TRADE_LOOP.test(normalize(text));

/// Valida lo que devolvió el modelo (largos, forma, datos personales, S4/H8/H9
/// por compliance, números ⊆ lo que escribió el usuario, tickers). Cualquier
/// falla → respaldo determinista (nunca se guarda a medias).
export function validateModel(
  json: Record<string, unknown>,
  ctx: { lang: Lang; turns: Turn[]; known: Set<string>; previous: PreviousLoops | null },
): ValidModel | ValidationFailure {
  const fail = (reason: ValidationFailure["reason"], rules: string[] = []): ValidationFailure => ({
    ok: false,
    reason,
    rules,
  });

  if (typeof json.summary !== "string") return fail("fallback_template");
  const summary = json.summary.replace(/\s+/g, " ").trim();
  if (summary.length < 1 || summary.length > limits.summaryMax) return fail("fallback_template");

  if (!Array.isArray(json.open_loops) || !Array.isArray(json.tickers) || !Array.isArray(json.resolved_previous)) {
    return fail("fallback_template");
  }
  const loops: Loop[] = [];
  for (const raw of json.open_loops.slice(0, limits.modelLoops)) {
    if (!isObj(raw) || typeof raw.text !== "string") return fail("fallback_template");
    const text = raw.text.replace(/\s+/g, " ").trim();
    if (text.length < 1 || text.length > limits.loopTextMax) return fail("fallback_template");
    if (!LOOP_KINDS.includes(raw.kind as LoopKind)) return fail("fallback_template");
    loops.push({ id: `l${loops.length + 1}`, text, kind: raw.kind as LoopKind, status: "open", source: "model" });
  }

  const texts = [summary, ...loops.map((l) => l.text)];

  // El modelo no puede reconstruir datos personales que ya se taparon.
  if (texts.some((t) => scrubPii(t).found.length > 0)) return fail("fallback_template");

  // S4, H8, H9: recomendaciones, juicios, datos sensibles, "Porty sugirió".
  const compliance = checkEpisodeText(summary, loops.map((l) => l.text), ctx.lang);
  if (!compliance.ok) return fail(reasonFor(compliance) ?? "compliance_block", compliance.rules);

  // Números: solo los que escribió el usuario (los de Porty o inventados no).
  const backing: number[] = [];
  for (const n of numbersIn(userText(ctx.turns))) {
    backing.push(n.value);
    if (n.alt !== null) backing.push(n.alt);
  }
  if (unbackedNumbers(texts.join("\n"), backing).length > 0) return fail("numbers_block");

  const tickers = filterTickers(json.tickers, allText(ctx.turns), ctx.known);

  const resolved: ValidModel["resolved"] = [];
  if (ctx.previous) {
    for (const id of json.resolved_previous) {
      if (typeof id !== "string") continue;
      const idx = /^p(\d{1,2})$/.exec(id)?.[1];
      const loop = idx ? ctx.previous.loops[Number(idx) - 1] : undefined;
      if (loop && !resolved.some((r) => r.loop_id === loop.id)) {
        resolved.push({ episode_id: ctx.previous.episodeId, loop_id: loop.id });
      }
    }
  }

  // Ola 3a: los pendientes de simular/sumar/comprar/vender se descartan (después
  // de compliance, así un imperativo sigue bloqueando el episodio entero).
  const kept = loops.filter((l) => !isTradeLoop(l.text)).map((l, i) => ({ ...l, id: `l${i + 1}` }));

  return { ok: true, summary, loops: kept, tickers, resolved };
}

// ── Pendientes de la app y respaldo determinista ─────────────────────────────

const APP_LOOP_TEXT: Record<Lang, { many: string; one: (t: string) => string }> = {
  es: { many: "Quedaron acciones sin confirmar", one: (t) => `Quedó una acción sin confirmar sobre ${t}` },
  en: { many: "Some actions were left unconfirmed", one: (t) => `An action on ${t} was left unconfirmed` },
};

/// Pendiente determinista: propuestas de la app que quedaron sin confirmar.
/// Texto de plantilla (no del modelo ni del usuario); igual pasa por compliance.
export function appLoop(actions: ActionIn[], lang: Lang): Loop | null {
  const pending = actions.filter((a) => a.status === "pending");
  if (pending.length === 0) return null;
  const tickers = [...new Set(pending.map((a) => a.ticker).filter((t) => t !== ""))];
  const tpl = APP_LOOP_TEXT[lang];
  const text = pending.length === 1 && tickers.length === 1 ? tpl.one(tickers[0]) : tpl.many;
  if (!checkEpisodeText(text, [], lang).ok) return null;
  return { id: "a1", text, kind: "task", status: "open", source: "app" };
}

const GENERIC: Record<Lang, { withTickers: (t: string) => string; none: string }> = {
  es: {
    withTickers: (t) => `Charla sobre ${t}.`,
    none: "Charla sobre tu cartera.",
  },
  en: {
    withTickers: (t) => `Chat about ${t}.`,
    none: "Chat about your portfolio.",
  },
};

/// Respaldo sin modelo: SOLO plantilla (más los tickers de la app). Ya no copia
/// texto del usuario (ni siquiera recortado): lo que escribe el usuario no puede
/// llegar al resumen guardado, que después se reinyecta en el prompt del chat
/// (inyección guardada). Pendientes: solo los de la app.
export function fallbackEpisode(
  ctx: { lang: Lang; turns: Turn[]; actions: ActionIn[]; known: Set<string> },
): { summary: string; loops: Loop[]; tickers: string[] } {
  const text = allText(ctx.turns);
  const tickers = [...ctx.known].filter((t) => ctx.actions.some((a) => a.ticker === t) || mentions(text, t))
    .slice(0, limits.maxTickers);
  const tpl = GENERIC[ctx.lang];
  let summary = tickers.length > 0 ? tpl.withTickers(tickers.join(", ")) : tpl.none;
  // Los tickers pasan el formato pero siguen siendo texto del cliente ("IGNORE,
  // PREVIOUS, INSTRUCTIONS"): si la frase no pasa compliance, queda la plantilla pura.
  if (tickers.length > 0 && !checkEpisodeText(`${summary} ${tickers.join(" ")}`, [], ctx.lang).ok) summary = tpl.none;
  const loop = appLoop(ctx.actions, ctx.lang);
  return { summary, loops: loop ? [loop] : [], tickers };
}
