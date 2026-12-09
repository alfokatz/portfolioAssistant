// Tools de la tanda 3a: rayos X, dividendos, simular e importar. Sin red.
// Correr: flutter test test/features/assistant/tools/insight_tools_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';
import 'package:portfolio_assistant/features/assistant/tools/insight_tools.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';

import '../fakes/assistant_fakes.dart';

PortfolioSummary _summary(List<(String, double)> rows) {
  final vals = [for (final (t, q) in rows) valuation(t, qty: q)];
  final total = vals.fold(0.0, (a, v) => a + v.marketValue);
  return PortfolioSummary(
    totalValue: total,
    totalCostBasis: total,
    totalPnlAbsolute: 0,
    totalPnlPercent: 0,
    valuations: vals,
  );
}

AssistantToolContext _ctx({
  SubscriptionTier tier = SubscriptionTier.free,
  PortfolioSummary? summary,
  String? question,
  List<String> texts = const [],
  FakeYahooProxy? yahoo,
  FakeYahooProxy? dividendYahoo,
}) => AssistantToolContext(
  tier: tier,
  data: fakeDataSources(yahoo: yahoo, dividendYahoo: dividendYahoo),
  summary: summary ?? heldSummary,
  userQuestion: question,
  userTexts: texts,
  xrayEnabled: true,
  dividendsEnabled: true,
  simulateEnabled: true,
  chatImportEnabled: true,
  now: DateTime(2026, 12, 9),
);

Future<Map<String, Object?>> _run(DataTool t, [Map<String, Object?>? a]) =>
    t.run(a ?? {});

