import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/sector_resolver.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

/// Las tools de la tanda 3a (ola 3): rayos X de los fondos (B4), dividendos
/// estimados (B5), "¿y si sumo/vendo X?" (B3a) y el aviso para importar un
/// resumen (B3b); y de la 3b, "Tu rendimiento (por precio)" (B2). Solo
/// existen con su flag prendido al abrir la conversación
/// (`AssistantToolContext.{xray,dividends,simulate,chatImport,pricePerformance}Enabled`);
/// el orden en la lista es el de [AssistantToolset].
///
/// Los números NUNCA los escribe el modelo: salen de los builders puros de
/// cada feature, y la tarjeta que ve el usuario (fuera del catálogo, ver
/// `AssistantTurnPolicy.dataCardsFor`) los dibuja la app con sus rótulos
/// obligatorios. Acá el modelo solo recibe una guía para la prosa corta.
abstract final class InsightTools {
  static const xray = GetPortfolioXrayTool.toolName;
  static const dividends = GetDividendEstimateTool.toolName;
  static const simulate = SimulateHoldingChangeTool.toolName;
  static const importOffer = OfferStatementImportTool.toolName;
  static const pricePerformance = GetPricePerformanceTool.toolName;

  static const names = {
    xray,
    dividends,
    simulate,
    importOffer,
    pricePerformance,
  };

  /// En el orden de la tanda (B4 → B3a → B3b → B5, y después la 3b: B2), cada
  /// una con su flag. Lo nuevo va siempre al final (el orden es del caché).
  static List<DataTool> build(AssistantToolContext ctx) => [
    if (ctx.xrayEnabled) GetPortfolioXrayTool(ctx),
    if (ctx.simulateEnabled) SimulateHoldingChangeTool(ctx),
    if (ctx.chatImportEnabled) OfferStatementImportTool(ctx),
    if (ctx.dividendsEnabled) GetDividendEstimateTool(ctx),
    if (ctx.pricePerformanceEnabled) GetPricePerformanceTool(ctx),
  ];

  static String day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Una simulación `ok` en [calls]: en ese turno no se muestra una
  /// propuesta de compra o venta (O3, H13c): el usuario la pide en otro
  /// mensaje si la quiere.
  static bool hasSimulation(List<ToolCallRecord> calls) =>
      calls.any((c) => c.name == simulate && c.status == 'ok');

  /// Si la propuesta de [toolName] se descarta por [hasSimulation].
  static bool suppressesProposal(List<ToolCallRecord> calls, String toolName) =>
      (toolName == 'propose_buy' || toolName == 'propose_sell') &&
      hasSimulation(calls);

  /// Hasta cuántos tickers de la cartera se consultan (los de más valor).
  static const maxTickers = 25;

  /// Tickers de la cartera (sin repetir, normalizados), los de más valor
  /// primero.
  static List<String> heldByValue(AssistantToolContext ctx) {
    final values = <String, double>{};
    for (final v in ctx.summary?.valuations ?? const []) {
      if (v.marketValue <= 0) continue;
      final t = DiagnosisMath.normalizeSymbol(v.position.ticker);
      values[t] = (values[t] ?? 0) + v.marketValue;
    }
    final sorted =
        values.keys.toList()..sort((a, b) {
          final c = values[b]!.compareTo(values[a]!);
          return c != 0 ? c : a.compareTo(b);
        });
    return sorted.take(maxTickers).toList();
  }
}

// ------------------------------------------------------------------- B4

class GetPortfolioXrayTool implements DataTool {
  GetPortfolioXrayTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_portfolio_xray';

  /// Tope de la consulta a Yahoo (varios fondos en paralelo).
  static const fetchTimeout = Duration(seconds: 15);

  @override
  String get name => toolName;

  @override
  String get description =>
      "What is INSIDE the user's own funds/ETFs and what they cost: exposure "
      'per company (direct + through each fund), sectors, annual fee (TER) '
      'per fund and the estimated yearly cost. No arguments; own portfolio '
      'only. Use it for "what do my funds hold", "do I own the same stock '
      'twice", "how much do I pay in fees". Based on each fund\'s top 10 '
      'holdings. status: ok | empty (reason no_funds | no_positions) | failed.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };

