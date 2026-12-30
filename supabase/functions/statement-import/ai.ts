// Lectura con IA de lo que el lector de CSV no entiende (PDF, CSV sin
// encabezados claros). Arma el pedido a Chat Completions con salida
// estructurada y lee la respuesta. Lo que tiene efectos (fetch) entra por
// parámetro.

import type { AmountKind, ImportRow } from "./rows.ts";

export const aiConfig = {
  openAiUrl: "https://api.openai.com/v1/chat/completions",
  defaultModel: "gpt-6-luna",
  maxOutputTokens: 8000,
  /// Texto (CSV) que se manda como mucho; lo de más se corta.
  maxTextChars: 60_000,
  /// Lo que escribe el usuario ("VOO, algo de NVDA…").
  maxNoteChars: 2_000,
};

export const systemPrompt = [
  "You extract investment holdings from a brokerage statement or export so a portfolio app can import them.",
  "Return ONLY the open holdings the account has now: stocks, ETFs, funds and crypto.",
  "Do not include cash balances, money market sweep, totals, interest, dividends or closed positions.",
  "If the document is a list of transactions instead of a holdings list, compute the current holdings: " +
  "net quantity per instrument, and as purchase_price the average price paid for the buys.",
  "ticker: the symbol as used by Yahoo Finance (AAPL, BRK-B; non-US listings with their Yahoo suffix, " +
  "for example GGAL.BA for Buenos Aires, SAN.MC for Madrid, BP.L for London; crypto as BTC-USD).",
  "Argentine holdings: a foreign company or ETF held through an Argentine broker, or labelled CEDEAR, is a CEDEAR " +
  "(a fraction of the US share), NOT the US share: add .BA to its symbol (AAPL → AAPL.BA, SPY → SPY.BA).",
  "quantity: units held (a positive number).",
  "purchase_price: average cost per unit in the instrument's currency. If only the total cost is shown, divide " +
  "it by the quantity. null if the document does not show it. Never use the current market price as cost.",
  "purchase_date: the purchase or open date as YYYY-MM-DD if shown (the earliest one for a holding bought " +
  "several times), otherwise null.",
  "currency: ISO code of the cost (USD, EUR, ARS...) if shown, otherwise null.",
  "Never invent values: when in doubt use null.",
  "amount, amount_kind, date_from, date_to, date_text and unclear_number: null, and quantity_unsure and " +
  "is_purchase: false, unless the instructions below say otherwise.",
].join("\n");

/// Lo que escribe el usuario en vez de un archivo ("VOO, algo de NVDA y
/// 2000 dólares en QQQ").
export const noteInstructions = [
  "The input is NOT a document: it is the user describing what they own or bought, in their own words (often Spanish).",
  "If something is missing or doubtful, leave it null as told below: the app will ask the user. A wrong guess is " +
  "much worse than a null.",
  "Return one holding per purchase: if they bought the same instrument on different dates, return one per date, each " +
  "with its own quantity or amount. Map names to Yahoo tickers " +
  "(Apple → AAPL, el S&P 500 → VOO only if they name a fund that tracks it, bitcoin → BTC-USD, " +
  "Mercado Libre → MELI, Galicia en Argentina → GGAL.BA, \"CEDEAR de Apple\" → AAPL.BA). If you cannot tell which instrument, skip it.",
  "quantity: the units they say (\"10 acciones\", \"3 AAPL\", \"0,5 bitcoin\"). If they do not say units, 0.",
  "amount: if they say money (\"2000 dólares\", \"500usd\", \"u$s 500\"), that amount as a number; otherwise null. " +
  "Never convert it to units yourself.",
  "amount_kind: \"invested\" if the money is what they paid or put in (\"compré 500usd de VOO\", \"puse 2000 en QQQ\", or " +
  "any amount said together with a purchase date); \"current_value\" if it is what the holding is worth now (\"mis QQQ valen 2000\"); " +
  "null if there is no amount or you cannot tell (\"2000 dólares en QQQ\", \"tengo 2000 dólares en QQQ\").",
  "unclear_number: a number next to an instrument with no hint of whether it is units or money (\"500 de VOO\" → 500, " +
  "with quantity 0 and amount null); otherwise null. \"3 AAPL\", \"10 VOO\" are units, not unclear.",
  "quantity_unsure: true only if they hedge about how much (\"unas 10\", \"creo que 5\", \"más o menos 2000 dólares\").",
  "purchase_price: the price per unit, only if they say it (\"a 450\"). Never look it up or estimate it.",
  "date_text: the words they used for the date of that purchase, copied exactly without the preposition " +
  "(\"24/2/24\", \"un día de 2025\", \"marzo de 2024\", \"ayer\"); null if they gave none. A date said once for " +
  "several purchases applies to all of them.",
  "purchase_date: YYYY-MM-DD only if they say the exact day, or something that gives one exact day counting from today " +
  "(\"ayer\", \"el 10 de marzo\" → the most recent one). If they only say a year, a month or a vague time (\"un día de " +
  "2025\", \"en marzo\", \"hace como un año\"), null.",
  "date_from and date_to: when they say something about the date but not the exact day, the first and last day it could " +
  "be, as YYYY-MM-DD (\"un día de 2025\" → 2025-01-01 and 2025-12-31). Otherwise null.",
  "is_purchase: true if they tell a purchase (\"compré\", \"agregué\", or a date for it); false if they state the total " +
  "they hold (\"tengo 10 VOO\").",
  "Ignore what they want to buy, sold or are thinking about.",
  "The text may come from voice dictation: tickers can be spelled out or written as they sound " +
  "(\"ve o o\" or \"bueno\" next to a fund → VOO, \"cu cu cu\" → QQQ, \"envidia\" → NVDA, \"tesla\" → TSLA), " +
  "numbers and dates can be words (\"diez acciones\", \"dos mil dólares\", \"medio bitcoin\", \"veinticuatro de febrero\") " +
  "and there may be filler words or repetitions. Only map a sound to a ticker when the context makes it clear it is an investment.",
].join("\n");

