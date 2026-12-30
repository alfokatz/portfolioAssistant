// Filas de una importación: lo que devuelve `statement-import` a la app,
// salga del lector de CSV o de la IA. Puro.

import { major } from "../_shared/usd.ts";

export type ImportRow = {
  /// Ticker en el formato de Porty (el de Yahoo: `AAPL`, `BRK-B`, `GGAL.BA`).
  ticker: string;
  /// Nombre del instrumento si el archivo lo trae (solo para mostrar).
  name: string | null;
  quantity: number;
  /// Precio de compra promedio por unidad. `null` = el archivo no lo dice
  /// (la app lo pide antes de importar).
  purchase_price: number | null;
  /// "YYYY-MM-DD". `null` = el archivo no lo dice.
  purchase_date: string | null;
  /// Moneda que informa el archivo ("USD", "EUR"…), si la informa.
  currency: string | null;
  /// Lo que dijo en dinero ("500 dólares de VOO"), cuando no dijo unidades: la
  /// app calcula la cantidad. Solo en notas y capturas.
  amount?: number | null;
  /// Qué es `amount`: lo que puso al comprar (se divide por el precio de ese
  /// día) o lo que vale hoy. `null` = no se sabe, la app lo pregunta.
  amount_kind?: AmountKind | null;
  /// Si dijo la fecha a medias ("un día de 2025"): entre qué días fue. La app
  /// pregunta el día.
  date_from?: string | null;
  date_to?: string | null;
  /// La otra lectura posible de `purchase_date` (día/mes o mes/día).
  alt_date?: string | null;
  /// Un número sin decir si son acciones o plata ("500 de VOO").
  unclear_number?: number | null;
  /// Lo dijo más o menos ("unas 10").
  quantity_unsure?: boolean;
  /// Contó una compra puntual, no el total que tiene.
  is_purchase?: boolean;
  /// La fecha como la escribió. No sale del servidor.
  date_text?: string | null;
};

export type AmountKind = "invested" | "current_value";

/// Avisos para la vista previa (la app los traduce por `type`).
export type ImportWarning =
  | { type: "skipped_rows"; count: number }
  | { type: "ambiguous_dates" }
  | { type: "truncated"; limit: number }
  | { type: "cash_skipped"; count: number }
  | { type: "non_usd_currency"; currencies: string[] }
  /// Un historial con más ventas que compras de estos tickers: le falta el
  /// principio.
  | { type: "oversold"; tickers: string[] };

/// Más filas que esto no entran en una vista previa razonable.
export const maxRows = 200;

/// Lo que no es una inversión: efectivo y totales.
const notAHolding = /^(CASH|USD|EUR|ARS|UYU|BRL|MXN|GBP|TOTAL|TOTALES|SUBTOTAL|EFECTIVO|SALDO)$/;

/// Normaliza un ticker: mayúsculas, sin prefijo de bolsa (`NASDAQ:AAPL`),
/// sin el `.US` de algunos brókers y con guion para las clases de acciones
/// (`BRK.B` → `BRK-B`, como Yahoo). Los sufijos de bolsa de Yahoo (`.L`,
/// `.BA`, `.TO`…) se respetan. `null` si no parece un ticker.
export function normalizeTicker(raw: string): string | null {
  let t = raw.trim().toUpperCase().replace(/\s+/g, "");
  if (t.includes(":")) t = t.slice(t.lastIndexOf(":") + 1);
  t = t.replace(/\.US$/, "");
  // Clase de acción de una letra: BRK.B, BF.B → con guion. Un sufijo de
  // bolsa de Yahoo es de 1 o 2 letras también, pero solo en estas listas.
  const m = t.match(/^([A-Z]{1,5})\.([A-Z])$/);
  if (m && !yahooOneLetterSuffixes.has(m[2])) t = `${m[1]}-${m[2]}`;
  if (!/^[A-Z0-9^][A-Z0-9.\-=^]{0,14}$/.test(t)) return null;
  if (notAHolding.test(t)) return null;
  return t;
}

