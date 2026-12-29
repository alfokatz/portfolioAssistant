import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/assistant/data/market/news_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/ticker_quote_builder.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

const _tickersSchema = {
  'type': 'array',
  'description': 'US stock tickers, uppercase (e.g. ["AAPL"]). 1 to 3.',
  'items': {'type': 'string'},
  'minItems': 1,
  'maxItems': 3,
};

const _tickersParams = {
  'type': 'object',
  'properties': {'tickers': _tickersSchema},
  'required': ['tickers'],
  'additionalProperties': false,
};

/// Precio actual y variación por período. Tickers en cartera: todos los
/// planes; ajenos: Premium o Gold.
class GetQuoteTool implements DataTool {
  GetQuoteTool(this.ctx);

  final AssistantToolContext ctx;

  @override
  String get name => 'get_quote';

  @override
  String get description =>
      'Current price and % change per period (day, week, month, quarter, '
      'year) for 1-3 US tickers, plus whether a price chart is available and, '
      'for tickers the user holds, their portfolio weight. Use it for any '
      'question about the price, move or evolution of a ticker, including '
      '"why did it move". For the market in general ("¿cómo está el '
      'mercado?") use SPY as the reference. Do NOT call it for conceptual '
      'questions that only use a ticker as an example ("¿qué es un ETF, '
      'como SPY?").';

  @override
  Map<String, Object?> get parameters => _tickersParams;

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final tickers = ToolArgs.tickers(args);
    if (tickers.isEmpty) return ToolArgs.invalid();

    final quotes = await Future.wait(
      tickers.map((ticker) async {
        final held = ctx.heldTickers.contains(ticker);
        if (!held && !ctx.marketDataServed) {
          ctx.lockedReasons.add(PaywallReason.marketDataLocked);
          return <String, Object?>{
            'held': false,
            'status': 'locked',
            'required_plan': 'premium',
          };
        }
        final entry = await TickerQuoteBuilder.build(
          ticker: ticker,
          quoteRepository: ctx.data.quoteRepository,
        );
        return <String, Object?>{
          'held': held,
          ...entry,
          if (held) 'weight_pct': _weightPct(ticker),
        };
      }),
    );

    final byTicker = {
      for (var i = 0; i < tickers.length; i++) tickers[i]: quotes[i],
    };
    final statuses = [for (final q in quotes) q['status'] ?? 'ok'];
    final result = <String, Object?>{
      'status':
          statuses.every((s) => s == 'locked')
              ? 'locked'
              : quotes.any((q) => q['fetch_ok'] == true)
              ? 'ok'
              : 'failed',
      'as_of': ctx.asOf,
      'tickers': byTicker,
    };
    return statuses.contains('locked') ? ctx.withMarketGuide(result) : result;
  }

  double? _weightPct(String ticker) {
    final summary = ctx.summary;
    if (summary == null || summary.totalValue <= 0) return null;
    for (final v in summary.valuations) {
      if (v.position.ticker.toUpperCase() == ticker) {
        return double.parse(
          (v.marketValue / summary.totalValue * 100).toStringAsFixed(2),
        );
      }
    }
    return null;
  }
}

/// Nombre de empresa → ticker (Finnhub `/search`).
class SearchSymbolTool implements DataTool {
  SearchSymbolTool(this.ctx);

  final AssistantToolContext ctx;

  @override
  String get name => 'search_symbol';

  @override
  String get description =>
      'Finds the US ticker for a company NAME ("Apple", "Nvidia", "Mercado '
      'Libre"). Use it ONLY when the user names a company and no ticker is '
      'known from the message or the conversation. Never for greetings, '
      'thanks, single common words, or financial acronyms (ROE, EPS, ETF). '
      'Returns resolved (one ticker), ambiguous (2-4 candidates: ask the user '
      'which one, never guess) or not_found.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'query': {
        'type': 'string',
        'description': 'The company name as the user wrote it.',
      },
    },
    'required': ['query'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final query = ToolArgs.string(args, 'query');
    if (query == null) return ToolArgs.invalid();
    final resolution = await ctx.data.tickerResolver.resolve(query);
    final matches = resolution.matches;
    if (resolution.ticker != null) {
      // B3: de acá puede salir un ticker "nombrado por el usuario" si la
      // consulta la escribió él (`UserNamedTickers`).
      ctx.symbolSearches.add(
        SymbolSearch(query: query, ticker: resolution.ticker!),
      );
      return {'status': 'resolved', 'ticker': resolution.ticker};
    }
    if (matches != null && matches.isNotEmpty) {
      return {
        'status': 'ambiguous',
        'matches': [
          for (final m in matches)
            {'symbol': m.symbol, 'description': m.description},
        ],
      };
    }
    return {'status': 'not_found'};
  }
}

