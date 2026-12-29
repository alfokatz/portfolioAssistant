// El chat de Porty para las grabaciones de marketing
// (marketing_recordings_test.dart): la pantalla, las tools, las tarjetas y el
// chequeo de la respuesta son los de la app; lo que contesta el modelo está
// escrito acá, con la cartera de ejemplo.
import 'dart:convert';
import 'dart:math' as math;

import 'package:dartz/dartz.dart' show Either, Right;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/entities/company_fundamentals.dart';
import 'package:portfolio_assistant/domain/entities/company_news_item.dart';
import 'package:portfolio_assistant/domain/entities/earnings_calendar_entry.dart';
import 'package:portfolio_assistant/domain/entities/earnings_report_result.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/repositories/closed_position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/investor_profile_repository.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/use_cases/delete_positions_by_ticker_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_benchmark_comparison_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_closed_positions_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_portfolio_history_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_portfolio_summary_use_case.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_deps.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_openai_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/ai_proxy_client.dart';
import 'package:portfolio_assistant/features/investor_profile/providers/investor_profile_provider.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';

import '../features/assistant/fakes/assistant_fakes.dart';
import '../features/subscription/paywall_test_harness.dart' show FakeSession;

import 'marketing_english.dart';
import 'marketing_prices.dart';

/// Un turno: las tools que llama el modelo y lo que contesta. En [cards],
/// "{{clave}}" se reemplaza por ese campo del resultado de la última tool.
class ChatTurn {
  const ChatTurn(this.text, {this.cards = const [], this.calls = const []});

  /// Sin cifras propias: el chequeo de la app borra las que no salen de los
  /// datos del turno.
  final String text;
  final List<Map<String, Object?>> cards;
  final List<(String, Map<String, Object?>)> calls;
}

/// Lo que necesita el chat además de la suscripción (que ya pone la toma).
List<Override> chatOverrides({
  required PortfolioSummary summary,
  required List<ChatTurn> turns,
}) {
  final api = ScriptedOpenAi([
    for (final t in turns) ...[
      // Todas en una sola ronda, como las pide la app.
      if (t.calls.isNotEmpty)
        (_) => toolCallsReply([
          for (final (i, (name, args)) in t.calls.indexed)
            ('call_$i', name, args),
        ]),
      _answer(t),
    ],
  ], responseDelay: const Duration(milliseconds: 450));
  return [
    homeProvider.overrideWith((ref) => _LoadedHome(ref, summary)),
    getClosedPositionsUseCaseProvider.overrideWithValue(_NoClosedPositions()),
    investorProfileProvider.overrideWith(
      (ref) => InvestorProfileNotifier(
        repository: _Profile(),
        authService: FakeSession(),
      ),
    ),
    // El gráfico de precio pide su serie acá.
    quoteRepositoryProvider.overrideWithValue(_Prices(summary)),
    assistantDepsProvider.overrideWithValue(
      AssistantDeps(
        createService:
            () => AssistantOpenAiService(
              proxy: AiProxyConfig.fixed(
                Uri.parse('https://proxy.test'),
                'jwt-test',
              ),
              model: 'gpt-4.1-mini',
              httpClient: api.client,
            ),
        createData:
            () => fakeDataSources(
              quotes: _Prices(summary),
              news: _News(),
              fundamentals: FakeCompanyFundamentalsRepository(data: _msft),
              earnings: FakeEarningsCalendarRepository(
                next: EarningsCalendarEntry(
                  ticker: 'MSFT',
                  reportDate: DateTime(2027, 1, 27),
                  epsEstimate: 3.9,
                ),
                latest: EarningsReportResult(
                  ticker: 'MSFT',
                  reportDate: DateTime(2026, 10, 28),
                  epsActual: 3.8,
                  epsEstimate: 3.7,
                ),
              ),
            ),
      ),
    ),
  ];
}

String _textOf(Map m) {
  final content = m['content'];
  if (content is String) return content;
  return (content as List).map((c) => (c as Map)['text'] ?? '').join();
}

Map<String, Object?> Function(Map<String, dynamic>) _answer(ChatTurn turn) => (
  body,
) {
  final messages = (body['messages'] as List).cast<Map>();
  final id =
      RegExp(r'SURFACE_ID[^:]*: (\S+)')
          .firstMatch(_textOf(messages.lastWhere((m) => m['role'] == 'user')))!
          .group(1)!;
  final results = <String, Object?>{};
  for (final m in messages.where((m) => m['role'] == 'tool')) {
    final decoded = jsonDecode(_textOf(m));
    if (decoded is Map) results.addAll(decoded.cast<String, Object?>());
  }
  Object? fill(Object? v) => switch (v) {
    String s when s.startsWith('{{') => results[s.substring(2, s.length - 2)],
    Map m => {for (final e in m.entries) e.key: fill(e.value)},
    List l => [for (final x in l) fill(x)],
    _ => v,
  };
  final cards = [
    for (final (i, c) in turn.cards.indexed)
      {...(fill(loc(c))! as Map), 'id': 'c$i'},
  ];
  final update = jsonEncode({
    'version': 'v0.9',
    'updateComponents': {
      'surfaceId': id,
      'components': [
        {
          'id': 'root',
          'component': 'Column',
          'children': ['t', for (final c in cards) c['id']],
        },
        {'id': 't', 'component': 'QaAnswerText', 'text': loc(turn.text)},
        ...cards,
      ],
    },
  });
  return textReply(
    '{"version":"v0.9","createSurface":{"surfaceId":"$id",'
    '"catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}}\n'
    '$update',
  );
};

