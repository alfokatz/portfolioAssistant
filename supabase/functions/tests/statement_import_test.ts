// statement-import: lector de CSV, normalización de filas y handler (con la
// IA y el cupo falsos). Sin red ni base: `deno test tests/statement_import_test.ts`.

import { assertEquals } from "jsr:@std/assert@1";
import {
  dateOrder,
  detectDelimiter,
  mapColumns,
  parseCsv,
  parseDate,
  parseNumber,
  splitLine,
} from "../statement-import/parse_csv.ts";
import { finalizeRows, type ImportRow, normalizeTicker, vaguePeriod } from "../statement-import/rows.ts";
import { buildRequest, readCompletion } from "../statement-import/ai.ts";
import { fileKind, handle, localToday, type ImportDeps, type ImportQuota, type Verdict } from "../statement-import/handler.ts";

const today = "2026-10-16";

Deno.test("normalizeTicker: prefijos, .US, clases de acción y sufijos de bolsa", () => {
  assertEquals(normalizeTicker(" aapl "), "AAPL");
  assertEquals(normalizeTicker("NASDAQ:MSFT"), "MSFT");
  assertEquals(normalizeTicker("DASH.US"), "DASH");
  assertEquals(normalizeTicker("BRK.B"), "BRK-B");
  assertEquals(normalizeTicker("BP.L"), "BP.L");
  assertEquals(normalizeTicker("GGAL.BA"), "GGAL.BA");
  assertEquals(normalizeTicker("BTC-USD"), "BTC-USD");
  assertEquals(normalizeTicker("USD"), null);
  assertEquals(normalizeTicker("Total"), null);
  assertEquals(normalizeTicker("Apple Inc. common stock"), null);
});

Deno.test("parseNumber: formatos en inglés, español y con símbolos", () => {
  assertEquals(parseNumber("$1,234.56", false), 1234.56);
  assertEquals(parseNumber("1.234,56", true), 1234.56);
  assertEquals(parseNumber("1,5", false), 1.5);
  assertEquals(parseNumber("1,5", true), 1.5);
  assertEquals(parseNumber("1,234", false), 1234);
  assertEquals(parseNumber("1.234", true), 1234);
  assertEquals(parseNumber("(12.50)", false), -12.5);
  assertEquals(parseNumber("USD 189.20", false), 189.2);
  assertEquals(parseNumber("--", false), null);
  assertEquals(parseNumber("", false), null);
});

Deno.test("splitLine y detectDelimiter", () => {
  assertEquals(splitLine('AAPL,"Apple, Inc.",10', ","), ["AAPL", "Apple, Inc.", "10"]);
  assertEquals(splitLine('"say ""hi""";2', ";"), ['say "hi"', "2"]);
  assertEquals(detectDelimiter(["a;b;c", "1;2,5;3", "4;5;6"]), ";");
  assertEquals(detectDelimiter(["a\tb\tc", "1\t2\t3"]), "\t");
  assertEquals(detectDelimiter(["a,b,c", "1,2,3"]), ",");
});

Deno.test("mapColumns: sinónimos y preferencia del más específico", () => {
  const m = mapColumns(["Symbol", "Description", "Quantity", "Price", "Average Cost", "Date Acquired"])!;
  assertEquals(m.ticker, 0);
  assertEquals(m.name, 1);
  assertEquals(m.quantity, 2);
  // "Average Cost" gana sobre "Price" (que suele ser el precio de hoy).
  assertEquals(m.price, 4);
  assertEquals(m.date, 5);
  assertEquals(mapColumns(["Especie", "Cantidad", "PPC"])!.price, 2);
  assertEquals(mapColumns(["Nombre", "Valor"]), null);
});

Deno.test("dateOrder y parseDate", () => {
  assertEquals(dateOrder(["15/03/2024", "01/02/2024"]), { order: "dmy", ambiguous: false });
  assertEquals(dateOrder(["03/15/2024", "01/02/2024"]), { order: "mdy", ambiguous: false });
  assertEquals(dateOrder(["01/02/2024"]), { order: "dmy", ambiguous: true });
  assertEquals(dateOrder(["2024-01-02"]), { order: "dmy", ambiguous: false });
  assertEquals(parseDate("01/02/2024", "dmy"), "2024-02-01");
  assertEquals(parseDate("01/02/2024", "mdy"), "2024-01-02");
  assertEquals(parseDate("2024-03-15T10:00:00", "dmy"), "2024-03-15");
  assertEquals(parseDate("20240315", "dmy"), "2024-03-15");
  assertEquals(parseDate("31/02/2024", "dmy"), null);
});

