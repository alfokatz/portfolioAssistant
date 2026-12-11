// notify-dispatch SIN red ni base: store en memoria (misma semántica que
// las RPCs de 20261011000000_push_notifications.sql, que cubre
// supabase/tests/push_notifications_db_test.sql) y FCM falso.
//
//   deno test --allow-env tests/notify_dispatch_test.ts

import { assert, assertEquals, assertMatch, assertStringIncludes } from "jsr:@std/assert@1";
import { decide, runDispatch } from "../notify-dispatch/dispatch.ts";
import { isKind, kinds } from "../notify-dispatch/kinds.ts";
import { classify, type FcmMessage, FcmSender } from "../notify-dispatch/fcm.ts";
import { handle } from "../notify-dispatch/handler.ts";
import { localDate, quietEndsAt } from "../notify-dispatch/quiet.ts";
import type { OutboxRow, PushConfig } from "../notify-dispatch/store.ts";
import { render } from "../notify-dispatch/templates.ts";
import { FakeSender, MemoryDispatchStore } from "./push_fakes.ts";

// Mediodía de un martes en Buenos Aires (UTC-3).
const noonBA = Date.parse("2026-10-13T15:00:00Z");
// 23:30 en Buenos Aires.
const nightBA = Date.parse("2026-10-14T02:30:00Z");

// ── silencio ────────────────────────────────────────────────────────────────

Deno.test("silencio: cruza la medianoche y termina a las 08:00 locales", () => {
  const tz = "America/Argentina/Buenos_Aires";
  assertEquals(quietEndsAt(noonBA, tz, "22:00", "08:00"), null);
  assertEquals(quietEndsAt(nightBA, tz, "22:00", "08:00"), Date.parse("2026-10-14T11:00:00Z"));
  // Sin silencio (inicio == fin).
  assertEquals(quietEndsAt(nightBA, tz, "00:00", "00:00"), null);
  // Silencio que no cruza la medianoche: 13:00–15:00.
  assertEquals(quietEndsAt(noonBA, tz, "11:00", "13:00"), Date.parse("2026-10-13T16:00:00Z"));
  // Zona inválida: UTC.
  assertEquals(quietEndsAt(Date.parse("2026-10-13T23:00:00Z"), "Marte/Olympus", "22:00", "08:00"), Date.parse("2026-10-14T08:00:00Z"));
});

Deno.test("silencio: respeta el cambio de horario (Nueva York, noviembre)", () => {
  // 2026-11-01 es el cambio a EST: las 23:00 locales son 04:00Z.
  const t = Date.parse("2026-11-02T04:00:00Z");
  assertEquals(localDate(t, "America/New_York"), "2026-11-01");
  assertEquals(quietEndsAt(t, "America/New_York", "22:00", "08:00"), Date.parse("2026-11-02T13:00:00Z"));
});

// ── reglas ──────────────────────────────────────────────────────────────────

function ctxOf(store: MemoryDispatchStore, u: string) {
  return store.ctx.get(u);
}

Deno.test("reglas: interruptor, lista de prueba, tipo apagado, preferencias y plan", () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1");
  s.user("free", { tier: "free" });
  const row = (kind: string, user = "u1"): OutboxRow => ({
    id: 1, user_id: user, kind, dedupe_key: "x", data: {}, created_at: new Date(noonBA).toISOString(), attempts: 1,
  });
  const on: PushConfig = { enabled: true, allowUsers: [], kinds: {} };

  assertEquals(decide(row("big_move"), ctxOf(s, "u1"), { ...on, enabled: false }, noonBA), { action: "skip", reason: "push_disabled" });
  assertEquals(decide(row("big_move"), ctxOf(s, "u1"), { ...on, enabled: false, allowUsers: ["u1"] }, noonBA), { action: "send" });
  assertEquals(decide(row("big_move"), ctxOf(s, "u1"), { ...on, kinds: { big_move: false } }, noonBA), { action: "skip", reason: "kind_disabled" });
  assertEquals(decide(row("nuevo"), ctxOf(s, "u1"), on, noonBA), { action: "skip", reason: "unknown_kind" });
  assertEquals(decide(row("earnings_result"), ctxOf(s, "u1"), on, noonBA), { action: "skip", reason: "plan" });
  assertEquals(decide(row("big_move", "nadie"), undefined, on, noonBA), { action: "skip", reason: "no_devices" });

  s.user("u2", {}, { big_moves: false });
  assertEquals(decide(row("big_move", "u2"), ctxOf(s, "u2"), on, noonBA), { action: "skip", reason: "user_disabled_kind" });
  assertEquals(decide(row("portfolio_move", "u2"), ctxOf(s, "u2"), on, noonBA), { action: "send" });
  s.user("u3", {}, { enabled: false });
  assertEquals(decide(row("price_alert", "u3"), ctxOf(s, "u3"), on, noonBA), { action: "skip", reason: "user_disabled" });
  // La de prueba sale aunque el usuario apagó todo (la pidió él).
  assertEquals(decide(row("test", "u3"), ctxOf(s, "u3"), on, noonBA), { action: "send" });
});

