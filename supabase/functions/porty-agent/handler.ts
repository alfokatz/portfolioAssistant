// porty-agent: runner de fondo del agente Porty (F4a, pedidos agendados).
// Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F4a, F7b) y
// docs/runbooks/porty-agent.md.
//
//   POST /functions/v1/porty-agent   (x-cron-secret)   body {"job": "tick" | "daily" | "heartbeat" | "eval" | "dream"}
//
// tick: reclama las ocurrencias vencidas y, por cada una: plan -> guardas ->
// datos reales -> texto de plantilla (compliance) -> detalle del modelo solo si
// hay presupuesto -> mensaje en la bandeja (+ push si el tope lo permite) ->
// cierre de la corrida. Un pedido del usuario nunca se pierde en silencio.
// daily: mira la SEC por los pedidos `on_event` (resultados) y corre lo nuevo.
// heartbeat: reclama la ventana semanal/diaria de cada usuario habilitado y mira
// lo que vigila (`porty_watch_items`); sin señal no manda nada (F4b).
// eval: juez semanal sobre una muestra (F5b); solo con `agent_guard.evals` prendido.
// dream: dreaming semanal (F6, domingos en tandas): ordena la memoria y ajusta el
// estilo de respuesta; solo con `agent_guard.dreaming` prendido (ver `dream.ts`).
// Sin interruptor general (`agent_guard.enabled` + fase `followups` o
// `heartbeat`), no reclama.

import { corsHeaders, type Deps, json, typedError } from "../_shared/common.ts";
import { isCronRequest } from "../_shared/cron.ts";
import type { Lang } from "../_shared/porty_agent/compliance.ts";
import { callJson, LlmError } from "../_shared/porty_agent/llm.ts";
import {
  FOLLOWUP_DETAIL_SCHEMA,
  FOLLOWUP_MAX_TOKENS,
  followupDetailSystemPrompt,
  followupDetailUserPrompt,
} from "../_shared/porty_agent/prompts.ts";
import {
  buildGeneric,
  buildReminder,
  type Built,
  buildTemplate,
  buildWhyMoved,
  isTemplateId,
  type MessageFact,
  planAllows,
  TEMPLATE_RULES,
  type TemplateId,
} from "../_shared/porty_agent/templates.ts";
import type { Headline } from "../_shared/gdelt.ts";
import { computeInputs, localDay, type QuoteLite, scopeFor, symbolsFor, validateDetail } from "./checks.ts";
import { buildDelivery, reviewBuilt } from "./deliver.ts";
import { type DreamOutcome, processDream } from "./dream.ts";
import { runEval } from "./eval.ts";
import {
  type EarningsSoon,
  earningsSymbols,
  evaluateAll,
  HEARTBEAT_TEMPLATE,
  symbolsForHeartbeat,
} from "./heartbeat.ts";
import { candidateHeadlines, selectHeadlines } from "./why_moved.ts";
import { type AgentStore, type ClaimedItem, type FinishResult, type HeartbeatItem, supabaseStore } from "./store.ts";

export type AgentDeps = Deps & {
  quotes: (symbols: string[]) => Promise<Map<string, QuoteLite>>;
  /// Resultados presentados desde [since] (YYYY-MM-DD) por [symbols].
  releases: (symbols: string[], since: string) => Promise<{ symbol: string; date: string }[]>;
  /// Resultados estimados en los próximos días hábiles (heartbeat). Sin esto,
  /// `earnings_soon` no encuentra nada.
  earnings?: (symbols: string[], day: string) => Promise<EarningsSoon[]>;
  /// Titulares recientes de un ticker (B1, `YYYY-MM-DD` = hoy). Sin esto, el
  /// aviso de B1 sale sin titulares. Nunca debería lanzar; si lanza, se ignora.
  headlines?: (ticker: string, day: string) => Promise<Headline[]>;
  /// Solo tests: reemplaza el re-filtro de compliance del texto del heartbeat.
  review?: typeof reviewBuilt;
};

export const handlerConfig = { claimLimit: 50, leaseSeconds: 300 };

const log = (fields: Record<string, unknown>) => console.log(JSON.stringify({ fn: "porty-agent", ...fields }));

export type Outcome = "delivered" | "degraded" | "skipped" | "error";

