// La tool get_price_performance (tanda 3b, B2): gating por plan (el total es
// de todos; la tasa anual y el S&P 500 piden `benchmark`), todos los status,
// la tarjeta fuera del catálogo y la regla de nombre ("por precio", O1).
// Sin red. Correr: flutter test test/features/assistant/tools/price_performance_tool_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';
import 'package:portfolio_assistant/features/assistant/tools/insight_tools.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';

import '../fakes/assistant_fakes.dart';

final _now = DateTime(2026, 12, 9);

Position _lot(String ticker, double qty, double price, int daysAgo) => Position(
  id: '$ticker-$daysAgo',
  ticker: ticker,
  quantity: qty,
  purchasePrice: price,
  purchaseDate: _now.subtract(Duration(days: daysAgo)),
  purchaseDateKnown: true,
);

/// Serie diaria creciente del S&P 500 (sin importar el valor exacto).
List<PriceCandle> _series() {
  final from = _now.subtract(const Duration(days: 900));
  return [
    for (var i = 0; i <= 900; i++)
      PriceCandle(date: from.add(Duration(days: i)), close: 4000 + i * 2.0),
  ];
}

/// Un cálculo real con el builder; cuenta cuántas veces se bajó la serie.
class _Loader {
  _Loader(this.lots, {this.prices = const {'VOO': 121}});

  final List<Position> lots;
  final Map<String, double> prices;
  int sp500Calls = 0;
  bool? lastAnnualAllowed;

  Future<PricePerformance> call({required bool annualAllowed}) {
    lastAnnualAllowed = annualAllowed;
    return PricePerformanceBuilder.build(
      PricePerformanceInputs(
        lots: lots,
        priceUsd: prices,
        now: _now,
        annualAllowed: annualAllowed,
        sp500Loader: () async {
          sp500Calls++;
          return _series();
        },
      ),
    );
  }
}

AssistantToolContext _ctx(
  SubscriptionTier tier,
  Future<PricePerformance> Function({required bool annualAllowed})? loader, {
  bool enabled = true,
}) => AssistantToolContext(
  tier: tier,
  data: fakeDataSources(),
  pricePerformanceEnabled: enabled,
  loadPricePerformance: loader,
  now: _now,
);

Future<Map<String, Object?>> _run(AssistantToolContext ctx) =>
    GetPricePerformanceTool(ctx).run({});

Map<String, Object?> _annual(Map<String, Object?> r) =>
    Map<String, Object?>.from(r['annual']! as Map);