/// Titulares de ejemplo, los mismos de la sección Noticias.
class _News extends FakeCompanyNewsRepository {
  @override
  Future<Either<HttpError, List<CompanyNewsItem>>> getRecentNews(
    String ticker, {
    int limit = 3,
    DateTime? from,
    DateTime? to,
  }) async => Right([
    for (final (i, (title, summary)) in (_byTicker[ticker] ?? const []).indexed)
      CompanyNewsItem(
        ticker: ticker,
        headline: loc(title),
        summary: loc(summary),
        url: 'https://example.com/$ticker-$i',
        source: loc('Diario de ejemplo'),
        publishedAt: DateTime.now().subtract(Duration(days: i + 1)),
      ),
  ]);

  static const _byTicker = {
    'NVDA': [
      (
        'NVIDIA (NVDA) presentó un chip nuevo para inteligencia artificial',
        'Lo usan los centros de datos donde funcionan los programas de IA.',
      ),
      (
        'Más fábricas de autos eligen las computadoras de NVIDIA (NVDA)',
        'Las van a usar en modelos que salen el año que viene.',
      ),
    ],
    'MSFT': [
      (
        'Microsoft (MSFT) suma más funciones de IA a sus programas',
        'Llegan primero a las empresas que ya son clientes.',
      ),
    ],
  };
}

/// Números de ejemplo para el análisis de Microsoft.
final _msft = CompanyFundamentals(
  ticker: 'MSFT',
  companyName: 'Microsoft Corp',
  industry: loc('Tecnología'),
  peTTM: 32,
  netMarginTTM: 36,
  roeTTM: 33,
  dividendYieldIndicatedAnnual: .7,
  // El techo y el piso salen de la misma curva que dibuja el gráfico.
  week52High: 450 * _Prices.path('MSFT').skip(34).reduce(math.max),
  week52Low: 450 * _Prices.path('MSFT').skip(34).reduce(math.min),
);

class _Prices implements QuoteRepository {
  _Prices(this.summary);
  final PortfolioSummary summary;

  double _of(String ticker) => summary.valuations
      .where((v) => v.position.ticker == ticker)
      .map((v) => v.currentPrice)
      .firstWhere((_) => true, orElse: () => ticker == 'AAPL' ? 230 : 100);

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async =>
      Right(_of(ticker));

  /// Cómo se movió cada uno: semilla de la curva, cuánto se mueve por día, y
  /// lo que subió en el año, el mes, la semana y el último día (%). Semana y
  /// día son los que muestran el informe y "Hoy en tu cartera".
  static const _moves = {
    'NVDA': (15, .017, 32.0, 7.5, 5.0, 2.1),
    'MSFT': (85, .0095, 13.0, 2.8, 1.0, .9),
    'AAPL': (260, .012, 9.0, 2.0, 1.0, .2),
    'KO': (24, .007, 5.0, 1.0, -1.8, -.8),
  };

  /// Los últimos 400 días en proporción al precio de hoy.
  static List<double> path(String ticker) {
    final (seed, vol, year, month, week, day) =
        _moves[ticker] ?? (30, .008, 12.0, 1.5, 1.0, .2);
    double before(double percent) => 1 / (1 + percent / 100);
    return marketPath(
      seed: seed,
      vol: vol,
      knots: [
        (0, before(year * 1.05)),
        (34, before(year)),
        (369, before(month)),
        (392, before(week)),
        (398, before(day)),
        (399, 1),
      ],
    );
  }

  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String ticker,
  ) async {
    final now = DateTime.now();
    final path = _Prices.path(ticker);
    DateTime day(int i) => DateTime(now.year, now.month, now.day - 399 + i);
    return Right([
      // Sin fines de semana, como la bolsa. Hoy va siempre.
      for (var i = 0; i < 400; i++)
        if (i == 399 || day(i).weekday <= DateTime.friday)
          PriceCandle(date: day(i), close: _of(ticker) * path[i]),
    ]);
  }

  @override
  Future<List<PriceCandle>> getIntradayCandles(String ticker) async => const [];
}

class _Unused {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected call: ${invocation.memberName}');
}

class _Summary extends _Unused implements GetPortfolioSummaryUseCase {}

class _History extends _Unused implements GetPortfolioHistoryUseCase {}

class _Benchmark extends _Unused implements GetBenchmarkComparisonUseCase {}

class _Delete extends _Unused implements DeletePositionsByTickerUseCase {}

class _ClosedRepo extends _Unused implements ClosedPositionRepository {}

class _Profile extends _Unused implements InvestorProfileRepository {
  @override
  Future<InvestorProfile?> fetch() async => InvestorProfile(
    risk: RiskTolerance.moderate,
    horizon: InvestmentHorizon.long,
    objective: InvestmentObjective.growth,
    updatedAt: DateTime.now(),
  );
}

class _NoClosedPositions extends GetClosedPositionsUseCase {
  _NoClosedPositions() : super(repository: _ClosedRepo());

  @override
  Future<Either<HttpError, List<ClosedPosition>>> call({void params}) async =>
      const Right([]);
}

/// El chat lee la cartera de la Home: la de ejemplo de los videos.
class _LoadedHome extends HomeProvider {
  _LoadedHome(Ref ref, PortfolioSummary summary)
    : super(
        ref: ref,
        getPortfolioSummaryUseCase: _Summary(),
        getPortfolioHistoryUseCase: _History(),
        getBenchmarkComparisonUseCase: _Benchmark(),
        deletePositionsByTickerUseCase: _Delete(),
        getClosedPositionsUseCase: _NoClosedPositions(),
      ) {
    state = HomeState(summary: summary);
  }
}