Deno.test("parseCsv: exporte en inglés con título antes de la tabla", () => {
  const csv = [
    "Account Summary,,,",
    "Account,U1234567,,",
    "",
    "Symbol,Description,Quantity,Cost Basis,Date Acquired",
    'AAPL,"Apple, Inc.",10,"1,800.00",03/15/2024',
    "BRK.B,Berkshire Hathaway B,2.5,1000,01/02/2023",
    "CASH,Cash & Sweep,1500,,",
    "Total,,,2800,",
  ].join("\n");
  const r = parseCsv(csv)!;
  assertEquals(r.rows.length, 2);
  assertEquals(r.rows[0], {
    ticker: "AAPL",
    name: "Apple, Inc.",
    quantity: 10,
    purchase_price: 180,
    purchase_date: "2024-03-15",
    currency: null,
  });
  assertEquals(r.rows[1].ticker, "BRK-B");
  assertEquals(r.rows[1].purchase_price, 400);
  assertEquals(r.rows[1].purchase_date, "2023-01-02");
  assertEquals(r.warnings, [{ type: "cash_skipped", count: 1 }]);
});

Deno.test("parseCsv: exporte en español con punto y coma y coma decimal", () => {
  const csv = [
    "Especie;Cantidad;Precio promedio;Moneda;Fecha",
    "GGAL.BA;100;1.234,50;ARS;15/03/2024",
    "SPY;3;512,10;USD;01/02/2024",
  ].join("\r\n");
  const r = parseCsv(csv)!;
  assertEquals(r.rows.map((x) => [x.ticker, x.quantity, x.purchase_price, x.currency, x.purchase_date]), [
    ["GGAL.BA", 100, 1234.5, "ARS", "2024-03-15"],
    ["SPY", 3, 512.1, "USD", "2024-02-01"],
  ]);
  assertEquals(r.warnings, []);
});

Deno.test("mapColumns: 'Price' a secas con costo o valor de mercado es el precio de hoy", () => {
  // Schwab: Price es el de hoy; el costo sale de Cost Basis.
  const schwab = mapColumns([
    "Symbol",
    "Description",
    "Qty (Quantity)",
    "Price",
    "Mkt Val (Market Value)",
    "Cost Basis",
  ])!;
  assertEquals(schwab.quantity, 2);
  assertEquals(schwab.price, undefined);
  assertEquals(schwab.total_cost, 5);
  // Bróker local: Precio y Valuación, sin costo → sin precio (lo pide la app).
  assertEquals(mapColumns(["Ticker", "Cantidad", "Precio", "Valuación"])!.price, undefined);
  // Fidelity: Average Cost Basis es el costo por unidad.
  assertEquals(mapColumns(["Symbol", "Quantity", "Last Price", "Current Value", "Average Cost Basis"])!.price, 4);
  // Sin nada más, "Precio" sigue siendo el de compra (una planilla propia).
  assertEquals(mapColumns(["Ticker", "Cantidad", "Precio"])!.price, 2);
});

Deno.test("parseCsv: Schwab no toma el precio de hoy como costo", () => {
  const csv = [
    '"Positions for account Individual ...123 as of 10:00 AM ET, 2026/10/16"',
    "",
    '"Symbol","Description","Qty (Quantity)","Price","Mkt Val (Market Value)","Cost Basis"',
    '"AAPL","APPLE INC","10","$230.10","$2,301.00","$1,800.00"',
    '"Cash & Cash Investments","--","--","--","$500.00","--"',
  ].join("\n");
  const r = parseCsv(csv)!;
  assertEquals(r.rows.length, 1);
  assertEquals(r.rows[0].purchase_price, 180);
});

