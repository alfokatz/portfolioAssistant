import 'dart:convert';
import 'package:portfolio_assistant/features/assistant/data/market_taste/market_taste_repository.dart';
import 'package:portfolio_assistant/features/assistant/data/market/news_provider.dart';

import 'package:dartz/dartz.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:portfolio_assistant/features/assistant/data/web/web_search_client.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/company_fundamentals.dart';
import 'package:portfolio_assistant/domain/entities/company_news_item.dart';
import 'package:portfolio_assistant/domain/entities/earnings_calendar_entry.dart';
import 'package:portfolio_assistant/domain/entities/earnings_report_result.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/entities/symbol_search_result.dart';
import 'package:portfolio_assistant/domain/managers/preferences_manager.dart';
import 'package:portfolio_assistant/domain/repositories/company_fundamentals_repository.dart';
import 'package:portfolio_assistant/domain/repositories/company_news_repository.dart';
import 'package:portfolio_assistant/domain/repositories/earnings_calendar_repository.dart';
import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/repositories/symbol_search_repository.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/yahoo_company_profile_client.dart';
import 'package:portfolio_assistant/features/assistant/data/market/company_ticker_resolver.dart';
import 'package:portfolio_assistant/features/assistant/data/market/earnings_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/dividend_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/etf_holdings_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/fundamentals_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/news_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/yahoo_proxy_client.dart';

/// Registra cada ticker pedido a Yahoo, para verificar que solo se piden
/// los datos que el modelo pidió.
class CountingQuoteRepository implements QuoteRepository {
  CountingQuoteRepository({this.failing = const {}});

  final Set<String> failing;
  final priceCalls = <String>[];
  final dailyCalls = <String>[];

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async {
    priceCalls.add(ticker);
    if (failing.contains(ticker)) return Left(HttpError(code: 'x'));
    return const Right(150);
  }

  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String ticker,
  ) async {
    dailyCalls.add(ticker);
    if (failing.contains(ticker)) return Left(HttpError(code: 'x'));
    final end = DateTime(2026, 9, 25);
    return Right([
      for (var i = 0; i < 400; i++)
        PriceCandle(
          date: end.subtract(Duration(days: 399 - i)),
          close: 100.0 + i / 10,
        ),
    ]);
  }

  @override
  Future<List<PriceCandle>> getIntradayCandles(String ticker) async => const [];
}

class FakeSymbolSearchRepository implements SymbolSearchRepository {
  FakeSymbolSearchRepository([this.results = const {}]);

  final Map<String, List<SymbolSearchResult>> results;
  final queries = <String>[];

  @override
  Future<Either<HttpError, List<SymbolSearchResult>>> search(
    String query,
  ) async {
    queries.add(query);
    return Right(results[query] ?? const []);
  }
}

class FakeCompanyNewsRepository implements CompanyNewsRepository {
  FakeCompanyNewsRepository({this.fail = false});

  final bool fail;
  final calls = <String>[];

  @override
  Future<Either<HttpError, List<CompanyNewsItem>>> getRecentNews(
    String ticker, {
    int limit = 3,
    DateTime? from,
    DateTime? to,
  }) async {
    calls.add(ticker);
    if (fail) return Left(HttpError(code: 'x'));
    return Right([
      CompanyNewsItem(
        ticker: ticker,
        headline: '$ticker headline',
        summary: 'summary',
        url: 'https://example.com',
        source: 'Reuters',
        publishedAt: DateTime.utc(2026, 9, 24),
      ),
    ]);
  }
}

class FakeEarningsCalendarRepository implements EarningsCalendarRepository {
  FakeEarningsCalendarRepository({this.next, this.latest, this.fail = false});

  final EarningsCalendarEntry? next;
  final EarningsReportResult? latest;
  final bool fail;
  final calls = <String>[];

  @override
  Future<Either<HttpError, EarningsCalendarEntry?>> getNextEarningsDate(
    String ticker,
  ) async {
    calls.add(ticker);
    return fail ? Left(HttpError(code: 'x')) : Right(next);
  }

  @override
  Future<Either<HttpError, EarningsReportResult?>> getLatestEarningsResult(
    String ticker,
  ) async => fail ? Left(HttpError(code: 'x')) : Right(latest);
}

class FakeCompanyFundamentalsRepository
    implements CompanyFundamentalsRepository {
  FakeCompanyFundamentalsRepository({this.data, this.fail = false});

  final CompanyFundamentals? data;
  final bool fail;
  final calls = <String>[];

  @override
  Future<Either<HttpError, CompanyFundamentals?>> getFundamentals(
    String ticker,
  ) async {
    calls.add(ticker);
    return fail ? Left(HttpError(code: 'x')) : Right(data);
  }
}

