// Plantillas de la tanda 3a (B1, B3, B4, B5): lee los textos de la app
// (`assets/translations/{es-ES,en-US}.json`, solo lectura), reemplaza los
// `{placeholders}` con valores de ejemplo y corre el filtro de compliance
// (R1-R16) sobre cada clave de la revisión legal §5 usada en esta tanda. Solo
// mira lo que hace el servidor con esos textos; el render es de la app.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-read tests/porty_ola3a_templates_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import { checkText, type Lang, type Surface } from "../_shared/porty_agent/compliance.ts";

const FILES: Record<Lang, string> = { es: "../../../assets/translations/es-ES.json", en: "../../../assets/translations/en-US.json" };

/// Claves de §5 de la revisión usadas en esta tanda (prefijo o nombre exacto).
const KEY_PREFIXES = [
  "xray_note",
  "costs_note",
  "costs_ask_cheaper_redirect",
  "why_moved_",
  "push_big_move",
  "sim_",
  "import_ai_notice",
  "div_",
  "assistant_advice_disclaimer",
];

/// Superficie con la que se revisa cada clave (por defecto, la bandeja, la más
/// estricta que corresponde a un texto fijo).
///  - `why_moved_free` vive en la apertura (nunca en bandeja ni push: R7 lo
///    frenaría por nombrar el plan, a propósito).
///  - Las redirecciones niegan un consejo ("No puedo decirte si te conviene"):
///    el filtro de chat las deja pasar por la negación.
const SURFACE: Record<string, Surface> = {
  why_moved_free: "chip",
  sim_ask_advice_redirect: "chat",
  costs_ask_cheaper_redirect: "chat",
};

/// Rótulos de control del simulador ("Sumar"/"Vender"): no son un mensaje.
const NOT_A_MESSAGE = new Set(["sim_sheet_side_add", "sim_sheet_side_sell"]);

const SAMPLE: Record<string, string> = {
  ticker: "NVDA",
  etf: "SMH",
  pct: "6,1 %",
  pct2: "2,3 %",
  dir: "bajó",
  dir2: "subió",
  when: "hoy",
  date: "7 dic",
  date1: "7 dic",
  date2: "9 dic",
  outlet: "Reuters",
  time: "14:32",
  headline: "Nvidia presenta un nuevo chip",
};

const fill = (s: string, lang: Lang) =>
  s.replace(/\{(\w+)\}/g, (_m, k: string) => {
    if (lang === "en") {
      if (k === "pct" || k === "pct2") return "6.1%";
      if (k === "dir") return "fell";
      if (k === "dir2") return "rose";
      if (k === "when") return "today";
      if (k === "headline") return "Nvidia unveils a new chip";
    }
    return SAMPLE[k] ?? "3";
  });

async function load(lang: Lang): Promise<Record<string, string>> {
  return JSON.parse(await Deno.readTextFile(new URL(FILES[lang], import.meta.url)));
}

for (const lang of ["es", "en"] as Lang[]) {
  Deno.test(`plantillas 3a (${lang}): cada clave pasa R1-R16 en bandeja`, async () => {
    const t = await load(lang);
    const keys = Object.keys(t).filter((k) => KEY_PREFIXES.some((p) => k.startsWith(p)) && !NOT_A_MESSAGE.has(k));
    assert(keys.length > 10, `pocas claves: ${keys.length}`);
    const failed: string[] = [];
    for (const k of keys) {
      const r = checkText(fill(t[k], lang), { surface: SURFACE[k] ?? "inbox", lang });
      if (!r.ok) failed.push(`${k}: ${r.rules.join(",")}`);
    }
    assertEquals(failed, []);
  });
}

Deno.test("plantillas 3a: B1 tiene sus claves en los dos idiomas y la plantilla del servidor coincide con push_big_move", async () => {
  const [es, en] = [await load("es"), await load("en")];
  for (const k of [
    "why_moved_intro",
    "why_moved_source",
    "why_moved_none",
    "why_moved_footer",
    "why_moved_free",
    "push_big_move",
  ]) {
    assert(es[k] && en[k], `falta ${k}`);
  }
  // El cuerpo que arma el servidor es la plantilla de la app con sus huecos.
  assertEquals(es.push_big_move, "{ticker} {dir} {pct} {when}.");
  assertEquals(en.push_big_move, "{ticker} {dir} {pct} {when}.");
  // El Free ve el texto sobrio de O8 (sin urgencia ni "descubrí").
  assert(!/no te quedes|descubr|ahora|ya mismo|hoy mismo/i.test(es.why_moved_free), es.why_moved_free);
  assert(!/don't miss|discover|right now|act now/i.test(en.why_moved_free), en.why_moved_free);
});