/// Valuación, rentabilidad y dividendo (Gold). Legacy: Finnhub; v2: SEC
/// EDGAR + precio actual.
class GetFundamentalsTool implements DataTool {
  GetFundamentalsTool(this.ctx);

  final AssistantToolContext ctx;

  @override
  String get name => 'get_fundamentals';

  @override
  String get description => ctx.secData ? _secDescription : _legacyDescription;

  static const _legacyDescription =
      'Company fundamentals for 1-3 tickers: company_name, industry, '
      'market_capitalization (millions of USD), shares_outstanding (millions), '
      'pe_ttm, forward_pe, pb, ps_ttm, ev_ebitda_ttm, peg_ttm, beta, roe_ttm, '
      'roa_ttm (%), gross/operating/net_margin_ttm (%), eps_ttm, '
      'eps_growth_ttm_yoy (%), dividend_yield_indicated_annual (ALREADY in %, '
      'e.g. 0.51 = 0,51% — never multiply by 100), dividend_per_share_ttm, '
      'payout_ratio_ttm (%), week_52_high/low, week_52_price_return_daily '
      '(%), average_volume_10_day (millions). Use it for valuation, margins, '
      'dividend, beta, market cap or "fundamentals de X". status: ok | empty '
      '(no data) | failed (could not fetch now) | locked (not in the plan).';

  static const _secDescription =
      'Company fundamentals for 1-3 tickers, from the company\'s own SEC '
      'filings (source SEC EDGAR; data in English — answer in the user\'s '
      'language): company_name, industry, currency, data_period_end, '
      'ttm_basis (last_4_quarters | last_fiscal_year), revenue_ttm_millions, '
      'revenue_growth_ttm_yoy (%), net_income_ttm_millions, eps_ttm, '
      'eps_growth_ttm_yoy (%), gross/operating/net_margin_ttm (%), roe_ttm, '
      'roa_ttm (%), long_term_debt_millions, cash_millions, '
      'shares_outstanding (millions), dividend_per_share_ttm; and, only when '
      'the company reports in USD, computed with the current price: '
      'market_capitalization (millions of USD), pe_ttm, ps_ttm, pb, '
      'ev_ebitda_ttm, dividend_yield_indicated_annual (ALREADY in %, never '
      'multiply by 100), payout_ratio_ttm (%); week_52_high/low (daily '
      'closes). NOT available: forward P/E, PEG, beta — never invent them. '
      'Tickers in not_in_sec do not file with the SEC (say there is no data). '
      'Use it for valuation, margins, growth, debt, dividend or '
      '"fundamentals de X". status: ok | empty | failed | locked.';

  @override
  Map<String, Object?> get parameters => _tickersParams;

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final tickers = ToolArgs.tickers(args);
    if (tickers.isEmpty) return ToolArgs.invalid();
    final locked = ctx.gate(PlanFeature.fundamentals, tickers);
    if (locked != null) return locked;
    final source = await ctx.data.fundamentals();
    return ctx.courtesyTag({...await source.fetch(tickers), 'as_of': ctx.asOf});
  }
}

/// Próximo reporte y último resultado (Gold). Legacy: Finnhub (calendario
/// y consenso); v2: SEC EDGAR (comunicado de resultados, fecha estimada,
/// sin consenso).
class GetEarningsTool implements DataTool {
  GetEarningsTool(this.ctx);

  final AssistantToolContext ctx;

  @override
  String get name => 'get_earnings';

  @override
  String get description => ctx.secData ? _secDescription : _legacyDescription;

  static const _legacyDescription =
      'Earnings for 1-3 tickers: next_report (date ISO, date_label, '
      'fiscal_period_label, timing_label?, eps_estimate = market CONSENSUS '
      'for the upcoming report, may be absent), latest_result (last '
      'reported quarter: report_date_label? or fiscal_period_label, '
      'eps_actual, eps_estimate, surprise_pct, beat) and history (up to 4 '
      'reported quarters, OLDEST first: fiscal_period_label, eps_actual, '
      'eps_estimate, surprise_pct, beat). Use it for "¿cuándo reporta X?", '
      'expected earnings / EPS consensus, or how the last report(s) went. '
      'status: ok | empty | failed | locked.';