Deno.test("reglas: en el silencio lo de mercado se descarta y el informe se corre", () => {
  const s = new MemoryDispatchStore(() => nightBA);
  s.user("u1");
  const on: PushConfig = { enabled: true, allowUsers: [], kinds: {} };
  const row = (kind: string): OutboxRow => ({
    id: 1, user_id: "u1", kind, dedupe_key: "x", data: {}, created_at: new Date(nightBA).toISOString(), attempts: 1,
  });
  assertEquals(decide(row("big_move"), ctxOf(s, "u1"), on, nightBA), { action: "skip", reason: "quiet_hours" });
  assertEquals(decide(row("weekly_report"), ctxOf(s, "u1"), on, nightBA), {
    action: "defer",
    reason: "quiet_hours",
    until: Date.parse("2026-10-14T11:00:00Z"),
  });
  // La alerta de precio también espera a la mañana (la pidió, pero no a
  // las 23:30).
  assertEquals(decide(row("price_alert"), ctxOf(s, "u1"), on, nightBA).action, "defer");
});

Deno.test("reglas: lo viejo no se manda", () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1");
  const row: OutboxRow = {
    id: 1, user_id: "u1", kind: "big_move", dedupe_key: "x", data: {},
    created_at: new Date(noonBA - 61 * 60_000).toISOString(), attempts: 1,
  };
  assertEquals(decide(row, ctxOf(s, "u1"), { enabled: true, allowUsers: [], kinds: {} }, noonBA), { action: "skip", reason: "stale" });
});

// ── despacho ────────────────────────────────────────────────────────────────

Deno.test("despacho: tope de 3 automáticas por día, y las alertas pasan primero", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1", { automaticLast24h: 1 });
  const moves = [s.add("u1", "big_move", { symbol: "A", change_pct: 6, weight_pct: 10 }),
    s.add("u1", "big_move", { symbol: "B", change_pct: -6, weight_pct: 10 }),
    s.add("u1", "big_move", { symbol: "C", change_pct: 7, weight_pct: 10 })];
  const alert = s.add("u1", "price_alert", { symbol: "VOO", condition: "above", target: 750, price: 751.2 });
  const sender = new FakeSender();

  const r = await runDispatch(s, sender, () => noonBA);
  assertEquals(r.sent, 3);
  assertEquals(r.skipped, { daily_cap: 1 });
  assertEquals(s.row(alert).status, "sent");
  assertEquals(sender.sent[0].data.kind, "price_alert");
  assertEquals(moves.map((id) => s.row(id).status), ["sent", "sent", "skipped"]);
});

Deno.test("despacho: un mensaje por dispositivo, en su idioma, y el token muerto se borra", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1", {
    devices: [
      { id: "d-es", token: "tok-es", platform: "ios", locale: "es", timezone: "America/Argentina/Buenos_Aires" },
      { id: "d-en", token: "tok-en", platform: "android", locale: "en", timezone: "America/Argentina/Buenos_Aires" },
      { id: "d-dead", token: "tok-dead", platform: "android", locale: "es", timezone: "UTC" },
    ],
  });
  const id = s.add("u1", "weekly_report", { week_start: "2026-10-05" });
  const sender = new FakeSender();
  sender.results.set("tok-dead", "invalid_token");

  const r = await runDispatch(s, sender, () => noonBA);
  assertEquals(r.sent, 1);
  assertEquals(r.invalidTokens, 1);
  assertEquals(s.deletedDevices, ["d-dead"]);
  assertEquals(s.logs[0].device_count, 2);
  assertEquals(s.row(id).status, "sent");
  const titles = sender.sent.map((m) => `${m.token}:${m.title}`).sort();
  assertEquals(titles[0], "tok-dead:Tu semana en Porty está lista");
  assertEquals(titles[1], "tok-en:Your week in Porty is ready");
  for (const m of sender.sent) {
    assertEquals(m.data.route, "weekly_report");
    assertEquals(m.data.log_id, "1");
    assertEquals(m.androidChannel, "reports");
  }
});

Deno.test("despacho: si no llegó a ningún dispositivo vuelve a la cola, y a los 3 intentos falla", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1");
  const id = s.add("u1", "price_alert", { symbol: "VOO", condition: "below", target: 500, price: 499 });
  const sender = new FakeSender();
  sender.results.set("tok-u1", "retry");
  for (let i = 0; i < 3; i++) await runDispatch(s, sender, () => noonBA);
  assertEquals(s.row(id).status, "failed");
  assertEquals(s.logs.length, 0);
});

// ── plantillas ──────────────────────────────────────────────────────────────

Deno.test("plantillas: sin montos del usuario salvo con show_amounts", () => {
  const data = { change_pct: -3.42, change_value: -1234.5, benchmark_change_pct: -2.1, moves: [{ symbol: "NVDA", change_pct: -7.2 }] };
  const hidden = render("portfolio_move", data, { locale: "es", showAmounts: false });
  assertEquals(hidden.title, "Tu cartera baja 3.4% hoy");
  assertEquals(hidden.body, "El S&P 500 baja 2.1%. Lo que más pesa: NVDA -7.2%.");
  assert(!hidden.title.includes("$"));
  const shown = render("portfolio_move", data, { locale: "en", showAmounts: true });
  assertEquals(shown.title, "Your portfolio is down 3.4% today (-$1,234.50)");
});