/// Sufijos de bolsa de Yahoo de una sola letra: Londres, Tokio, TSX
/// Venture y Frankfurt (`BP.L` no es la clase L de BP).
const yahooOneLetterSuffixes = new Set(["L", "T", "V", "F"]);

export function isoDate(year: number, month: number, day: number): string | null {
  if (!(year >= 1970 && year <= 2100 && month >= 1 && month <= 12 && day >= 1 && day <= 31)) return null;
  const d = new Date(Date.UTC(year, month - 1, day));
  if (d.getUTCMonth() !== month - 1) return null;
  return d.toISOString().slice(0, 10);
}

/// Deja las filas listas para la app: tickers normalizados, cantidades y
/// precios positivos, sin fechas futuras, como mucho [maxRows].
///
/// [allowMissingQuantity] (lo que escribe el usuario): una fila sin cantidad
/// queda con 0 para que la complete en la vista previa (o la app la calcule
/// con `amount`).
export function finalizeRows(
  rows: ImportRow[],
  today: string,
  { allowMissingQuantity = false, locale = "es" }: { allowMissingQuantity?: boolean; locale?: string } = {},
): { rows: ImportRow[]; warnings: ImportWarning[] } {
  const out: ImportRow[] = [];
  let skipped = 0;
  for (const r of rows) {
    const ticker = normalizeTicker(r.ticker ?? "");
    const hasQuantity = Number.isFinite(r.quantity) && r.quantity > 0;
    if (!ticker || (!hasQuantity && !allowMissingQuantity)) {
      skipped++;
      continue;
    }
    // Los peniques (`GBp`, `GBX`) se llevan a la moneda entera.
    const money = major(r.currency ?? "");
    const amount = r.amount !== null && r.amount !== undefined && Number.isFinite(r.amount) && r.amount > 0
      ? round(r.amount / money.divisor, 2)
      : null;
    let price = r.purchase_price !== null && Number.isFinite(r.purchase_price) && r.purchase_price > 0
      ? round(r.purchase_price / money.divisor, 6)
      : null;
    // "3 de AAPL por 600 dólares": lo que pagó por cada una.
    if (price === null && hasQuantity && amount !== null && r.amount_kind === "invested") {
      price = round(amount / r.quantity, 6);
    }
    const when = resolveDate(r, today, locale);
    const currency = /^[A-Z]{3}$/.test(money.currency) ? money.currency : null;
    const name = r.name?.trim() ? r.name.trim().slice(0, 80) : null;
    out.push({
      ticker,
      name,
      quantity: hasQuantity ? round(r.quantity, 8) : 0,
      purchase_price: price,
      purchase_date: when.date,
      currency,
      ...(when.from && when.to ? { date_from: when.from, date_to: when.to } : {}),
      ...(when.alt ? { alt_date: when.alt } : {}),
      ...(allowMissingQuantity
        ? {
          amount: hasQuantity ? null : amount,
          ...(!hasQuantity && amount !== null ? { amount_kind: r.amount_kind ?? null } : {}),
          ...(!hasQuantity && amount === null && positive(r.unclear_number)
            ? { unclear_number: r.unclear_number }
            : {}),
          ...(r.quantity_unsure && (hasQuantity || amount !== null) ? { quantity_unsure: true } : {}),
          ...(r.is_purchase ? { is_purchase: true } : {}),
        }
        : {}),
    });
  }
  const warnings: ImportWarning[] = [];
  if (skipped > 0) warnings.push({ type: "skipped_rows", count: skipped });
  if (out.length > maxRows) warnings.push({ type: "truncated", limit: maxRows });
  const currencies = [...new Set(out.map((r) => r.currency).filter((c): c is string => !!c && c !== "USD"))].sort();
  if (currencies.length > 0) warnings.push({ type: "non_usd_currency", currencies });
  return { rows: out.slice(0, maxRows), warnings };
}

const positive = (v: number | null | undefined) => typeof v === "number" && Number.isFinite(v) && v > 0;

const validDay = (v: string | null | undefined) => {
  const m = v?.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  return m ? isoDate(+m[1], +m[2], +m[3]) : null;
};

