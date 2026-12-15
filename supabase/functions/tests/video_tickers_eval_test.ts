// Eval de `assignTickers` (videos por activo de la cartera): mide contra un set
// etiquetado a mano cuántos videos se asignan a la empresa equivocada
// (precisión) y cuántos de una empresa se escapan (cobertura). No usa IA ni red:
// corre en el CI como cualquier test.
//
// El set (fixtures/video_tickers_eval/cases.json) tiene títulos reales de RSS
// de YouTube del 15/12/2026 (10 canales en inglés y español) y casos sintéticos
// difíciles (palabras comunes que son empresas, siglas, roundups). Para sumar
// casos: agregalos al JSON con `expected` puesto a mano ANTES de correr esto.
//
// Correr y ver el detalle: deno test --allow-read tests/video_tickers_eval_test.ts
// (con EVAL_VERBOSE=1 lista cada acierto y cada error).

import { assert } from "jsr:@std/assert@1";
import { assignTickers, type Company, companyNames } from "../news-warm/youtube.ts";

type Case = { title: string; channel: string; origin: "real" | "synthetic"; expected: string[] };
type EvalSet = { companies: { ticker: string; sec_title: string }[]; cases: Case[] };

/// Pisos del CI. Precisión alta a propósito: un video de otra empresa en "lo
/// tuyo" confunde más que un video que falta. Si se mejora el algoritmo, se
/// suben; nunca se bajan para que un cambio pase. Medido el 15/12: 100 % y
/// 83 % (182 casos, 10 de ellos trampas para los nombres ambiguos), con los
/// alias y la regla de nombres ambiguos ajustados sobre este mismo set: la
/// cobertura real en títulos nuevos puede ser menor. Refrescar el set.
export const evalThresholds = { precision: 0.95, recall: 0.8 };

const set = JSON.parse(
  await Deno.readTextFile(new URL("./fixtures/video_tickers_eval/cases.json", import.meta.url)),
) as EvalSet;

const companies: Company[] = set.companies.map((c) => ({ ticker: c.ticker, names: companyNames(c.sec_title, c.ticker) }));

function score(cases: Case[]) {
  let tp = 0, fp = 0, fn = 0;
  const errors: string[] = [];
  for (const c of cases) {
    const got = new Set(assignTickers(c.title, companies));
    const want = new Set(c.expected);
    for (const t of got) {
      if (want.has(t)) tp++;
      else {
        fp++;
        errors.push(`  FALSO POSITIVO ${t}: ${c.title}`);
      }
    }
    for (const t of want) {
      if (!got.has(t)) {
        fn++;
        errors.push(`  SE ESCAPÓ ${t}: ${c.title}`);
      }
    }
  }
  const precision = tp + fp === 0 ? 1 : tp / (tp + fp);
  const recall = tp + fn === 0 ? 1 : tp / (tp + fn);
  return { tp, fp, fn, precision, recall, errors };
}

const pct = (x: number) => `${(x * 100).toFixed(1)}%`;

Deno.test("eval assignTickers: precisión y cobertura sobre el set etiquetado", () => {
  const all = score(set.cases);
  const real = score(set.cases.filter((c) => c.origin === "real"));
  const synthetic = score(set.cases.filter((c) => c.origin === "synthetic"));
  console.log(
    `\n[eval videos] ${set.cases.length} casos · precisión ${pct(all.precision)} · cobertura ${pct(all.recall)}` +
      ` (reales: ${pct(real.precision)} / ${pct(real.recall)}; sintéticos: ${pct(synthetic.precision)} / ${pct(synthetic.recall)})`,
  );
  if (Deno.env.get("EVAL_VERBOSE") === "1" || all.precision < evalThresholds.precision || all.recall < evalThresholds.recall) {
    console.log(all.errors.join("\n"));
  }
  assert(all.precision >= evalThresholds.precision, `precisión ${pct(all.precision)} < ${pct(evalThresholds.precision)}`);
  assert(all.recall >= evalThresholds.recall, `cobertura ${pct(all.recall)} < ${pct(evalThresholds.recall)}`);
});

Deno.test("eval assignTickers: los títulos sin empresa no se asignan a nada", () => {
  const noise = set.cases.filter((c) => c.expected.length === 0);
  const wrong = noise.filter((c) => assignTickers(c.title, companies).length > 0);
  assert(noise.length >= 100, "el set necesita muchos títulos sin empresa");
  assert(wrong.length === 0, `asignados por error:\n${wrong.map((c) => `  ${c.title}`).join("\n")}`);
});
