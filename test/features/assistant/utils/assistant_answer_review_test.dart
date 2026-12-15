import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/goal_projection_builder.dart';
import 'package:portfolio_assistant/features/assistant/tools/advice_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/assistant_answer_review.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';

const _fundamentals = ToolCallRecord(
  name: 'get_fundamentals',
  args: {
    'tickers': ['BAC'],
  },
  result: {
    'status': 'ok',
    'fundamentals': {
      'BAC': {'pe_ttm': 11.63, 'net_margin_ttm': 30.16, 'roe_ttm': 11.13},
    },
  },
);

ToolCallRecord _other(String name) => ToolCallRecord(
  name: name,
  args: const {
    'tickers': ['BAC'],
  },
  result: const {'status': 'empty'},
);

final _evidence = TurnEvidence(
  calls: [
    _fundamentals,
    _other('get_quote'),
    _other('get_earnings'),
    _other('get_news'),
  ],
);

String _answer(List<Map<String, Object?>> children) => jsonEncode({
  'version': 'v0.9',
  'updateComponents': {
    'surfaceId': 's',
    'components': [
      {
        'id': 'root',
        'component': 'Column',
        'children': [for (final c in children) c['id']],
      },
      ...children,
    ],
  },
});

Map<String, Object?> _intro(String text) => {
  'id': 'a',
  'component': 'QaAnswerText',
  'text': text,
};

Map<String, Object?> _analysis(String summary) => {
  'id': 'x',
  'component': 'QaCompanyAnalysis',
  'ticker': 'BAC',
  'summary': summary,
};