class FakePreferences implements PreferencesManager {
  ({String label, double targetAmount, String targetDate})? goal;
  double? monthly;

  @override
  Future<void> saveGoal({
    required String label,
    required double targetAmount,
    required String targetDate,
  }) async {
    goal = (label: label, targetAmount: targetAmount, targetDate: targetDate);
  }

  @override
  Future<({String label, double targetAmount, String targetDate})?>
  getSavedGoal() async => goal;

  @override
  Future<double?> getMonthlyContribution() async => monthly;

  @override
  Future<void> saveMonthlyContribution(double amount) async => monthly = amount;

  @override
  Future<String?> getToken() async => null;

  @override
  Future<void> saveToken({required String token}) async {}

  @override
  bool hasCompletedOnboarding() => true;

  @override
  Future<void> setOnboardingCompleted({required bool completed}) async {}
}

/// Perfiles de compañía fijos para tests (sin red). Un ticker que no está
/// en [profiles] vuelve `null`, como una falla de Yahoo.
class FakeProfileClient extends YahooCompanyProfileClient {
  FakeProfileClient([this.profiles = const {}]);

  final Map<String, YahooCompanyProfile> profiles;
  final requested = <String>[];

  @override
  Future<Map<String, YahooCompanyProfile?>> fetchProfiles(
    Iterable<String> tickers,
  ) async {
    requested.addAll(tickers);
    return {
      for (final t in tickers) t.toUpperCase(): profiles[t.toUpperCase()],
    };
  }
}

/// Proxy de Yahoo sin red: `quoteSummary` fijo por símbolo. Un símbolo que
/// no está en [results] es 404 (sin dato); uno en [failing], una falla.
class FakeYahooProxy extends YahooProxyClient {
  FakeYahooProxy({this.results = const {}, this.failing = const {}})
    : super(baseUrl: 'https://proxy.test', accessToken: () async => null);

  final Map<String, Map<String, dynamic>> results;
  final Set<String> failing;
  final requested = <String>[];

  @override
  Future<Map<String, dynamic>?> quoteSummary(
    String symbol,
    List<String> modules,
  ) async {
    requested.add(symbol);
    if (failing.contains(symbol)) {
      throw const YahooUnavailableException('http_502');
    }
    return results[symbol];
  }
}

/// Un `quoteSummary` de ETF como lo manda Yahoo (fracciones, {raw, fmt}).
Map<String, dynamic> etfQuoteSummary({
  String name = 'Financial Select Sector SPDR Fund',
  List<(String, String, double)> holdings = const [
    ('BRK-B', 'Berkshire Hathaway Inc Class B', 0.1205),
    ('JPM', 'JPMorgan Chase & Co', 0.1021),
    ('V', 'Visa Inc Class A', 0.0754),
  ],
}) => {
  'quoteType': {'quoteType': 'ETF', 'longName': name},
  'topHoldings': {
    'stockPosition': {'raw': 0.9989},
    'bondPosition': {'raw': 0.0},
    'holdings': [
      for (final (symbol, holdingName, pct) in holdings)
        {
          'symbol': symbol,
          'holdingName': holdingName,
          'holdingPercent': {'raw': pct, 'fmt': '${pct * 100}%'},
        },
    ],
    'sectorWeightings': [
      {
        'financial_services': {'raw': 0.8712},
      },
      {
        'technology': {'raw': 0.0},
      },
      {
        'realestate': {'raw': 0.0123},
      },
    ],
  },
  'fundProfile': {
    'family': 'SPDR State Street Global Advisors',
    'categoryName': 'Financial',
    'feesExpensesInvestment': {
      'annualReportExpenseRatio': {'raw': 0.0008},
    },
  },
  'summaryDetail': {
    'totalAssets': {'raw': 49500000000},
  },
};