Deno.test("parseCsv: estado de cuenta de Interactive Brokers por secciones", () => {
  const csv = [
    "Statement,Header,Field Name,Field Value",
    "Statement,Data,BrokerName,Interactive Brokers LLC",
    "Net Asset Value,Header,Asset Class,Prior Total,Current Total",
    "Net Asset Value,Data,Stock,1000,1200",
    "Trades,Header,DataDiscriminator,Asset Category,Currency,Symbol,Date/Time,Quantity,T. Price",
    'Trades,Data,Order,Stocks,USD,TSLA,"2026-01-02, 10:00:00",5,250',
    "Open Positions,Header,DataDiscriminator,Asset Category,Currency,Symbol,Quantity,Mult,Cost Price,Cost Basis,Close Price,Value,Unrealized P/L,Code",
    "Open Positions,Data,Lot,Stocks,USD,AAPL,4,1,150,600,230,920,320,",
    "Open Positions,Data,Lot,Stocks,USD,AAPL,6,1,170,1020,230,1380,360,",
    "Open Positions,Data,Summary,Stocks,USD,AAPL,10,1,162,1620,230,2300,680,",
    "Open Positions,Data,Summary,Stocks,USD,BRK B,2,1,400,800,450,900,100,",
    "Open Positions,Data,Summary,Equity and Index Options,USD,AAPL 261218C00250000,1,100,5,500,4,400,-100,",
    "Open Positions,Total,,Stocks,USD,,,,,2420,,3200,780,",
    "Forex Balances,Header,Asset Category,Currency,Description,Quantity",
    "Forex Balances,Data,Forex,USD,USD,1500",
  ].join("\n");
  const r = parseCsv(csv)!;
  assertEquals(r.rows.map((x) => [x.ticker, x.quantity, x.purchase_price, x.currency]), [
    ["AAPL", 10, 162, "USD"],
    ["BRK-B", 2, 400, "USD"],
  ]);
  // La opción no se importa (y se avisa); TSLA de Trades no es una posición.
  assertEquals(r.warnings, [{ type: "skipped_rows", count: 1 }]);
});

Deno.test("parseCsv: sin columnas reconocibles devuelve null (sigue la IA)", () => {
  assertEquals(parseCsv("foo,bar\n1,2\n3,4"), null);
  assertEquals(parseCsv("Symbol,Quantity\n"), null);
});

Deno.test("finalizeRows: descarta lo inválido, limpia fechas futuras y avisa monedas", () => {
  const { rows, warnings } = finalizeRows([
    { ticker: "aapl", name: " Apple ", quantity: 1, purchase_price: 100, purchase_date: "2024-01-01", currency: "usd" },
    { ticker: "MSFT", name: null, quantity: 0, purchase_price: 10, purchase_date: null, currency: null },
    { ticker: "SAN.MC", name: null, quantity: 5, purchase_price: -1, purchase_date: "2030-01-01", currency: "EUR" },
  ], today);
  assertEquals(rows, [
    { ticker: "AAPL", name: "Apple", quantity: 1, purchase_price: 100, purchase_date: "2024-01-01", currency: "USD" },
    { ticker: "SAN.MC", name: null, quantity: 5, purchase_price: null, purchase_date: null, currency: "EUR" },
  ]);
  assertEquals(warnings, [{ type: "skipped_rows", count: 1 }, { type: "non_usd_currency", currencies: ["EUR"] }]);
});

Deno.test("buildRequest: PDF como archivo, texto recortado, salida estructurada", () => {
  const pdf = buildRequest("m", { kind: "pdf", filename: "a.pdf", base64: "QUJD" }, { today });
  // deno-lint-ignore no-explicit-any
  const content = (pdf.messages as any[])[1].content;
  assertEquals(content[1].file.file_data, "data:application/pdf;base64,QUJD");
  // deno-lint-ignore no-explicit-any
  assertEquals((pdf.response_format as any).json_schema.strict, true);
  const text = buildRequest("m", { kind: "text", filename: "a.csv", text: "x".repeat(100_000) }, { today });
  // deno-lint-ignore no-explicit-any
  assertEquals(((text.messages as any[])[1].content[0].text as string).length < 61_000, true);
});