  static const guide =
      'One or two short sentences using only numbers from this result. The '
      'app shows the card with every number, the coverage note and the cost '
      'note below your answer: do not list rows, do not add QaInfoList or any '
      'other data card, and do not repeat the card. Say the '
      "figures cover each fund's top 10 holdings. Never call anything "
      'expensive, cheap, high, low, excessive, duplicated, redundant or '
      'overexposed, and never say what to do. Compare only funds the user '
      'holds, as ordered data. If asked for a cheaper or better fund, answer '
      'with the meaning of: "I can\'t tell you which fund to pick; I can '
      'show the annual fee of each fund you hold."';

  static const emptyGuide =
      'There are no funds in the portfolio (or no positions): say it in one '
      'sentence and offer nothing else. No card is shown.';

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final locked = ctx.gate(PlanFeature.ownPortfolio, const []);
    if (locked != null) return locked;
    try {
      final tickers = InsightTools.heldByValue(ctx);
      final now = ctx.now;
      if (tickers.isEmpty) {
        return AnswerGuide.attach(
          PortfolioXray.empty(
            XrayEmptyReason.noPositions,
            asOf: now,
          ).toToolJson(),
          emptyGuide,
        );
      }
      final fetched = await ctx.data.etfHoldings
          .fetch(tickers)
          .timeout(fetchTimeout);
      final etfs = fetched['etfs'];
      final funds = <String, FundLook>{
        if (etfs is Map)
          for (final MapEntry(:key, :value) in etfs.entries)
            if (value is Map)
              '$key'.toUpperCase(): FundLook.fromJson(
                Map<String, Object?>.from(value),
              ),
      };
      if (funds.isEmpty && fetched['status'] == 'failed') {
        return {'status': 'failed', 'as_of': ctx.asOf};
      }
      final stocks = [
        for (final t in tickers)
          if (!funds.containsKey(t)) t,
      ];
      var sectors = const <String, String>{};
      if (funds.isNotEmpty && stocks.isNotEmpty) {
        try {
          final profiles = await ctx.data.profileClient
              .fetchProfiles(stocks)
              .timeout(const Duration(seconds: 10));
          sectors = SectorResolver.fromProfiles(stocks, profiles);
        } catch (_) {
          // Sin sector, la acción queda "Sin clasificar": no se adivina.
        }
      }
      final xray = PortfolioXrayBuilder.build(
        XrayInputs(
          valuations: ctx.summary?.valuations ?? const [],
          funds: funds,
          sectorByTicker: sectors,
          now: now,
        ),
      );
      if (xray.isEmpty) {
        return AnswerGuide.attach(xray.toToolJson(), emptyGuide);
      }
      ctx.xrayResult = xray;
      return AnswerGuide.attach(xray.toToolJson(), guide);
    } catch (_) {
      return {'status': 'failed', 'as_of': ctx.asOf};
    }
  }
}

// ------------------------------------------------------------------- B5

class GetDividendEstimateTool implements DataTool {
  GetDividendEstimateTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_dividend_estimate';

  static const fetchTimeout = Duration(seconds: 15);

  @override
  String get name => toolName;

  @override
  String get description =>
      "Estimated dividends over the next 12 months for the user's OWN "
      'holdings (what each paid in the last 12 months × what they hold now), '
      'plus upcoming ex-dividend dates. No arguments. Use it for "how much '
      'would my portfolio pay in dividends per year". For one ticker\'s '
      'yield use get_dividends. status: ok | empty | failed.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };

