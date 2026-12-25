// Segunda barrera de compliance para los push de Porty (`porty_followup` y
// `porty_heartbeat`): el runner ya revisó el texto antes de guardarlo, pero un
// texto que falla acá no sale (revisión legal §5.3, punto 6). Pura: sin red ni
// reloj.
//
// Forma de `notification_outbox.data` para estos kinds:
//   { message_id, run_id, template, title, body, lang: "es"|"en",
//     facts: [{key, value, as_of?, private?, ticker?, kind?}], tickers: ["MELI"] }
//
// - `reminder` es texto del propio usuario (exento del filtro de contenido,
//   H14): tiene que salir con el prefijo "Me pediste que te recuerde:", sin
//   enlaces y con largos acotados.
// - `goal_pace` (B6) es un texto fijo aprobado (O5): sale solo si título y
//   cuerpo son literalmente los aprobados (sin montos ni nombre de meta) y pasa
//   el filtro de contenido de push.
// - El resto pasa por `checkMessage` con superficie `push` (R1-R8, R10, forma,
//   números ⊆ facts con fecha, tickers ⊆ lo que el usuario tiene) y R8 sobre
//   las cifras `private`.

import {
  checkMessage,
  checkText,
  type Fact,
  GOAL_PACE_TEXT,
  GOAL_PACE_TITLE,
  type Lang,
  realReturnNamed,
  REMINDER_PREFIX,
} from "../_shared/porty_agent/compliance.ts";

const URL_RE = /(?:https?:\/\/|www\.|\b[a-z0-9-]+\.(?:com|net|org|io|ly|co|app|me)\b\/?)/i;
const MAX_TITLE = 80;
const MAX_PUSH_BODY = 240;

type Data = Record<string, unknown>;

function parseFacts(raw: unknown): Fact[] | null {
  if (raw === undefined) return [];
  if (!Array.isArray(raw) || raw.length > 40) return null;
  const out: Fact[] = [];
  for (const f of raw) {
    if (!f || typeof f !== "object" || Array.isArray(f)) return null;
    const r = f as Record<string, unknown>;
    if (typeof r.key !== "string" || typeof r.value !== "number" || !Number.isFinite(r.value)) return null;
    out.push({
      key: r.key,
      value: r.value,
      as_of: typeof r.as_of === "string" ? r.as_of : undefined,
      private: r.private === true,
      ticker: typeof r.ticker === "string" ? r.ticker : undefined,
      kind: typeof r.kind === "string" ? r.kind as Fact["kind"] : undefined,
    });
  }
  return out;
}

/// ¿Puede salir este push? `rules` trae los ids de regla que fallaron (nunca
/// el texto). "SHAPE" = la fila no tiene la forma esperada.
export function recheckPortyPush(data: Data | null | undefined): { ok: boolean; rules: string[] } {
  const d = data ?? {};
  const title = typeof d.title === "string" ? d.title : null;
  const body = typeof d.body === "string" ? d.body : null;
  const lang: Lang | null = d.lang === "es" || d.lang === "en" ? d.lang : null;
  if (title === null || body === null || lang === null) return { ok: false, rules: ["SHAPE"] };

  if (d.template === "reminder") {
    const rules: string[] = [];
    if (title.trim() === "" || title.length > MAX_TITLE) rules.push("F1");
    if (body.trim() === "" || body.length > MAX_PUSH_BODY || !body.startsWith(REMINDER_PREFIX[lang])) {
      rules.push("F2");
    }
    if (URL_RE.test(title) || URL_RE.test(body)) rules.push("R7");
    return { ok: rules.length === 0, rules };
  }

  if (d.template === "goal_pace") {
    const rules: string[] = [];
    if (title !== GOAL_PACE_TITLE[lang]) rules.push("F1");
    if (body !== GOAL_PACE_TEXT[lang]) rules.push("F2");
    const extra = checkText(`${title}. ${body}`, { surface: "push", lang });
    for (const r of extra.rules) if (!rules.includes(r)) rules.push(r);
    if (Array.isArray(d.tickers) && d.tickers.length > 0) rules.push("T1");
    return { ok: rules.length === 0, rules };
  }

  // O1/T5: el rendimiento por precio no se llama "real".
  if (realReturnNamed(`${title}. ${body}`, lang)) return { ok: false, rules: ["T5"] };

  const facts = parseFacts(d.facts);
  if (facts === null) return { ok: false, rules: ["SHAPE"] };
  const tickers = Array.isArray(d.tickers) ? d.tickers.filter((t): t is string => typeof t === "string") : [];
  const result = checkMessage({ title, body, questionKey: null }, {
    surface: "push",
    lang,
    facts,
    userTickers: tickers,
  });
  return { ok: result.ok, rules: result.rules };
}