Deno.test("plantillas: alertas, movimientos y earnings", () => {
  const above = render("price_alert", { symbol: "VOO", condition: "above", target: 750, price: 751.2, alert_id: "a1" }, { locale: "es", showAmounts: false });
  assertEquals(above.title, "VOO pasó $750.00");
  assertEquals(above.body, "Ahora está en $751.20.");
  assertEquals(above.route, "ticker");
  assertEquals(above.routeArgs, { ticker: "VOO", alert_id: "a1" });

  const pct = render("price_alert", { symbol: "NVDA", condition: "pct_down", target: 10, reference_price: 180, price: 161.5, repeat: "daily" }, { locale: "en", showAmounts: false });
  assertEquals(pct.title, "NVDA is down 10% since your alert");
  assertStringIncludes(pct.body, "(it was $180.00)");
  assertStringIncludes(pct.body, "crosses again");

  const move = render("big_move", { symbol: "NVDA", change_pct: -7.24, weight_pct: 24.4 }, { locale: "es", showAmounts: false });
  assertEquals(move.title, "NVDA baja 7.2% hoy");
  assertMatch(move.body, /^Pesa 24% en tu cartera\./);
  assertEquals(move.route, "assistant");
  assertEquals(move.routeArgs.question, "¿Por qué se mueve NVDA hoy?");

  const digest = render("big_move_digest", { moves: [{ symbol: "NVDA", change_pct: -7.2 }, { symbol: "AMD", change_pct: -6.1 }] }, { locale: "es", showAmounts: false });
  assertEquals(digest.title, "2 de tus acciones se mueven fuerte hoy");
  assertEquals(digest.body, "NVDA -7.2% · AMD -6.1%");

  const tomorrow = render("earnings_tomorrow", { symbols: ["AAPL", "MSFT", "NVDA"] }, { locale: "es", showAmounts: false });
  assertEquals(tomorrow.title, "AAPL, MSFT y NVDA presentan resultados mañana");
  const result = render("earnings_result", { symbol: "AAPL", surprise: "beat", eps_actual: 1.52, eps_estimate: 1.43 }, { locale: "en", showAmounts: false });
  assertEquals(result.body, "Earnings per share came in above expectations ($1.52 vs. $1.43).");
});

Deno.test("plantillas: ningún texto da consejos ni usa tono de casino", () => {
  const banned = /compr[áa]|vend[ée]|\bbuy\b|\bsell\b|oportunidad|opportunit|🚀|!|ahora o nunca|don't miss/i;
  const samples: [Parameters<typeof render>[0], Record<string, unknown>][] = [
    ["test", {}],
    ["price_alert", { symbol: "VOO", condition: "below", target: 500, price: 499 }],
    ["big_move", { symbol: "NVDA", change_pct: 9, weight_pct: 30 }],
    ["big_move_digest", { moves: [{ symbol: "A", change_pct: 5 }] }],
    ["portfolio_move", { change_pct: 3.5 }],
    ["weekly_report", {}],
    ["etoro_reconnect", {}],
    ["earnings_tomorrow", { symbols: ["AAPL"] }],
    ["earnings_result", { symbol: "AAPL", surprise: "miss" }],
    ["allocation_drift", { items: [{ symbol: "VOO", current_pct: 62, target_pct: 50 }] }],
    ["watchlist_move", { symbol: "AMZN", change_pct: -6.1, since_added_pct: -12 }],
    ["earnings_tomorrow", { symbols: ["NVDA"], items: [{ symbol: "NVDA", weight_pct: 18, eps_estimate: 0.85, hour: "amc" }] }],
    ["daily_brief", { day: "2026-12-02", moved: true, news_tickers: 2, signals: 1, earnings: 2 }],
    ["daily_brief", {}],
  ];
  for (const locale of ["es", "en"] as const) {
    for (const [kind, data] of samples) {
      const r = render(kind, data, { locale, showAmounts: true });
      assert(!banned.test(`${r.title} ${r.body}`), `${kind}/${locale}: ${r.title} ${r.body}`);
      assert(r.title.length <= 65, `${kind}/${locale}: título largo`);
    }
  }
});

// ── FCM ─────────────────────────────────────────────────────────────────────