  static const guide =
      'One or two short sentences: "we estimate ... based on the last 12 '
      'months of payments", gross amounts, using only numbers from this '
      'result. The app shows the card with every number and the note below '
      'your answer: do not list rows. Never say "you will receive/collect", '
      '"they will pay you", "passive income" or "guaranteed"; dividends can '
      'change or stop. Mention an ex-dividend date only with the meaning of: '
      '"Whoever holds the stock before the ex-dividend date receives the '
      'next payment", never as an instruction. No ranking, and no '
      '"high/low/normal". Rows in other currencies stay outside the total: '
      'never convert them.';

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final locked = ctx.gate(PlanFeature.ownPortfolio, const []);
    if (locked != null) return locked;
    try {
      final tickers = InsightTools.heldByValue(ctx);
      final today = ctx.now;
      if (tickers.isEmpty) {
        return {
          'status': 'empty',
          'reason': 'no_positions',
          'as_of': InsightTools.day(today),
        };
      }
      final fetched = await ctx.data.dividends
          .fetch(tickers)
          .timeout(fetchTimeout);
      final raw = fetched['tickers'];
      final byTicker = <String, Map<String, Object?>>{
        if (raw is Map)
          for (final MapEntry(:key, :value) in raw.entries)
            if (value is Map) '$key': Map<String, Object?>.from(value),
      };
      if (fetched['status'] == 'failed') {
        return {'status': 'failed', 'as_of': ctx.asOf};
      }
      final estimate = DividendEstimateBuilder.build(
        DividendInputs(
          valuations: ctx.summary?.valuations ?? const [],
          byTicker: byTicker,
          today: today,
        ),
      );
      final json = estimate.toToolJson();
      if (json['status'] != 'ok') return json;
      ctx.dividendResult = estimate;
      return AnswerGuide.attach(json, guide);
    } catch (_) {
      return {'status': 'failed', 'as_of': ctx.asOf};
    }
  }
}

// ------------------------------------------------------------------ B3a

class SimulateHoldingChangeTool implements DataTool {
  SimulateHoldingChangeTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'simulate_holding_change';

  @override
  String get name => toolName;