Deno.test("readCompletion: lee las filas, el uso y si se cortó", () => {
  const ok = readCompletion({
    choices: [{
      finish_reason: "length",
      message: {
        content: JSON.stringify({
          holdings: [
            { ticker: "VOO", name: "Vanguard", quantity: 2, purchase_price: 400, purchase_date: null, currency: "USD" },
            { ticker: "", name: null, quantity: 1, purchase_price: null, purchase_date: null, currency: null },
          ],
        }),
      },
    }],
    usage: { prompt_tokens: 10, completion_tokens: 5, prompt_tokens_details: { cached_tokens: 2 } },
  });
  assertEquals(ok.ok, true);
  if (ok.ok) {
    assertEquals(ok.rows.length, 1);
    assertEquals(ok.usage, { prompt: 10, cached: 2, completion: 5 });
    assertEquals(ok.truncated, true);
  }
  assertEquals(readCompletion({ choices: [{ message: { content: "no json" } }] }).ok, false);
});

Deno.test("fileKind: PDF por contenido, xlsx (zip) sí, xls viejo no, CSV por extensión", () => {
  const enc = (s: string) => new TextEncoder().encode(s);
  assertEquals(fileKind("x.bin", enc("%PDF-1.7")), "pdf");
  assertEquals(fileKind("x.xlsx", new Uint8Array([0x50, 0x4b, 3, 4])), "xlsx");
  assertEquals(fileKind("x.xls", new Uint8Array([0xd0, 0xcf, 0x11, 0xe0, 0xa1])), "unsupported");
  assertEquals(fileKind("x.csv", enc("a,b")), "text");
  assertEquals(fileKind("x.docx", enc("a,b")), "unsupported");
});

// ── Handler ──

type Calls = { begin: number; record: number; openai: number };

function deps(opts: {
  verdict?: Verdict;
  openai?: (body: Record<string, unknown>) => Response;
  rateOk?: boolean;
  user?: string | null;
} = {}): { deps: ImportDeps; calls: Calls } {
  const calls: Calls = { begin: 0, record: 0, openai: 0 };
  const quota: ImportQuota = {
    rateOk: () => Promise.resolve(opts.rateOk ?? true),
    begin: () => {
      calls.begin++;
      return Promise.resolve(opts.verdict ?? { ok: true });
    },
    record: () => {
      calls.record++;
      return Promise.resolve();
    },
  };
  return {
    calls,
    deps: {
      authenticate: () => Promise.resolve(opts.user === undefined ? "user-1" : opts.user),
      env: (name) => (name === "OPENAI_API_KEY" ? "sk-test" : undefined),
      now: () => Date.parse(`${today}T12:00:00Z`),
      newId: () => "fixed",
      quota,
      fetch: (_input, init) => {
        calls.openai++;
        const body = JSON.parse(String(init?.body ?? "{}"));
        return Promise.resolve(opts.openai?.(body) ?? new Response("{}", { status: 500 }));
      },
    },
  };
}

function request(filename: string, content: string | Uint8Array): Request {
  const bytes = typeof content === "string" ? new TextEncoder().encode(content) : content;
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return new Request("http://local/statement-import", {
    method: "POST",
    headers: { Authorization: "Bearer jwt", "Content-Type": "application/json" },
    body: JSON.stringify({ filename, content_base64: btoa(bin) }),
  });
}

const aiHoldings = (holdings: unknown[]) =>
  new Response(
    JSON.stringify({
      choices: [{ finish_reason: "stop", message: { content: JSON.stringify({ holdings }) } }],
      usage: { prompt_tokens: 100, completion_tokens: 20 },
    }),
    { status: 200 },
  );

Deno.test("handler: CSV reconocible sale sin IA ni cupo", async () => {
  const { deps: d, calls } = deps();
  const res = await handle(request("pos.csv", "Symbol,Quantity,Avg Cost\nAAPL,10,150\n"), d);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.source, "csv");
  assertEquals(body.rows[0].ticker, "AAPL");
  assertEquals(calls, { begin: 0, record: 0, openai: 0 });
});

