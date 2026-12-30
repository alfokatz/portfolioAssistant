// Candidatos, prioridades y orden base del feed v2 (spec §4.1–4.2).
// Correr: flutter test test/features/home_widget/domain/widget_feed_builder_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/company_news_item.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_day_move.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_brand.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_feed_builder.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_insight_copy.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_items_selector.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_portfolio_facts.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_snapshot.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_texts.dart';

import '../home_widget_test_helpers.dart';

final _now = DateTime(2026, 11, 6, 12);

WidgetFeedInputs _inputs({
  WidgetItemsSelection? selection,
  List<WidgetInsightInput> insights = const [],
  WidgetMoverFact? mover,
  Map<String, WidgetBrand> brands = const {},
  Map<String, String> newsNotes = const {},
}) => WidgetFeedInputs(
  tier: SubscriptionTier.gold,
  now: _now,
  staleAt: _now.add(const Duration(hours: 24)),
  period: DayMovePeriod.today,
  platform: WidgetPlatform.ios,
  selection: selection,
  insights: insights,
  mover: mover,
  brands: brands,
  newsNotes: newsNotes,
);

WidgetItemsSelection _earnings(String ticker, DateTime date) =>
    WidgetItemsSelection(
      items: [SelectedEarnings(ticker, date)],
      teaser: null,
      itemsSection: true,
    );

const _drift = WidgetInsightInput(
  id: 'drift:GOOGL',
  kind: WidgetInsightKind.allocationDrift,
  score: 60,
  ticker: 'GOOGL',
  numbers: {'current': 0, 'target': 25},
);

const _concentration = WidgetInsightInput(
  id: 'concentration:VOO',
  kind: WidgetInsightKind.concentration,
  score: 50,
  ticker: 'VOO',
  numbers: {'weight': 50},
);

void main() {
  late WidgetTexts t;
  setUpAll(() async => t = await loadRealTexts('es'));

  test('order: dated (prio 1) before insights (2) before context (3)', () {
    final build = WidgetFeedBuilder.build(
      _inputs(
        selection: _earnings('NVDA', DateTime(2026, 11, 7)),
        insights: const [_drift],
        mover: const WidgetMoverFact(ticker: 'MSFT', pct: -2.1),
      ),
      t,
    );
    expect(
      [for (final i in build.items) i.kind],
      [WidgetFeedKind.earnings, WidgetFeedKind.insight, WidgetFeedKind.mover],
    );
    expect([for (final i in build.items) i.prioAt(_now)], [1, 2, 3]);
    // Cada ítem con pregunta la tiene en drafts, por id.
    for (final item in build.items) {
      expect(item.id, isNotNull);
    }
    expect(build.drafts.keys, contains(build.items.first.id));
  });

  test('earnings far away start as context and become dated 2 days before', () {
    final build = WidgetFeedBuilder.build(
      _inputs(selection: _earnings('NVDA', DateTime(2026, 11, 12))),
      t,
    );
    final item = build.items.single;
    expect(item.prioAt(_now), 3);
    expect(item.prioAt(DateTime(2026, 11, 10, 9)), 1);
    expect(item.prioAt(DateTime(2026, 11, 12, 9)), 1);
  });

  test('how much a position weighs is not news of the day', () {
    final build = WidgetFeedBuilder.build(
      _inputs(insights: const [_concentration]),
      t,
    );
    expect(build.items, isEmpty);
  });

  test('tiles: name, logo, what happened and the value on the right', () {
    final build = WidgetFeedBuilder.build(
      _inputs(
        selection: WidgetItemsSelection(
          items: [
            SelectedEarnings('NVDA', DateTime(2026, 11, 7)),
            SelectedNews(
              'GOOGL',
              CompanyNewsItem(
                ticker: 'GOOGL',
                headline: 'Titular',
                summary: '',
                source: 'Fuente',
                url: 'https://e.com/1',
                publishedAt: _now.subtract(const Duration(hours: 2)),
              ),
            ),
          ],
          teaser: null,
          itemsSection: true,
        ),
        mover: const WidgetMoverFact(ticker: 'NFLX', pct: -2.4),
        brands: const {
          'NFLX': WidgetBrand(name: 'Netflix', logo: 'cG5n'),
          'GOOGL': WidgetBrand(name: 'Alphabet'),
        },
        newsNotes: const {'https://e.com/1': 'Contó que sufrió un ciberataque'},
      ),
      t,
    );
    final json = {for (final i in build.items) i.kind: i.toJson()};
    final mover = json[WidgetFeedKind.mover]!;
    expect(mover['name'], 'Netflix');
    expect(mover['logo'], 'cG5n');
    expect(mover['dir'], 'down');
    final moverText = (mover['segments']! as List).first as Map;
    expect(moverText['line'], 'Netflix es la que más baja.');
    expect(moverText['value'], contains('2'));
    final news = json[WidgetFeedKind.news]!;
    expect(news['name'], 'Alphabet');
    expect(news.containsKey('logo'), isFalse);
    final newsText = (news['segments']! as List).first as Map;
    expect(newsText['line'], 'Hay una noticia de hoy sobre Alphabet.');
    expect(newsText['note'], 'Contó que sufrió un ciberataque');
    expect(newsText['value'], '{age}');
    // Sin nombre conocido, el ticker.
    final earnings = json[WidgetFeedKind.earnings]!;
    expect(earnings['name'], 'NVDA');
    expect(
      ((earnings['segments']! as List).first as Map)['line'],
      contains('fecha estimada'),
    );
  });

  test('nothing to say: empty feed (the widget falls back to the chart)', () {
    final build = WidgetFeedBuilder.build(_inputs(), t);
    expect(build.items, isEmpty);
    expect(build.drafts, isEmpty);
  });

  test('ids are stable between builds', () {
    WidgetFeedBuild once() => WidgetFeedBuilder.build(
      _inputs(
        insights: const [_drift],
        mover: const WidgetMoverFact(ticker: 'MSFT', pct: -2.1),
      ),
      t,
    );
    expect(
      [for (final i in once().items) i.id],
      [for (final i in once().items) i.id],
    );
  });
}