  static const _secDescription =
      'Earnings for 1-3 tickers, from SEC filings (source SEC EDGAR; data and '
      'press release in English — answer in the user\'s language): '
      'next_report {date, date_label, estimated: true} is an ESTIMATE from '
      'the company\'s past reporting calendar, never a confirmed date — '
      'always say it is estimated; latest_result (last reported quarter: '
      'fiscal_period_label, report_date_label, eps_actual, eps_yoy_pct, '
      'revenue_millions, revenue_yoy_pct, net_income_millions); history (up '
      'to 4 quarters, OLDEST first, same fields); annual (companies without '
      'quarterly data); press_release.text (the company\'s own earnings '
      'release, truncated: summarize it, quote figures only from it or the '
      'fields). There is NO analyst consensus here: never say a result beat '
      'or missed expectations. If the user needs the confirmed date or the '
      'consensus, call get_news with a `question`. Tickers in not_in_sec do '
      'not file with the SEC. Use it for "¿cuándo reporta X?" or how the '
      'last report(s) went. status: ok | empty | failed | locked.';

  @override
  Map<String, Object?> get parameters => _tickersParams;

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final tickers = ToolArgs.tickers(args);
    if (tickers.isEmpty) return ToolArgs.invalid();
    final locked = ctx.gate(PlanFeature.earnings, tickers);
    if (locked != null) return locked;
    final source = await ctx.data.earnings();
    return ctx.courtesyTag({...await source.fetch(tickers), 'as_of': ctx.asOf});
  }
}

/// Titulares recientes (Gold). v2: titulares de GDELT (medios permitidos) +
/// contexto con citas de la búsqueda web del servidor.
class GetNewsTool implements SlowDataTool {
  GetNewsTool(this.ctx, {this.contextTimeout = defaultContextTimeout});

  final AssistantToolContext ctx;

  /// v2: la búsqueda web del servidor (gpt-5-mini, que busca al menos dos
  /// veces: hoy/ayer y la semana) puede tardar más de 20 s; el servidor la
  /// corta a los 25 (`news-context` `timeoutMs`). La app espera un poco más
  /// que eso: antes cortaba la tool entera a los 22 s y se perdían la
  /// búsqueda Y los titulares que ya habían llegado ("la búsqueda de
  /// noticias falló", NVDA, 2026-11-13). Este tope tiene que quedar por
  /// encima de [contextTimeout].
  @override
  Duration get timeout =>
      ctx.secData ? const Duration(seconds: 32) : const Duration(seconds: 8);

  /// Tope propio de la búsqueda con contexto: si no llega, la tool
  /// responde igual con los titulares.
  static const defaultContextTimeout = Duration(seconds: 28);
  final Duration contextTimeout;

  static const headlinesTimeout = Duration(seconds: 10);

  @override
  String get name => 'get_news';

  @override
  String get description =>
      ctx.secData ? _contextDescription : _legacyDescription;

  static const _legacyDescription =
      'Up to 3 of the most relevant real headlines (last 7-14 days, reputable '
      'outlets first) for 1-3 tickers: ticker, title, snippet (may be empty), '
      'url (copy it verbatim into the widget: the app uses it '
      'for the image and link), source, published_at. Use it when the user asks '
      'for news, or asks WHY a ticker moved (the only allowed source of '
      'causes). status: ok | empty (no recent news) | failed | locked.';

  /// v2: "¿por qué se movió mi cartera?" pide las que más movieron, en UNA
  /// búsqueda (una por turno): con 3 quedaba afuera media cartera.
  static const maxContextTickers = 5;