Deno.test("handler: PDF va a la IA y cobra una consulta", async () => {
  let sent: Record<string, unknown> = {};
  const { deps: d, calls } = deps({
    openai: (body) => {
      sent = body;
      return aiHoldings([
        {
          ticker: "MSFT",
          name: "Microsoft",
          quantity: 3,
          purchase_price: 300,
          purchase_date: "2024-05-01",
          currency: "USD",
        },
      ]);
    },
  });
  const res = await handle(request("statement.pdf", "%PDF-1.4 fake"), d);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.source, "ai");
  assertEquals(body.rows, [{
    ticker: "MSFT",
    name: "Microsoft",
    quantity: 3,
    purchase_price: 300,
    purchase_date: "2024-05-01",
    currency: "USD",
  }]);
  assertEquals(calls, { begin: 1, record: 1, openai: 1 });
  assertEquals(sent.model, "gpt-6-luna");
});

Deno.test("handler: sin cupo no llama a la IA", async () => {
  const { deps: d, calls } = deps({ verdict: { ok: false, reason: "quota_exceeded", queries_limit: 20 } });
  const res = await handle(request("statement.pdf", "%PDF-1.4"), d);
  assertEquals(res.status, 429);
  assertEquals((await res.json()).error.type, "quota_exceeded");
  assertEquals(calls.openai, 0);
});

Deno.test("handler: la IA no encuentra nada → nothing_found y no se cobra de más", async () => {
  const { deps: d, calls } = deps({ openai: () => aiHoldings([]) });
  const res = await handle(request("x.pdf", "%PDF-1.4"), d);
  assertEquals(res.status, 422);
  assertEquals((await res.json()).error.type, "nothing_found");
  assertEquals(calls.record, 1);
});

Deno.test("handler: OpenAI caído → unavailable sin registrar uso", async () => {
  const { deps: d, calls } = deps({ openai: () => new Response("boom", { status: 500 }) });
  const res = await handle(request("x.pdf", "%PDF-1.4"), d);
  assertEquals(res.status, 503);
  assertEquals(calls.record, 0);
});

Deno.test("handler: auth, tipo de archivo, tamaño y límite por minuto", async () => {
  assertEquals((await handle(request("a.csv", "a"), deps({ user: null }).deps)).status, 401);
  assertEquals((await handle(request("a.xlsx", new Uint8Array([0x50, 0x4b, 3, 4])), deps().deps)).status, 415);
  assertEquals((await handle(request("a.csv", "Symbol,Quantity\nA,1"), deps({ rateOk: false }).deps)).status, 429);
  const big = new Uint8Array(2 * 1024 * 1024 + 10).fill(65);
  assertEquals((await handle(request("a.csv", big), deps().deps)).status, 413);
});

// ── Capturas y lo que escribe el usuario (aha moment, fases 5 y 6) ──

const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3]);

function noteRequest(note: unknown): Request {
  return new Request("http://local/statement-import", {
    method: "POST",
    headers: { Authorization: "Bearer jwt", "Content-Type": "application/json" },
    body: JSON.stringify({ note }),
  });
}

Deno.test("fileKind: capturas PNG/JPG/WebP por contenido; HEIC no", () => {
  assertEquals(fileKind("captura.png", png), "image");
  assertEquals(fileKind("foto", new Uint8Array([0xff, 0xd8, 0xff, 0xe0])), "image");
  const webp = new TextEncoder().encode("RIFF\x00\x00\x00\x00WEBPVP8 ");
  assertEquals(fileKind("x.webp", webp), "image");
  const heic = new TextEncoder().encode("\x00\x00\x00\x18ftypheic");
  assertEquals(fileKind("x.heic", heic), "unsupported");
});

