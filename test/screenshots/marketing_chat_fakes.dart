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
      for (final (i, (name, args)) in t.calls.indexed)
        (_) => toolCallsReply([('call_$i', name, args)]),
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
        createData: () => fakeDataSources(quotes: _Prices(summary)),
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
      {...(fill(c)! as Map), 'id': 'c$i'},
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
        {'id': 't', 'component': 'QaAnswerText', 'text': turn.text},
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

class _Prices implements QuoteRepository {
  _Prices(this.summary);
  final PortfolioSummary summary;

  double _of(String ticker) => summary.valuations
      .where((v) => v.position.ticker == ticker)
      .map((v) => v.currentPrice)
      .firstWhere((_) => true, orElse: () => 100);

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String ticker) async =>
      Right(_of(ticker));

  /// Lo que se movió cada uno en la semana y en el último día (%): los
  /// mismos números que muestran el informe y "Hoy en tu cartera".
  static const _moves = {'NVDA': (5.0, 2.1), 'KO': (-1.8, -.8)};

  /// El día [i] (0 a 399) en proporción al precio de hoy: sube de a poco,
  /// con altibajos, hasta la última semana.
  static double _path(String ticker, int i) {
    if (i == 399) return 1;
    final (week, day) = _moves[ticker] ?? (1.0, .2);
    final start = 1 / (1 + week / 100), yesterday = 1 / (1 + day / 100);
    if (i >= 392) {
      final k = (i - 392) / 6;
      return start + (yesterday - start) * k + .004 * math.sin(k * math.pi * 2);
    }
    final left = 392 - i;
    return start *
        (1 -
            .10 * left / 392 -
            .02 * math.min(1, left / 24) +
            .006 * math.sin(left * .9) +
            .007 * math.sin(left * .37));
  }

  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String ticker,
  ) async {
    final now = DateTime.now();
    return Right([
      for (var i = 0; i < 400; i++)
        PriceCandle(
          date: DateTime(now.year, now.month, now.day - 399 + i),
          close: _of(ticker) * _path(ticker, i),
        ),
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