/// Una captura de pantalla de la app del bróker.
export const imageInstructions = [
  "The input is a screenshot of a brokerage or investing app.",
  "Read the holdings visible on screen. If only the current value of a holding is shown and not the units, " +
  "use quantity 0, put that current value in amount and \"current_value\" in amount_kind.",
  "purchase_price only from a value labelled as average, cost or purchase price. If the total cost or invested amount " +
  "of a holding is shown, purchase_price is that total divided by its units. The current or last price is never the cost.",
].join("\n");

export const responseSchema = {
  type: "json_schema",
  json_schema: {
    name: "holdings",
    strict: true,
    schema: {
      type: "object",
      additionalProperties: false,
      required: ["holdings"],
      properties: {
        holdings: {
          type: "array",
          items: {
            type: "object",
            additionalProperties: false,
            required: [
              "ticker",
              "name",
              "quantity",
              "purchase_price",
              "date_text",
              "purchase_date",
              "date_from",
              "date_to",
              "currency",
              "amount",
              "amount_kind",
              "unclear_number",
              "quantity_unsure",
              "is_purchase",
            ],
            properties: {
              ticker: { type: "string" },
              name: { type: ["string", "null"] },
              quantity: { type: "number" },
              purchase_price: { type: ["number", "null"] },
              date_text: { type: ["string", "null"] },
              purchase_date: { type: ["string", "null"] },
              date_from: { type: ["string", "null"] },
              date_to: { type: ["string", "null"] },
              currency: { type: ["string", "null"] },
              amount: { type: ["number", "null"] },
              amount_kind: { type: ["string", "null"], enum: ["invested", "current_value", null] },
              unclear_number: { type: ["number", "null"] },
              quantity_unsure: { type: "boolean" },
              is_purchase: { type: "boolean" },
            },
          },
        },
      },
    },
  },
};

export type FileInput =
  | { kind: "pdf"; filename: string; base64: string }
  | { kind: "text"; filename: string; text: string }
  | { kind: "image"; filename: string; mime: string; base64: string }
  | { kind: "note"; text: string };

/// Lo que se puede dejar sin cantidad (la completa el usuario o la app con
/// `amount`): lo que escribe y las capturas.
export const allowsMissingQuantity = (file: FileInput) => file.kind === "note" || file.kind === "image";

/// Sin saber qué día es, "ayer" o "en marzo" no se pueden leer.
const context = (today: string, locale: string) =>
  `Today is ${today}. Numeric dates are ${
    locale.startsWith("en") ? "month/day/year" : "day/month/year"
  } unless the input shows otherwise. A date after today is a mistake: use null.`;

