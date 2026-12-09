// Limpieza de datos personales conocidos antes de mandar texto del usuario al
// modelo (F1, H8): mails, teléfonos, CBU/CVU (22 dígitos), DNI/CUIT/CUIL y
// tarjetas. NO es anonimización: no cubre nombres, salud, empleador ni
// direcciones (eso lo cubren el prompt y el filtro E2 de `compliance.ts`). En
// los textos al usuario se dice "tapamos datos personales conocidos", nunca
// "anónimo".
//
// Los casos están en tests/fixtures/porty_pii_cases.json; el test de Dart
// (limpieza local de la app) recorre el mismo archivo. Si cambia una regla,
// cambia el fixture y la limpieza de la app.
//
// Puro: sin red ni reloj. Los marcadores son fijos (`[email]`, `[phone]`,
// `[account]`, `[id]`, `[card]`).

export type PiiKind = "email" | "phone" | "account" | "id" | "card";

export const PII_PLACEHOLDER: Record<PiiKind, string> = {
  email: "[email]",
  phone: "[phone]",
  account: "[account]",
  id: "[id]",
  card: "[card]",
};

const digitsOf = (s: string) => s.replace(/\D/g, "");

/// Luhn (tarjetas).
function luhn(digits: string): boolean {
  let sum = 0;
  let dbl = false;
  for (let i = digits.length - 1; i >= 0; i--) {
    let d = digits.charCodeAt(i) - 48;
    if (dbl) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
    dbl = !dbl;
  }
  return sum % 10 === 0;
}

/// CUIT/CUIL: 11 dígitos con prefijo válido y dígito verificador módulo 11.
function validCuit(digits: string): boolean {
  if (digits.length !== 11) return false;
  if (!["20", "23", "24", "25", "26", "27", "30", "33", "34"].includes(digits.slice(0, 2))) return false;
  const w = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];
  let sum = 0;
  for (let i = 0; i < 10; i++) sum += (digits.charCodeAt(i) - 48) * w[i];
  let check = 11 - (sum % 11);
  if (check === 11) check = 0;
  if (check === 10) return false;
  return check === digits.charCodeAt(10) - 48;
}

const EMAIL = /[\p{L}\p{N}._%+-]+@[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)+/gu;

// 22 dígitos seguidos o separados por espacios o guiones (CBU/CVU).
const ACCOUNT = /(?<!\d)(?:\d[ -]?){21}\d(?!\d)/g;

// 13 a 19 dígitos con espacios o guiones, validados con Luhn.
const CARD = /(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)/g;

// CUIT/CUIL con o sin guiones (validado por dígito verificador).
const CUIT = /(?<![\d.,])\d{2}[ -]?\d{8}[ -]?\d(?!\d)/g;

// DNI y otros documentos: solo con la palabra clave adelante (un número de
// 8 dígitos solo es, la mayoría de las veces, un monto).
const DOC_KEYWORD =
  /(?<![\p{L}\p{N}])(dni|d\.n\.i\.?|documento(?: de identidad)?|cuil|cuit|pasaporte|passport|ssn|tax id)(?![\p{L}\p{N}])([^\d\n]{0,15})(\d{1,2}(?:[. ]?\d{3}){2}|\d{7,9})(?!\d)/giu;

// Teléfonos. A: internacional con "+". B: con característica (011 4567-8901,
// 11 5555-1234, (0351) 15-555-1234). C: ocho dígitos en dos grupos de cuatro.
// D: con una palabra clave adelante (tel, cel, whatsapp...).
const PHONE_INTL = /(?<![\p{L}\p{N}])\+\d[\d\s().-]{7,16}\d(?!\d)/gu;
const PHONE_AREA = /(?<![\p{L}\p{N}.,/-])\(?0?\d{2,4}\)?[ -]+(?:15[ -]+)?\d{3,4}[ -]\d{4}(?!\d)/gu;
const PHONE_8 = /(?<![\p{L}\p{N}.,/-])\d{4}[ -]\d{4}(?![\p{N}]|[.,]\d)/gu;
const PHONE_KEYWORD =
  /((?<![\p{L}\p{N}])(?:tel[eé]fono|tel|cel(?:ular)?|whats?app|wsp|phone|mobile|llamame al|call me at)(?![\p{L}\p{N}])\W{0,5})(\+?\d[\d ().-]{6,18}\d)(?!\d)/giu;

const isYear = (s: string) => /^(?:19|20)\d{2}$/.test(s);

export type ScrubResult = { text: string; found: PiiKind[] };

/// Tapa los datos personales conocidos de [input]. Devuelve el texto limpio y
/// qué tipos encontró (sin repetidos, en orden de aparición de las reglas).
export function scrubPii(input: string): ScrubResult {
  const found = new Set<PiiKind>();
  let text = input;
  const mark = (kind: PiiKind) => {
    found.add(kind);
    return PII_PLACEHOLDER[kind];
  };

  text = text.replace(EMAIL, () => mark("email"));
  text = text.replace(ACCOUNT, (m) => digitsOf(m).length === 22 ? mark("account") : m);
  text = text.replace(CUIT, (m) => validCuit(digitsOf(m)) ? mark("id") : m);
  text = text.replace(DOC_KEYWORD, (_m, kw: string, gap: string) => `${kw}${gap}${mark("id")}`);
  text = text.replace(CARD, (m) => {
    const d = digitsOf(m);
    return d.length >= 13 && d.length <= 19 && luhn(d) ? mark("card") : m;
  });
  text = text.replace(PHONE_INTL, (m) => digitsOf(m).length >= 8 ? mark("phone") : m);
  text = text.replace(PHONE_KEYWORD, (_m, kw: string) => `${kw}${mark("phone")}`);
  text = text.replace(PHONE_AREA, (m) => digitsOf(m).length >= 9 ? mark("phone") : m);
  text = text.replace(PHONE_8, (m) => {
    const [a, b] = m.split(/[ -]/);
    // "2025-2026" o "2025 2026" son períodos, no teléfonos.
    return isYear(a) && isYear(b) ? m : mark("phone");
  });

  return { text, found: [...found] };
}