const months: Record<string, number> = {
  enero: 1,
  ene: 1,
  january: 1,
  jan: 1,
  febrero: 2,
  feb: 2,
  february: 2,
  marzo: 3,
  mar: 3,
  march: 3,
  abril: 4,
  abr: 4,
  april: 4,
  apr: 4,
  mayo: 5,
  may: 5,
  junio: 6,
  jun: 6,
  june: 6,
  julio: 7,
  jul: 7,
  july: 7,
  agosto: 8,
  ago: 8,
  august: 8,
  aug: 8,
  septiembre: 9,
  setiembre: 9,
  sep: 9,
  set: 9,
  september: 9,
  octubre: 10,
  oct: 10,
  october: 10,
  noviembre: 11,
  nov: 11,
  november: 11,
  diciembre: 12,
  dic: 12,
  december: 12,
  dec: 12,
};

/// El mes de un nombre ("marzo", "Mar", "sept"), o `null`.
export function monthOf(word: string): number | null {
  return months[word.toLowerCase().replace(/^sept$/, "sep")] ?? null;
}

/// Un año, o un mes y un año, sin el día ("un día de 2025", "en marzo de
/// 2024"): el período entero. `null` si dice algo más (que lo lea la IA).
export function vaguePeriod(text: string): { from: string; to: string } | null {
  const words = text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
    .replace(/[.,;]/g, " ").split(/\s+/).filter(Boolean);
  let year = 0;
  let month = 0;
  for (const w of words) {
    if (/^(19|20)\d{2}$/.test(w) && !year) year = +w;
    else if (monthOf(w) && !month) month = monthOf(w)!;
    else if (!/^(en|de|del|un|una|algun|dia|el|la|ano|mes|durante|some|a|one|day|in|of|during|the|year|month)$/.test(w)) return null;
  }
  if (!year) return null;
  const last = month ? new Date(Date.UTC(year, month, 0)).getUTCDate() : 31;
  return { from: isoDate(year, month || 1, 1)!, to: isoDate(year, month || 12, last)! };
}

/// La fecha de una fila. Lo escrito en números lo lee este código y no la IA:
/// "24/2/24" es siempre el 24 de febrero de 2024. Lo que no dice el día queda
/// como período para preguntarlo.
function resolveDate(
  r: ImportRow,
  today: string,
  locale: string,
): { date: string | null; alt?: string | null; from?: string; to?: string } {
  const text = r.date_text?.trim() ?? "";
  const numeric = text.match(/^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})$/);
  if (numeric) {
    const [a, b] = [+numeric[1], +numeric[2]];
    const year = numeric[3].length === 2 ? 2000 + +numeric[3] : +numeric[3];
    const past = (d: string | null) => (d && d <= today ? d : null);
    const dmy = past(isoDate(year, b, a));
    const mdy = past(isoDate(year, a, b));
    const monthFirst = locale.startsWith("en");
    const date = monthFirst ? mdy ?? dmy : dmy ?? mdy;
    // En inglés hay quien escribe el día primero: si las dos sirven, se
    // pregunta. En español siempre va el día primero.
    const alt = monthFirst && dmy && mdy && dmy !== mdy ? dmy : null;
    if (date) return { date, alt };
  }
  const period = vaguePeriod(text);
  let date = period ? null : validDay(r.purchase_date);
  const alt = validDay(r.alt_date);
  // Una compra no puede ser futura: si la otra lectura sirve, es esa.
  if (date && date > today) date = alt && alt <= today ? alt : null;
  if (date) {
    return { date, alt: alt && alt <= today && alt !== date ? alt : null };
  }
  const from = period?.from ?? validDay(r.date_from);
  let to = period?.to ?? validDay(r.date_to);
  if (to && to > today) to = today;
  if (!from || !to || from > to) return { date: null };
  return from === to ? { date: from } : { date: null, from, to };
}

function round(v: number, decimals: number): number {
  const f = 10 ** decimals;
  return Math.round(v * f) / f;
}