export async function processItem(store: AgentStore, deps: AgentDeps, item: ClaimedItem): Promise<Outcome> {
  const lang: Lang = item.locale === "en" ? "en" : "es";
  const finish = (status: "delivered" | "degraded" | "skipped" | "failed", reason: string | null, looked: Record<string, unknown> = {}) =>
    store.finish(item.run_id, { status, reason, looked_at: looked });
  try {
    if (!isTemplateId(item.template)) {
      await finish("failed", "error");
      return "error";
    }
    const template: TemplateId = item.template;
    // El plan se vuelve a leer en cada corrida (si bajó, se pausa el pedido).
    if (!planAllows(item.tier, template)) {
      await finish("skipped", "plan");
      return "skipped";
    }
    const decision = await store.decision(item.user_id);
    const rules = TEMPLATE_RULES[template];
    const tickers = (item.params?.tickers ?? []).map((t) => t.toUpperCase());

    let built: Built;
    let detail: string | null = null;
    let degraded: string | null = null;
    let blocked: "compliance_block" | "numbers_block" | null = null;
    let looked: Record<string, unknown> = { template };

    if (template === "reminder") {
      const r = buildReminder(item.title, item.note, lang);
      built = r;
      detail = r.detail;
    } else {
      const facts = await store.userFacts(item.user_id, scopeFor(template, item.params?.goal_id ?? null));
      const symbols = symbolsFor(template, tickers, facts);
      const quotes = symbols.length > 0 ? await deps.quotes([...new Set(symbols)]) : new Map<string, QuoteLite>();
      const inputs = computeInputs(template, facts, tickers, quotes, deps.now(), item.timezone, item.event_day);
      built = buildTemplate(template as Exclude<TemplateId, "reminder">, inputs, lang);
      looked = { template, facts: built.facts.length, symbols: symbols.length };
      blocked = reviewBuilt(built, lang, template);
      if (blocked) {
        built = buildGeneric(lang);
        degraded = blocked;
      } else if (rules.model) {
        const shown = built.facts.filter((f) => !f.private);
        if (shown.length === 0) {
          // nada que redactar
        } else if (!decision.allowModel) {
          degraded = decision.reason ?? "kill_switch";
        } else if (item.attempt > 1) {
          // Un reintento no vuelve a gastar: queda el texto de plantilla.
          degraded = "fallback_template";
        } else {
          detail = await draftDetail(store, deps, item, lang, template, shown, decision.guard.model, (r) => (degraded = r));
        }
      }
    }

    const wantPush = decision.allowPush && (await store.followupPushOk(item.user_id));
    const delivery = buildDelivery(built, lang, template, detail, wantPush, blocked);
    await store.deliver(item.run_id, delivery.message, delivery.push);
    await finish(degraded ? "degraded" : "delivered", degraded, { ...looked, push: delivery.push !== null });
    return degraded ? "degraded" : "delivered";
  } catch (e) {
    // La corrida queda `running`: el lease vence y se reintenta (hasta 3).
    log({ event: "item_error", attempt: item.attempt, error: e instanceof Error ? e.message : "unknown" });
    return "error";
  }
}

async function draftDetail(
  store: AgentStore,
  deps: AgentDeps,
  item: { run_id: string },
  lang: Lang,
  template: string,
  facts: MessageFact[],
  model: string,
  setDegraded: (reason: string) => void,
): Promise<string | null> {
  try {
    const price = await store.price(model);
    const res = await callJson({
      system: followupDetailSystemPrompt(lang),
      user: followupDetailUserPrompt({
        template,
        facts: facts.map((f) => ({ label: f.label, value: f.value, unit: f.unit, as_of: f.as_of, ticker: f.ticker })),
      }),
      schema: FOLLOWUP_DETAIL_SCHEMA,
      maxTokens: FOLLOWUP_MAX_TOKENS,
    }, { fetch: deps.fetch, env: deps.env, price, model });
    // El gasto se anota apenas se llama: si algo falla después, ya está en el libro.
    await store.spend(item.run_id, res.model, res.usage, res.costUsd);
    const v = validateDetail(res.json.detail, lang, facts);
    if (v.ok) return v.detail;
    setDegraded(v.reason);
    return null;
  } catch (e) {
    if (e instanceof LlmError && e.spent) {
      await store.spend(item.run_id, model, e.spent.usage, e.spent.costUsd).catch(() => {});
    }
    setDegraded("error");
    return null;
  }
}

export type HeartbeatOutcome = Outcome | "silent";