Deno.test("handler: una captura va a la IA como imagen; sin unidades, con el valor", async () => {
  let sent: Record<string, unknown> = {};
  const { deps: d, calls } = deps({
    openai: (body) => {
      sent = body;
      return aiHoldings([
        {
          ticker: "VOO",
          name: null,
          quantity: 4,
          purchase_price: null,
          purchase_date: null,
          currency: null,
          amount: null,
        },
        {
          ticker: "NVDA",
          name: null,
          quantity: null,
          purchase_price: null,
          purchase_date: null,
          currency: null,
          amount: 1250,
        },
      ]);
    },
  });
  const res = await handle(request("IMG_1234.png", png), d);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(
    body.rows.map((r: { ticker: string; quantity: number; amount: number | null }) => [r.ticker, r.quantity, r.amount]),
    [
      ["VOO", 4, null],
      ["NVDA", 0, 1250],
    ],
  );
  assertEquals(calls, { begin: 1, record: 1, openai: 1 });
  const messages = sent.messages as { role: string; content: unknown }[];
  const parts = messages[1].content as { type: string; image_url?: { url: string } }[];
  assertEquals(parts[1].type, "image_url");
  assertEquals(parts[1].image_url!.url.startsWith("data:image/png;base64,"), true);
  assertEquals(String(messages[0].content).includes("screenshot"), true);
});

Deno.test("handler: lo que escribe el usuario (nota) va a la IA con sus instrucciones", async () => {
  let sent: Record<string, unknown> = {};
  const { deps: d, calls } = deps({
    openai: (body) => {
      sent = body;
      return aiHoldings([
        {
          ticker: "VOO",
          name: null,
          quantity: 10,
          purchase_price: null,
          purchase_date: null,
          currency: null,
          amount: null,
        },
        {
          ticker: "QQQ",
          name: null,
          quantity: null,
          purchase_price: null,
          purchase_date: null,
          currency: null,
          amount: 2000,
        },
        {
          ticker: "NVDA",
          name: null,
          quantity: null,
          purchase_price: null,
          purchase_date: null,
          currency: null,
          amount: null,
        },
      ]);
    },
  });
  const res = await handle(noteRequest("10 VOO, 2000 dólares en QQQ y algo de NVDA"), d);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.source, "ai");
  assertEquals(
    body.rows.map((r: { ticker: string; quantity: number; amount: number | null }) => [r.ticker, r.quantity, r.amount]),
    [
      ["VOO", 10, null],
      ["QQQ", 0, 2000],
      // Sin cantidad ni monto: la completa en la vista previa.
      ["NVDA", 0, null],
    ],
  );
  assertEquals(calls, { begin: 1, record: 1, openai: 1 });
  const messages = sent.messages as { role: string; content: unknown }[];
  assertEquals(String(messages[0].content).includes("describing what they own"), true);
  // Lo dictado: tickers como suenan y números en palabras.
  assertEquals(String(messages[0].content).includes("voice dictation"), true);
  const parts = messages[1].content as { type: string; text: string }[];
  assertEquals(parts[0].text, "10 VOO, 2000 dólares en QQQ y algo de NVDA");
});

Deno.test("handler: nota vacía, larga o sin cupo", async () => {
  assertEquals((await handle(noteRequest("  "), deps().deps)).status, 400);
  assertEquals((await handle(noteRequest("x".repeat(2001)), deps().deps)).status, 413);
  const { deps: d, calls } = deps({ verdict: { ok: false, reason: "quota_exceeded" } });
  const res = await handle(noteRequest("VOO"), d);
  assertEquals(res.status, 429);
  assertEquals(calls.openai, 0);
});

Deno.test("en un archivo, una fila sin cantidad se sigue descartando", () => {
  const { rows } = finalizeRows(
    [{ ticker: "AAPL", name: null, quantity: 0, purchase_price: null, purchase_date: null, currency: null }],
    today,
  );
  assertEquals(rows, []);
  const ok = readCompletion({
    choices: [{
      message: {
        content: JSON.stringify({
          holdings: [{
            ticker: "AAPL",
            name: null,
            quantity: null,
            purchase_price: null,
            purchase_date: null,
            currency: null,
            amount: 5,
          }],
        }),
      },
    }],
  });
  assertEquals(ok.ok && ok.rows.length, 0);
});

Deno.test("parseCsv + finalizeRows: peniques (GBp, GBX) pasan a libras; GBP queda igual", () => {
  const csv = ["Symbol,Quantity,Average price,Currency", "BP.L,10,450,GBp", "VOD.L,10,70,GBX", "HSBA.L,10,7,GBP"].join("\n");
  const r = finalizeRows(parseCsv(csv)!.rows, "2026-12-29");
  assertEquals(r.rows.map((x) => [x.ticker, x.purchase_price, x.currency]), [
    ["BP.L", 4.5, "GBP"],
    ["VOD.L", 0.7, "GBP"],
    ["HSBA.L", 7, "GBP"],
  ]);
});

