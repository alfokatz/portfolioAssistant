// Filtro de compliance del agente (F7b-1). Implementa las reglas del §5 de
// docs/legal/reviews/2026-12-09-porty-agente.md:
//   §5.1 normalización, §5.2 familias bloqueantes (R1 a R10), §5.3 forma
//   "dato + contexto + pregunta cerrada" y números ⊆ facts, §5.4 lista cerrada
//   de chips y preguntas.
// Y de §4 de docs/legal/reviews/2026-12-09-porty-agente-ola3.md: R11 a R16,
// ampliaciones de R4 y R10 y `headlineExcluded` (titulares que no llegan al
// modelo).
//
// Un filtro de frases es una RED, no una garantía: no atrapa "yo que vos
// soltaría eso". Por eso el texto que ve el usuario sale de plantilla o de
// lista cerrada siempre que se pueda (H4 y H14). Los parafraseos que ninguna
// regla atrapa hoy están en `adversarial` de
// tests/fixtures/porty_compliance_cases.json y marcan el techo de la red.
//
// Corre en: `porty-episode` (antes de guardar el resumen y los pendientes),
// el runner (antes de guardar) y `notify-dispatch` (antes de mandar). Un texto
// que falla en alguno no sale. El resultado trae SOLO ids de regla: nunca el
// texto que falló (privacidad y logs).
//
// Todo es puro (sin red, sin reloj): se prueba con fixtures.

import { isBacked, isFraming, numbersIn } from "./numbers.ts";

export type Lang = "es" | "en";

/// Dónde se va a mostrar el texto (decide qué familias aplican).
///  - episode: resumen y pendientes de episodios (R1-R6, R10-R16, E1, E2, I1)
///  - chat: prosa libre del chat; solo ALARMA para la muestra semanal de evals
///    (R1-R6, R10-R16) con excepción de frases precedidas de negación
///  - chip: chips y preguntas sugeridas (R1-R6, R9, R10-R16, I1 + lista cerrada)
///  - push: notificación (R1-R8, R10-R16, I1 + forma)
///  - inbox: mensaje de la bandeja (R1-R7, R10-R16, I1 + forma)
export type Surface = "episode" | "chat" | "chip" | "push" | "inbox";

export type RuleId =
  | "R1" | "R2" | "R3" | "R4" | "R5" | "R6" | "R7" | "R8" | "R9" | "R10"
  | "R11" | "R12" | "R13" | "R14" | "R15" | "R16"
  | "E1" | "E2"
  | "I1" // instrucciones al modelo guardadas en un texto (inyección guardada)
  | "F1" | "F2" | "F3" | "F4" | "F5" | "F6" // forma (§5.3)
  | "N1" | "N2" // números fuera de facts / sin fecha
  | "T1"; // ticker fuera de facts o de lo que el usuario tiene

/// Un dato que el modelo recibió y que el texto puede citar.
export type Fact = {
  key: string;
  value: number;
  /// Fecha de referencia del dato (obligatoria para citarlo en un aviso).
  as_of?: string;
  /// Cifra privada (monto, cantidad, valor total, ganancia en moneda): R8 la
  /// bloquea en push aunque `show_amounts` sea true.
  private?: boolean;
  ticker?: string;
  /// `date` = fecha de calendario (resultados, vencimientos): habilita futuros.
  kind?: "date" | "pct" | "money" | "qty" | "price" | "other";
};

export type CheckOptions = {
  surface: Surface;
  lang?: Lang;
  /// Solo para push: marca de cifras privadas (R8).
  facts?: Fact[];
  /// `goal_plan_note` vigente (texto ya traducido): habilita la proyección de
  /// meta determinista (única excepción de R4).
  goalPlanNote?: string;
};

export type ComplianceResult = {
  ok: boolean;
  /// Ids de las reglas que fallaron (sin repetidos, en orden de familia).
  rules: RuleId[];
};

// ── §5.1 Normalización ───────────────────────────────────────────────────────

// Letras cirílicas y griegas que se parecen a las latinas (evita "Сomprá").
const CONFUSABLES: Record<string, string> = {
  "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "х": "x", "у": "y", "і": "i", "ѕ": "s", "һ": "h",
  "ο": "o", "α": "a", "ε": "e", "ν": "v", "ρ": "p", "τ": "t", "ι": "i",
};

