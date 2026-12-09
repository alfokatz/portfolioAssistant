// porty-agent: runner de fondo del agente Porty (F4a, pedidos agendados).
// Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F4a, F7b) y
// docs/runbooks/porty-agent.md.
//
//   POST /functions/v1/porty-agent   (x-cron-secret)   body {"job": "tick" | "daily"}
//
// tick: reclama las ocurrencias vencidas y, por cada una: plan -> guardas ->
// datos reales -> texto de plantilla (compliance) -> detalle del modelo solo si
// hay presupuesto -> mensaje en la bandeja (+ push si el tope lo permite) ->
// cierre de la corrida. Un pedido del usuario nunca se pierde en silencio.
// daily: mira la SEC por los pedidos `on_event` (resultados) y corre lo nuevo.
// Sin interruptor general (`agent_guard.enabled` + fase `followups`), no reclama.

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
  isTemplateId,
  type MessageFact,
  planAllows,
  TEMPLATE_RULES,
  type TemplateId,
} from "../_shared/porty_agent/templates.ts";
import { computeInputs, type QuoteLite, scopeFor, symbolsFor, validateDetail } from "./checks.ts";
import { buildDelivery, reviewBuilt } from "./deliver.ts";
import { type AgentStore, type ClaimedItem, supabaseStore } from "./store.ts";

export type AgentDeps = Deps & {
  quotes: (symbols: string[]) => Promise<Map<string, QuoteLite>>;
  /// Resultados presentados desde [since] (YYYY-MM-DD) por [symbols].
  releases: (symbols: string[], since: string) => Promise<{ symbol: string; date: string }[]>;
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
  item: ClaimedItem,
  lang: Lang,
  template: TemplateId,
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
  if (job !== "tick" && job !== "daily") return json(200, { status: "ignored", job });

  const store = storeFor(deps);
  const guard = await store.guard();
  if (!guard || !guard.enabled || !guard.features.followups) {
    log({ event: "skipped", job, reason: "kill_switch" });
    return json(200, { status: "skipped", reason: "kill_switch" });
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
  log({ event: "done", job, ...summary });
  return json(200, { status: "ok", job, ...summary });
}
