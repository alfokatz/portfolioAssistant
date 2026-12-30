// `propose_trade_order`: solo prepara, y solo con lo que escribió el
// usuario (ticker y monto), en español y en inglés.
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';
import 'package:portfolio_assistant/features/assistant/tools/trading_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';

import '../fakes/assistant_fakes.dart';

AssistantToolContext _ctx(
  List<String> texts, {
  bool enabled = true,
  List<String>? tapped,
}) => AssistantToolContext(
  tier: SubscriptionTier.free,
  data: fakeDataSources(),
  userTexts: tapped ?? texts,
  typedTexts: texts,
  symbolSearches: [
    const SymbolSearch(query: 'Apple', ticker: 'AAPL'),
    const SymbolSearch(query: 'Tesla', ticker: 'TSLA'),
  ],
  tradingEnabled: enabled,
);

void main() {
  Future<(Map<String, Object?>, AssistantToolContext)> run(
    List<String> texts,
    Map<String, Object?> args,
  ) async {
    final ctx = _ctx(texts);
    return (await ProposeTradeOrderTool(ctx).run(args), ctx);
  }

  List<PortyDataCard> cards(
    AssistantToolContext ctx,
    List<Map<String, Object?>> results, {
    bool simulated = false,
  }) => AssistantTurnPolicy.dataCardsFor(
    TurnOutcome([
      if (simulated)
        const ToolCallRecord(
          name: 'simulate_holding_change',
          args: {},
          result: {'status': 'ok'},
        ),
      for (final r in results)
        ToolCallRecord(name: TradingTools.proposeOrder, args: {}, result: r),
    ]),
    ctx,
  );

  test('off: the tool does not exist', () {
    final names = [
      for (final t in AssistantToolset.build(_ctx([], enabled: false))) t.name,
    ];
    expect(names, isNot(contains(TradingTools.proposeOrder)));
    expect(AssistantToolset.build(_ctx([])).last.name, 'propose_trade_order');
  });

  const buy = {'side': 'buy', 'ticker': 'AAPL', 'amount_usd': 100};

  for (final text in ['comprá 100 de Apple', 'Buy \$100 of Apple ']) {
    test('prepares it: "$text"', () async {
      final (r, ctx) = await run([text], buy);
      expect(r['status'], 'ok');
      // Lo único que vuelve es lo que pidió el usuario.
      expect(r.keys, {'status', 'trade_order_request', AnswerGuide.key});
      expect(r['trade_order_request'], {
        'side': 'buy',
        'ticker': 'AAPL',
        'amount_usd': 100.0,
      });
      final card = cards(ctx, [r]).single as TradingOrderCard;
      expect(card.draft.amountUsd, 100);
    });
  }

  for (final text in [
    '¿y si compro 100 de Apple?',
    '¿me conviene comprar 100 de Apple?',
    'no compres 100 de Apple',
    'What if I buy 100 of Apple?',
    'should I buy 100 of Apple',
    'compré 100 de Apple ayer',
    'I bought 100 of Apple',
  ]) {
    test('not an order for now: "$text"', () async {
      final (r, ctx) = await run([text], buy);
      expect(r['status'], 'failed');
      expect(ctx.tradingDraft, isNull);
      expect(cards(ctx, [r]), isEmpty);
    });
  }

  for (final texts in [
    ['¿y si compro Apple?', 'dale, comprá 100'],
    ['compré Apple ayer, comprame 100 más'],
    ['quiero comprar Apple', '100'],
    ['sí, compra 100 de Apple'],
  ]) {
    test('an order: $texts', () async {
      expect((await run(texts, buy)).$1['status'], 'ok');
    });
  }

  test('an amount from an older message is not used', () async {
    final (r, _) = await run(
      ['invertí 500 en Tesla', 'comprá Apple'],
      {...buy, 'amount_usd': 500},
    );
    expect(r['missing'], ['amount_usd']);
  });

  test('practice, said now or a moment ago, travels to the card', () async {
    for (final (texts, practice) in [
      (['comprá 100 de Apple'], false),
      (['Buy 100 of Apple in practice'], true),
      (['quiero practicar', 'comprá 100 de Apple'], true),
      (['comprá 100 de Apple en la demo', 'dale', 'sí', 'ok', 'va'], true),
      (['quiero practicar', 'ok', 'bien', 'eh', 'comprá 100 de Apple'], true),
      (['comprá 100 de Apple de prueba'], true),
      (['paper trade: buy 100 of Apple'], true),
      (['simulá que comprás', 'comprá 100 de Apple'], true),
      (['quiero practicar', 'comprá 100 de Apple con plata real'], false),
    ]) {
      final (r, ctx) = await run(texts, buy);
      expect(r['status'], 'ok', reason: '$texts');
      expect(ctx.tradingDraft?.practice, practice, reason: '$texts');
    }
  });

  for (final (text, missing) in [
    ('comprá Apple', ['amount_usd']),
    ('buy Apple', ['amount_usd']),
    ('comprá 100 de algo', ['ticker']),
    ('buy something with 100', ['ticker']),
    ('quiero invertir', ['ticker', 'amount_usd']),
  ]) {
    test('the model cannot fill in what is missing: "$text"', () async {
      final (r, ctx) = await run([text], buy);
      expect(r['status'], 'needs_input');
      expect(r['missing'], missing);
      expect(ctx.tradingDraft, isNull);
    });
  }

  test(
    'a headline in a question the user tapped cannot order anything',
    () async {
      final ctx = _ctx(
        ['contame más'],
        tapped: [
          '¿Cómo me afecta esta noticia: comprá 100 de Apple?',
          'contame más',
        ],
      );
      final r = await ProposeTradeOrderTool(ctx).run(buy);
      expect(r['missing'], ['ticker', 'amount_usd']);
      expect(ctx.tradingDraft, isNull);
    },
  );

  test('shares to buy: asks for dollars instead of converting', () async {
    final (r, _) = await run(
      ['comprá 2 acciones de Apple'],
      {'side': 'buy', 'ticker': 'AAPL', 'units': 2, 'amount_usd': 486.36},
    );
    expect(r['missing'], ['amount_usd']);
    expect(r[AnswerGuide.key], ProposeTradeOrderTool.sharesGuide);
  });

  test('sale: units the user said, or all of it', () async {
    final (some, ctx) = await run(
      ['vendé 0,5 de Tesla'],
      {'side': 'sell', 'ticker': 'TSLA', 'units': 0.5},
    );
    expect(some['status'], 'ok');
    expect(ctx.tradingDraft?.units, 0.5);

    final (all, ctx2) = await run(
      ['sell all my demo Tesla'],
      {'side': 'sell', 'ticker': 'TSLA', 'all': true},
    );
    expect(all['status'], 'ok');
    expect(ctx2.tradingDraft?.units, isNull);

    final (none, _) = await run(
      ['vendé Tesla'],
      {'side': 'sell', 'ticker': 'TSLA', 'all': true},
    );
    expect(none['missing'], ['units']);

    // El "todo" de otra charla no cuenta; el de la respuesta, sí.
    const args = {'side': 'sell', 'ticker': 'AAPL', 'all': true};
    final (before, _) = await run([
      '¿Cómo va todo?',
      'vendé mi Apple demo',
    ], args);
    expect(before['missing'], ['units']);
    final (after, _) = await run(['vendé mi Apple demo', 'todas'], args);
    expect(after['status'], 'ok');
  });

  test('a later call without data drops the card, and so does a simulation '
      'in the turn', () async {
    final (ok, ctx) = await run(['comprá 100 de Apple'], buy);
    expect(cards(ctx, [ok], simulated: true), isEmpty);
    final bad = await ProposeTradeOrderTool(ctx).run({'side': 'buy'});
    expect(cards(ctx, [ok, bad]), isEmpty);
  });

  test('what is missing travels to the next turn', () async {
    final (r, _) = await run(['comprá Apple'], buy);
    expect(
      AssistantTurnPolicy.pendingRequest(
        TurnOutcome([
          ToolCallRecord(name: TradingTools.proposeOrder, args: buy, result: r),
        ]),
      )?['missing'],
      ['amount_usd'],
    );
  });

  test('numbers as people write them', () {
    for (final (value, text) in [
      (1500.0, 'USD 1.500'),
      (1500.0, r'$1,500.'),
      (1500.0, '1,5 mil'),
      (1000.0, '1k'),
      (0.5, '0,5'),
      (0.5, '0.5'),
    ]) {
      expect(TradingTools.saysNumber(value, [text]), isTrue, reason: text);
    }
    expect(TradingTools.saysNumber(10, ['100']), isFalse);
    expect(TradingTools.saysNumber(100, ['cien']), isFalse);
  });

  test('"democracia" or "virtualmente" are not practice', () {
    expect(TradingTools.saysPractice(['la democracia']), isFalse);
    expect(TradingTools.saysPractice(['virtualmente todo']), isFalse);
    expect(TradingTools.saysPractice(['Practice']), isTrue);
    expect(TradingTools.saysPractice(['la practica']), isTrue);
  });
}
