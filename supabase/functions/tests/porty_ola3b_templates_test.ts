// Plantillas de la tanda 3b (B2 rendimiento por precio, B6 aportes a metas):
// las claves de la revisión legal (§3.5, §3.6) y las nuevas de la spec (§4.5)
// existen en `assets/translations/{es-ES,en-US}.json` (solo lectura), con los
// mismos `{placeholders}` en los dos idiomas, y ninguna llama "real" al
// rendimiento (O1/T5). El texto del push de `goal_pace` es el literal que
// compara el servidor. El render es de la app.
//
//   cd supabase/functions && SERVICE_ROLE_KEY=dummy ANON_KEY=dummy deno test --allow-read tests/porty_ola3b_templates_test.ts

import { assert, assertEquals } from "jsr:@std/assert@1";
import { GOAL_PACE_TEXT, type Lang, realReturnNamed } from "../_shared/porty_agent/compliance.ts";

const FILES: Record<Lang, string> = { es: "../../../assets/translations/es-ES.json", en: "../../../assets/translations/en-US.json" };

/// Las claves que el servidor o la revisión legal nombran (spec §4.5).
const KEYS = [
  "rr_title",
  "rr_disclaimer",
  "rr_coverage",
  "rr_no_annual",
  "rr_compare",
  "rr_compare_note",
  "rr_paywall",
  "rr_method",
  "rr_sp500_basis",
  "rr_low_coverage",
  "rr_other_currency",
  "rr_series_short",
  "next_step_open_performance",
  "next_step_open_undated",
  "next_step_sheet_goal_contribution",
  "goal_contrib_ask",
  "goal_contrib_no",
  "goal_contrib_register",
  "goal_contrib_sheet_title",
  "goal_contrib_source_porty",
  "goal_contrib_source_sync",
  "goal_pace_inbox",
  "goal_pace_goal_fallback",
  "push_goal_pace",
];

async function load(lang: Lang): Promise<Record<string, string>> {
  return JSON.parse(await Deno.readTextFile(new URL(FILES[lang], import.meta.url)));
}

const placeholders = (s: string) => [...s.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort();

Deno.test("plantillas 3b: cada clave existe en es y en, no vacía", async () => {
  const [es, en] = [await load("es"), await load("en")];
  for (const k of KEYS) {
    assert(typeof es[k] === "string" && es[k].trim() !== "", `falta ${k} en es-ES`);
    assert(typeof en[k] === "string" && en[k].trim() !== "", `falta ${k} en en-US`);
  }
});

Deno.test("plantillas 3b: los {placeholders} son los mismos en es y en", async () => {
  const [es, en] = [await load("es"), await load("en")];
  for (const k of KEYS) assertEquals(placeholders(es[k]), placeholders(en[k]), k);
});

for (const lang of ["es", "en"] as Lang[]) {
  Deno.test(`plantillas 3b (${lang}): ninguna llama "real" al rendimiento (O1/T5)`, async () => {
    const t = await load(lang);
    const named = KEYS.filter((k) => realReturnNamed(t[k], lang));
    assertEquals(named, []);
  });

  Deno.test(`plantillas 3b (${lang}): sin "atrasad" ni "le ganaste" en las claves nuevas`, async () => {
    const t = await load(lang);
    const bad = KEYS.filter((k) => /atrasad|le ganaste|superaste|outperform|you beat/i.test(t[k]));
    assertEquals(bad, []);
  });

  Deno.test(`plantillas 3b (${lang}): push_goal_pace es el literal que compara el servidor`, async () => {
    const t = await load(lang);
    assertEquals(t["push_goal_pace"], GOAL_PACE_TEXT[lang]);
  });

  Deno.test(`plantillas 3b (${lang}): el push de goal_pace no lleva montos ni nombre de meta`, async () => {
    const t = await load(lang);
    assertEquals(placeholders(t["push_goal_pace"]), []);
    assert(!/\d/.test(t["push_goal_pace"]));
  });
}