/// Una ventana de heartbeat de un usuario: evalúa lo que vigila (sin modelo) y,
/// solo si hay una señal que pasa cooldown y firma, arma UN mensaje. El modelo
/// se llama solo si queda cupo de avisos proactivos de la semana y presupuesto
/// de gasto; sin cupo, el mensaje igual va a la bandeja con la plantilla.
export async function processHeartbeat(store: AgentStore, deps: AgentDeps, item: HeartbeatItem): Promise<HeartbeatOutcome> {
  const lang: Lang = item.locale === "en" ? "en" : "es";
  const finish = (r: FinishResult) => store.finish(item.run_id, r);
  try {
    // El plan se vuelve a leer en cada corrida: sin cadencia (Free), no hay heartbeat.
    if (item.tier !== "premium" && item.tier !== "gold") {
      await finish({ status: "skipped", reason: "plan" });
      return "skipped";
    }
    const decision = await store.decision(item.user_id, "heartbeat");
    if (!decision.guard.enabled || !decision.guard.features.heartbeat) {
      // Corrida abierta: vuelve a intentarlo si se prende de nuevo en la ventana.
      await finish({ status: "skipped", reason: "kill_switch" });
      return "skipped";
    }
    const ctx = await store.heartbeatContext(item.user_id);
    const nowMs = deps.now();
    const today = localDay(nowMs, item.timezone);

    const symbols = symbolsForHeartbeat(ctx);
    const quotes = symbols.length > 0 ? await deps.quotes(symbols) : new Map<string, QuoteLite>();
    const eSymbols = earningsSymbols(ctx);
    let earnings: EarningsSoon[] = [];
    if (eSymbols.length > 0 && deps.earnings) {
      try {
        earnings = await deps.earnings(eSymbols, today);
      } catch {
        earnings = []; // la SEC no respondió: ese chequeo no encuentra nada
      }
    }

    const ev = evaluateAll({ ctx, quotes, earnings, nowMs, timeZone: item.timezone, lang });
    const looked = { items: ev.checked.length, signals: ev.signals.length, suppressed: ev.suppressed, symbols: symbols.length };
    const best = ev.signals[0];
    if (!best) {
      await finish({
        status: "silent",
        reason: ev.suppressed > 0 ? "cooldown" : "no_signal",
        looked_at: looked,
        watch: { checked: ev.checked, seen: ev.seen },
      });
      return "silent";
    }

    // B1: un big_move sobre una tenencia, con el flag prendido, sale como "lo
    // que se publicó" (titulares textuales, sin prosa del modelo). Este plan ya
    // tiene `heldNews` (Premium y Gold); Free no tiene heartbeat.
    const why = best.move && ctx.why_moved === true ? best.move : null;
    const draft = why
      ? buildWhyMoved({ ticker: why.ticker, changePct: why.changePct, asOf: why.day }, today, lang, [], false)
      : best.built;

    // Re-filtro de compliance sobre el texto final: si no pasa, no se manda
    // nada (no hay un "texto genérico" válido para un aviso que nadie pidió).
    const blocked = (deps.review ?? reviewBuilt)(draft, lang, HEARTBEAT_TEMPLATE);
    if (blocked) {
      await finish({ status: "silent", reason: blocked, looked_at: { ...looked, kind: best.kind }, watch: { checked: ev.checked, seen: ev.seen } });
      return "silent";
    }

    // Cupo semanal del plan: push enviados (`agent_push_budget`) y corridas con
    // gasto de modelo (cuenta aunque `proactive_push` esté apagado).
    const pushBudgetOk = (await store.heartbeatPushOk(item.user_id)) && (await store.heartbeatModelOk(item.user_id));
    let detail: string | null = null;
    let degraded: string | null = null;
    let built = draft;
    let whyLooked: Record<string, unknown> = {};
    if (why) {
      let raw: Headline[] = [];
      try {
        raw = (await deps.headlines?.(why.ticker, today)) ?? [];
      } catch {
        raw = []; // la fuente no respondió: el aviso sale sin titulares
      }
      const candidates = candidateHeadlines(raw, why.day, nowMs, lang);
      const gate = !pushBudgetOk
        ? { modelOk: false, whyNot: "push_budget" }
        : !decision.allowModel
        ? { modelOk: false, whyNot: decision.reason ?? "kill_switch" }
        : item.attempt > 1
        ? { modelOk: false, whyNot: "fallback_template" }
        : { modelOk: true, whyNot: null };
      const sel = await selectHeadlines(store, deps, item, why, candidates, decision.guard.model, gate);
      degraded = sel.degraded;
      built = { ...draft, headlines: sel.headlines.slice(0, 3), aiOrdered: sel.aiOrdered };
      whyLooked = { why_moved: true, candidates: candidates.length, shown: sel.headlines.length, ai_ordered: sel.aiOrdered };
    } else {
      const shown = best.built.facts.filter((f) => !f.private);
      if (!pushBudgetOk) {
        degraded = "push_budget";
      } else if (best.built.variant === "goal_pace") {
        // B6: texto fijo, sin modelo (ni montos ni nombre de meta salen de acá).
      } else if (!decision.allowModel) {
        degraded = decision.reason ?? "kill_switch";
      } else if (item.attempt > 1) {
        degraded = "fallback_template";
      } else if (shown.length > 0) {
        detail = await draftDetail(store, deps, item, lang, HEARTBEAT_TEMPLATE, shown, decision.guard.model, (r) => (degraded = r));
      }
    }

    // Push: opt-in del usuario, cupo semanal y tope diario de automáticas (lo
    // vuelve a mirar `notify-dispatch`). Sin cupo, solo bandeja.
    const wantPush = item.proactive_push && pushBudgetOk && decision.allowPush;
    // `goal_pace` lleva su propio nombre de plantilla: el re-chequeo del push (notify-dispatch) lo compara literal.
    const delivery = buildDelivery(built, lang, built.variant === "goal_pace" ? "goal_pace" : HEARTBEAT_TEMPLATE, detail, wantPush);
    await store.deliver(item.run_id, delivery.message, delivery.push);
    await finish({
      status: degraded ? "degraded" : "delivered",
      reason: degraded,
      looked_at: { ...looked, ...whyLooked, kind: best.kind, push: delivery.push !== null },
      watch: { checked: ev.checked, fired: { id: best.itemId, signal: best.signature }, seen: ev.seen },
    });
    return degraded ? "degraded" : "delivered";
  } catch (e) {
    // La corrida queda `running`: el lease vence y se reintenta (hasta 3).
    log({ event: "heartbeat_error", attempt: item.attempt, error: e instanceof Error ? e.message : "unknown" });
    return "error";
  }
}

