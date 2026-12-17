// Arma lo que se entrega (mensaje de la bandeja y push) a partir del texto de
// plantilla. Puro. Todo texto pasa por compliance acá, antes de guardarlo; el
// push lo vuelve a revisar `notify-dispatch`.

import { checkMessage, checkText, GOAL_PACE_TEXT, type Lang, questionText, realReturnNamed, reasonFor } from "../_shared/porty_agent/compliance.ts";
import { type Built, type MessageChip, toComplianceFacts, type WhyHeadline } from "../_shared/porty_agent/templates.ts";

export type MessagePayload = {
  title: string;
  body: string;
  detail: string | null;
  question_key: string | null;
  question: string | null;
  facts: unknown[];
  language: Lang;
  /// Ola 3a (B1). Solo si el mensaje es `why_moved`; sin ellos el payload es el de siempre.
  variant?: "why_moved" | "goal_pace";
  headlines?: WhyHeadline[];
  ai_ordered?: boolean;
  chips?: MessageChip[];
};

export type PushPayload = {
  title: string;
  body: string;
  lang: Lang;
  template: string;
  facts: unknown[];
  tickers: string[];
};

export type Delivery = {
  message: MessagePayload;
  push: PushPayload | null;
  /// Motivo si el texto de plantilla no pasó y se usó el texto genérico.
  blocked: "compliance_block" | "numbers_block" | null;
};

/// ¿El texto de plantilla pasa el filtro? Los textos sin forma completa
/// (`pushable: false`) solo se revisan con las reglas de contenido.
export function reviewBuilt(b: Built, lang: Lang, template: string): "compliance_block" | "numbers_block" | null {
  if (template === "reminder") return null; // texto del usuario con prefijo (H14)
  // O1/T5: nada que sale a la bandeja o al push llama "real" al rendimiento.
  if (realReturnNamed(`${b.title}. ${b.body}`, lang)) return "compliance_block";
  // B6: texto fijo aprobado (sin montos ni nombre de meta). Solo sale tal cual
  // y con el filtro de contenido sobre la superficie más estricta (push).
  if (b.variant === "goal_pace") {
    if (b.body !== GOAL_PACE_TEXT[lang]) return "compliance_block";
    return checkText(`${b.title}. ${b.body}`, { surface: "push", lang }).ok ? null : "compliance_block";
  }
  if (b.pushable) {
    const r = checkMessage({ title: b.title, body: b.body, questionKey: b.questionKey }, {
      surface: "inbox",
      lang,
      facts: toComplianceFacts(b.facts),
      userTickers: b.tickers,
    });
    return r.ok ? null : reasonFor(r);
  }
  const r = checkText(`${b.title}. ${b.body}`, { surface: "inbox", lang });
  return r.ok ? null : "compliance_block";
}

export function buildDelivery(
  b: Built,
  lang: Lang,
  template: string,
  detail: string | null,
  wantPush: boolean,
  blocked: Delivery["blocked"] = null,
): Delivery {
  const message: MessagePayload = {
    title: b.title,
    body: b.body,
    detail,
    question_key: b.questionKey,
    question: b.questionKey ? questionText(b.questionKey, lang) : null,
    facts: b.facts,
    language: lang,
  };
  if (b.variant === "why_moved") {
    message.variant = "why_moved";
    message.headlines = b.headlines ?? [];
    message.ai_ordered = b.aiOrdered === true;
    message.chips = b.chips ?? [];
  } else if (b.variant === "goal_pace") {
    // Sin titulares ni nombre de meta: el chip lleva el goal_id y la app busca el nombre.
    message.variant = "goal_pace";
    message.chips = b.chips ?? [];
  }
  // El push nunca lleva titulares ni enlaces (R7): solo el texto de plantilla.
  const push = wantPush && b.pushable
    ? { title: b.title, body: b.body, lang, template, facts: toComplianceFacts(b.facts), tickers: b.tickers }
    : null;
  return { message, push, blocked };
}