AssistantDataSources fakeDataSources({
  QuoteRepository? quotes,
  FxRates fx = const NoFxRates(),
  FakePreferences? preferences,
  FakeSymbolSearchRepository? symbols,
  FakeCompanyNewsRepository? news,
  FakeEarningsCalendarRepository? earnings,
  FakeCompanyFundamentalsRepository? fundamentals,
  FakeProfileClient? profiles,
  FakeYahooProxy? yahoo,
  FakeYahooProxy? dividendYahoo,
  WebSearchClient? webSearch,
}) => AssistantDataSources(
  newsProvider: NewsProvider.legacy,
  quoteRepository: quotes ?? CountingQuoteRepository(),
  fx: fx,
  preferences: preferences ?? FakePreferences(),
  tickerResolver: CompanyTickerResolver(
    repository: symbols ?? FakeSymbolSearchRepository(),
  ),
  news: NewsFetcher(repository: news ?? FakeCompanyNewsRepository()),
  earnings: EarningsFetcher(
    repository: earnings ?? FakeEarningsCalendarRepository(),
  ),
  fundamentals: FundamentalsFetcher(
    repository: fundamentals ?? FakeCompanyFundamentalsRepository(),
  ),
  etfHoldings: EtfHoldingsFetcher(proxy: yahoo ?? FakeYahooProxy()),
  dividends: DividendFetcher(proxy: dividendYahoo ?? yahoo ?? FakeYahooProxy()),
  profileClient: profiles ?? FakeProfileClient(),
  webSearch: webSearch ?? FakeWebSearch(),
);

/// `web-search` sin red: responde lo que se le pasa (por defecto, el precio
/// de un producto con su fuente) y guarda las consultas.
class FakeWebSearch extends WebSearchClient {
  FakeWebSearch({Map<String, Object?>? result})
    : _result =
          result ??
          const {
            'status': 'ok',
            'answer':
                'La MacBook Neo cuesta 599 USD en EE. UU. en todos sus '
                'colores, incluido el rosa.',
            'sources': [
              {'title': 'Apple', 'url': 'https://www.apple.com/macbook-neo/'},
            ],
          },
      super(url: '');

  final Map<String, Object?> _result;
  final queries = <String>[];

  @override
  Future<Map<String, Object?>> search(String query) async {
    queries.add(query);
    return _result;
  }
}

/// Un `quoteSummary` con dividendos como lo manda Yahoo: ETFs con `yield`,
/// acciones con `dividendYield` (fracciones, {raw, fmt}).
Map<String, dynamic> dividendQuoteSummary({
  required String name,
  bool etf = true,
  double? yieldFraction,
  double? dividendRate,
  double price = 100,
}) => {
  'quoteType': {'quoteType': etf ? 'ETF' : 'EQUITY', 'longName': name},
  'summaryDetail': {
    'previousClose': {'raw': price},
    if (yieldFraction != null)
      etf ? 'yield' : 'dividendYield': {'raw': yieldFraction},
    if (dividendRate != null) 'dividendRate': {'raw': dividendRate},
    'exDividendDate': {'raw': 1790000000},
  },
};

PositionValuation valuation(String ticker, {double qty = 2}) =>
    PositionValuation(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: qty,
        purchasePrice: 100,
        purchaseDate: DateTime(2024, 1, 1),
      ),
      currentPrice: 150,
      marketValue: qty * 150,
      pnlAbsolute: qty * 50,
      pnlPercent: 50,
    );

/// Cartera de prueba: AAPL y NVDA en tenencia.
final heldSummary = PortfolioSummary(
  totalValue: 600,
  totalCostBasis: 400,
  totalPnlAbsolute: 200,
  totalPnlPercent: 50,
  valuations: [valuation('AAPL'), valuation('NVDA')],
);

// ---------------------------------------------------------------- OpenAI

/// Una respuesta guionada de Chat Completions.
Map<String, Object?> toolCallsReply(
  List<(String id, String name, Object args)> calls,
) => {
  'role': 'assistant',
  'content': null,
  'tool_calls': [
    for (final (id, name, args) in calls)
      {
        'id': id,
        'type': 'function',
        'function': {'name': name, 'arguments': jsonEncode(args)},
      },
  ],
};

Map<String, Object?> textReply(String text) => {
  'role': 'assistant',
  'content': text,
};

/// A2UI mínimo válido para [surfaceId] con un QaAnswerText.
String a2uiAnswer(String surfaceId, String text) =>
    '{"version":"v0.9","createSurface":{"surfaceId":"$surfaceId",'
    '"catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}}\n'
    '{"version":"v0.9","updateComponents":{"surfaceId":"$surfaceId",'
    '"components":[{"id":"root","component":"Column","children":["a"]},'
    '{"id":"a","component":"QaAnswerText","text":"$text"}]}}';

/// OpenAI falso a nivel HTTP: devuelve [script] en orden y guarda el body
/// de cada request — los tests afirman sobre lo que la app MANDÓ.
/// Rechazo tipado del proxy `ai-chat` (402 cuota, 429 tope diario…) como
/// paso de un [ScriptedOpenAi].
Map<String, Object?> proxyRejection(int status, String type) => {
  '__status': status,
  '__body': {
    'error': {'type': type, 'message': type},
  },
};