async function testAccount() {
  const pair = await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true,
    ["sign", "verify"],
  );
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  let s = "";
  for (const b of pkcs8) s += String.fromCharCode(b);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(s).match(/.{1,64}/g)!.join("\n")}\n-----END PRIVATE KEY-----\n`;
  return { account: { project_id: "porty-test", client_email: "push@porty-test.iam.gserviceaccount.com", private_key: pem }, publicKey: pair.publicKey };
}

Deno.test("FCM: firma el JWT, reusa el token OAuth y arma el mensaje v1", async () => {
  const { account, publicKey } = await testAccount();
  const calls: { url: string; body: string }[] = [];
  const fetchImpl = ((url: string, init?: RequestInit) => {
    calls.push({ url, body: String(init?.body ?? "") });
    if (url.includes("oauth2")) return Promise.resolve(Response.json({ access_token: "at-1", expires_in: 3600 }));
    return Promise.resolve(Response.json({ name: "projects/porty-test/messages/1" }));
  }) as typeof fetch;
  const sender = FcmSender.fromEnv(JSON.stringify(account), fetchImpl, () => noonBA)!;
  const msg: FcmMessage = {
    token: "device-token", title: "VOO pasó $750.00", body: "Ahora está en $751.20.",
    data: { kind: "price_alert", route: "ticker", ticker: "VOO" },
    androidChannel: "price_alerts", interruption: "time-sensitive", threadId: "price_alert",
  };
  assertEquals(await sender.send(msg), "ok");
  assertEquals(await sender.send(msg), "ok");
  assertEquals(calls.filter((c) => c.url.includes("oauth2")).length, 1);

  // El JWT verifica con la clave pública.
  const assertion = new URLSearchParams(calls[0].body).get("assertion")!;
  const [h, c, sig] = assertion.split(".");
  const b64 = (x: string) => Uint8Array.from(atob(x.replace(/-/g, "+").replace(/_/g, "/")), (ch) => ch.charCodeAt(0));
  assert(await crypto.subtle.verify("RSASSA-PKCS1-v1_5", publicKey, b64(sig), new TextEncoder().encode(`${h}.${c}`)));
  const claims = JSON.parse(new TextDecoder().decode(b64(c)));
  assertEquals(claims.iss, account.client_email);
  assertEquals(claims.scope, "https://www.googleapis.com/auth/firebase.messaging");

  const sent = JSON.parse(calls[1].body).message;
  assertEquals(calls[1].url, "https://fcm.googleapis.com/v1/projects/porty-test/messages:send");
  assertEquals(sent.token, "device-token");
  assertEquals(sent.android.notification.channel_id, "price_alerts");
  assertEquals(sent.apns.payload.aps["interruption-level"], "time-sensitive");
  assertEquals(sent.data.ticker, "VOO");
});

Deno.test("FCM: 401 renueva el token una vez; errores clasificados", async () => {
  const { account } = await testAccount();
  let sends = 0;
  let oauth = 0;
  const fetchImpl = ((url: string) => {
    if (url.includes("oauth2")) return Promise.resolve(Response.json({ access_token: `at-${++oauth}`, expires_in: 3600 }));
    return Promise.resolve(++sends === 1 ? new Response("", { status: 401 }) : Response.json({}));
  }) as typeof fetch;
  const sender = FcmSender.fromEnv(JSON.stringify(account), fetchImpl, () => noonBA)!;
  assertEquals(await sender.send({ token: "t", title: "a", body: "b", data: {}, androidChannel: "account", interruption: "active", threadId: "x" }), "ok");
  assertEquals(oauth, 2);

  const unregistered = JSON.stringify({ error: { status: "NOT_FOUND", details: [{ "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "UNREGISTERED" }] } });
  assertEquals(classify(404, unregistered), "invalid_token");
  assertEquals(classify(400, JSON.stringify({ error: { status: "INVALID_ARGUMENT", message: "The registration token is not a valid FCM registration token" } })), "invalid_token");
  assertEquals(classify(429, "{}"), "retry");
  assertEquals(classify(503, ""), "retry");
  assertEquals(classify(400, JSON.stringify({ error: { status: "INVALID_ARGUMENT", message: "Invalid JSON payload" } })), "error");
  assertEquals(FcmSender.fromEnv("no es json", fetchImpl, () => 0), null);
});

// ── handler ─────────────────────────────────────────────────────────────────

Deno.test("handler: solo con el secreto del cron", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  const deps = { env: (k: string) => (k === "CRON_SECRET" ? "s3cret" : undefined), now: () => noonBA, store: s, sender: new FakeSender() };
  const req = (secret?: string) =>
    new Request("http://local/functions/v1/notify-dispatch", { method: "POST", headers: secret ? { "x-cron-secret": secret } : {} });
  assertEquals((await handle(req(), deps)).status, 401);
  assertEquals((await handle(req("otro-secret"), deps)).status, 401);
  assertEquals((await handle(req("s3cret"), deps)).status, 200);
  assertEquals((await handle(req("s3cret"), { ...deps, sender: null })).status, 503);
  // Sin CRON_SECRET configurado nadie entra.
  assertEquals((await handle(req("s3cret"), { ...deps, env: () => undefined })).status, 401);
});

Deno.test("plantillas: plan de cartera y lista de seguimiento", () => {
  const drift = render("allocation_drift", {
    items: [
      { symbol: "VOO", current_pct: 62.4, target_pct: 50 },
      { symbol: "BND", current_pct: 28, target_pct: 40 },
      { symbol: "NVDA", current_pct: 9.6, target_pct: 10 },
    ],
  }, { locale: "es", showAmounts: false });
  assertEquals(drift.title, "Tu cartera se alejó de tu plan");
  assertEquals(
    drift.body,
    "VOO pesa 62% (tu objetivo: 50%); BND pesa 28% (tu objetivo: 40%). Tocá para ver cómo volver a tu plan.",
  );
  assertEquals(drift.route, "allocation");

  const watch = render("watchlist_move", { symbol: "AMZN", change_pct: -6.14, since_added_pct: -12 }, {
    locale: "en",
    showAmounts: false,
  });
  assertEquals(watch.title, "AMZN, on your watchlist, is down 6.1% today");
  assertEquals(watch.body, "Since you added it: -12.0%. Tap to ask Porty what's going on.");
  assertEquals(watch.route, "assistant");
  assertEquals(watch.routeArgs.question, "What's going on with AMZN?");
  // Sin el dato desde que la agregó, solo la invitación.
  const bare = render("watchlist_move", { symbol: "AMZN", change_pct: 7 }, { locale: "es", showAmounts: false });
  assertEquals(bare.body, "Tocá para preguntarle a Porty qué está pasando.");
});

Deno.test("plantillas: resumen antes de los resultados", () => {
  const one = render("earnings_tomorrow", {
    symbols: ["NVDA"],
    items: [{ symbol: "NVDA", weight_pct: 18.4, eps_estimate: 0.85, hour: "amc" }],
  }, { locale: "es", showAmounts: false });
  assertEquals(one.title, "NVDA presenta resultados mañana");
  assertEquals(
    one.body,
    "Pesa 18% en tu cartera; se espera una ganancia por acción de $0.85, después del cierre. Tocá para ver el resumen de Porty.",
  );
  assertEquals(
    one.routeArgs.question,
    "Armame un resumen antes de los resultados de NVDA: qué se espera, qué conviene mirar y cuánto pesa en mi cartera.",
  );

  const en = render("earnings_tomorrow", {
    symbols: ["NVDA"],
    items: [{ symbol: "NVDA", weight_pct: null, eps_estimate: null, hour: "bmo" }],
  }, { locale: "en", showAmounts: false });
  assertEquals(en.body, "Before the open. Tap for Porty's briefing.");

  const many = render("earnings_tomorrow", {
    symbols: ["AAPL", "MSFT"],
    items: [
      { symbol: "AAPL", weight_pct: 6, eps_estimate: 1.4, hour: "amc" },
      { symbol: "MSFT", weight_pct: 12.2, eps_estimate: 3.1, hour: "amc" },
    ],
  }, { locale: "es", showAmounts: false });
  assertEquals(many.body, "Pesan: MSFT 12% · AAPL 6%. Tocá para ver el resumen de Porty.");

  // Filas viejas (sin items): el texto de antes.
  const legacy = render("earnings_tomorrow", { symbols: ["AAPL"] }, { locale: "es", showAmounts: false });
  assertEquals(legacy.body, "Tocá para ver qué se espera.");
});

Deno.test("plantillas: resumen de la mañana", () => {
  const one = render("morning_brief", {
    signals: [{ kind: "concentration", symbol: "NVDA", weight_pct: 62.4 }],
    count: 1,
  }, { locale: "es", showAmounts: false });
  assertEquals(one.title, "Porty te marca algo hoy");
  assertEquals(one.body, "NVDA pesa 62% de tu cartera. Tocá para verlo.");
  assertEquals(one.route, "home");

  const two = render("morning_brief", {
    signals: [
      { kind: "drift", symbol: "VOO", current_pct: 71.4, target_pct: 60 },
      { kind: "concentration", symbol: "VOO", weight_pct: 71.4 },
    ],
    count: 2,
  }, { locale: "en", showAmounts: false });
  assertEquals(two.title, "Porty noticed 2 things today");
  assertEquals(two.body, "VOO is 71% (your target: 60%). And one more thing. Tap to see it.");
});

Deno.test("plantillas: recordatorio de aporte", () => {
  const data = {
    amount: 500,
    split: [{ symbol: "VOO", amount: 300 }, { symbol: "BND", amount: 200 }],
    more: 0,
  };
  // Sin show_amounts: el aporte es un monto del usuario, va en partes.
  const hidden = render("contribution_reminder", data, { locale: "es", showAmounts: false });
  assertEquals(hidden.title, "Te toca tu aporte del mes");
  assertEquals(hidden.body, "Para acercarte a tu plan: 60% a VOO y 40% a BND. Tocá para armarlo con Porty.");

  const es = render("contribution_reminder", data, { locale: "es", showAmounts: true });
  assertEquals(es.title, "Te toca aportar $500.00");
  assertEquals(es.body, "Para acercarte a tu plan: $300.00 a VOO y $200.00 a BND. Tocá para armarlo con Porty.");
  assertEquals(es.route, "assistant");
  assertEquals(es.routeArgs.question, "Armame el aporte de $500.00 según mi plan");

  const bare = render("contribution_reminder", { amount: null, split: [], more: 0 }, {
    locale: "en",
    showAmounts: false,
  });
  assertEquals(bare.title, "Time for this month's contribution");
  assertEquals(bare.body, "Tap to plan it with Porty.");
});

// ── brief diario (spec §3.7) ────────────────────────────────────────────────

Deno.test("daily_brief: plantilla sin IA ni montos, porcentajes ni tickers; ruta al brief del día", () => {
  const data = { day: "2026-12-02", moved: true, news_tickers: 2, signals: 0, earnings: 0 };
  const es = render("daily_brief", data, { locale: "es", showAmounts: true });
  assertEquals(es.title, "Tu brief de hoy está listo");
  assertEquals(es.body, "Tu cartera se movió más que de costumbre. Hay 2 noticias de lo tuyo.");
  assertEquals(es.route, "daily_brief");
  assertEquals(es.routeArgs, { day: "2026-12-02" });
  const en = render("daily_brief", data, { locale: "en", showAmounts: true });
  assertEquals(en.title, "Your daily brief is ready");
  assertEquals(en.body, "Your portfolio moved more than usual. There are 2 news stories about your holdings.");

  // Singulares, señales y resultados (Gold).
  assertEquals(
    render("daily_brief", { day: "2026-12-02", news_tickers: 1, signals: 1, earnings: 1 }, { locale: "es", showAmounts: false }).body,
    "Hay 1 noticia de lo tuyo. Porty marcó algo en tu cartera. Salió un resultado de lo tuyo.",
  );
  assertEquals(
    render("daily_brief", { day: "2026-12-02", earnings: 3 }, { locale: "en", showAmounts: false }).body,
    "Earnings are out for 3 of your holdings.",
  );

  // Aunque el outbox traiga tickers, montos o porcentajes, la plantilla no los muestra.
  const leaky = render("daily_brief", {
    day: "2026-12-02", moved: true, news_tickers: 1, symbol: "NVDA", change_pct: 4.2, amount: 1234, signal_keys: ["0a1b2c3d"],
  }, { locale: "en", showAmounts: true });
  assert(!/NVDA|4\.2|1234|\$|%|0a1b2c3d/.test(`${leaky.title} ${leaky.body}`));

  // Fila vacía (productor viejo): la invitación sola.
  assertEquals(render("daily_brief", {}, { locale: "es", showAmounts: false }).body, "Tocá para ver cómo viene tu cartera.");
});

Deno.test("daily_brief: kind automático gratis, con la preferencia morning_brief, silencio diferido y canal reports", () => {
  assertEquals(kinds.daily_brief, {
    pref: "morning_brief",
    category: "automatic",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 360,
    androidChannel: "reports",
    interruption: "active",
  });
  assert(isKind("daily_brief"));
  // Mismo horario y preferencia que el morning_brief al que reemplaza.
  assertEquals(kinds.daily_brief.pref, kinds.morning_brief.pref);
  assertEquals(kinds.daily_brief.maxAgeMinutes, kinds.morning_brief.maxAgeMinutes);
});

Deno.test("daily_brief: se apaga con la preferencia morning_brief, respeta el silencio y el tope de 3", () => {
  const on: PushConfig = { enabled: true, allowUsers: [], kinds: {} };
  const row = (at: number): OutboxRow => ({
    id: 1, user_id: "u1", kind: "daily_brief", dedupe_key: "daily_brief:2026-10-13", data: {},
    created_at: new Date(at).toISOString(), attempts: 1,
  });
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("free", { tier: "free" });
  assertEquals(decide(row(noonBA), ctxOf(s, "free"), on, noonBA), { action: "send" }, "Free también lo recibe");
  s.user("off", {}, { morning_brief: false });
  assertEquals(decide(row(noonBA), ctxOf(s, "off"), on, noonBA), { action: "skip", reason: "user_disabled_kind" });
  // Tope de 3 automáticas en 24 h: no sale (el brief sigue en la Home).
  s.user("cap", { automaticLast24h: 3 });
  assertEquals(decide(row(noonBA), ctxOf(s, "cap"), on, noonBA), { action: "skip", reason: "daily_cap" });
  // Silencio: se corre al terminar (la mañana siguiente sigue valiendo).
  s.user("quiet");
  const night = Date.parse("2026-10-14T10:30:00Z"); // 7:30 en Buenos Aires: todavía silencio
  const d = decide(row(night), ctxOf(s, "quiet"), on, night);
  assertEquals(d.action, "defer");
  // Pasadas 6 h, ya no se manda.
  assertEquals(decide(row(noonBA - 7 * 3600_000), ctxOf(s, "quiet"), on, noonBA), { action: "skip", reason: "stale" });
});

// ── Porty agente: porty_followup / porty_heartbeat (F7b-2 + F4a) ─────────────

import { buildGoal, buildReminder, buildTickerCheck, type Built, toComplianceFacts } from "../_shared/porty_agent/templates.ts";
import { portyKinds } from "../notify-dispatch/kinds.ts";
import { recheckPortyPush } from "../notify-dispatch/porty_recheck.ts";

const onCfg: PushConfig = { enabled: true, allowUsers: [], kinds: {} };
const todayStr = "2026-10-13";

/// `data` de un push de Porty, igual que lo arma `porty-agent` al entregar.
function portyData(b: Built, lang: "es" | "en" = "es", over: Record<string, unknown> = {}) {
  return {
    message_id: "11111111-1111-4111-8111-111111111111",
    run_id: "22222222-2222-4222-8222-222222222222",
    template: "ticker_check",
    title: b.title,
    body: b.body,
    lang,
    facts: toComplianceFacts(b.facts),
    tickers: b.tickers,
    ...over,
  };
}
const goodPush = () =>
  portyData(buildTickerCheck({
    today: todayStr,
    tickers: [{ ticker: "NVDA", price: 142.3, currency: "USD", changePct: 1.2, asOf: todayStr }],
  }, "es"));

const prow = (kind: string, data: Record<string, unknown>, id = 1, user = "u1"): OutboxRow => ({
  id, user_id: user, kind, dedupe_key: `porty:${id}`, data, created_at: new Date(noonBA).toISOString(), attempts: 1,
});
const run = (agentPush = true, heartbeatThisRun = 0) => ({ agentPush, heartbeatThisRun });

Deno.test("porty: kinds del agente (categoría, plan, silencio, canal, opt-in)", () => {
  assertEquals(kinds.porty_followup, {
    pref: "porty_followup",
    category: "requested",
    minTier: "free",
    quiet: "defer",
    maxAgeMinutes: 720,
    androidChannel: "reports",
    interruption: "active",
  });
  assertEquals(kinds.porty_heartbeat, {
    pref: "porty_heartbeat",
    optIn: true,
    category: "automatic",
    minTier: "premium",
    quiet: "defer",
    maxAgeMinutes: 720,
    androidChannel: "reports",
    interruption: "active",
  });
  assertEquals([...portyKinds], ["porty_followup", "porty_heartbeat"]);
  assert(isKind("porty_followup") && isKind("porty_heartbeat"));
});

Deno.test("porty: un pedido del usuario sale, con ruta al mensaje y sin consumir el tope diario de automáticas", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1", { tier: "free", automaticLast24h: 3 });
  const id = s.add("u1", "porty_followup", goodPush());
  const sender = new FakeSender();
  const r = await runDispatch(s, sender, () => noonBA);
  assertEquals(r.sent, 1);
  assertEquals(s.row(id).status, "sent");
  const m = sender.sent[0];
  assertEquals(m.data.kind, "porty_followup");
  assertEquals(m.data.route, "porty_message");
  assertEquals(m.data.message_id, "11111111-1111-4111-8111-111111111111");
  assertEquals(m.androidChannel, "reports");
  assertMatch(m.body, /NVDA/);
});

Deno.test("porty: compliance_block, el texto que no pasa el filtro no sale", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1");
  const bad = s.add("u1", "porty_followup", { ...goodPush(), title: "Comprá NVDA ya", body: "Tu NVDA subió 1,2 % hoy." });
  const hype = s.add("u1", "porty_followup", { ...goodPush(), body: "Tu NVDA subió 1,2 % hoy 🚀." });
  const noShape = s.add("u1", "porty_followup", { title: "x", body: "y" });
  const foreignTicker = s.add("u1", "porty_followup", { ...goodPush(), body: "Tu TSLA subió 1,2 % hoy." });
  const sender = new FakeSender();
  const r = await runDispatch(s, sender, () => noonBA);
  assertEquals(r.sent, 0);
  assertEquals(r.skipped, { compliance_block: 4 });
  for (const id of [bad, hype, noShape, foreignTicker]) assertEquals(s.row(id).skip_reason, "compliance_block");
  assertEquals(sender.sent.length, 0);
});

Deno.test("porty: R8, una cifra privada no sale en el push aunque show_amounts sea true", () => {
  const goal = buildGoal({
    today: todayStr,
    goal: { progressPct: 42.4, monthsRemaining: 18, savedUsd: 4246, targetUsd: 10000 },
  }, "es");
  const data = portyData(goal, "es", { template: "goal_check" });
  assertEquals(recheckPortyPush(data).ok, true);
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1", {}, { show_amounts: true });
  // Mismo texto pero con el monto ahorrado escrito (cifra marcada private en facts).
  const leaked = { ...data, body: "Tu meta lleva US$ 4.246 hoy." };
  const r = recheckPortyPush(leaked);
  assertEquals(r.ok, false);
  assert(r.rules.includes("R8"), `reglas: ${r.rules}`);
  assertEquals(decide(prow("porty_followup", leaked), ctxOf(s, "u1"), onCfg, noonBA, 0, run()), {
    action: "skip",
    reason: "compliance_block",
  });
});

Deno.test("porty: recordatorio con prefijo pasa; sin prefijo, con enlace o sin forma no", () => {
  const rem = buildReminder("Cargar el aporte", "", "es");
  const ok = portyData(rem, "es", { template: "reminder" });
  assertEquals(recheckPortyPush(ok), { ok: true, rules: [] });
  // El recordatorio es texto del usuario: "comprá" no lo bloquea.
  const own = portyData(buildReminder("Comprá el regalo", "", "es"), "es", { template: "reminder" });
  assertEquals(recheckPortyPush(own).ok, true);
  assertEquals(recheckPortyPush({ ...ok, body: "Cargar el aporte" }).ok, false);
  assertEquals(recheckPortyPush({ ...ok, body: "Me pediste que te recuerde: mirá https://x.io/a" }).rules, ["R7"]);
  assertEquals(recheckPortyPush({ ...ok, lang: "fr" }).rules, ["SHAPE"]);
  assertEquals(recheckPortyPush(null).rules, ["SHAPE"]);
  assertEquals(recheckPortyPush({ ...goodPush(), facts: "nope" }).rules, ["SHAPE"]);
});

Deno.test("porty: porty_followup respeta su preferencia, el plan y el silencio", () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1");
  s.user("off", {}, { porty_followup: false });
  s.user("sinDato", {}, { porty_followup: undefined });
  s.user("quiet");
  const d = goodPush();
  assertEquals(decide(prow("porty_followup", d), ctxOf(s, "u1"), onCfg, noonBA, 0, run()), { action: "send" });
  assertEquals(decide(prow("porty_followup", d, 2, "off"), ctxOf(s, "off"), onCfg, noonBA, 0, run()), {
    action: "skip",
    reason: "user_disabled_kind",
  });
  // Sin dato de la preferencia (base vieja): el pedido del usuario sale.
  assertEquals(decide(prow("porty_followup", d, 3, "sinDato"), ctxOf(s, "sinDato"), onCfg, noonBA, 0, run()), { action: "send" });
  // Silencio (BA 23:30): se difiere a la mañana.
  const night = nightBA;
  const row = { ...prow("porty_followup", d, 4, "quiet"), created_at: new Date(night).toISOString() };
  assertEquals(decide(row, ctxOf(s, "quiet"), onCfg, night, 0, run()).action, "defer");
});

Deno.test("porty: porty_heartbeat es opt-in, premium, y tiene tope semanal", () => {
  const s = new MemoryDispatchStore(() => noonBA);
  const d = goodPush();
  s.user("opt", {}, { porty_heartbeat: true });
  s.user("sinDato", {}, { porty_heartbeat: undefined });
  s.user("apagado", {}, { porty_heartbeat: false });
  s.user("free", { tier: "free", portyHeartbeatCap: 1 }, { porty_heartbeat: true });
  s.user("tope", { portyHeartbeat7d: 2, portyHeartbeatCap: 2 }, { porty_heartbeat: true });
  s.user("sinCap", { portyHeartbeatCap: 0 }, { porty_heartbeat: true });
  const hb = (u: string) => prow("porty_heartbeat", { ...d, template: "heartbeat" }, 1, u);

  assertEquals(decide(hb("opt"), ctxOf(s, "opt"), onCfg, noonBA, 0, run()), { action: "send" });
  // Opt-in: sin un true explícito no se manda.
  assertEquals(decide(hb("sinDato"), ctxOf(s, "sinDato"), onCfg, noonBA, 0, run()), { action: "skip", reason: "user_disabled_kind" });
  assertEquals(decide(hb("apagado"), ctxOf(s, "apagado"), onCfg, noonBA, 0, run()), { action: "skip", reason: "user_disabled_kind" });
  assertEquals(decide(hb("free"), ctxOf(s, "free"), onCfg, noonBA, 0, run()), { action: "skip", reason: "plan" });
  assertEquals(decide(hb("tope"), ctxOf(s, "tope"), onCfg, noonBA, 0, run()), { action: "skip", reason: "weekly_budget" });
  // Sin dato del tope (base sin la migración): falla cerrado.
  assertEquals(decide(hb("sinCap"), ctxOf(s, "sinCap"), onCfg, noonBA, 0, run()), { action: "skip", reason: "weekly_budget" });
  // Los que salieron en esta misma corrida cuentan.
  s.user("uno", { portyHeartbeat7d: 1, portyHeartbeatCap: 2 }, { porty_heartbeat: true });
  assertEquals(decide(hb("uno"), ctxOf(s, "uno"), onCfg, noonBA, 0, run(true, 0)), { action: "send" });
  assertEquals(decide(hb("uno"), ctxOf(s, "uno"), onCfg, noonBA, 0, run(true, 1)), { action: "skip", reason: "weekly_budget" });
});

Deno.test("porty: el tope semanal se aplica dentro de una corrida y los pedidos no lo consumen", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1", { portyHeartbeat7d: 1, portyHeartbeatCap: 2 }, { porty_heartbeat: true });
  const d = goodPush();
  const h1 = s.add("u1", "porty_heartbeat", { ...d, template: "heartbeat" });
  const h2 = s.add("u1", "porty_heartbeat", { ...d, template: "heartbeat" });
  const f1 = s.add("u1", "porty_followup", d);
  const f2 = s.add("u1", "porty_followup", d);
  const sender = new FakeSender();
  const r = await runDispatch(s, sender, () => noonBA);
  assertEquals(r.skipped, { weekly_budget: 1 });
  assertEquals([h1, h2].map((id) => s.row(id).status), ["sent", "skipped"]);
  assertEquals(s.row(h2).skip_reason, "weekly_budget");
  assertEquals([f1, f2].map((id) => s.row(id).status), ["sent", "sent"]);
  // Los pedidos salen primero (categoría requested) y el heartbeat después.
  assertEquals(sender.sent.map((m) => m.data.kind), ["porty_followup", "porty_followup", "porty_heartbeat"]);
});

Deno.test("porty: con el interruptor del agente en push=false solo queda la bandeja (el resto de los push sigue)", async () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.agentPush = false;
  s.user("u1");
  const f = s.add("u1", "porty_followup", goodPush());
  const alert = s.add("u1", "price_alert", { symbol: "VOO", condition: "above", target: 750, price: 751.2 });
  const sender = new FakeSender();
  const r = await runDispatch(s, sender, () => noonBA);
  assertEquals(r.skipped, { agent_push_off: 1 });
  assertEquals(s.row(f).skip_reason, "agent_push_off");
  assertEquals(s.row(alert).status, "sent");
  assertEquals(s.agentPushReads, 1);

  // Sin filas de Porty en la tanda no se consulta la guarda.
  const s2 = new MemoryDispatchStore(() => noonBA);
  s2.user("u1");
  s2.add("u1", "price_alert", { symbol: "VOO", condition: "above", target: 750, price: 751.2 });
  await runDispatch(s2, new FakeSender(), () => noonBA);
  assertEquals(s2.agentPushReads, 0);

  // Sin dato de la guarda, decide() falla cerrado.
  assertEquals(decide(prow("porty_followup", goodPush()), ctxOf(s2, "u1"), onCfg, noonBA), {
    action: "skip",
    reason: "agent_push_off",
  });
});

Deno.test("porty: un texto viejo no se manda y el kind apagado en app_config corta", () => {
  const s = new MemoryDispatchStore(() => noonBA);
  s.user("u1");
  const old = { ...prow("porty_followup", goodPush()), created_at: new Date(noonBA - 13 * 3600_000).toISOString() };
  assertEquals(decide(old, ctxOf(s, "u1"), onCfg, noonBA, 0, run()), { action: "skip", reason: "stale" });
  assertEquals(
    decide(prow("porty_followup", goodPush()), ctxOf(s, "u1"), { ...onCfg, kinds: { porty_followup: false } }, noonBA, 0, run()),
    { action: "skip", reason: "kind_disabled" },
  );
});

Deno.test("porty: la plantilla del push solo pasa el texto ya revisado y la ruta", () => {
  const r = render("porty_followup", { title: "Tu recordatorio", body: "Me pediste que te recuerde: algo", message_id: "abc" }, {
    locale: "es",
    showAmounts: true,
  });
  assertEquals(r, { title: "Tu recordatorio", body: "Me pediste que te recuerde: algo", route: "porty_message", routeArgs: { message_id: "abc" } });
  assertEquals(render("porty_heartbeat", {}, { locale: "en", showAmounts: false }).route, "porty_message");
});
