// Números citados en un texto y si salen de los datos que recibió el modelo.
// Port a TypeScript de `AnalysisProseCheck.numbersIn` / `isBacked`
// (lib/features/assistant/utils/analysis_prose_check.dart): mismo criterio,
// bilingüe (1.234,5 y 1,234.5). Si cambia uno, cambia el otro.

export type ParsedNumber = {
  value: number;
  decimals: number;
  /// "T", "B", "M", "K" o "" (escala en palabras o sufijo).
  scale: string;
  percent: boolean;
  /// Lectura alternativa de "1,234" / "1.234" (ambiguos: mil doscientos o 1,2).
  alt: number | null;
  altDecimals: number;
};

// Miles con punto o coma, decimales con coma o punto. Escalas en palabras:
// español (escala larga: "billón" = 10^12; "330 mil millones"; "12 millones")
// e inglés ("billion" = 10^9).
const NUMBER_RE = new RegExp(
  "(?<![\\w.,])(" +
    "\\d{1,3}(?:,\\d{3})+\\.\\d+|" +
    "\\d{1,3}(?:\\.\\d{3})+,\\d+|" +
    "\\d{1,3}(?:,\\d{3}){2,}(?![.,]?\\d)|" +
    "\\d{1,3}(?:\\.\\d{3}){2,}(?![.,]?\\d)|" +
    "\\d+(?:[.,]\\d+)?" +
    ")\\s?" +
    "(%|x|×|billones|bill[oó]n|mil\\s+millones|millones|mill[oó]n|" +
    "trillions?|billions?|millions?|thousands?|bn|" +
    "[TBMK](?![a-záéíóú]))?",
  "gi",
);

const decimalsOf = (normalized: string) => {
  const dot = normalized.indexOf(".");
  return dot < 0 ? 0 : normalized.length - dot - 1;
};

const SUFFIX: Record<string, string> = {
  "billones": "T",
  "billón": "T",
  "billon": "T",
  "trillion": "T",
  "trillions": "T",
  "mil millones": "B",
  "billion": "B",
  "billions": "B",
  "bn": "B",
  "millones": "M",
  "millón": "M",
  "millon": "M",
  "million": "M",
  "millions": "M",
  "thousand": "K",
  "thousands": "K",
};

export function numbersIn(text: string): ParsedNumber[] {
  const out: ParsedNumber[] = [];
  for (const m of text.matchAll(NUMBER_RE)) {
    const raw = m[1];
    const word = (m[2] ?? "").toLowerCase().replace(/\s+/g, " ");
    const suffix = SUFFIX[word] ?? word.toUpperCase();
    let normalized: string;
    let altNormalized: string | null = null;
    if (raw.includes(".") && raw.includes(",")) {
      // El último separador es el decimal.
      const decimalSep = raw.lastIndexOf(".") > raw.lastIndexOf(",") ? "." : ",";
      normalized = raw.replaceAll(decimalSep === "." ? "," : ".", "").replaceAll(decimalSep, ".");
    } else if (/^\d{1,3}([.,])\d{3}(\1\d{3})+$/.test(raw)) {
      normalized = raw.replace(/[.,]/g, "");
    } else if (/^[1-9]\d{0,2}[.,]\d{3}$/.test(raw)) {
      const thousands = raw.replace(/[.,]/g, "");
      const decimal = raw.replaceAll(",", ".");
      const dotIsThousands = raw.includes(".");
      normalized = dotIsThousands ? thousands : decimal;
      altNormalized = dotIsThousands ? decimal : thousands;
    } else {
      normalized = raw.replaceAll(",", ".");
    }
    const value = Number(normalized);
    if (!Number.isFinite(value)) continue;
    const alt = altNormalized === null ? null : Number(altNormalized);
    out.push({
      value,
      decimals: decimalsOf(normalized),
      scale: ["T", "B", "M", "K"].includes(suffix) ? suffix : "",
      percent: suffix === "%",
      alt: alt !== null && Number.isFinite(alt) ? alt : null,
      altDecimals: altNormalized === null ? 0 : decimalsOf(altNormalized),
    });
  }
  return out;
}

/// Números de lenguaje llano que no son datos: "2 de cada 3", "52 semanas", años.
export function isFraming(v: number, decimals: number, scale: string): boolean {
  if (decimals > 0 || scale !== "") return false;
  if (v >= 0 && v <= 10) return true;
  if ([12, 52, 100, 1000].includes(v)) return true;
  return v >= 2020 && v <= 2035;
}

function backed(
  value: number,
  decimals: number,
  scale: string,
  backing: Iterable<number>,
  allowFraming: boolean,
): boolean {
  if (allowFraming && isFraming(value, decimals, scale)) return true;
  // Tolerancia de UN paso de la precisión escrita (redondear o truncar), más
  // un piso relativo por si el modelo redondeó distinto.
  const halfStep = Math.pow(10, -decimals);
  const candidates: number[] = [
    value,
    ...(scale === "T" ? [value * 1e6] : []),
    ...(scale === "B" ? [value * 1e3] : []),
    ...(scale === "M" ? [value] : []),
    ...(scale === "K" ? [value / 1e3] : []),
    // Ratios que el modelo pasa a porcentaje o al revés.
    ...(scale === "" ? [value / 100, value * 100] : []),
  ];
  for (const b of backing) {
    for (const c of candidates) {
      const scaledStep = c === value ? halfStep : halfStep * Math.abs(c / value);
      const tolerance = Math.max(scaledStep, Math.abs(c) * 0.006);
      if (Math.abs(b - c) <= tolerance + 1e-9) return true;
      // Valor absoluto de una variación ("bajó 1,96%" con dato -1.96).
      if (Math.abs(Math.abs(b) - c) <= tolerance + 1e-9) return true;
    }
  }
  return false;
}

/// `true` si [n] (tal como se escribió) sale de alguno de [backing].
///
/// Con `allowFraming` (por defecto, como en la app) los números de lenguaje
/// llano ("2 de cada 3", años) pasan sin dato. Un aviso lo apaga para los
/// porcentajes: "bajó 9 %" nunca es lenguaje llano.
export function isBacked(n: ParsedNumber, backing: Iterable<number>, allowFraming = true): boolean {
  const list = [...backing];
  return backed(n.value, n.decimals, n.scale, list, allowFraming) ||
    (n.alt !== null && backed(n.alt, n.altDecimals, n.scale, list, allowFraming));
}

/// Números del texto que no salen de [backing] (los de lenguaje llano no cuentan).
export function unbackedNumbers(text: string, backing: Iterable<number>): ParsedNumber[] {
  const list = [...backing];
  return numbersIn(text).filter((n) => !isBacked(n, list));
}