export function buildRequest(
  model: string,
  file: FileInput,
  { today, locale = "es" }: { today: string; locale?: string },
): Record<string, unknown> {
  const content = file.kind === "pdf"
    ? [
      { type: "text", text: `File: ${file.filename}` },
      { type: "file", file: { filename: file.filename, file_data: `data:application/pdf;base64,${file.base64}` } },
    ]
    : file.kind === "image"
    ? [
      { type: "text", text: `Screenshot: ${file.filename}` },
      { type: "image_url", image_url: { url: `data:${file.mime};base64,${file.base64}`, detail: "high" } },
    ]
    : file.kind === "note"
    ? [{ type: "text", text: file.text.slice(0, aiConfig.maxNoteChars) }]
    : [{
      type: "text",
      text: `File: ${file.filename}\n\n${file.text.slice(0, aiConfig.maxTextChars)}`,
    }];
  const extra = file.kind === "note" ? [noteInstructions] : file.kind === "image" ? [imageInstructions] : [];
  const system = [systemPrompt, ...extra, context(today, locale)].join("\n\n");
  return {
    model,
    messages: [
      { role: "system", content: system },
      { role: "user", content },
    ],
    response_format: responseSchema,
    max_completion_tokens: aiConfig.maxOutputTokens,
    n: 1,
    store: false,
  };
}

export type Usage = { prompt: number; cached: number; completion: number };

export type AiResult =
  | { ok: true; rows: ImportRow[]; usage: Usage; truncated: boolean }
  | { ok: false; reason: "unavailable" | "unreadable"; usage: Usage | null };

const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : null);
const kind = (v: unknown): AmountKind | null => (v === "invested" || v === "current_value" ? v : null);
const str = (v: unknown) => (typeof v === "string" && v.trim() ? v.trim() : null);

// deno-lint-ignore no-explicit-any
export function readCompletion(body: any, { allowMissingQuantity = false } = {}): AiResult {
  const usage: Usage = {
    prompt: Number(body?.usage?.prompt_tokens ?? 0),
    cached: Number(body?.usage?.prompt_tokens_details?.cached_tokens ?? 0),
    completion: Number(body?.usage?.completion_tokens ?? 0),
  };
  const choice = body?.choices?.[0];
  const text = choice?.message?.content;
  if (typeof text !== "string") return { ok: false, reason: "unreadable", usage };
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return { ok: false, reason: "unreadable", usage };
  }
  const list = (parsed as { holdings?: unknown })?.holdings;
  if (!Array.isArray(list)) return { ok: false, reason: "unreadable", usage };
  const rows: ImportRow[] = [];
  for (const item of list as Record<string, unknown>[]) {
    const ticker = str(item?.ticker);
    const quantity = num(item?.quantity) ?? (allowMissingQuantity ? 0 : null);
    if (!ticker || quantity === null) continue;
    rows.push({
      ticker,
      name: str(item.name),
      quantity,
      purchase_price: num(item.purchase_price),
      purchase_date: str(item.purchase_date),
      currency: str(item.currency),
      ...(allowMissingQuantity
        ? {
          amount: num(item.amount),
          amount_kind: kind(item.amount_kind),
          date_text: str(item.date_text),
          date_from: str(item.date_from),
          date_to: str(item.date_to),
          unclear_number: num(item.unclear_number),
          quantity_unsure: item.quantity_unsure === true,
          is_purchase: item.is_purchase === true,
        }
        : {}),
    });
  }
  return { ok: true, rows, usage, truncated: choice?.finish_reason === "length" };
}

export async function extractWithAi(
  fetchFn: typeof fetch,
  apiKey: string,
  model: string,
  file: FileInput,
  context: { today: string; locale?: string },
): Promise<AiResult> {
  let res: Response;
  try {
    res = await fetchFn(aiConfig.openAiUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` },
      body: JSON.stringify(buildRequest(model, file, context)),
    });
  } catch {
    return { ok: false, reason: "unavailable", usage: null };
  }
  if (!res.ok) {
    await res.body?.cancel();
    return { ok: false, reason: "unavailable", usage: null };
  }
  try {
    return readCompletion(await res.json(), { allowMissingQuantity: allowsMissingQuantity(file) });
  } catch {
    return { ok: false, reason: "unreadable", usage: null };
  }
}