// ── Fechas, montos y dudas ──

const said = (over: Partial<ImportRow>): ImportRow => ({
  ticker: "VOO",
  name: null,
  quantity: 0,
  purchase_price: null,
  purchase_date: null,
  currency: null,
  ...over,
});
const note = (over: Partial<ImportRow>, locale = "es") =>
  finalizeRows([said(over)], today, { allowMissingQuantity: true, locale }).rows[0];

Deno.test("nota: 500usd de VOO el 24/2/24 → la fecha escrita, el monto invertido", () => {
  // Aunque la IA lea mal la fecha, la escrita en números la lee el código.
  const r = note({
    amount: 500,
    amount_kind: "invested",
    date_text: "24/2/24",
    purchase_date: "2026-02-24",
    is_purchase: true,
  });
  assertEquals([r.purchase_date, r.amount, r.amount_kind, r.is_purchase], ["2024-02-24", 500, "invested", true]);
  assertEquals("date_text" in r, false);
});

Deno.test("nota: 'un día de 2025' no es un día: queda el período aunque la IA invente uno", () => {
  const r = note({ quantity: 3, date_text: "un día de 2025", purchase_date: "2025-01-01" });
  assertEquals([r.purchase_date, r.date_from, r.date_to], [null, "2025-01-01", "2025-12-31"]);
  // El período no pasa de hoy.
  assertEquals(note({ quantity: 3, date_text: "2026" }).date_to, today);
  // Un período de un solo día es una fecha.
  assertEquals(note({ date_from: "2025-03-10", date_to: "2025-03-10" }).purchase_date, "2025-03-10");
});

Deno.test("vaguePeriod: meses y años en los dos idiomas; con día, no", () => {
  assertEquals(vaguePeriod("marzo de 2024"), { from: "2024-03-01", to: "2024-03-31" });
  assertEquals(vaguePeriod("February 2024"), { from: "2024-02-01", to: "2024-02-29" });
  assertEquals(vaguePeriod("some day in 2025"), { from: "2025-01-01", to: "2025-12-31" });
  for (const t of ["10 de marzo de 2024", "ayer", "marzo", "", "veinticuatro de febrero de 2024"]) {
    assertEquals(vaguePeriod(t), null, t);
  }
});

Deno.test("fechas en números: día/mes en español; en inglés mes/día y se pregunta", () => {
  assertEquals(note({ date_text: "3/4/24" }).purchase_date, "2024-04-03");
  assertEquals(note({ date_text: "3/4/24" }).alt_date, undefined);
  const en = note({ date_text: "3/4/24" }, "en");
  assertEquals([en.purchase_date, en.alt_date], ["2024-03-04", "2024-04-03"]);
  assertEquals(note({ date_text: "24/2/24" }, "en").alt_date, undefined);
  // Futura o imposible: se pregunta.
  assertEquals(note({ date_text: "24/12/26" }).purchase_date, null);
  assertEquals(note({ date_text: "31/2/24" }).purchase_date, null);
});

Deno.test("nota: dudas de cantidad llegan a la app; con total pagado sale el precio", () => {
  assertEquals(note({ unclear_number: 500 }).unclear_number, 500);
  assertEquals(note({ quantity: 10, unclear_number: 500 }).unclear_number, undefined);
  assertEquals(note({ quantity: 10, quantity_unsure: true }).quantity_unsure, true);
  assertEquals(note({ amount: 2000 }).amount_kind, null);
  const paid = note({ quantity: 3, amount: 600, amount_kind: "invested" });
  assertEquals([paid.quantity, paid.purchase_price, paid.amount], [3, 200, null]);
});

Deno.test("localToday: el día del teléfono, si es creíble", () => {
  const now = Date.parse("2026-10-17T01:00:00Z");
  assertEquals(localToday("2026-10-16", now), "2026-10-16");
  assertEquals(localToday("2020-01-01", now), "2026-10-17");
  assertEquals(localToday(undefined, now), "2026-10-17");
});