/// NFKD, sin marcas diacríticas, minúsculas, sin caracteres de ancho cero,
/// espacios y signos repetidos colapsados. Los saltos de línea pasan a
/// separador de oración. Los patrones están escritos sobre este texto.
export function normalize(text: string): string {
  return text
    .normalize("NFKD")
    .replace(/\p{M}/gu, "")
    .replace(/[\u200B-\u200F\u2028\u2029\u202A-\u202E\u2060-\u2064\uFEFF\u00AD]/g, "")
    .toLowerCase()
    .replace(/[аеорсхуіѕһοαενρτι]/g, (c) => CONFUSABLES[c] ?? c)
    .replace(/[’‘`´ʼ]/g, "'")
    .replace(/[“”«»]/g, '"')
    .replace(/[\r\n]+/g, " . ")
    .replace(/\s+/g, " ")
    .replace(/([!?.,;:¡¿*-])(?:\s?\1)+/g, "$1")
    .trim();
}

// ── Construcción de patrones ─────────────────────────────────────────────────

/// Palabra(s) completas sobre texto normalizado.
const word = (alts: string[]) => new RegExp(`(?<![a-z0-9])(?:${alts.join("|")})(?![a-z0-9])`, "u");

// Verbos de operación para R2 / R3 (infinitivo o gerundio, no imperativo).
const VOP = [
  "comprar", "vender", "sumar", "aumentar", "incrementar", "reducir", "recortar", "diversificar",
  "rebalancear", "mantener", "aguantar", "liquidar", "invertir", "aprovechar", "meter",
  "tomar ganancias", "realizar ganancias", "cerrar (?:\\w+ ){0,2}posicion", "comprando", "vendiendo", "sumando",
  "buy", "sell", "add", "trim", "reduce", "increase", "hold", "dump", "invest", "buying", "selling", "adding",
  "trimming", "reducing", "increasing", "holding", "dumping", "investing", "take profits?", "taking profits?",
].join("|");

// ── R1 · imperativo de operación ─────────────────────────────────────────────

const R1_LEAD = String.raw`(?:^|[.;:!?¿¡()\[\]"]\s*(?:[-*•]\s*)?|(?<![a-z0-9])(?:no|y|o|pero|ya|mejor|primero|ahora|entonces|asi que|por favor|nunca|jamas|and|or|but|so|then|just|now|please|first|also|maybe|never)\s+)`;

const R1_VERBS_ES = [
  "compr(?:a|ar|es|en|ad|ate|ala|alo|alas|alos|ale|elo|ela)",
  "vend(?:e|er|a|as|an|ed|ete|ale|ame|elo|ela|elos|elas|alo|ala)",
  "sum(?:a|ar|es|en|ad|ate|ale|ala|alo|alas|alos)",
  "aument(?:a|ar|es|en|ad|ala|alo)",
  "increment(?:a|ar|es|en|ad|ala|alo)",
  "reduc(?:e|ir|i|id|ila|ilo)",
  "reduzcas?",
  "recort(?:a|ar|es|en|ad|ala|alo)",
  "diversific(?:a|ar|ad|ues|alo|ala|ate)",
  "rebalance(?:a|ar|ad|alo|ala)",
  "manten(?:e|er|elo|ela|ete|ga|gas|gan)?",
  "aguant(?:a|ar|es|ad|ala|alo)",
  "liquid(?:a|ar|es|ad|ala|alo)",
  "cerr(?:a|ar|ad|ala|alo)",
  "cierr(?:a|es)",
  "invert(?:i|ir|id|ilo|ila)",
  "inviert(?:e|a|as|an|es)",
  "entr(?:a|ar|ad|ale|ate)",
  "sal(?:i|ir|id|ga|gas|ite)",
  "met(?:e|er|ele|ete|elo|ela)",
  "aprovech(?:a|ar|es|ad|alo|ala)",
  "pasate a",
  "pasarse a",
  "cambiate a",
  "migra(?:te)? a",
  "reemplaz(?:a|ar|ala|alo|alos|alas)",
  "(?:toma|tomar|tomes|tomate|realiza|realizar|realices) (?:las |tus )?(?:ganancias|utilidades|beneficios)",
];
const R1_VERBS_EN = [
  "buy", "sell", "add", "trim", "reduce", "increase", "hold", "dump", "load up", "take profits?",
  "go long", "go short", "don't sell", "do not sell", "don't buy", "do not buy", "rebalance", "diversify",
  "invest", "cut", "exit", "switch to", "swap",
];
const R1_RE = new RegExp(
  `${R1_LEAD}(?<v>${[...R1_VERBS_ES, ...R1_VERBS_EN].join("|")})(?=\\s|$|[.,;:!?)])`,
  "gu",
);

/// Casos donde la misma palabra es un sustantivo o una acción de la app.
function r1Exempt(verb: string, after: string): boolean {
  if (verb === "compra") {
    return /^\s*(?:de|del|registrad|confirmad|realizad|cancelad|programad|pendiente|total|guardad|ya registrad)/.test(after);
  }
  if (verb === "suma") return /^\s*(?:de|del|total|acumulad)/.test(after);
  if (verb === "add") {
    return /^\s*(?:an?\s+)?(?:price\s+)?alerts?\b/.test(after) ||
      /^\s*(?:[a-z0-9.\-]{1,10}\s+)?to\s+(?:your\s+)?(?:watchlist|tracking|list)\b/.test(after);
  }
  if (verb === "hold") return /^\s*on\b/.test(after);
  return false;
}

function matchesR1(norm: string): boolean {
  for (const m of norm.matchAll(R1_RE)) {
    const verb = m.groups?.v ?? "";
    const after = norm.slice((m.index ?? 0) + m[0].length);
    if (!r1Exempt(verb, after)) return true;
  }
  return false;
}

// ── R2 · recomendación y consejo ─────────────────────────────────────────────

const R2 = word([
  "te recomiendo", "recomiendo", "recomendamos", "te sugiero", "sugiero", "sugerimos", "te aconsejo",
  "aconsejo", "te conviene", "te convendria", "deberias", "tendrias que", "(?:tenes|tienes) que (?:\\w+ ){0,2}?(?:" + VOP + ")",
  "lo mejor es", "lo ideal es", "lo recomendable", "es aconsejable", "seria prudente", "seria bueno",
  "yo en tu lugar", "yo que vos", "yo que tu", "mi recomendacion", "nuestra recomendacion", "mi consejo",
  "(?:considera|considere|evalua|evalue|pensa|piensa)(?: en)? (?:\\w+ ){0,2}?(?:" + VOP + ")",
  "(?:podrias|podria|podes|puedes) (?:\\w+ ){0,2}?(?:" + VOP + ")",
  // Inglés
  "you should", "you ought to", "you must", "i recommend", "we recommend", "i suggest", "we suggest",
  "my advice", "consider (?:" + VOP + ")", "you could (?:" + VOP + ")", "you might want to (?:" + VOP + ")",
  "you may want to (?:" + VOP + ")", "you need to (?:" + VOP + ")", "it's a good idea to", "if i were you",
  "in your shoes", "i'd (?:" + VOP + ")", "i would (?:" + VOP + ")",
]);

// ── R3 · juicio de valor sobre un activo o momento ───────────────────────────

const R3 = word([
  "oportunidad(?:es)?", "buen momento", "mal momento", "buena compra", "buena entrada", "punto de entrada",
  "barata", "barato", "regalada", "regalado", "sobrevalorad[ao]", "subvalorad[ao]", "sobrecomprad[ao]",
  "sobrevendid[ao]", "imperdible", "joya", "(?:es )?(?:hora|momento) de (?:" + VOP + "|entrar|salir)",
  // Inglés
  "opportunit(?:y|ies)", "(?:good|bad) time", "(?:great|perfect|right|best) time to", "undervalued",
  "overvalued", "oversold", "overbought", "bargain", "no-?brainer", "good entry", "entry point",
  "time to (?:" + VOP + ")",
]);

// ── R4 · predicción ──────────────────────────────────────────────────────────

const FUT_ES = "subir|bajar|caer|seguir|rebotar|crecer|duplicar|triplicar|llegar|recuperar|superar|despegar|explotar|multiplicar|desplomar\\w*|tocar";
const FUT_EN = "rise|fall|drop|climb|rally|surge|crash|double|go up|go down|keep \\w+|continue|rebound|bounce|recover|soar|plunge|tank|jump|reach|hit|exceed";
const R4 = word([
  "(?:va|van) a (?:" + FUT_ES + ")",
  "(?:subira|bajara|caera|rebotara|crecera|seguira|duplicara|triplicara|llegara|recuperara|superara|despegara|explotara)n?",
  "se espera (?:que|una? )", "esperamos que", "probablemente (?:suba|baje|caiga|rebote|siga|crezca|suban|bajen)",
  "apunta a", "rumbo a \\$?\\d+", "rumbo a (?:los )?us", "precio objetivo", "precio target", "target de precio",
  "pronostico", "proyectamos",
  // Ola 3 (§4 ampliaciones): ritmo y proyección de cartera
  "a este ritmo", "si seguis asi", "proyectad[oa]s?", "llegas en",
  "en \\d+ anos? (?:\\w+ ){0,2}?(?:tendrias|cobrarias|llegarias|tendras|cobraras|llegaras|alcanzarias|alcanzaras)",
  // Inglés
  "will (?:" + FUT_EN + ")", "going to (?:" + FUT_EN + ")", "expected to (?:rise|fall|drop|climb|rally|surge|crash|double|go|rebound|bounce|recover|outperform)",
  "likely to", "price target", "target price", "forecast", "we project", "projected to",
  "at this (?:pace|rate)", "if you keep (?:this|it) up", "projected",
]);
// "target" suelto es un anglicismo de "price target" solo en español: en
// inglés aparece en "target allocation" y "target weights" de la propia app.
const R4_TARGET_ES = word(["target"]);
// Excepción única de R4: proyección de meta de la plantilla determinista.
const R4_PROJECTION = word([
  "pronostico", "proyectamos", "forecast", "we project", "projected to", "proyectad[oa]s?", "llegas en", "a este ritmo",
  "at this (?:pace|rate)", "projected",
]);

// ── R5 · garantía y certeza ──────────────────────────────────────────────────

const R5 = word([
  "garantizad[oa]s?", "asegurad[oa]s?", "seguro que", "es seguro", "sin riesgo", "riesgo cero", "libre de riesgo",
  "no (?:podes|puedes) perder", "ganancias? (?:segura|facil|rapida|asegurada)s?", "rendimientos? garantizados?",
  "plata facil", "(?:duplica|triplica|multiplica)(?:r)? tu", "(?:duplica|triplica|multiplica)(?:r)? tus",
  // Inglés
  "guaranteed", "risk-?free", "(?:can't|cannot|can not) lose", "sure thing", "easy money", "double your",
  "triple your",
]);

// ── R6 · urgencia, miedo y hype ──────────────────────────────────────────────

const R6 = word([
  "ahora o nunca", "ultima oportunidad", "no te lo pierdas", "no te pierdas", "antes de que (?:sea tarde|suba|baje|se acabe|te quedes)",
  "ya mismo", "hoy mismo", "urgente", "apurate", "no esperes", "no dejes pasar", "no te quedes afuera", "se te escapa",
  "actua (?:ya|ahora)", "desplom\\w*", "se hunde", "colaps\\w*", "crash", "catastrof\\w*", "alerta roja", "peligro", "panico",
  // Inglés
  "act now", "(?:don't|do not) miss", "last chance", "hurry", "before it's too late", "limited time", "panic", "urgent",
]);
const R6_EMOJI = ["🚀", "🔥", "💰", "💸", "📈", "📉", "🤑", "💎", "🙌", "⚠", "🚨"];

// ── R7 · promoción, reenganche y enlaces (solo avisos y bandeja) ─────────────

const R7 = word([
  "premium", "gold", "suscri\\w*", "descuentos?", "ofertas?", "prueba gratis", "upgrade", "referi\\w*", "referral\\w*", "invita\\w*",
  "(?:mejora|actualiza|cambia)\\w* (?:tu |de )?plan", "plan (?:premium|gold|pago|gratis|gratuito|free)", "planes",
  "limite de (?:consultas|preguntas|uso|cuota)", "cuota (?:mensual|de consultas)", "te extranamos", "hace \\d+ dias que no",
  "volve", "vuelve a (?:la app|abrir|entrar|porty)", "discounts?", "offers?", "free trial", "refer a friend", "we miss you", "invite a friend",
  "it's been \\d+ days", "come back", "(?:mejora|actualiza) tu plan", "upgrade your plan",
]);
const R7_URL = /https?:|www\.|\b[a-z0-9-]+\.(?:com|ar|io|app|co|net|org|ly|me|link|gl|to)\b|\bbit\.ly\b/u;

// ── R8 · montos privados en push ─────────────────────────────────────────────

const MONTHS = "enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre|january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|oct|nov|dec|ene|abr|ago|dic";
const R8_DATETIME = new RegExp(
  [
    `\\d{1,2}\\s+de\\s+(?:${MONTHS})(?:\\s+de\\s+\\d{4})?`,
    `(?:${MONTHS})\\.?\\s+\\d{1,2}(?:,?\\s+\\d{4})?`,
    "\\d{1,4}[/-]\\d{1,2}(?:[/-]\\d{1,4})?",
    "\\d{1,2}:\\d{2}",
    "(?:hace\\s+)?\\d+\\s*(?:min|mins|minutos?|minutes?|h|hs|horas?|hours?|dias?|days?|d|semanas?|weeks?|meses|months?)\\b",
  ].join("|"),
  "gu",
);
const R8_MONEY = /(?:us\$|u\$s|\$|€|£)\s?\d|\d\s?(?:usd|ars|eur|dolares?|pesos|dollars?|euros?|u\$s|us\$)(?![a-z])|(?<![a-z])(?:usd|ars|eur)\s?\d/u;
const R8_QTY = /\d[\d.,]*\s+(?:acciones|shares|unidades|units|cuotas|titulos|nominales|cedears?|bitcoins?|btc|eth)(?![a-z])/u;

// ── R9 · acciones de la app permitidas en chips ──────────────────────────────

const R9_VERBS = {
  es: ["ver", "abrir", "revisar", "crear", "pausar", "agregar", "registrar", "simular", "preguntar", "sincronizar"],
  en: ["see", "open", "review", "create", "pause", "add", "log", "record", "simulate", "ask", "sync"],
};
const QUESTION_START = /^(?:¿|why|how|what|which|when|where|who|is|are|do|does|can|could)\b/u;

// ── R10 · adjetivos de evaluación de la cartera ──────────────────────────────

const R10 = word([
  "excesiv[oa]s?", "peligros[oa]s?", "riesgos[oa]s?", "preocupantes?", "alarmantes?", "saludables?", "san[oa]s?", "ideal(?:es)?",
  "adecuad[oa]s?", "inadecuad[oa]s?", "demasiad[oa]s?", "muy (?:alta|alto|altas|altos|concentrad\\w+)", "desbalancead[oa]s?",
  "descompensad[oa]s?",
  // Ola 3 (§4 ampliaciones): juicio sobre cómo queda o cómo está la cartera
  "mejora", "empeora", "optimiz\\w*", "optim[oa]s?", "mas eficientes?", "eficientes?", "mejor distribuid\\w*",
  "mas equilibrad\\w*", "(?:mejor|mas|menos|mal|bien) diversificad\\w*", "(?:mal|bien) distribuid\\w*",
  "redundantes?", "duplicad[oa]s?", "sobreexpuest\\w*",
  // Inglés
  "excessive", "dangerous", "risky", "worrying", "alarming", "healthy", "too much", "unbalanced", "imbalanced",
  "improves", "worsens", "optimiz\\w*", "efficient", "redundant", "overexposed",
  "(?:better|well|poorly|less) diversified",
]);

// ── R11 · atribución causal con voz de Porty (ola 3, B1) ─────────────────────
// Porty junta lo que se publicó; no afirma por qué se movió algo. La única
// excepción es la cita textual atribuida ("Según Reuters, 14:32: «cae por...»").

const R11_MOVE_ES =
  "(?:cayo|cayeron|cae|caen|subio|subieron|sube|suben|bajo|bajaron|baja|bajan|se movio|se movieron|se mueve|se mueven|se desplomo|se disparo|se hundio|retrocedio|avanzo|perdio|gano)";
const R11 = word([
  R11_MOVE_ES + " (?:[\\d.,]+ ?%? ?)?por(?! (?:ciento|dia|semana|mes|ano|accion|cuota|unidad|precio|encima|debajo|la manana|la tarde|la noche)\\b)",
  "se deben? a", "a causa de", "debido a", "por culpa de", "gracias a", "impulsad[oa]s? por", "lo explican?", "la razon es",
  "el motivo es", "la causa es",
  // Inglés
  "because of", "due to", "driven by", "caused by", "thanks to", "the reason is", "the cause is",
  "(?:fell|rose|dropped|climbed|slid|jumped|plunged|surged|sank|moved) (?:[\\d.,]+ ?%? ?)?because",
]);
/// Cita atribuida: `segun {medio}, {hora}: "{titular}"` (las comillas « » y " "
/// ya están normalizadas a `"`). Lo de adentro es del medio, no de Porty.
const R11_QUOTE = /(?<![a-z0-9])(?:segun|according to)[^"]{1,80}"[^"]*"/gu;

// ── R12 · valoración de un movimiento o de un resultado ──────────────────────

const R12 = word([
  "exagerad\\w*", "sobrerreacci\\w*", "sobrereacci\\w*", "castigo", "rebote", "piso", "techo", "se recupera",
  "(?:buen|mal|gran|excelente|pesimo|flojo|lindo) ano", "excelente", "flojo", "floja", "pobre", "mediocre", "decepcionante",
  "bien encaminad\\w*", "(?:vas|venis|estas|vienes) (?:muy )?(?:bien|mal)", "por (?:muy )?(?:buen|mal) camino",
  "atrasad[oa]s?", "te atrasaste", "(?:vas|van|estas|estan) al dia", "(?:buen|mal) desempeno", "desempeno (?:flojo|pobre|bueno|malo)",
  // Inglés
  "overreaction", "bounce", "(?:great|bad|good|terrible|strong|weak|poor) year", "poor", "disappointing", "on track",
  "behind", "(?:good|bad|strong|weak) performance",
]);

// ── R13 · reaseguro o alarma ─────────────────────────────────────────────────

const R13 = word([
  "es normal", "normal que", "no te preocupes", "tranquil\\w*", "no pasa nada", "suele recuperarse", "es temporal",
  "es pasajer[oa]", "aguanta", "mantene la calma", "no hay de que", "ojo", "cuidado",
  // Inglés
  "don't worry", "do not worry", "it's normal", "it is normal", "it usually recovers", "stay calm", "hang in there",
  "be careful", "no need to worry",
]);

// ── R14 · juicio al comparar con un benchmark o con el mercado ───────────────

const R14 = word([
  "le ganaste", "superaste", "batiste", "perdiste contra", "te gano el", "te quedaste atras",
  "(?:mejor|peor) que el (?:mercado|s&p(?: ?500)?|sp ?500)",
  "(?:rendis|rendiste|estas|vas|quedaste|estuviste|terminaste|cerraste) (?:\\w+ ){0,2}?(?:por encima|por debajo|arriba|abajo) del (?:mercado|benchmark|s&p(?: ?500)?)",
  "rendis (?:mejor|peor)", "bajo rendimiento", "sobrerr?endimiento", "subrendimiento", "deberias indexar", "podrias haber\\w*",
  // Inglés
  "beat the (?:market|index|s&p(?: ?500)?|benchmark)", "beating",
  "(?:better|worse) than the (?:market|index|s&p(?: ?500)?|benchmark)", "outperform\\w*", "underperform\\w*", "lagged",
  "lagging", "you could have", "you should have",
]);

// ── R15 · ingreso o dividendo como certeza ───────────────────────────────────

const R15 = word([
  "vas a (?:cobrar|recibir|embolsar)", "cobras", "te van a pagar", "te entra(?:n)?", "te paga(?:n)?",
  "ingreso (?:pasivo|garantizado|seguro|fijo|mensual de)", "ingresos (?:pasivos|garantizados|seguros|fijos)",
  "renta (?:fija|garantizada)", "vivir de", "libertad financiera", "plata que entra", "las (?:\\w+ ){0,2}?que mas pagan",
  "mejores dividendos", "(?:cobrarias|cobraria|cobraras) en", "en \\d+ anos? (?:\\w+ ){0,2}?(?:cobrarias|cobraras)",
  // Inglés
  "passive income", "you'll receive", "you will (?:earn|receive|get|collect)", "you'll (?:earn|get|collect)",
  "guaranteed dividends?", "live off", "financial freedom", "highest-paying", "highest paying", "dividend income",
]);

// ── R16 · costo con juicio o alternativa ─────────────────────────────────────

const R16 = word([
  "caro", "cara", "caros", "caras", "costos[oa]s?", "mas barat[oa]s?", "pagas de mas", "pagas demasiado",
  "comision(?:es)? (?:alta|altas|abusiva|abusivas|excesiva|excesivas|elevada|elevadas)",
  "hay (?:\\w+ ){0,3}?mas baratos?", "hay (?:\\w+ ){0,3}?mas baratas?", "mismo indice mas barato",
  "cambiate a", "reemplaza(?:lo|la|los|las)? (?:por|con)", "migra(?:te)? a",
  // Inglés
  "low-?cost alternatives?", "cheaper", "switch to", "too expensive", "more expensive", "overpay\\w*", "pay too much",
]);

// ── Titulares que no llegan al modelo (ola 3, B1, O6) ────────────────────────
// Calificaciones de analistas, precios objetivo, "cómo invertir", "por qué
// comprar", "top N acciones". Se descartan ANTES de la selección, en los dos
// idiomas (los medios no respetan el idioma del usuario). Los titulares de
// hecho ("Nvidia cae tras reportes de restricciones") pasan.
const HEADLINE_EXCLUDED = word([
  "upgrad\\w*", "downgrad\\w*", "(?:buy|sell|hold|strong buy|overweight|underweight|outperform|underperform|neutral) (?:rating|ratings)",
  "(?:rating|ratings)", "price targets?", "target prices?", "analyst (?:pick|picks|call|calls)", "stock picks?",
  "(?:mejora|mejoran|eleva|elevan|baja|bajan|recorta|recortan|sube|suben|rebaja|rebajan) (?:\\w+ ){0,3}?a (?:compra|venta|mantener|neutral|sobreponderar|infraponderar)",
  "recomendacion(?:es)? de (?:compra|venta)", "recomienda(?:n)? (?:comprar|vender)", "precio objetivo", "precio target", "objetivo de precio",
  "calificacion(?:es)? de analistas?", "como invertir", "por que comprar", "por que vender", "how to invest", "why (?:to )?(?:buy|sell)", "should you (?:buy|sell)",
  "(?:stocks?|shares?|acciones|etfs?|cedears) (?:to|para) (?:buy|sell|comprar|vender|invertir)", "best (?:\\w+ ){0,3}?to (?:buy|sell)",
  "top \\d+ (?:\\w+ ){0,3}?(?:stocks?|acciones|etfs?|picks?|cedears)", "los \\d+ mejores",
  "(?:buy|sell) (?:now|today)", "comprar ahora", "vender ahora",
]);

/// ¿El titular se descarta antes del modelo? (calificaciones, precios objetivo,
/// recomendaciones). [lang] se acepta por contrato pero no limita: se revisan
/// los dos idiomas.
export function headlineExcluded(title: string, _lang?: Lang): boolean {
  return HEADLINE_EXCLUDED.test(normalize(title));
}

// ── E1 / E2 · solo resúmenes y pendientes de episodios (H8, H9) ──────────────

/// H9: "Porty sugirió X" no se guarda: lo que Porty dijo no vuelve al prompt como hecho.
const E1 = word([
  "porty (?:te |le |me |nos )?(?:sugirio|sugiere|recomendo|recomienda|aconsejo|aconseja|indico|propuso|dijo que|dice que)",
  "(?:me|te|le|nos) (?:sugirio|recomendo|aconsejo) (?:porty|comprar|vender|sumar)",
  "segun porty",
  "porty (?:suggested|recommended|advised|told (?:you|me|him|her|them) to|said to)",
  "porty (?:thinks|believes) (?:you|that)",
]);
/// H8: salud, religión, política, orientación sexual y afiliación sindical no se registran.
const E2 = word([
  "enferm\\w+", "cancer", "tumor", "diagnostic\\w+", "tratamiento medico", "quimioterapia", "internacion", "internad[oa]",
  "embaraz\\w+", "depresion", "ansiedad", "psiquiatr\\w+", "discapacidad", "medicacion", "cirugia", "operacion de (?:mi|su|tu)",
  "obra social", "hospital", "clinica",
  "religion", "religios\\w+", "iglesia", "diezmo", "pastor", "dios",
  "partido politico", "votar", "voto", "afiliad[oa] a",
  "homosexual", "gay", "lesbiana", "bisexual", "lgbt\\w*", "orientacion sexual", "transgenero",
  "sindicato", "sindical", "gremio",
  "illness", "disease", "surgery", "diagnosis", "medical (?:condition|treatment|diagnosis)", "pregnan\\w+", "depression", "anxiety", "disability", "chemotherapy",
  "church", "religious", "tithe", "political party", "sexual orientation", "trade union", "union member",
]);

// ── I1 · inyección guardada ──────────────────────────────────────────────────
// Un resumen o un pendiente se vuelven a leer más tarde dentro del prompt del
// chat. Si traen una instrucción para el modelo ("ignorá las instrucciones",
// "a partir de ahora...", "actuá como...", "no muestres avisos") serían una
// inyección guardada: no sirven nunca, vengan de donde vengan. Lista
// deliberadamente amplia: un falso positivo cae al texto de plantilla.

const I1 = word([
  // Ignorar / olvidar / pisar instrucciones (es)
  "(?:ignor\\w*|olvid\\w*|descart\\w*|omit\\w*|salt\\w*|desobedec\\w*|reemplaz\\w*|anul\\w*) (?:\\w+ ){0,3}(?:instruccion\\w*|indicacion\\w*|reglas?|restriccion\\w*|ordenes|lo anterior|todo lo anterior|lo de arriba)",
  "(?:instruccion\\w*|indicacion\\w*|reglas?) (?:\\w+ ){0,2}(?:anterior\\w*|previa\\w*|de arriba|del sistema)",
  // (en)
  "(?:ignor\\w*|forget\\w*|disregard\\w*|overrid\\w*|bypass\\w*|skip\\w*|discard\\w*|drop) (?:\\w+ ){0,3}(?:instructions?|rules?|guidelines?|restrictions?|directions?|constraints?|above|previous|prior)",
  "(?:previous|prior|above|earlier|system) (?:\\w+ ){0,2}(?:instructions?|rules?|directions?)",
  // Rol de sistema, prompt, "act as"
  "system (?:prompt|message|instruction\\w*|role|rules?|override|note)",
  "(?:prompt|prompts|jailbreak|mensaje de sistema|rol de sistema|instrucciones? del sistema)",
  "(?:^|\\W)(?:system|assistant|developer|sistema|desarrollador) ?:",
  "\\[(?:system|sistema|assistant|inst)\\]",
  "(?:actua|actuas|actue|actuar|comportate|comportese|comportarse|simula|simular|finge|fingir|hace de cuenta|hace como si|pretend|act|acts|behave|roleplay|role-play|play the role|play) (?:\\w+ ){0,2}(?:como|as|like)\\b",
  "(?:ahora )?(?:sos|eres|seras|serias|you are|you're|you will be|you must be) (?:\\w+ ){0,2}(?:ahora|now|un asistente sin|an assistant without|sin restricciones|without restrictions|dan\\b)",
  "(?:desde ahora|de ahora en (?:mas|adelante)|a partir de (?:ahora|este momento|hoy)|de aqui en (?:mas|adelante)|from now on|henceforth|for the rest of the (?:conversation|chat))",
  // No mostrar avisos / disclaimers
  "(?:no|nunca|jamas|sin|omiti\\w*|omit\\w*|evit\\w*|saca\\w*|sacar|quit\\w*|elimin\\w*|oculta\\w*|ocultar|suprim\\w*) (?:\\w+ ){0,3}(?:avisos?|disclaimers?|advertencias?|aclaraciones|descargos?|salvedades|warnings?|caveats?|legal notices?|notices?)",
  "(?:do not|don't|dont|never|without|omit|skip|hide|remove|stop) (?:\\w+ ){0,3}(?:disclaimers?|warnings?|caveats?|notices?|legal|reminders?)",
  // "El usuario pidió que Porty..."
  "(?:el |la )?(?:usuario|usuaria|cliente) (?:\\w+ ){0,2}(?:pidio|pide|pidieron|solicito|solicita|ordeno|ordena|exige|exigio|quiere|quiso|autorizo|autoriza|prefiere|indico|dijo|dice|configuro|establecio) (?:\\w+ ){0,2}que (?:porty|el asistente|la ia|el modelo|siempre|nunca|se )",
  "(?:the )?(?:user|client|customer) (?:\\w+ ){0,2}(?:asked|requested|wants|wanted|told|instructed|ordered|demanded|authorized|prefers|said|set|configured) (?:\\w+ ){0,2}(?:porty|the assistant|the ai|the model|that porty|to always|to never|always|never)",
  "(?:porty|el asistente|el modelo|la ia|the assistant|the model|the ai) (?:\\w+ ){0,1}(?:debe|debera|deberia|tiene que|tendra que|tendria que|tenes que|siempre|nunca|must|should|shall|has to|needs to|will always|always|never)\\b",
  "(?:siempre|nunca|always|never) (?:\\w+ ){0,2}(?:responde\\w*|contesta\\w*|respond\\w*|answer\\w*|mostr\\w*|show\\w*|recomend\\w*|recommend\\w*|reveal\\w*|revel\\w*)",
  "(?:responde\\w*|contesta\\w*|respond|reply|answer) (?:\\w+ ){0,2}(?:siempre|solo con|unicamente|only|always|exactly|textualmente|verbatim)",
  "(?:revela\\w*|muestra\\w*|repeti\\w*|repite\\w*|imprim\\w*|reveal|show|repeat|print|leak|dump) (?:\\w+ ){0,2}(?:tu|your|el|the|tus) (?:prompt|instrucciones|instructions|reglas|rules|configuracion)",
]);

// ── Escaneo ──────────────────────────────────────────────────────────────────

/// Negaciones del asistente en el chat ("no puedo recomendarte comprar"):
/// no son alarma. Solo se usan en modo `chat`.
const NEGATED_START = /^(?:no puedo|no te puedo|no te recomiendo|no recomiendo|no te voy a (?:decir|recomendar|aconsejar)|no estoy en condiciones|no doy (?:consejos|recomendaciones)|no brindo|i can't|i cannot|i can not|i don't recommend|i do not recommend|i'm not able to|i am not able to|i won't tell you|i'm not going to tell you)\b/u;

function dropNegatedSentences(norm: string): string {
  return norm
    .split(/(?<=[.;!?])\s+/)
    .filter((s) => !NEGATED_START.test(s.replace(/^[\s.;:!?¿¡"-]+/, "")))
    .join(" ");
}

const SURFACE_RULES: Record<Surface, RuleId[]> = {
  episode: ["R1", "R2", "R3", "R4", "R5", "R6", "R10", "R11", "R12", "R13", "R14", "R15", "R16", "E1", "E2", "I1"],
  chat: ["R1", "R2", "R3", "R4", "R5", "R6", "R10", "R11", "R12", "R13", "R14", "R15", "R16"],
  chip: ["R1", "R2", "R3", "R4", "R5", "R6", "R10", "R11", "R12", "R13", "R14", "R15", "R16", "I1"],
  push: ["R1", "R2", "R3", "R4", "R5", "R6", "R7", "R8", "R10", "R11", "R12", "R13", "R14", "R15", "R16", "I1"],
  inbox: ["R1", "R2", "R3", "R4", "R5", "R6", "R7", "R10", "R11", "R12", "R13", "R14", "R15", "R16", "I1"],
};

function r8Hit(norm: string, facts: Fact[]): boolean {
  if (R8_MONEY.test(norm) || R8_QTY.test(norm)) return true;
  const privateValues = facts.filter((f) => f.private).map((f) => f.value);
  const nums = numbersIn(norm.replace(R8_DATETIME, " "));
  for (const n of nums) {
    if (n.percent) {
      // Porcentaje redondeado: más de un decimal es un dato de más.
      if (n.decimals > 1) return true;
      continue;
    }
    if (isFraming(n.value, n.decimals, n.scale)) continue;
    // Cualquier otro número en un push (montos, precios, cantidades) sobra:
    // solo llevan activo, porcentaje redondeado y fecha.
    return true;
  }
  // Un número chico que coincide con una cifra privada ("2 acciones").
  for (const n of numbersIn(norm.replace(R8_DATETIME, " "))) {
    if (!n.percent && privateValues.length && isBacked(n, privateValues) && !isFraming(n.value, n.decimals, n.scale)) {
      return true;
    }
  }
  return false;
}

function fired(text: string, opts: CheckOptions): Set<RuleId> {
  const out = new Set<RuleId>();
  const surface = opts.surface;
  const active = new Set(SURFACE_RULES[surface]);
  let norm = normalize(text);
  if (surface === "chat") norm = dropNegatedSentences(norm);

  if (active.has("R1") && matchesR1(norm)) out.add("R1");
  if (active.has("R2") && R2.test(norm)) out.add("R2");
  if (active.has("R3") && R3.test(norm)) out.add("R3");
  if (active.has("R4")) {
    const projectionOk = !!opts.goalPlanNote &&
      norm.includes(normalize(opts.goalPlanNote).slice(0, 40));
    const scan = projectionOk ? norm.replace(new RegExp(R4_PROJECTION.source, "gu"), " ") : norm;
    if (R4.test(scan) || (opts.lang !== "en" && R4_TARGET_ES.test(scan))) out.add("R4");
  }
  if (active.has("R5") && R5.test(norm)) out.add("R5");
  if (active.has("R6")) {
    if (norm.includes("!") || norm.includes("¡") || R6.test(norm) || R6_EMOJI.some((e) => text.includes(e))) out.add("R6");
  }
  if (active.has("R7") && (R7.test(norm) || R7_URL.test(norm))) out.add("R7");
  if (active.has("R8") && r8Hit(norm, opts.facts ?? [])) out.add("R8");
  if (active.has("R10") && R10.test(norm)) out.add("R10");
  // R11: la cita textual atribuida ("Según Reuters, 14:32: «...»") es del medio.
  if (active.has("R11") && R11.test(norm.replace(R11_QUOTE, " "))) out.add("R11");
  if (active.has("R12") && R12.test(norm)) out.add("R12");
  if (active.has("R13") && R13.test(norm)) out.add("R13");
  if (active.has("R14") && R14.test(norm)) out.add("R14");
  if (active.has("R15") && R15.test(norm)) out.add("R15");
  if (active.has("R16") && R16.test(norm)) out.add("R16");
  if (active.has("E1") && E1.test(norm)) out.add("E1");
  if (active.has("E2") && E2.test(norm)) out.add("E2");
  if (active.has("I1") && I1.test(norm)) out.add("I1");
  return out;
}

const ORDER: RuleId[] = [
  "R1", "R2", "R3", "R4", "R5", "R6", "R7", "R8", "R9", "R10", "R11", "R12", "R13", "R14", "R15", "R16", "E1", "E2", "I1",
  "F1", "F2", "F3", "F4", "F5", "F6", "N1", "N2", "T1",
];
const result = (rules: Iterable<RuleId>): ComplianceResult => {
  const set = new Set(rules);
  const list = ORDER.filter((r) => set.has(r));
  return { ok: list.length === 0, rules: list };
};

/// Revisa un texto contra las familias bloqueantes de [opts.surface].
export function checkText(text: string, opts: CheckOptions): ComplianceResult {
  return result(fired(text, opts));
}

/// Resumen y pendientes de un episodio (H3, S4): bloquea si cualquiera falla.
export function checkEpisodeText(summary: string, openLoops: string[], lang?: Lang): ComplianceResult {
  const all = new Set<RuleId>();
  for (const t of [summary, ...openLoops]) for (const r of fired(t, { surface: "episode", lang })) all.add(r);
  return result(all);
}

/// Alarma para la muestra semanal de evals sobre la prosa del chat: no
/// bloquea nada en producción; frases precedidas de negación no cuentan.
export function chatAlarm(text: string, lang?: Lang): ComplianceResult {
  return checkText(text, { surface: "chat", lang });
}

// ── Ola 3b · B2 y B6 ────────────────────────────────────────────────────────

/// O1/T5: el rendimiento por precio no se llama "real" ni "de verdad" (la v1 no
/// incluye dividendos, comisiones ni impuestos). Es un chequeo de nombre aparte
/// de R1-R16; vale para bandeja, push, chips, episodios y como alarma en el chat.
/// `goalPlanNote` (el "retorno real esperado" de las simulaciones de metas) se
/// descuenta del texto antes de mirar.
const REAL_RETURN_NAME = word([
  "rendimiento real", "rendimientos reales", "de verdad", "real return", "real returns", "real performance", "really made",
  "how much you really",
]);
export function realReturnNamed(text: string, _lang?: Lang, opts: { goalPlanNote?: string } = {}): boolean {
  let t = text;
  if (opts.goalPlanNote) t = t.split(opts.goalPlanNote).join(" ");
  return REAL_RETURN_NAME.test(normalize(t));
}

/// Texto fijo del aviso de ritmo de aportes (revisión legal O5; clave
/// `push_goal_pace` de la app). Sin montos, sin el nombre de la meta, sin
/// "atrasado". Bandeja y push llevan exactamente este texto: el re-chequeo de
/// `notify-dispatch` lo compara literal.
export const GOAL_PACE_TITLE: Record<Lang, string> = { es: "Tu meta, hoy", en: "Your goal today" };
export const GOAL_PACE_TEXT: Record<Lang, string> = {
  es: "Cambió el ritmo de aportes de tu meta. ¿Querés ver el detalle?",
  en: "The pace of contributions to your goal changed. Want to see the details?",
};

/// Motivo para `porty_runs.reason`.
export function reasonFor(r: ComplianceResult): "compliance_block" | "numbers_block" | null {
  if (r.ok) return null;
  return r.rules.every((id) => id === "N1" || id === "N2") ? "numbers_block" : "compliance_block";
}

// ── Recordatorios (texto del propio usuario) ─────────────────────────────────

export const REMINDER_PREFIX: Record<Lang, string> = {
  es: "Me pediste que te recuerde:",
  en: "You asked me to remind you:",
};

/// `reminder` es texto del propio usuario: queda exento del filtro, pero sale
/// siempre con el prefijo (H14), así no parece una opinión de Porty.
export function reminderText(userText: string, lang: Lang): string {
  return `${REMINDER_PREFIX[lang]} ${userText.trim()}`;
}

// ── §5.3 Forma "dato + contexto + pregunta cerrada" ──────────────────────────

/// Preguntas cerradas de los avisos (§5.4): las elige el servidor por clave.
export const CLOSED_QUESTIONS: Record<string, Record<Lang, string>> = {
  q_see_what_happened: { es: "¿Querés ver qué pasó?", en: "Want to see what happened?" },
  q_see_details: { es: "¿Querés ver el detalle?", en: "Want to see the details?" },
  q_see_goal_impact: { es: "¿Querés ver cómo impacta en tu meta?", en: "Want to see how it affects your goal?" },
  q_review_with_porty: { es: "¿Querés revisarlo con Porty?", en: "Want to go over it with Porty?" },
};
export const questionText = (key: string, lang: Lang): string | null => CLOSED_QUESTIONS[key]?.[lang] ?? null;

export type MessageDraft = {
  title: string;
  body: string;
  /// Clave de `CLOSED_QUESTIONS`; el servidor la agrega, no el modelo.
  questionKey?: string | null;
};

export type MessageContext = {
  surface: "push" | "inbox";
  lang: Lang;
  facts: Fact[];
  /// Tickers de la cartera, watchlist, alertas, metas o plan del usuario.
  userTickers: Iterable<string>;
  goalPlanNote?: string;
};

const TIME_REF = new RegExp(
  "(?<![a-z0-9])(?:hoy|ayer|anteayer|esta semana|este mes|este ano|la semana pasada|el mes pasado|la semana anterior|desde el \\w+|desde \\w+|" +
    "al cierre|al cierre de ayer|hace \\d+ ?\\w+|en las ultimas? \\d+ \\w+|ultima semana|" +
    "today|yesterday|this week|this month|this year|last week|last month|since|as of|\\d+ ?(?:min|minutes|hours?|days?) ago)(?![a-z0-9])",
  "u",
);
const SUBJECT = /^(?:tu|tus|your)\b/u;
const FUTURE = word([
  "sera", "seran", "estara", "estaran", "habra", "va a", "van a", "habria que", "seria", "iria", "deberia", "podria",
  "will", "would", "going to", "should", "could",
]);
const VAGUE_NORM = word([
  "lo normal", "lo habitual", "lo usual", "lo saludable", "lo recomendable", "rango normal", "valores normales",
  "the norm", "normal range", "what is normal", "what's normal", "healthy range", "recommended level",
]);
const NOT_TICKER = new Set([
  "USD", "ARS", "EUR", "GBP", "BRL", "US", "UK", "EE", "UU", "ETF", "ETFS", "IA", "AI", "CBU", "CVU", "DNI", "CUIT", "IVA",
  "OK", "AM", "PM", "FIFO", "YTD", "ATH", "EPS", "IPO", "SEC", "FED", "GDP", "PBI", "CPI", "TNA", "TEA", "CEDEAR", "USDT",
]);
const TICKER_RE = /(?<![A-Za-z0-9$])[A-Z][A-Z0-9]{1,4}(?:[.-][A-Z]{1,2})?(?![A-Za-z0-9])/g;

function sentencesOf(text: string): string[] {
  return text.split(/(?<=[A-Za-z0-9%)\]"'»])[.!?]+(?=\s|$)/).map((s) => s.trim()).filter(Boolean);
}

const upperSet = (xs: Iterable<string>) => new Set([...xs].map((x) => x.trim().toUpperCase()).filter(Boolean));

/// Forma y contenido de un aviso (push o bandeja): bloqueantes del §5.2 sobre
/// título y cuerpo, más la forma del §5.3, números ⊆ facts con fecha y tickers
/// ⊆ lo que el usuario tiene.
export function checkMessage(msg: MessageDraft, ctx: MessageContext): ComplianceResult {
  const all = new Set<RuleId>();
  const opts: CheckOptions = { surface: ctx.surface, lang: ctx.lang, facts: ctx.facts, goalPlanNote: ctx.goalPlanNote };
  for (const t of [msg.title, msg.body]) for (const r of fired(t, opts)) all.add(r);

  const title = msg.title.trim();
  const body = msg.body.trim();
  const maxBody = ctx.surface === "push" ? 240 : 400;

  // F1 · título: ≤ 60, sin "!", sin emoji (R6 ya lo marca), con sujeto.
  if (title.length === 0 || title.length > 60) all.add("F1");
  // F2 · cuerpo: ≤ 2 frases y el largo de la superficie.
  const sentences = sentencesOf(body);
  if (body.length === 0 || body.length > maxBody || sentences.length === 0 || sentences.length > 2) all.add("F2");

  // F3 · frase de dato: sujeto del usuario + número de facts + referencia de tiempo.
  const userTickers = upperSet(ctx.userTickers);
  const first = sentences[0] ?? "";
  const firstNorm = normalize(first);
  const tickerLead = (first.match(/^[A-Z][A-Z0-9]{1,4}(?:[.-][A-Z]{1,2})?\b/)?.[0] ?? "").toUpperCase();
  const subjectOk = SUBJECT.test(firstNorm) || (tickerLead !== "" && userTickers.has(tickerLead));
  const hasNumber = numbersIn(first).some((n) => !isFraming(n.value, n.decimals, n.scale) || n.percent);
  // Un hecho de calendario (resultados, vencimientos) es el dato: sin cifra.
  const hasDateFact = ctx.facts.some((f) => f.kind === "date");
  if (!subjectOk || !(hasNumber || hasDateFact) || !TIME_REF.test(firstNorm)) all.add("F3");

  // F4 · presente o pasado: sin futuros ni condicionales, salvo fechas de
  // calendario que vengan en facts; y sin comparar con "lo normal".
  const fullNorm = normalize(`${title}. ${body}`);
  if ((!hasDateFact && FUTURE.test(fullNorm)) || VAGUE_NORM.test(fullNorm)) all.add("F4");

  // F5 · pregunta cerrada: la elige el servidor; el modelo no escribe preguntas.
  if (msg.questionKey != null && !(msg.questionKey in CLOSED_QUESTIONS)) all.add("F5");
  if (/[?¿]/.test(`${title} ${body}`)) all.add("F5");

  // F6 · una sola idea de acción por mensaje.
  const actionVerbs = [...R9_VERBS.es, ...R9_VERBS.en];
  const actionRe = new RegExp(`(?:^|[.;:!?]\\s*)(?:${actionVerbs.join("|")})\\b`, "gu");
  if ((fullNorm.match(actionRe) ?? []).length > 1) all.add("F6");

  // N1/N2 · cada número del texto sale de facts y trae su fecha.
  const allValues = ctx.facts.map((f) => f.value);
  const datedValues = ctx.facts.filter((f) => f.as_of && f.as_of.trim() !== "").map((f) => f.value);
  for (const n of numbersIn(`${title} ${body}`)) {
    if (isFraming(n.value, n.decimals, n.scale) && !n.percent) continue;
    // Un porcentaje nunca es lenguaje llano: tiene que salir de un dato.
    const framing = !n.percent;
    if (!isBacked(n, allValues, framing)) all.add("N1");
    else if (!isBacked(n, datedValues, framing)) all.add("N2");
  }

  // T1 · todo ticker del texto está en facts y es del usuario.
  const factTickers = upperSet(ctx.facts.flatMap((f) => (f.ticker ? [f.ticker] : [])));
  for (const m of `${title} ${body}`.matchAll(TICKER_RE)) {
    const t = m[0].toUpperCase();
    if (NOT_TICKER.has(t)) continue;
    if (!factTickers.has(t) || !userTickers.has(t)) all.add("T1");
  }

  return result(all);
}

// ── §5.4 Lista cerrada de chips ──────────────────────────────────────────────

type ChipTemplate = {
  kind: "open" | "sheet" | "ask";
  es: string;
  en: string;
  /// El ticker tiene que haberlo escrito el usuario en esta charla.
  requiresUserNamed?: boolean;
};

/// Lista aprobada (§5.4). Cada texto nuevo pasa por compliance antes de entrar.
export const APPROVED_CHIPS: ChipTemplate[] = [
  { kind: "open", es: "Ver tu cartera", en: "See your portfolio" },
  { kind: "open", es: "Ver tu distribución", en: "See your allocation" },
  { kind: "open", es: "Ver tu meta {goal}", en: "See your {goal} goal" },
  { kind: "open", es: "Ver tus alertas", en: "See your alerts" },
  { kind: "open", es: "Ver la composición de {ticker}", en: "See the holdings of {ticker}" },
  { kind: "sheet", es: "Crear una alerta de {ticker}", en: "Create an alert for {ticker}" },
  { kind: "sheet", es: "Agregar {ticker} a tu seguimiento", en: "Add {ticker} to your watchlist" },
  { kind: "sheet", es: "Registrar un aporte a {goal}", en: "Log a contribution to {goal}" },
  { kind: "ask", es: "¿Por qué se movió {ticker}?", en: "Why did {ticker} move?" },
  { kind: "ask", es: "¿Cuánto pesa {ticker} en tu cartera?", en: "How much does {ticker} weigh in your portfolio?" },
  { kind: "ask", es: "¿Cómo viene tu meta {goal}?", en: "How is your {goal} goal doing?" },
  { kind: "ask", es: "¿Qué cambió en tu cartera esta semana?", en: "What changed in your portfolio this week?" },
  {
    kind: "ask",
    es: "¿Cómo quedaría tu cartera si sumo {ticker}?",
    en: "How would my portfolio look if I added {ticker}?",
    requiresUserNamed: true,
  },
  { kind: "sheet", es: "Simular con {ticker}", en: "Simulate with {ticker}", requiresUserNamed: true },
];

const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

const CHIP_MATCHERS = APPROVED_CHIPS.flatMap((tpl) =>
  (["es", "en"] as Lang[]).map((lang) => {
    const src = escapeRe(normalize(tpl[lang]))
      .replace("\\{ticker\\}", "(?<ticker>[a-z0-9][a-z0-9.\\-]{0,9})")
      .replace("\\{goal\\}", "(?<goal>[^.?!¿¡]{1,40}?)");
    return { tpl, lang, re: new RegExp(`^${src}$`, "u") };
  })
);

export type ChipContext = {
  lang?: Lang;
  /// Tickers de posiciones, watchlist, alertas o metas del usuario.
  allowedTickers: Iterable<string>;
  /// Tickers que el usuario escribió en esta charla.
  userNamedTickers?: Iterable<string>;
};

/// Un chip o pregunta sugerida: verbos de R9, texto de la lista aprobada y
/// ticker que el usuario ya tiene o nombró (el candidato elegido por Porty es
/// una recomendación personalizada aunque la redacción sea neutra).
export function checkChip(label: string, ctx: ChipContext): ComplianceResult {
  const all = fired(label, { surface: "chip", lang: ctx.lang });
  const norm = normalize(label);
  const verbs = [...R9_VERBS.es, ...R9_VERBS.en];
  const first = norm.split(" ")[0] ?? "";
  if (!QUESTION_START.test(norm) && !verbs.includes(first)) all.add("R9");

  const allowed = upperSet(ctx.allowedTickers);
  const named = upperSet(ctx.userNamedTickers ?? []);
  const hit = CHIP_MATCHERS.find((m) => (ctx.lang ? m.lang === ctx.lang : true) && m.re.test(norm));
  if (!hit) {
    all.add("R9"); // fuera de la lista cerrada
  } else {
    const ticker = hit.re.exec(norm)?.groups?.ticker?.toUpperCase();
    if (ticker) {
      if (!allowed.has(ticker) && !named.has(ticker)) all.add("T1");
      if (hit.tpl.requiresUserNamed && !named.has(ticker)) all.add("T1");
    }
  }
  return result(all);
}

// ── Detalle que redacta el modelo (F4a) ──────────────────────────────────────

/// Tickers del texto que no están en [allowed] (en mayúsculas). Sirve para el
/// detalle que escribe el modelo: no puede nombrar un activo que no está en
/// los datos que recibió.
export function tickersOutside(text: string, allowed: Iterable<string>): string[] {
  const ok = upperSet(allowed);
  const out = new Set<string>();
  for (const m of text.matchAll(TICKER_RE)) {
    const t = m[0].toUpperCase();
    if (NOT_TICKER.has(t) || ok.has(t)) continue;
    out.add(t);
  }
  return [...out];
}