  @override
  String get description =>
      'Shows how the weights of the user\'s portfolio would change if they '
      'ADD or SELL one holding, as the user asked: ticker, side (add | '
      'sell) and exactly one of amount_usd, quantity or fraction (sell '
      'only, 0-1). ONLY with a ticker the user wrote or named; never pick '
      'one, never suggest an amount. If either is missing, call it anyway '
      'and ask what the result says. Also use it when the user asks whether '
      'adding or selling a ticker THEY named is a good idea, to show the '
      'simulation instead of an opinion. One scenario per turn. status: ok '
      '| needs_input | invalid | locked | failed.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'ticker': {
        'type': 'string',
        'description': 'The ticker the user named, uppercase.',
      },
      'side': {
        'type': 'string',
        'enum': ['add', 'sell'],
      },
      'amount_usd': {'type': 'number', 'description': 'Dollars, as asked.'},
      'quantity': {'type': 'number', 'description': 'Shares, as asked.'},
      'fraction': {
        'type': 'number',
        'description': 'Share of the holding to sell, 0-1.',
      },
    },
    'required': ['ticker', 'side'],
    'additionalProperties': false,
  };

  static const tickerGuide =
      'The user has not named this ticker. Ask which asset they want to '
      'simulate with the meaning of: "Which asset do you want to simulate it '
      'with? Write it yourself." Do not propose, list or hint at any ticker.';

  static const amountGuide =
      'The amount is missing. Ask how much, in one short question. Do not '
      'suggest any figure or range.';

  static const okGuide =
      'One or two short sentences like "it would weigh X % (before Y %)", '
      'using only numbers from this result and no judgment (never '
      '"better/worse/improves/safer/more diversified"). The app shows the '
      'card with the weights and the note below your answer: do not list '
      'rows. If the user asked "is it a good idea?", start with the meaning '
      'of: "I can\'t tell you whether it suits you; I can show how your '
      'portfolio would look if you add {ticker}." Only this scenario: never '
      '"also try...", never "complete your plan", never mention registering '
      'or making the purchase or sale, and do not call propose_buy or '
      'propose_sell.';

  static const invalidGuide =
      'Say in one sentence why it cannot be simulated (reason) and stop. '
      'Do not suggest another amount or ticker.';

  Map<String, Object?> _needsInput(List<String> missing, {String? reason}) => {
    'status': 'needs_input',
    'missing': missing,
    if (reason != null) 'reason': reason,
    'as_of': ctx.asOf,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    try {
      final ticker =
          ToolArgs.tickers(
            {
              't': [args['ticker']],
            },
            key: 't',
            max: 1,
          ).firstOrNull;
      // O3.1: lo garantiza código. Un ticker que el usuario no escribió (ni
      // resolvió con un nombre suyo) no se simula, aunque el modelo lo pida.
      if (ticker == null || !ctx.userNamed(ticker)) {
        return AnswerGuide.attach(
          _needsInput(['ticker'], reason: 'ticker_not_user_named'),
          tickerGuide,
        );
      }
      final side = SimSide.fromWire(args['side']);
      if (side == null) return ToolArgs.invalid();

      final amount = ToolArgs.number(args, 'amount_usd');
      final quantity = ToolArgs.number(args, 'quantity');
      final fraction = ToolArgs.number(args, 'fraction');
      if (amount == null && quantity == null && fraction == null) {
        return AnswerGuide.attach(_needsInput(['amount']), amountGuide);
      }

      final valuations = ctx.summary?.valuations ?? const [];
      final held = [
        for (final v in valuations)
          if (DiagnosisMath.normalizeSymbol(v.position.ticker) ==
              DiagnosisMath.normalizeSymbol(ticker))
            v,
      ];
      final isHeld = held.any((v) => v.marketValue > 0);
      if (side == SimSide.sell && !isHeld) {
        return AnswerGuide.attach({
          'status': 'invalid',
          'reason': SimError.notHeld.wire,
          'as_of': ctx.asOf,
        }, invalidGuide);
      }

      // Precio: lo que tiene, de su cartera; un ticker ajeno, con el gating
      // de datos de mercado de hoy (incluida la consulta gratis de Free).
      double? price;
      if (isHeld) {
        price = held.firstWhere((v) => v.marketValue > 0).currentPrice;
      } else {
        if (!ctx.marketDataServed) {
          ctx.lockedReasons.add(PaywallReason.marketDataLocked);
          return ctx.withMarketGuide({
            'status': 'locked',
            'required_plan': 'premium',
            'as_of': ctx.asOf,
          });
        }
        final fetched = await ctx.data.quoteRepository.getCurrentPrice(ticker);
        price = fetched.fold<double?>((_) => null, (p) => p);
      }
      if (price == null || !price.isFinite || price <= 0) {
        return {'status': 'failed', 'reason': 'no_price', 'as_of': ctx.asOf};
      }

      final plan = await _plan();
      final outcome = HoldingChangeSimulator.run(
        SimInputs(
          valuations: valuations,
          ticker: ticker,
          side: side,
          amountUsd: amount,
          quantity: quantity,
          fraction: fraction,
          priceUsd: price,
          priceAsOf: ctx.now,
          // La app no sabe si el precio es de este instante: se avisa.
          priceDelayed: true,
          plan: plan,
        ),
      );
      final error = outcome.error;
      if (error != null) {
        return AnswerGuide.attach({
          'status': 'invalid',
          'reason': error.wire,
          'as_of': ctx.asOf,
        }, invalidGuide);
      }
      final result = outcome.result!;
      ctx.simulationResult = result;
      return AnswerGuide.attach({
        ...result.toToolJson(),
        'as_of': InsightTools.day(ctx.now),
      }, okGuide);
    } catch (_) {
      return {'status': 'failed', 'as_of': ctx.asOf};
    }
  }

  Future<AllocationPlan?> _plan() async {
    try {
      return await ctx.loadAllocationPlan?.call();
    } catch (_) {
      return null;
    }
  }
}

// ------------------------------------------------------------------ B3b

/// "Importá tu resumen": la tool no hace nada más que devolver `ok`. La app
/// agrega debajo de la respuesta el botón que abre el flujo de importación
/// (con su aviso y su vista previa). El archivo, el texto extraído y las
/// filas nunca entran en la conversación (O4).
class OfferStatementImportTool implements DataTool {
  OfferStatementImportTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'offer_statement_import';

