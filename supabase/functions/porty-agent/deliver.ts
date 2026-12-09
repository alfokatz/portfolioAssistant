// Arma lo que se entrega (mensaje de la bandeja y push) a partir del texto de
// plantilla. Puro. Todo texto pasa por compliance acá, antes de guardarlo; el
// push lo vuelve a revisar `notify-dispatch`.

import { checkMessage, checkText, type Lang, questionText, reasonFor } from "../_shared/porty_agent/compliance.ts";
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
  variant?: "why_moved";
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
  }
  // El push nunca lleva titulares ni enlaces (R7): solo el texto de plantilla.
  const push = wantPush && b.pushable
    ? { title: b.title, body: b.body, lang, template, facts: toComplianceFacts(b.facts), tickers: b.tickers }
    : null;
  return { message, push, blocked };
}