  static const _contextDescription =
      'News for 1-5 tickers (for the whole portfolio: its biggest movers, '
      'in ONE call). news: up to 3 recent headlines from reputable '
      'outlets (ticker, title, url — copy it verbatim into the widget —, '
      'source, published_at; snippet is empty). context: {summary: short '
      'sentences on what happened in the last 7 days and why it matters, '
      'each starting with its ticker (several tickers) and date, from a web '
      'search restricted to reputable outlets; sources: [{title, '
      'url, source}]} — the app shows the sources as links, never paste '
      'URLs in your text. Use it when the user asks for news, or asks WHY a '
      'ticker moved (the only allowed source of causes: base the "why" on '
      'context.summary). Optional question: one specific question about '
      'recent facts no other tool has (the CONFIRMED date of the next '
      'earnings report, the analysts\' consensus, a recent event), answered '
      'from the web with sources. At most ONE call per turn. status: ok | '
      'empty | failed | locked; context.status limit = no more web searches '
      'now (answer with the headlines).';

  @override
  Map<String, Object?> get parameters =>
      ctx.secData
          ? const {
            'type': 'object',
            'properties': {
              'tickers': {
                'type': 'array',
                'description':
                    'US stock or ETF tickers, uppercase (e.g. ["AAPL"]). 1 '
                    'to 5.',
                'items': {'type': 'string'},
                'minItems': 1,
                'maxItems': maxContextTickers,
              },
              'question': {
                'type': 'string',
                'description':
                    'Optional. A specific question about recent facts '
                    '("When does NVDA report next?").',
              },
            },
            'required': ['tickers'],
            'additionalProperties': false,
          }
          : _tickersParams;

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    var tickers = ToolArgs.tickers(
      args,
      max: ctx.secData ? maxContextTickers : 3,
    );
    if (tickers.isEmpty) return ToolArgs.invalid();

    // Spec 2026-11-05 §3.4: Gold (o la cortesía) todo; Premium solo lo que
    // tiene en cartera; Free nada.
    var lockedTickers = const <String>[];
    if (!ctx.allows(PlanFeature.news) && !ctx.courtesyCovers(tickers)) {
      // Sin v2 no hay fuente permitida para noticias de cartera: Gold.
      if (!ctx.secData) return ctx.lockedFeature(PlanFeature.news);
      final held = [
        for (final t in tickers)
          if (ctx.heldTickers.contains(t)) t,
      ];
      final others = [
        for (final t in tickers)
          if (!ctx.heldTickers.contains(t)) t,
      ];
      if (!ctx.allows(PlanFeature.heldNews)) {
        return ctx.lockedFeature(
          held.isNotEmpty ? PlanFeature.heldNews : PlanFeature.news,
        );
      }
      if (held.isEmpty) {
        // Premium pidió noticias de algo que no tiene: no corta el turno, la
        // app agrega el bloque de Gold (`chat_news_not_held`).
        ctx.lockedFeatures.add(PlanFeature.news);
        return {
          ...ctx.locked(
            ctx.requiredPlanFor(PlanFeature.news),
            PaywallReason.goldRequired,
          ),
          'reason': notHeldReason,
        };
      }
      tickers = held;
      lockedTickers = others;
    }

    // B1: si Porty ya juntó los titulares de este ticker en un aviso de las
    // últimas 48 h ("lo que se publicó"), se muestran esos y no se busca en
    // la web otra vez.
    final collected = await _alreadyCollected(tickers);
    if (collected != null) return ctx.courtesyTag(collected);

    final news = await ctx.data.news();
    if (!ctx.secData) {
      return ctx.courtesyTag({...await news.fetch(tickers), 'as_of': ctx.asOf});
    }