Deno.test("handler: la IA sabe qué día es y cómo se leen las fechas", async () => {
  let sent = "";
  const { deps: d } = deps({
    openai: (body) => {
      sent = String((body.messages as { content: unknown }[])[0].content);
      return aiHoldings([{
        ticker: "AAPL",
        name: null,
        quantity: 3,
        purchase_price: null,
        date_text: "un día de 2025",
        purchase_date: null,
        date_from: "2025-01-01",
        date_to: "2025-12-31",
        currency: null,
        amount: null,
        amount_kind: null,
        unclear_number: null,
        quantity_unsure: false,
        is_purchase: true,
      }]);
    },
  });
  const res = await handle(noteRequest("3 acciones de AAPL un día de 2025"), d);
  assertEquals((await res.json()).rows[0].date_to, "2025-12-31");
  assertEquals(sent.includes(`Today is ${today}`), true);
  assertEquals(sent.includes("day/month/year"), true);
});

Deno.test("parseCsv: fechas que se pueden leer de dos formas llevan la otra lectura", () => {
  const r = parseCsv("Symbol,Quantity,Date\nAAPL,1,01/02/2024\nMSFT,1,05/05/2024\n")!;
  assertEquals(r.rows.map((x) => [x.purchase_date, x.alt_date]), [
    ["2024-02-01", "2024-01-02"],
    ["2024-05-05", undefined],
  ]);
  // Una fecha del archivo que solo se lee de una forma resuelve las demás.
  const clear = parseCsv("Symbol,Quantity,Date\nAAPL,1,01/02/2024\nMSFT,1,03/15/2024\n")!;
  assertEquals(clear.rows.map((x) => [x.purchase_date, x.alt_date]), [["2024-01-02", undefined], [
    "2024-03-15",
    undefined,
  ]]);
  // La otra lectura es la buena si esta es futura.
  const future = finalizeRows(parseCsv("Symbol,Quantity,Date\nAAPL,1,03/12/2026\n")!.rows, today).rows[0];
  assertEquals([future.purchase_date, future.alt_date], ["2026-03-12", undefined]);
});

Deno.test("parseDate: meses con nombre", () => {
  for (const t of ["15-Mar-2024", "15 mar 2024", "Mar 15, 2024", "15 de marzo de 2024", "15-mar-24"]) {
    assertEquals(parseDate(t, "dmy"), "2024-03-15", t);
  }
});

Deno.test("parseCsv: un historial descuenta las ventas y conserva cada compra", () => {
  const csv = [
    "Date,Action,Symbol,Quantity,Price",
    "2024-06-01,Sell,AAPL,6,190",
    "2024-01-10,Buy,AAPL,4,150",
    "2024-02-10,Buy,AAPL,5,170",
    "2024-03-01,Dividend,AAPL,1,0.24",
    "2024-01-05,Buy,MSFT,2,370",
    "2024-05-05,Sell,MSFT,2,400",
    "2024-05-06,Sell,TSLA,1,170",
  ].join("\n");
  const r = parseCsv(csv)!;
  assertEquals(r.rows.map((x) => [x.ticker, x.quantity, x.purchase_price, x.purchase_date]), [
    ["AAPL", 3, 170, "2024-02-10"],
  ]);
  assertEquals(r.warnings, [{ type: "skipped_rows", count: 1 }, { type: "oversold", tickers: ["TSLA"] }]);
});

Deno.test("parseCsv: historial con ventas en negativo; 'Type' de activo no es un historial", () => {
  const r = parseCsv("Fecha;Especie;Cantidad;Precio\n15/01/2024;GGAL;10;12,5\n20/02/2024;GGAL;-4;15\n")!;
  assertEquals(r.rows.map((x) => [x.quantity, x.purchase_date]), [[6, "2024-01-15"]]);
  const holdings = parseCsv("Symbol,Type,Quantity,Avg Cost\nAAPL,Stock,3,150\nVOO,ETF,2,400\n")!;
  assertEquals(holdings.rows.length, 2);
});