void main() {
  group('previewSafePrefix (what the streaming preview may type)', () {
    String safe(String t) => AssistantAnswerReview.previewSafePrefix(t);

    test('only complete sentences: the one still arriving waits', () {
      expect(
        safe('Tu cartera tuvo una buena semana. NVDA fue la que'),
        'Tu cartera tuvo una buena semana. ',
      );
      expect(safe('Tu cartera tuvo una buena'), '');
      expect(
        safe('• Subió por los chips de IA\n• Y por'),
        '• Subió por los chips de IA\n',
      );
    });

    test('stops at the first sentence a check could remove or rewrite', () {
      // Con cifras: puede repetir la card o no tener respaldo.
      expect(safe('NVDA bajó 3,1% hoy. La baja vino por China. '), '');
      expect(
        safe('La baja vino por China. Cayó 3,1% en el día. Igual sigue fuerte. '),
        'La baja vino por China. ',
      );
      // Consejo, juicio de valuación, acción no hecha, promesa.
      expect(safe('Es un buen momento. Comprá ahora. '), 'Es un buen momento. ');
      expect(safe('Parece barata frente a sus pares. '), '');
      expect(safe('Preparé la operación, revisala y confirmala. '), '');
      expect(safe('Voy a revisar tu plan. '), '');
    });
  });

  group('phantom action', () {
    String answer(String text) =>
        '{"version":"v0.9","updateComponents":{"surfaceId":"s","components":'
        '[{"id":"root","component":"Column","children":["a"]},'
        '{"id":"a","component":"QaAnswerText","text":"$text"}]}}';
    const claim =
        'Preparé la operación de compra de 10 acciones de Apple, revisala y '
        'confirmala.';

    test('claiming a prepared operation without propose_* is rejected', () {
      final correction = AssistantAnswerReview.check(
        answer(claim),
        const TurnEvidence(calls: []),
      );
      expect(correction, isNotNull);
      expect(correction!.requiresTools, isTrue);
      expect(correction.message, contains('propose_buy'));
    });

    test('with a propose_* call this turn it passes', () {
      const call = ToolCallRecord(
        name: 'propose_buy',
        args: {},
        result: {'status': 'ok', 'proposal_id': 'p1'},
      );
      expect(
        AssistantAnswerReview.check(
          answer(claim),
          const TurnEvidence(calls: [call], turnCalls: [call]),
        ),
        isNull,
      );
    });

    test('asking for what is missing is fine', () {
      expect(
        AssistantAnswerReview.check(
          answer('¿Cuántas acciones compraste y en qué fecha?'),
          const TurnEvidence(calls: []),
        ),
        isNull,
      );
    });
  });

  test('a clean analysis passes', () {
    final raw = _answer([
      _intro('Este es el análisis de BAC.'),
      _analysis(
        'Es un banco grande que gana 30 de cada 100 dólares que vende.',
      ),
    ]);
    expect(AssistantAnswerReview.check(raw, _evidence), isNull);
  });

  test('an unbacked number asks to rewrite the text, without tools', () {
    final raw = _answer([
      _intro('Este es el análisis de BAC.'),
      _analysis('Su P/E está 40% por debajo del sector.'),
    ]);
    final correction = AssistantAnswerReview.check(raw, _evidence);
    expect(correction, isNotNull);
    expect(correction!.requiresTools, isFalse);
    expect(correction.message, contains('40'));
  });

  test('buy/sell advice asks to rewrite the text', () {
    final raw = _answer([
      _intro('Este es el análisis de BAC.'),
      _analysis('Es buen momento para comprar.'),
    ]);
    expect(
      AssistantAnswerReview.check(raw, _evidence)?.message,
      contains('advice'),
    );
  });

  test('an analysis missing a source asks to call it (with tools)', () {
    final raw = _answer([_intro('Análisis de BAC.'), _analysis('Un banco.')]);
    final correction = AssistantAnswerReview.check(
      raw,
      const TurnEvidence(calls: [_fundamentals]),
    );
    expect(correction?.requiresTools, isTrue);
    expect(correction?.message, contains('get_news'));
  });

  test('an analysis without any tool result for the ticker needs tools', () {
    final raw = _answer([_intro('Análisis de BAC.'), _analysis('Un banco.')]);
    final correction = AssistantAnswerReview.check(raw, TurnEvidence.empty);
    expect(correction?.requiresTools, isTrue);
  });

  test('an intro that lists the card numbers costs no extra round', () {
    final raw = _answer([
      _intro('Aquí tienes: P/E 11,63x, margen neto 30,16% y ROE 11,13%.'),
      {
        'id': 'f',
        'component': 'QaFundamentals',
        'ticker': 'BAC',
        'items': [
          {'label': 'P/E', 'value': '11,63x'},
          {'label': 'Margen neto', 'value': '30,16%'},
        ],
      },
    ]);
    expect(AssistantAnswerReview.check(raw, _evidence), isNull);
    final out = AssistantAnswerReview.postProcess(raw, _evidence);
    expect(
      out,
      contains(
        'Estos son los indicadores de BAC que tienen que ver con tu pregunta.',
      ),
    );
    expect(out, isNot(contains('Aquí tienes')));
  });

  test('a price card without numbers in its JSON (the app puts them from '
      'get_quote) still catches an intro that repeats them', () {
    const quote = ToolCallRecord(
      name: 'get_quote',
      args: {
        'tickers': ['NVDA'],
      },
      result: {
        'status': 'ok',
        'tickers': {
          'NVDA': {
            'fetch_ok': true,
            'current_price': 120.5,
            'periods': {
              'week': {
                'change_pct': -2.1,
                'price_start': 123.09,
                'price_end': 120.5,
                'has_sufficient_history': true,
                'label_es': 'últimos 7 días',
              },
            },
          },
        },
      },
    );
    final raw = _answer([
      _intro('NVDA está en 120,50 dólares y bajó 2,1% en la semana.'),
      {
        'id': 'p',
        'component': 'QaPriceChart',
        'ticker': 'NVDA',
        'initialRange': '1W',
        'period': 'week',
      },
    ]);
    final evidence = TurnEvidence(calls: const [quote]);
    expect(AssistantAnswerReview.check(raw, evidence), isNull);
    final out = AssistantAnswerReview.postProcess(raw, evidence);
    expect(out, isNot(contains('120,50')));
    expect(out, contains('Este es el gráfico de precio de NVDA'));

    // Los números quedan escritos en el componente que va a pantalla: la
    // card no depende de que la evidencia siga en memoria.
    final card =
        (((jsonDecode(out) as Map)['updateComponents'] as Map)['components']
                as List)
            .cast<Map>()
            .firstWhere((c) => c['id'] == 'p');
    expect(card['currentPrice'], 120.5);
    expect(card['weekChangePct'], -2.1);
    expect(card['periodLabel'], 'últimos 7 días');
    expect(card['priceStart'], 123.09);
    expect(card['priceEnd'], 120.5);
  });

  test('a portfolio card with only the period gets its numbers from the '
      'brief (what PortyAnswerTone reads), and an intro repeating them is '
      'dropped', () {
    final evidence = TurnEvidence(
      calls: const [],
      pinnedContext: 'PORTFOLIO_BRIEF — x:\n${jsonEncode({
        'has_positions': true,
        'period_returns': {
          'week': {
            'label_es': 'últimos 7 días',
            'pnl_abs': -320.5,
            'pnl_pct': -1.3,
            'value_start': 24671.3,
            'value_end': 24350.8,
            'has_sufficient_history': true,
          },
        },
      })}',
    );
    final raw = _answer([
      _intro('Tu cartera bajó 1,3% en la semana.'),
      {'id': 'p', 'component': 'QaPeriodChange', 'period': 'week'},
    ]);
    final out = AssistantAnswerReview.postProcess(raw, evidence);
    final card =
        (((jsonDecode(out) as Map)['updateComponents'] as Map)['components']
                as List)
            .cast<Map>()
            .firstWhere((c) => c['id'] == 'p');
    expect(card['changeAbs'], -320.5);
    expect(card['changePct'], -1.3);
    expect(card['periodLabel'], 'últimos 7 días');
    expect(out, isNot(contains('1,3%')));
  });

  test('an intro that names the period but not the card numbers is kept', () {
    final raw = _answer([
      _intro(
        'Comparé cómo se movieron tus posiciones en los últimos 30 días: a '
        'la izquierda la que más subió, a la derecha la que más bajó.',
      ),
      {
        'id': 'm',
        'component': 'QaTopMovers',
        'periodLabel': 'últimos 30 días',
        'items': [
          {'ticker': 'VOO', 'changePct': -0.3},
          {'ticker': 'AMZN', 'changePct': -5.0},
        ],
      },
    ]);
    final out = AssistantAnswerReview.postProcess(raw, _evidence);
    expect(out, contains('Comparé cómo se movieron tus posiciones'));
  });

  test('an intro made only of card numbers falls back to describing the '
      'card, never to a content-free opener', () {
    final raw = _answer([
      _intro('VOO bajó 0,3% y AMZN bajó 5,0%.'),
      {
        'id': 'm',
        'component': 'QaTopMovers',
        'periodLabel': 'últimos 30 días',
        'items': [
          {'ticker': 'VOO', 'changePct': -0.3},
          {'ticker': 'AMZN', 'changePct': -5.0},
        ],
      },
    ]);
    final out = AssistantAnswerReview.postProcess(raw, _evidence);
    expect(out, isNot(contains('0,3')));
    expect(out, isNot(contains('Esto es lo que encontré')));
    expect(out, contains('la que mejor le fue'));
  });

  test('over a list card, a sentence that points at ONE of its values is the '
      'answer and stays; reciting two is still dropped', () {
    Map<String, Object?> bar() => {
      'id': 'b',
      'component': 'QaConcentrationBar',
      'items': [
        {'ticker': 'NVDA', 'weightPct': 50, 'isHighlighted': true},
        {'ticker': 'AAPL', 'weightPct': 30, 'isHighlighted': false},
      ],
    };
    final one = AssistantAnswerReview.postProcess(
      _answer([_intro('NVDA representa el 50 % de tu cartera.'), bar()]),
      _evidence,
    );
    expect(one, contains('NVDA representa el 50 % de tu cartera.'));

    final two = AssistantAnswerReview.postProcess(
      _answer([
        _intro('Pesás 50 % en NVDA y 30 % en AAPL. Es una cartera concentrada.'),
        bar(),
      ]),
      _evidence,
    );
    expect(two, isNot(contains('30 %')));
    expect(two, contains('Es una cartera concentrada.'));
  });

  test('a card number repeated in one line drops only that line, keeping '
      'bullets and paragraphs', () {
    // "¿Por qué se movió mi cartera?": antes, sin punto al final de las
    // viñetas, todo era UNA oración, y el "37" de la card borraba el texto
    // entero (quedaba "Así cambió el valor de tu portfolio…").
    final normalized = _answer([
      _intro(
        'Tu cartera bajó 37 \$ en la semana\n'
        '• MSFT: Estados Unidos le prohibió contratos con firmas indias\n'
        '- GOOGL: presentó su nuevo modelo de IA\n\n'
        'SGOV quedó estable.',
      ),
      {
        'id': 'p',
        'component': 'QaPeriodChange',
        'periodLabel': 'últimos 7 días',
        'changeAbs': -37.2,
        'changePct': -0.6,
        'valueStart': 5605,
        'valueEnd': 6568,
      },
    ]);
    final out = AssistantAnswerReview.postProcess(normalized, _evidence);
    final components =
        ((jsonDecode(out) as Map)['updateComponents'] as Map)['components']
            as List;
    final intro = components.cast<Map>().firstWhere((c) => c['id'] == 'a');
    expect(
      intro['text'],
      '• MSFT: Estados Unidos le prohibió contratos con firmas indias\n'
      '• GOOGL: presentó su nuevo modelo de IA\n\n'
      'SGOV quedó estable.',
    );
  });

  test('postProcess drops what the model did not fix', () {
    final normalized = _answer([
      _intro('Aquí tienes: P/E 11,63x y margen neto 30,16%.'),
      _analysis('Es un banco grande. Su P/E está 40% por debajo del sector.'),
    ]);
    final out = AssistantAnswerReview.postProcess(normalized, _evidence);
    final components =
        ((jsonDecode(out) as Map)['updateComponents'] as Map)['components']
            as List;
    final byId = <Object?, Map>{
      for (final c in components) (c as Map)['id']: c,
    };
    expect(byId['x']!['summary'], 'Es un banco grande.');
    expect(byId['a']!['text'], 'Este es el análisis de BAC.');
  });

  test('postProcess adds the intro sentence when the model dropped it', () {
    final out = AssistantAnswerReview.postProcess(
      _answer([_analysis('Es un banco grande.')]),
      _evidence,
    );
    final update = (jsonDecode(out) as Map)['updateComponents'] as Map;
    final root = (update['components'] as List).cast<Map>().firstWhere(
      (c) => c['id'] == 'root',
    );
    expect((root['children'] as List).first, 'analysisIntro');
    expect(out, contains('Este es el análisis de BAC.'));
  });

  test('a text-only answer to a locked Gold source gets the Gold teaser '
      'right after the intro', () {
    const locked = ToolCallRecord(
      name: 'get_news',
      args: {
        'tickers': ['NVDA'],
      },
      result: {'status': 'locked', 'required_plan': 'gold'},
    );
    final out = AssistantAnswerReview.postProcess(
      _answer([_intro('Las noticias están incluidas en Gold.')]),
      const TurnEvidence(calls: [locked], turnCalls: [locked]),
    );
    final update = (jsonDecode(out) as Map)['updateComponents'] as Map;
    final components = (update['components'] as List).cast<Map>();
    final root = components.firstWhere((c) => c['id'] == 'root');
    expect(root['children'], ['a', 'goldTeaser']);
    expect(
      components.firstWhere((c) => c['id'] == 'goldTeaser')['ticker'],
      'NVDA',
    );
  });

  test(
    'selling something imported adds "open in the broker" after the text',
    () {
      const sell = ToolCallRecord(
        name: 'propose_sell',
        args: {'ticker': 'voo', 'all': true},
        result: {
          'status': 'invalid',
          'reason': 'managed_by_broker',
          'broker': 'etoro',
        },
      );
      final out = AssistantAnswerReview.postProcess(
        _answer([_intro('VOO vino de eToro: se vende allá.')]),
        const TurnEvidence(calls: [sell], turnCalls: [sell]),
      );
      final update = (jsonDecode(out) as Map)['updateComponents'] as Map;
      final components = (update['components'] as List).cast<Map>();
      final root = components.firstWhere((c) => c['id'] == 'root');
      expect(root['children'], ['a', 'brokerLink']);
      final link = components.firstWhere((c) => c['id'] == 'brokerLink');
      expect(link['component'], 'QaBrokerLink');
      expect(link['ticker'], 'VOO');
      expect(link['broker'], 'etoro');
    },
  );

  test('no broker link for a normal sale or a previous turn', () {
    const notHeld = ToolCallRecord(
      name: 'propose_sell',
      args: {'ticker': 'TSLA'},
      result: {'status': 'invalid', 'reason': 'not_held'},
    );
    const earlier = ToolCallRecord(
      name: 'propose_sell',
      args: {'ticker': 'VOO'},
      result: {
        'status': 'invalid',
        'reason': 'managed_by_broker',
        'broker': 'etoro',
      },
    );
    final out = AssistantAnswerReview.postProcess(
      _answer([_intro('No tenés TSLA.')]),
      // `earlier` es de un turno anterior: no está en turnCalls.
      const TurnEvidence(calls: [earlier, notHeld], turnCalls: [notHeld]),
    );
    expect(out, isNot(contains('QaBrokerLink')));
  });

  test('no teaser when a data card already answers', () {
    const locked = ToolCallRecord(
      name: 'get_news',
      args: {
        'tickers': ['NVDA'],
      },
      result: {'status': 'locked'},
    );
    final out = AssistantAnswerReview.postProcess(
      _answer([
        _intro('NVDA subió.'),
        {'id': 'p', 'component': 'QaPriceChart', 'ticker': 'NVDA'},
      ]),
      const TurnEvidence(calls: [locked], turnCalls: [locked]),
    );
    expect(out, isNot(contains('QaGoldTeaser')));
  });

  group('news card', () {
    const news = ToolCallRecord(
      name: 'get_news',
      args: {
        'tickers': ['AMZN'],
      },
      result: {
        'status': 'ok',
        'as_of': '2026-10-12T17:00:00Z',
        'news': [
          {
            'ticker': 'AMZN',
            'title': 'Amazon in Talks to Acquire Decart AI',
            'url': 'https://www.bloomberg.com/news/amazon-decart',
            'source': 'Bloomberg',
            'snippet': '',
            'published_at': '2026-10-11T15:00:00Z',
          },
          {
            'ticker': 'AMZN',
            'title': 'Amazon Launches Alexa+ Tablet',
            'url': 'https://www.reuters.com/amazon-alexa-tablet',
            'source': 'Reuters',
            'snippet': 'The tablet runs Google apps.',
            'published_at': '2026-10-08T15:00:00Z',
          },
        ],
        'context': {'status': 'ok', 'summary': 'Amazon negocia...'},
      },
    );

    List<Map> componentsOf(String out) =>
        (((jsonDecode(out) as Map)['updateComponents'] as Map)['components']
                as List)
            .cast<Map>();

    test('"¿qué noticias hay de AMZN?" answered with text only gets the '
        'news card with the real headlines, after the text', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([_intro('Estas son las noticias recientes de Amazon.')]),
        const TurnEvidence(calls: [news], turnCalls: [news]),
      );
      final components = componentsOf(out);
      final root = components.firstWhere((c) => c['id'] == 'root');
      expect(root['children'], ['a', 'newsCard']);
      final card = components.firstWhere((c) => c['id'] == 'newsCard');
      expect(card['component'], 'QaNewsSummary');
      expect(card['ticker'], 'AMZN');
      final items = (card['items'] as List).cast<Map>();
      expect(items.map((i) => i['headline']), [
        'Amazon in Talks to Acquire Decart AI',
        'Amazon Launches Alexa+ Tablet',
      ]);
      expect(
        items.first['url'],
        'https://www.bloomberg.com/news/amazon-decart',
      );
      expect(items.first['source'], 'Bloomberg');
      expect(items.first['dateLabel'], 'ayer');
      expect(items.last['summaryLine'], 'The tablet runs Google apps.');
    });

    test('"why did it move": the news card follows the price widget', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([
          _intro('AMZN bajó.'),
          {'id': 'p', 'component': 'QaTickerMove', 'ticker': 'AMZN'},
        ]),
        const TurnEvidence(calls: [news], turnCalls: [news]),
      );
      final root = componentsOf(out).firstWhere((c) => c['id'] == 'root');
      expect(root['children'], ['a', 'p', 'newsCard']);
    });

    test('"how does it affect me?" from a news item: no card the text never '
        'names, but a later turn gets it again', () {
      String pinned(int turnsAgo) =>
          'PORTFOLIO_BRIEF — …\n{"screen_context":{"screen":"news_item",'
          '"news":{"title":"Amazon compra Decart","ticker":"AMZN"},'
          '"turns_ago":$turnsAgo}}';
      final answer = _answer([
        _intro('Amazon negocia una compra.'),
        {'id': 'p', 'component': 'QaTickerMove', 'ticker': 'AMZN'},
      ]);
      expect(
        AssistantAnswerReview.postProcess(
          answer,
          TurnEvidence(
            calls: const [news],
            turnCalls: const [news],
            pinnedContext: pinned(0),
          ),
        ),
        isNot(contains('newsCard')),
      );
      expect(
        AssistantAnswerReview.postProcess(
          answer,
          TurnEvidence(
            calls: const [news],
            turnCalls: const [news],
            pinnedContext: pinned(1),
          ),
        ),
        contains('newsCard'),
      );
    });

    test('from a news item: the model\'s news card stays only if the text '
        'names one of its outlets, and the weight sentence is kept', () {
      const pinned =
          'PORTFOLIO_BRIEF — …\n{"screen_context":{"screen":"news_item",'
          '"news":{"title":"Amazon compra Decart","ticker":"AMZN"},'
          '"turns_ago":0}}';
      const evidence = TurnEvidence(
        calls: [news],
        turnCalls: [news],
        pinnedContext: pinned,
      );
      Map<String, dynamic> card() => {
        'id': 'n',
        'component': 'QaNewsSummary',
        'ticker': 'AMZN',
      };
      final silent = AssistantAnswerReview.postProcess(
        _answer([
          _intro('Una compra así suma tecnología. AMZN pesa 50 % de tu cartera.'),
          {'id': 'p', 'component': 'QaTickerMove', 'ticker': 'AMZN'},
          card(),
        ]),
        evidence,
      );
      final root = componentsOf(silent).firstWhere((c) => c['id'] == 'root');
      expect(root['children'], ['a', 'p']);
      expect(silent, contains('50 % de tu cartera'));

      final named = AssistantAnswerReview.postProcess(
        _answer([
          _intro('Según Bloomberg, Amazon negocia la compra.'),
          {'id': 'p', 'component': 'QaTickerMove', 'ticker': 'AMZN'},
          card(),
        ]),
        evidence,
      );
      expect(
        componentsOf(named).firstWhere((c) => c['id'] == 'root')['children'],
        ['a', 'p', 'n'],
      );
    });

    test('nothing added when the model already showed them, when another '
        'card answers, or without headlines', () {
      final shown = _answer([
        _intro('Noticias de AMZN.'),
        {
          'id': 'n',
          'component': 'QaNewsSummary',
          'ticker': 'AMZN',
          'items': [],
        },
      ]);
      expect(
        AssistantAnswerReview.postProcess(
          shown,
          const TurnEvidence(calls: [news], turnCalls: [news]),
        ),
        isNot(contains('newsCard')),
      );
      expect(
        AssistantAnswerReview.postProcess(
          _answer([_intro('Análisis.'), _analysis('Un banco.')]),
          const TurnEvidence(calls: [news], turnCalls: [news]),
        ),
        isNot(contains('newsCard')),
      );
      const empty = ToolCallRecord(
        name: 'get_news',
        args: {},
        result: {
          'status': 'ok',
          'news': [],
          'context': {'status': 'ok'},
        },
      );
      expect(
        AssistantAnswerReview.postProcess(
          _answer([_intro('Amazon negocia una compra.')]),
          const TurnEvidence(calls: [empty], turnCalls: [empty]),
        ),
        isNot(contains('newsCard')),
      );
    });
  });

  group('goal plan card', () {
    final plan = ToolCallRecord(
      name: GetGoalProjectionTool.toolName,
      args: const {},
      result: {
        'status': 'ok',
        ...GoalProjectionBuilder.build(
          currentPortfolioValue: 10000,
          targetAmount: 25000,
          targetDate: DateTime.utc(2029, 10, 11),
          label: 'Auto',
          isPurchase: true,
          asOf: DateTime.utc(2026, 10, 11),
        ),
      },
    );
    final planId = plan.result[GoalProjectionBuilder.planIdKey];

    List<Map> components(String out) =>
        (((jsonDecode(out) as Map)['updateComponents'] as Map)['components']
                as List)
            .cast<Map>();

    test('a complete plan answered with text only gets its card', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([_intro('Te armé el plan para el auto.')]),
        TurnEvidence(calls: [plan], turnCalls: [plan]),
      );
      final all = components(out);
      expect(all.firstWhere((c) => c['id'] == 'root')['children'], [
        'a',
        'planCard',
      ]);
      final card = all.firstWhere((c) => c['id'] == 'planCard');
      expect(card['component'], 'QaSavingsPlan');
      expect(card['planId'], planId);
    });

    test('a card with a wrong planId is pointed at the plan of the turn', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([
          _intro('Te armé el plan para el auto.'),
          {'id': 'p', 'component': 'QaSavingsPlan', 'planId': 'plan_x'},
        ]),
        TurnEvidence(calls: [plan], turnCalls: [plan]),
      );
      final all = components(out);
      expect(all.where((c) => c['component'] == 'QaSavingsPlan'), hasLength(1));
      expect(all.firstWhere((c) => c['id'] == 'p')['planId'], planId);
    });

    group('"¿cómo va mi meta?" (a saved goal, nothing changed)', () {
      final status = ToolCallRecord(
        name: GetGoalProjectionTool.toolName,
        args: const {'goal_id': 'g1'},
        result: plan.result,
      );

      test('the plan card nobody asked for becomes the goal status', () {
        final out = AssistantAnswerReview.postProcess(
          _answer([
            _intro('Tu meta Auto va en camino.'),
            {'id': 'p', 'component': 'QaSavingsPlan', 'planId': planId},
          ]),
          TurnEvidence(calls: [status], turnCalls: [status]),
        );
        final all = components(out);
        expect(all.where((c) => c['component'] == 'QaSavingsPlan'), isEmpty);
        expect(all.firstWhere((c) => c['id'] == 'root')['children'], [
          'a',
          'goalStatus',
        ]);
        final card = all.firstWhere((c) => c['id'] == 'goalStatus');
        expect(card['component'], 'QaGoalStatus');
        expect(card['goal'], 'Auto');
      });

      test('a text-only answer gets the goal status, not the plan', () {
        final out = AssistantAnswerReview.postProcess(
          _answer([_intro('Tu meta Auto va en camino.')]),
          TurnEvidence(calls: [status], turnCalls: [status]),
        );
        expect(out, isNot(contains('QaSavingsPlan')));
        expect(out, contains('QaGoalStatus'));
      });

      test('asking to change it ("hacelo en 2 años") still shows the new '
          'plan', () {
        final change = ToolCallRecord(
          name: GetGoalProjectionTool.toolName,
          args: const {'goal_id': 'g1', 'target_date': '2028-10-11'},
          result: plan.result,
        );
        final out = AssistantAnswerReview.postProcess(
          _answer([_intro('Así queda en dos años.')]),
          TurnEvidence(calls: [change], turnCalls: [change]),
        );
        expect(out, contains('QaSavingsPlan'));
        expect(out, isNot(contains('QaGoalStatus')));
      });
    });

    test('a plan from an earlier turn is not injected', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([_intro('¿Para cuándo lo necesitás?')]),
        TurnEvidence(calls: [plan]),
      );
      expect(out, isNot(contains('QaSavingsPlan')));
    });
  });

  group('proposal card', () {
    const watch = ToolCallRecord(
      name: 'propose_watch',
      args: {'ticker': 'NFLX'},
      result: {'status': 'ok', 'proposal_id': 'p1'},
    );

    test('a ready proposal without its card gets the card', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([_intro('Listo, preparé seguir NFLX.')]),
        const TurnEvidence(calls: [watch], turnCalls: [watch]),
      );
      final update = (jsonDecode(out) as Map)['updateComponents'] as Map;
      final components = (update['components'] as List).cast<Map>();
      final root = components.firstWhere((c) => c['id'] == 'root');
      expect(root['children'], ['a', 'proposal_p1']);
      expect(
        components.firstWhere((c) => c['id'] == 'proposal_p1')['proposalId'],
        'p1',
      );
    });

    test('not added twice when the model already shows it', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([
          _intro('Listo.'),
          {'id': 'x', 'component': 'QaActionProposal', 'proposalId': 'p1'},
        ]),
        const TurnEvidence(calls: [watch], turnCalls: [watch]),
      );
      expect('QaActionProposal'.allMatches(out).length, 1);
    });

    test('the same proposal repeated in the turn shows one card', () {
      const again = ToolCallRecord(
        name: 'propose_watch',
        args: {'ticker': 'NFLX'},
        result: {'status': 'ok', 'proposal_id': 'p2'},
      );
      final shown = AssistantAnswerReview.postProcess(
        _answer([
          _intro('Listo.'),
          {'id': 'x', 'component': 'QaActionProposal', 'proposalId': 'p1'},
        ]),
        const TurnEvidence(calls: [watch, again], turnCalls: [watch, again]),
      );
      expect(shown, isNot(contains('p2')));
      final none = AssistantAnswerReview.postProcess(
        _answer([_intro('Listo.')]),
        const TurnEvidence(calls: [watch, again], turnCalls: [watch, again]),
      );
      expect('"QaActionProposal"'.allMatches(none).length, 1);
    });

    test('a proposal from an earlier turn is not added', () {
      final out = AssistantAnswerReview.postProcess(
        _answer([_intro('Hola.')]),
        const TurnEvidence(calls: [watch]),
      );
      expect(out, isNot(contains('QaActionProposal')));
    });
  });
}