export async function handle(
  req: Request,
  deps: AgentDeps,
  storeFor: (deps: AgentDeps) => AgentStore = (d) => supabaseStore(d.db),
): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return typedError(405, "method_not_allowed", "POST only");
  if (!isCronRequest(req, deps)) return typedError(401, "unauthorized", "Missing or invalid cron secret");

  let job = "";
  try {
    job = String(((await req.json()) as { job?: unknown }).job ?? "");
  } catch {
    return typedError(400, "invalid_body", "Body is not valid JSON");
  }
  if (job !== "tick" && job !== "daily" && job !== "heartbeat" && job !== "eval" && job !== "dream") return json(200, { status: "ignored", job });

  const store = storeFor(deps);
  const guard = await store.guard();
  const phaseOn = job === "heartbeat"
    ? guard?.features.heartbeat
    : job === "eval"
    ? guard?.features.evals
    : job === "dream"
    ? guard?.features.dreaming
    : guard?.features.followups;
  if (!guard || !guard.enabled || !phaseOn) {
    log({ event: "skipped", job, reason: "kill_switch" });
    return json(200, { status: "skipped", reason: "kill_switch" });
  }

  if (job === "eval") {
    const summary = await runEval(store, deps);
    log({ event: "done", job, ...summary });
    return json(200, { status: "ok", job, ...summary });
  }

  if (job === "dream") {
    const dr: Record<DreamOutcome | "claimed", number> = { claimed: 0, applied: 0, silent: 0, skipped: 0, degraded: 0, error: 0 };
    for (const item of await store.claimDream(handlerConfig.claimLimit, handlerConfig.leaseSeconds)) {
      dr.claimed++;
      dr[await processDream(store, deps, item)]++;
    }
    log({ event: "done", job, ...dr });
    return json(200, { status: "ok", job, ...dr });
  }

  if (job === "heartbeat") {
    const hb = { claimed: 0, delivered: 0, degraded: 0, silent: 0, skipped: 0, error: 0 };
    for (const item of await store.claimHeartbeat(handlerConfig.claimLimit, handlerConfig.leaseSeconds)) {
      hb.claimed++;
      hb[await processHeartbeat(store, deps, item)]++;
    }
    log({ event: "done", job, ...hb });
    return json(200, { status: "ok", job, ...hb });
  }

  const summary = { claimed: 0, delivered: 0, degraded: 0, skipped: 0, error: 0 };
  const run = async (item: ClaimedItem) => {
    summary.claimed++;
    summary[await processItem(store, deps, item)]++;
  };

  if (job === "tick") {
    for (const item of await store.claim(handlerConfig.claimLimit, handlerConfig.leaseSeconds)) await run(item);
  } else {
    const schedules = await store.eventSchedules();
    const symbols = [...new Set(schedules.map((s) => s.ticker))];
    if (symbols.length > 0) {
      const since = schedules.map((s) => s.since).sort()[0];
      const releases = await deps.releases(symbols, since);
      for (const s of schedules) {
        for (const r of releases.filter((x) => x.symbol.toUpperCase() === s.ticker.toUpperCase() && x.date >= s.since)) {
          const item = await store.claimEvent(s.schedule_id, r.date, handlerConfig.leaseSeconds);
          if (item) await run(item);
        }
      }
    }
  }
  if (job === "daily") {
    // Resultados diferidos de las corridas de 14 días (solo lecturas y un update; sin gasto).
    try {
      const attributed = await store.attributeOutcomes();
      log({ event: "outcomes", attributed });
    } catch (e) {
      log({ event: "outcomes_error", error: e instanceof Error ? e.message : "unknown" });
    }
  }
  log({ event: "done", job, ...summary });
  return json(200, { status: "ok", job, ...summary });
}