    final question = ToolArgs.string(args, 'question');
    // GDELT admite un pedido cada ~5 s para todo Porty: si tarda, los
    // titulares faltan pero el contexto con citas llega igual.
    final headlinesF = news
        .fetch(tickers)
        .timeout(
          headlinesTimeout,
          onTimeout: () => const {'status': 'failed', 'news': []},
        );
    Map<String, Object?> context;
    if (ctx.newsContextCalls >= 1) {
      context = const {'status': 'limit', 'reason': 'turn_limit'};
    } else {
      ctx.newsContextCalls++;
      context = await _context(news, tickers, question).timeout(
        contextTimeout,
        onTimeout: () => const {'status': 'failed', 'reason': 'timeout'},
      );
    }
    final headlines = await headlinesF;
    final ok = headlines['status'] == 'ok' || context['status'] == 'ok';
    var result = <String, Object?>{
      ...headlines,
      'status':
          ok
              ? 'ok'
              : context['status'] == 'locked'
              ? 'locked'
              : context['status'] == 'empty' || headlines['status'] == 'empty'
              ? 'empty'
              : 'failed',
      'context': context,
      'as_of': ctx.asOf,
    };
    // Tope mensual de búsquedas con citas: es de costo, no una oferta de
    // plan (sin paywall). Responde con los titulares.
    if (context['reason'] == monthlyLimitReason) {
      result = AnswerGuide.attach(result, monthlyLimitGuide);
    } else if (context['status'] == 'failed' && headlines['status'] == 'ok') {
      result = AnswerGuide.attach(result, contextFailedGuide);
    } else if (!ok &&
        result['status'] == 'empty' &&
        (context['status'] == 'failed' || headlines['status'] == 'failed')) {
      result = AnswerGuide.attach(result, partialEmptyGuide);
    }
    if (lockedTickers.isNotEmpty) {
      ctx.lockedFeatures.add(PlanFeature.news);
      result = {
        ...result,
        'locked_tickers': lockedTickers,
        'required_plan': ctx.requiredPlanFor(PlanFeature.news),
      };
      // La guía de tickers bloqueados no pisa la del tope mensual.
      final current = result[AnswerGuide.key];
      result = AnswerGuide.attach(
        result,
        current == null ? lockedTickersGuide : '$current $lockedTickersGuide',
      );
    }
    return ctx.courtesyTag(result);
  }

  Future<Map<String, Object?>?> _alreadyCollected(List<String> tickers) async {
    final load = ctx.loadWhyMovedHeadlines;
    if (load == null || tickers.length != 1) return null;
    try {
      final headlines = await load(tickers.single);
      if (headlines == null) return null;
      return AnswerGuide.attach({
        'status': headlines.isEmpty ? 'empty' : 'ok',
        'news': headlines,
        'context': const {'status': 'skipped', 'reason': 'already_collected'},
        'as_of': ctx.asOf,
      }, whyMovedGuide);
    } catch (_) {
      return null;
    }
  }

  /// B1: titulares ya juntados en un aviso `why_moved`.
  static const whyMovedGuide =
      'These are the headlines Porty already collected for this move. Show '
      'them as published, one per line: "According to {source}, {time}: '
      '«{title}»", copying url verbatim. Never state a cause in your own '
      'voice, never say a headline explains the move, never judge the move '
      'or reassure. With no headlines, say with the meaning of: "We did not '
      'find a headline that explains the move." Do not search again.';

  Future<Map<String, Object?>> _context(
    NewsFetcher news,
    List<String> tickers,
    String? question,
  ) async {
    final found = await Future.wait(tickers.map(news.companyName));
    final names = <String, String>{
      for (var i = 0; i < tickers.length; i++)
        if (found[i] != null) tickers[i]: found[i]!,
    };
    return ctx.data.newsContext.fetch(
      tickers,
      names: names,
      question: question,
      // El resumen viene en el idioma de la pregunta (o el de la app).
      lang: AppLanguage.detect(question ?? '', fallback: ctx.appLanguage),
    );
  }

  /// La búsqueda con contexto no terminó pero hay titulares: que responda
  /// con ellos en vez de decir que "la búsqueda falló".
  static const contextFailedGuide =
      'The source-backed web search did not finish, but the headlines in '
      'news are real: if they cover the question, answer from them (titles '
      'only, no invented details) and say in one short clause that you only '
      'saw the headlines. Only if they do not cover it, say you could not '
      'find it right now.';

  /// Una fuente no trajo nada y la otra no contestó: no se puede afirmar que
  /// no haya noticias (META, 2026-12-29: había, y Porty dijo que no).
  static const partialEmptyGuide =
      'One of the news sources did not respond, so do NOT say there is no '
      'news. Say in one sentence that you could not find any right now '
      'because a source did not respond, and to try again in a few minutes. '
      'Do not answer with a price chart instead.';

  /// `reason` del `locked` de un ticker que Premium no tiene en cartera.
  static const notHeldReason = 'not_held';

  /// `context.reason` cuando se agotó el tope mensual de búsquedas.
  static const monthlyLimitReason = 'monthly_limit';

  static const monthlyLimitGuide =
      "This month's source-backed searches are used up; they come back on "
      'the 1st. Say it in one short clause; answer from the headlines; do '
      'not mention plans.';

  static const lockedTickersGuide =
      'News for locked_tickers needs Gold: say it in one clause, never '
      'invent.';
}