class ScriptedOpenAi {
  ScriptedOpenAi(this.script, {this.responseDelay = Duration.zero});

  /// Demora antes de cada respuesta (en el tiempo del test), para que se
  /// vea la espera de Porty sin depender de la velocidad de la máquina.
  final Duration responseDelay;

  final List<Map<String, Object?> Function(Map<String, dynamic> request)>
  script;
  final requests = <Map<String, dynamic>>[];

  late final http.Client client = MockClient((req) async {
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    requests.add(body);
    if (responseDelay > Duration.zero)
      await Future<void>.delayed(responseDelay);
    final index = requests.length - 1;
    if (index >= script.length) {
      return http.Response(
        jsonEncode({
          'error': {'message': 'unexpected request #$index'},
        }),
        500,
      );
    }
    final message = script[index](body);
    final status = message['__status'];
    if (status is int) {
      return http.Response(jsonEncode(message['__body']), status);
    }
    if (body['stream'] == true) {
      return http.Response(
        sseOf(message),
        200,
        headers: {'content-type': 'text/event-stream; charset=utf-8'},
      );
    }
    return http.Response(
      jsonEncode({
        'id': 'chatcmpl-$index',
        'object': 'chat.completion',
        'created': 1790000000,
        'model': 'gpt-4.1-mini',
        'system_fingerprint': 'fp',
        'choices': [
          {'index': 0, 'message': message, 'finish_reason': 'stop'},
        ],
        'usage': {
          'prompt_tokens': 10,
          'completion_tokens': 5,
          'total_tokens': 15,
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });

  /// [message] como lo manda OpenAI con `stream: true`: el texto en
  /// pedazos de [chunk] caracteres, cada tool call en dos (id y nombre,
  /// después los argumentos), el chunk de uso y `[DONE]`.
  static String sseOf(Map<String, Object?> message, {int chunk = 7}) {
    final events = <Map<String, Object?>>[];
    Map<String, Object?> delta(Map<String, Object?> d) => {
      'object': 'chat.completion.chunk',
      'choices': [
        {'index': 0, 'delta': d, 'finish_reason': null},
      ],
    };
    events.add(delta({'role': 'assistant', 'content': ''}));
    final content = message['content'];
    if (content is String) {
      for (var i = 0; i < content.length; i += chunk) {
        final end = i + chunk > content.length ? content.length : i + chunk;
        events.add(delta({'content': content.substring(i, end)}));
      }
    }
    final calls = message['tool_calls'];
    if (calls is List) {
      for (final (i, call) in calls.cast<Map>().indexed) {
        final function = call['function'] as Map;
        events.add(
          delta({
            'tool_calls': [
              {
                'index': i,
                'id': call['id'],
                'type': 'function',
                'function': {'name': function['name'], 'arguments': ''},
              },
            ],
          }),
        );
        events.add(
          delta({
            'tool_calls': [
              {
                'index': i,
                'function': {'arguments': function['arguments']},
              },
            ],
          }),
        );
      }
    }
    events.add({
      'object': 'chat.completion.chunk',
      'choices': <Object>[],
      'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
    });
    return [
      for (final e in events) 'data: ${jsonEncode(e)}\n\n',
      'data: [DONE]\n\n',
    ].join();
  }

  List<String> rolesOf(int request) => [
    for (final m in (requests[request]['messages'] as List).cast<Map>())
      m['role'] as String,
  ];
}

/// Las consultas de mercado gratis como las cuenta el servidor: [limit] por
/// mes, idempotentes por `turn_id`.
class FakeMarketTasteRepository implements MarketTasteRepository {
  FakeMarketTasteRepository({this.enabled = true, this.limit = 3, int used = 0})
    : _used = {for (var i = 0; i < used; i++) 'previous-turn-$i'};

  final bool enabled;
  final int limit;
  final Set<String> _used;

  var statusCalls = 0;

  /// (turn_id, tickers) de cada `consume`.
  final consumed = <(String, List<String>)>[];

  @override
  Future<MarketTasteStatus?> status() async {
    statusCalls++;
    return MarketTasteStatus(
      enabled: enabled,
      limit: limit,
      used: _used.length,
      remaining: limit - _used.length,
    );
  }

  @override
  Future<MarketTasteConsume> consume(
    String turnId,
    List<String> tickers,
  ) async {
    consumed.add((turnId, tickers));
    if (!enabled) return MarketTasteConsume.unavailable;
    if (!_used.contains(turnId)) {
      if (_used.length >= limit) return MarketTasteConsume.exhausted;
      _used.add(turnId);
    }
    return MarketTasteConsume(MarketTasteOutcome.granted, limit - _used.length);
  }
}