void main() {
  final twoYears = [_lot('VOO', 10, 100, 730)];

  group('lista de tools', () {
    test('con el flag apagado la lista es la de antes', () {
      final off = AssistantToolset.build(
        _ctx(SubscriptionTier.gold, _Loader(twoYears).call, enabled: false),
      );
      expect([
        for (final t in off) t.name,
      ], isNot(contains(GetPricePerformanceTool.toolName)));
    });

    test('prendido va al final de la lista', () {
      final on = AssistantToolset.build(
        _ctx(SubscriptionTier.gold, _Loader(twoYears).call),
      );
      expect(on.last.name, 'get_price_performance');
    });
  });

  group('get_price_performance', () {
    test('Premium: total + tasa anual + S&P 500, y la tarjeta', () async {
      final loader = _Loader(twoYears);
      final ctx = _ctx(SubscriptionTier.premium, loader.call);
      final r = await _run(ctx);
      expect(r['status'], 'ok');
      expect(r['basis'], 'price_only');
      expect(r['as_of'], '2026-12-09');
      expect(_annual(r)['status'], 'ok');
      expect(_annual(r)['sp500'], isNotNull);
      expect(loader.sp500Calls, 1);
      expect(r[AnswerGuide.key], isA<String>());
      expect(ctx.pricePerformanceResult, isNotNull);
      final cards = AssistantTurnPolicy.dataCardsFor(
        TurnOutcome([
          ToolCallRecord(name: 'get_price_performance', args: {}, result: r),
        ]),
        ctx,
      );
      expect(cards.single, isA<PerformanceCard>());
    });

    test('Free: el total sí; la tasa anual queda locked y no se baja '
        'el S&P 500', () async {
      final loader = _Loader(twoYears);
      final ctx = _ctx(SubscriptionTier.free, loader.call);
      final r = await _run(ctx);
      expect(r['status'], 'ok');
      expect((r['total']! as Map)['result_usd'], 210);
      expect(loader.lastAnnualAllowed, isFalse);
      expect(loader.sp500Calls, 0);
      expect(_annual(r), {'status': 'locked', 'required_plan': 'premium'});
      // El candado de la tasa no corta el turno ni abre un paywall solo.
      expect(ctx.lockedReasons, isEmpty);
      expect(ctx.lockedFeatures, isEmpty);
      // locked nunca se explica como "no hay datos".
      expect(r[AnswerGuide.key], contains('Premium'));
      expect(r[AnswerGuide.key], contains('never that there is no data'));
    });

    test('Free con menos de un año: not_shown, sin candado', () async {
      final ctx = _ctx(
        SubscriptionTier.free,
        _Loader([_lot('VOO', 10, 100, 150)]).call,
      );
      final r = await _run(ctx);
      expect(_annual(r), {'status': 'not_shown', 'reason': 'under_one_year'});
    });

    test(
      'no gasta la consulta gratis de mercado ni toca precios ajenos',
      () async {
        final ctx = _ctx(SubscriptionTier.free, _Loader(twoYears).call);
        await _run(ctx);
        expect(ctx.marketTaste, isFalse);
        expect(ctx.marketTasteRemaining, isNull);
        expect(ctx.marketTasteExhausted, isFalse);
        final quotes = ctx.data.quoteRepository;
        expect(quotes, isA<CountingQuoteRepository>());
        expect((quotes as CountingQuoteRepository).priceCalls, isEmpty);
      },
    );

    test('sin posiciones: empty con as_of, sin tarjeta', () async {
      final ctx = _ctx(
        SubscriptionTier.premium,
        _Loader(const <Position>[]).call,
      );
      final r = await _run(ctx);
      expect(r['status'], 'empty');
      expect(r['reason'], 'no_positions');
      expect(r['as_of'], '2026-12-09');
      expect(ctx.pricePerformanceResult, isNull);
      expect(
        AssistantTurnPolicy.dataCardsFor(
          TurnOutcome([
            ToolCallRecord(name: 'get_price_performance', args: {}, result: r),
          ]),
          ctx,
        ),
        isEmpty,
      );
    });

    test('sin precios: failed, nunca lanza', () async {
      final ctx = _ctx(
        SubscriptionTier.premium,
        _Loader(twoYears, prices: const {}).call,
      );
      final r = await _run(ctx);
      expect(r['status'], 'failed');
      expect(r.containsKey('as_of'), isTrue);
    });

    test('si el cálculo lanza: failed con as_of', () async {
      final ctx = _ctx(
        SubscriptionTier.premium,
        ({required bool annualAllowed}) async => throw StateError('boom'),
      );
      final r = await _run(ctx);
      expect(r['status'], 'failed');
      expect(r['as_of'], isNotNull);
    });

    test('sin cargador (fuera de la app): failed', () async {
      final r = await _run(_ctx(SubscriptionTier.premium, null));
      expect(r['status'], 'failed');
    });

    test('tarjeta: solo con la última llamada en ok', () {
      final ctx = _ctx(SubscriptionTier.premium, _Loader(twoYears).call);
      expect(
        AssistantTurnPolicy.dataCardsFor(
          TurnOutcome([
            ToolCallRecord(
              name: 'get_price_performance',
              args: {},
              result: {'status': 'failed'},
            ),
          ]),
          ctx,
        ),
        isEmpty,
      );
    });
  });

  group('nombre del rendimiento (O1)', () {
    final ctx = _ctx(SubscriptionTier.premium, _Loader(twoYears).call);
    final tool = GetPricePerformanceTool(ctx);

    test('la descripción dice "por precio" y prohíbe "real"', () {
      expect(tool.description, contains('Price-only performance'));
      expect(tool.description, contains('never call it "real"'));
    });

    test('la guía: sin verbos de ganarle al S&P ni proyecciones', () {
      const g = GetPricePerformanceTool.guide;
      expect(g, contains('price-only'));
      expect(g, contains('difference Z points'));
      expect(g, contains('never with verbs such as beat'));
      expect(g, contains('Never project'));
      expect(g, contains('never "find out if you beat it"'));
    });

    test('es una tool de datos sin argumentos', () {
      expect(tool.parameters['properties'], isEmpty);
      expect(tool.parameters['additionalProperties'], isFalse);
    });
  });
}