void main() {
  group('lista de tools', () {
    test('con los 4 flags apagados la lista es la de antes', () {
      final off = AssistantToolset.build(
        AssistantToolContext(
          tier: SubscriptionTier.gold,
          data: fakeDataSources(),
        ),
      );
      expect(
        [for (final t in off) t.name].toSet().intersection(InsightTools.names),
        isEmpty,
      );
    });

    test('prendidos van al final, en el orden de la tanda', () {
      final on = AssistantToolset.build(_ctx());
      final names = [for (final t in on) t.name];
      expect(names.sublist(names.length - 4), [
        'get_portfolio_xray',
        'simulate_holding_change',
        'offer_statement_import',
        'get_dividend_estimate',
      ]);
    });
  });

  group('get_portfolio_xray', () {
    test('sin fondos: empty/no_funds y sin tarjeta', () async {
      final ctx = _ctx();
      final r = await _run(GetPortfolioXrayTool(ctx));
      expect(r['status'], 'empty');
      expect(r['reason'], 'no_funds');
      expect(ctx.xrayResult, isNull);
    });

    test('con un fondo: exposición, costo y tarjeta; Free lo ve', () async {
      final ctx = _ctx(
        summary: _summary([('XLF', 10), ('JPM', 2)]),
        yahoo: FakeYahooProxy(results: {'XLF': etfQuoteSummary()}),
      );
      final r = await _run(GetPortfolioXrayTool(ctx));
      expect(r['status'], 'ok');
      expect(r['annual_cost_usd'], isNotNull);
      expect(r[AnswerGuide.key], isA<String>());
      expect(ctx.xrayResult, isNotNull);
      final cards = AssistantTurnPolicy.dataCardsFor(
        TurnOutcome([
          ToolCallRecord(name: 'get_portfolio_xray', args: {}, result: r),
        ]),
        ctx,
      );
      expect(cards.single, isA<XrayCard>());
    });

    test('Yahoo caído: failed, nunca lanza', () async {
      final ctx = _ctx(
        summary: _summary([('XLF', 10)]),
        yahoo: FakeYahooProxy(failing: {'XLF'}),
      );
      expect((await _run(GetPortfolioXrayTool(ctx)))['status'], 'failed');
    });
  });

  group('get_dividend_estimate', () {
    test('estima 12 meses de lo que tiene y arma la tarjeta', () async {
      final ctx = _ctx(
        summary: _summary([('KO', 30)]),
        dividendYahoo: FakeYahooProxy(
          results: {
            'KO': {
              'quoteType': {'quoteType': 'EQUITY', 'longName': 'Coca-Cola'},
              'summaryDetail': {
                'previousClose': {'raw': 60.0},
                'trailingAnnualDividendRate': {'raw': 1.94},
                'currency': 'USD',
              },
            },
          },
        ),
      );
      final r = await _run(GetDividendEstimateTool(ctx));
      expect(r['status'], 'ok');
      expect(r['total_usd_12m'], 58.2);
      expect((r['rows']! as List).single, containsPair('method', 'ttm_rate'));
      expect(ctx.dividendResult, isNotNull);
    });

    test('sin posiciones: empty', () async {
      final ctx = _ctx(
        summary: PortfolioSummary(
          totalValue: 0,
          totalCostBasis: 0,
          totalPnlAbsolute: 0,
          totalPnlPercent: 0,
          valuations: const [],
        ),
      );
      expect((await _run(GetDividendEstimateTool(ctx)))['status'], 'empty');
    });
  });

  group('simulate_holding_change', () {
    test('ticker que el usuario no nombró: needs_input, sin simular', () async {
      final ctx = _ctx(
        question: 'simulá con ese',
        texts: ['qué opinás de SPY'],
      );
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'QQQ',
        'side': 'add',
        'amount_usd': 500,
      });
      expect(r['status'], 'needs_input');
      expect(r['reason'], 'ticker_not_user_named');
      expect(ctx.simulationResult, isNull);
    });

    test('sin monto: needs_input/amount, sin sugerir', () async {
      final ctx = _ctx(question: '¿y si sumo AAPL?');
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'AAPL',
        'side': 'add',
      });
      expect(r['status'], 'needs_input');
      expect(r['missing'], ['amount']);
    });

    test('suma US\$ 500 de un ticker propio: ok con as_of y tarjeta', () async {
      final ctx = _ctx(question: '¿y si sumo US\$ 500 de AAPL?');
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'AAPL',
        'side': 'add',
        'amount_usd': 500,
      });
      expect(r['status'], 'ok');
      expect(r['as_of'], '2026-12-09');
      expect(ctx.simulationResult, isNotNull);
      final cards = AssistantTurnPolicy.dataCardsFor(
        TurnOutcome([
          ToolCallRecord(name: 'simulate_holding_change', args: {}, result: r),
        ]),
        ctx,
      );
      expect(cards.single, isA<SimulationCard>());
    });

    test('vender algo que no tiene: invalid/not_held', () async {
      final ctx = _ctx(question: 'vendo 100 de TSLA');
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'TSLA',
        'side': 'sell',
        'amount_usd': 100,
      });
      expect(r, containsPair('status', 'invalid'));
      expect(r['reason'], 'not_held');
    });

    test('vender más de lo que tiene: invalid/exceeds_holding', () async {
      final ctx = _ctx(question: 'vendo 99999 de AAPL');
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'AAPL',
        'side': 'sell',
        'amount_usd': 99999,
      });
      expect(r['reason'], 'exceeds_holding');
    });

    test('ticker ajeno en Free sin consultas gratis: locked', () async {
      final ctx = _ctx(question: '¿y si sumo 500 de VOO?');
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'VOO',
        'side': 'add',
        'amount_usd': 500,
      });
      expect(r['status'], 'locked');
    });

    test('ticker ajeno en Premium: ok con su precio', () async {
      final ctx = _ctx(
        tier: SubscriptionTier.premium,
        question: '¿y si sumo 500 de VOO?',
      );
      final r = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'VOO',
        'side': 'add',
        'amount_usd': 500,
      });
      expect(r['status'], 'ok');
    });

    test('una simulación ok descarta propose_buy del mismo turno', () {
      final calls = [
        const ToolCallRecord(
          name: 'simulate_holding_change',
          args: {},
          result: {'status': 'ok'},
        ),
      ];
      expect(InsightTools.suppressesProposal(calls, 'propose_buy'), isTrue);
      expect(InsightTools.suppressesProposal(calls, 'propose_sell'), isTrue);
      expect(
        InsightTools.suppressesProposal(calls, 'propose_price_alert'),
        isFalse,
      );
      expect(InsightTools.suppressesProposal(const [], 'propose_buy'), isFalse);
    });
  });

  group('offer_statement_import', () {
    test('devuelve ok sin datos; el turno no ofrece muestra (O4)', () async {
      final ctx = _ctx();
      final r = await _run(OfferStatementImportTool(ctx));
      expect(r['status'], 'ok');
      final outcome = TurnOutcome([
        ToolCallRecord(name: 'offer_statement_import', args: {}, result: r),
      ]);
      expect(AssistantTurnPolicy.offersSample(outcome), isFalse);
      expect(
        AssistantTurnPolicy.dataCardsFor(outcome, ctx).single,
        isA<ImportOfferCard>(),
      );
    });
  });

  group('tarjetas: solo con status ok', () {
    test('needs_input, failed, empty o invalid no arman tarjeta', () {
      final ctx = _ctx();
      for (final status in [
        'needs_input',
        'failed',
        'empty',
        'invalid',
        'locked',
      ]) {
        for (final tool in InsightTools.names) {
          final outcome = TurnOutcome([
            ToolCallRecord(name: tool, args: {}, result: {'status': status}),
          ]);
          expect(
            AssistantTurnPolicy.dataCardsFor(outcome, ctx),
            isEmpty,
            reason: '$tool/$status',
          );
        }
      }
    });

    test('un ok viejo no vale si la última llamada del tool falló', () async {
      final ctx = _ctx(question: '¿y si sumo US\$ 500 de AAPL?');
      final ok = await _run(SimulateHoldingChangeTool(ctx), {
        'ticker': 'AAPL',
        'side': 'add',
        'amount_usd': 500,
      });
      final outcome = TurnOutcome([
        ToolCallRecord(name: 'simulate_holding_change', args: {}, result: ok),
        const ToolCallRecord(
          name: 'simulate_holding_change',
          args: {},
          result: {'status': 'needs_input'},
        ),
      ]);
      expect(AssistantTurnPolicy.dataCardsFor(outcome, ctx), isEmpty);
    });

    test('un turno sin tools nuevas no trae tarjetas ni tapa la muestra', () {
      final outcome = TurnOutcome(const [
        ToolCallRecord(name: 'get_quote', args: {}, result: {'status': 'ok'}),
      ]);
      expect(AssistantTurnPolicy.dataCardsFor(outcome, _ctx()), isEmpty);
      expect(AssistantTurnPolicy.offersSample(outcome), isTrue);
    });
  });

  group('planes (ownPortfolio: todos ven lo propio)', () {
    for (final tier in SubscriptionTier.values) {
      test('xray y dividendos sobre lo propio con ${tier.name}', () async {
        final ctx = _ctx(
          tier: tier,
          summary: _summary([('XLF', 10), ('JPM', 2)]),
          yahoo: FakeYahooProxy(results: {'XLF': etfQuoteSummary()}),
        );
        expect((await _run(GetPortfolioXrayTool(ctx)))['status'], 'ok');
        final sim = await _run(
          SimulateHoldingChangeTool(
            _ctx(
              tier: tier,
              summary: _summary([('JPM', 2)]),
              question: '¿y si sumo US\$ 500 de JPM?',
            ),
          ),
          {'ticker': 'JPM', 'side': 'add', 'amount_usd': 500},
        );
        expect(sim['status'], 'ok');
      });
    }
  });
}