  @override
  String get name => toolName;

  @override
  String get description =>
      'Offers a button to import positions from a broker statement, PDF or '
      'screenshot. Use it when the user wants to load many positions at once '
      'or says they have a statement or screenshot. No arguments; it only '
      'shows the button.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };

  static const guide =
      'One sentence inviting the user to tap the import button shown below '
      'your answer. Never ask them to paste, upload or describe the '
      'screenshot, the file or the positions in the chat.';

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async =>
      AnswerGuide.attach({'status': 'ok', 'as_of': ctx.asOf}, guide);
}

// ------------------------------------------------------------------- B2

/// "Tu rendimiento (por precio)" (tanda 3b). El cálculo es puro y vive en
/// `PricePerformanceBuilder`; acá solo se aplica el plan: el total (acumulado)
/// es de todos; la tasa anual y la comparación con el S&P 500 piden
/// `PlanFeature.benchmark` y, sin él, ni se baja la serie del índice.
///
/// No consume la consulta gratis de mercado: no tiene tickers de entrada y
/// solo mira la cartera del usuario. Un Free con la tasa bloqueada recibe
/// `status: ok` con `annual.status: locked` (el turno no se corta).
class GetPricePerformanceTool implements DataTool {
  GetPricePerformanceTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_price_performance';

  /// Tope del cálculo (precios de toda la cartera + la serie del S&P 500).
  static const loadTimeout = Duration(seconds: 25);

  @override
  String get name => toolName;

  @override
  String get description =>
      "Price-only performance of the user's OWN portfolio (no dividends, "
      'fees or taxes): cumulative result in USD and %, per position, and the '
      'annual rate with a price-index S&P 500 comparison when plan and '
      'history allow. No arguments. For "how much have I made". Say '
      '"price-only performance"; never call it "real" return or "how much '
      'you really made". status: ok | empty | failed; annual.status: ok | '
      'not_shown | locked.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };

  static const guide =
      'One or two short sentences with figures copied from this result, '
      'never recalculated or rounded differently. Say "price-only '
      'performance" ("por precio"). The app shows the card with every '
      'number, the coverage note and the disclaimer below your answer: do '
      'not list positions or repeat the card. If annual.sp500 exists, give '
      'it only as ordered data in the form "Your portfolio X % a year, S&P '
      '500 Y % a year, difference Z points", never with verbs such as beat, '
      'outperformed, lost to ("le ganaste", "superaste"), never "you could '
      'have", and no adjectives about the result ("good year"). If '
      'annual.status is not_shown, say only the meaning of: "there is less '
      'than a year of history, or too few purchases with a date, so no annual '
      'rate is shown" (use the reason). If annual.status is locked, say only '
      'the meaning of: "the annual rate and the comparison with the S&P 500 '
      'are in Premium", never that there is no data and never "find out if '
      'you beat it". Never project ("at this pace", "in 5 years").';

  static const emptyGuide =
      'There are no positions to measure: say it in one sentence and offer '
      'nothing else. No card is shown.';

  Map<String, Object?> _withDate(Map<String, dynamic> json) => {
    for (final e in json.entries) e.key: e.value,
    'as_of': json['as_of'] ?? InsightTools.day(ctx.now),
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final locked = ctx.gate(PlanFeature.ownPortfolio, const []);
    if (locked != null) return locked;
    final load = ctx.loadPricePerformance;
    if (load == null) return {'status': 'failed', 'as_of': ctx.asOf};
    try {
      final result = await load(
        annualAllowed: ctx.allows(PlanFeature.benchmark),
      ).timeout(loadTimeout);
      final json = _withDate(result.toToolJson());
      switch (result.status) {
        case PerfStatus.empty:
          return AnswerGuide.attach(json, emptyGuide);
        case PerfStatus.failed:
          return json;
        case PerfStatus.ok:
          ctx.pricePerformanceResult = result;
          return AnswerGuide.attach(json, guide);
      }
    } catch (_) {
      return {'status': 'failed', 'as_of': ctx.asOf};
    }
  }
}