/// Qué tiene adentro un ETF o fondo (10 posiciones principales, sectores,
/// clase de activo, costo). Como el precio: ETFs en cartera, todos los
/// planes; ajenos, Premium o Gold.
class GetEtfHoldingsTool implements DataTool {
  GetEtfHoldingsTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_etf_holdings';

  @override
  String get name => toolName;

  @override
  String get description =>
      'What an ETF or mutual fund holds, for 1-3 fund tickers: fund_name, '
      'fund_family, category, expense_ratio_pct, total_assets_usd, '
      'top_holdings (its 10 largest positions: symbol, name, weight_pct — '
      'NOT the full portfolio), top_holdings_weight_pct (their combined '
      'weight), sectors (sector already in Spanish, weight_pct, largest '
      'first), stock/bond/cash_position_pct. All percentages are ALREADY in '
      '%. Use it for "¿qué acciones tiene XLF?", "¿en qué invierte VOO?", '
      '"¿cuánto pesa Apple en QQQ?", sector exposure or overlap between '
      'funds. Tickers in not_funds are stocks (no holdings to show). '
      'status: ok | empty | failed | locked.';

  @override
  Map<String, Object?> get parameters => _tickersParams;

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final tickers = ToolArgs.tickers(args);
    if (tickers.isEmpty) return ToolArgs.invalid();
    final allowed = [
      for (final t in tickers)
        if (ctx.marketDataServed || ctx.heldTickers.contains(t)) t,
    ];
    if (allowed.isEmpty) {
      return ctx.withMarketGuide(ctx.lockedFeature(PlanFeature.marketData));
    }
    final lockedTickers = [
      for (final t in tickers)
        if (!allowed.contains(t)) t,
    ];
    if (lockedTickers.isNotEmpty) {
      ctx.lockedReasons.add(PaywallReason.marketDataLocked);
    }
    final result = <String, Object?>{
      ...await ctx.data.etfHoldings.fetch(allowed),
      if (lockedTickers.isNotEmpty) ...{
        'locked_tickers': lockedTickers,
        'required_plan': ctx.requiredPlanFor(PlanFeature.marketData),
      },
      'as_of': ctx.asOf,
    };
    return lockedTickers.isEmpty ? result : ctx.withMarketGuide(result);
  }
}

/// Dividendos de acciones Y ETFs (Yahoo): rendimiento, pago anual por
/// acción, fecha ex-dividendo. Tickers en cartera: todos los planes;
/// ajenos: Premium o Gold (como el precio).
class GetDividendsTool implements DataTool {
  GetDividendsTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_dividends';

  @override
  String get name => toolName;

  @override
  String get description =>
      'Dividend data for 1-6 US stocks or ETFs (Yahoo): kind (etf|stock), '
      'name, price, dividend_yield_pct (ALREADY in %, 0 = pays none), '
      'dividend_per_share_annual, payout_ratio_pct, five_year_avg_yield_pct, '
      'ex_dividend_date. Use it for ANY dividend or yield question ("¿cuánto '
      'paga de dividendos?", "¿qué rendimiento tiene SCHD?"), also for ETFs '
      '— never say a dividend is unavailable without calling it.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'tickers': {
        'type': 'array',
        'description': 'US stock or ETF tickers, uppercase. 1 to 6.',
        'items': {'type': 'string'},
        'minItems': 1,
        'maxItems': 6,
      },
    },
    'required': ['tickers'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    final tickers = ToolArgs.tickers(args, max: 6);
    if (tickers.isEmpty) return ToolArgs.invalid();
    final allowed = [
      for (final t in tickers)
        if (ctx.heldTickers.contains(t) || ctx.marketDataServed) t,
    ];
    final locked = [
      for (final t in tickers)
        if (!allowed.contains(t)) t,
    ];
    if (locked.isNotEmpty) {
      ctx.lockedReasons.add(PaywallReason.marketDataLocked);
    }
    if (allowed.isEmpty) {
      return ctx.withMarketGuide({
        'status': 'locked',
        'required_plan': 'premium',
      });
    }
    final fetched = await ctx.data.dividends.fetch(allowed);
    final result = <String, Object?>{
      ...fetched,
      'as_of': ctx.asOf,
      if (locked.isNotEmpty) 'locked_tickers': locked,
    };
    return locked.isEmpty ? result : ctx.withMarketGuide(result);
  }
}
