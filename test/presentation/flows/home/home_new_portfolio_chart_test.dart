// El gráfico de la Home con una cartera recién cargada (todavía sin dos
// cierres) y las etiquetas de los períodos en el idioma de la app.
// Correr: flutter test test/presentation/flows/home/home_new_portfolio_chart_test.dart
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/assistant/services/price_chart_data_loader.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/utils/home_chart_utils.dart';
import 'package:portfolio_assistant/presentation/shared/charts/portfolio_area_line_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_loading_test.dart' show HomeTestHarness;

/// Domingo a la noche, con el mercado cerrado.
final _now = DateTime(2026, 12, 27, 21, 29);

PortfolioSummary _summary(
  List<DateTime> purchases, {
  double paid = 100,
  double price = 100,
  bool known = true,
}) => PortfolioCalculator.summarize([
  for (final (i, date) in purchases.indexed)
    PortfolioCalculator.valuate(
      position: Position(
        id: 'p$i',
        ticker: 'T$i',
        quantity: 2,
        purchasePrice: paid,
        purchaseDate: date,
        purchaseDateKnown: known,
      ),
      currentPrice: price,
    ),
]);

PortfolioHistoryPoint _point(DateTime date) =>
    PortfolioHistoryPoint(date: date, totalValue: 200, totalCostBasis: 200);

void main() {
  group('newPortfolioHistory', () {
    List<PortfolioHistoryPoint>? of(
      PortfolioSummary? summary, {
      List<PortfolioHistoryPoint> history = const [],
    }) => HomeChartUtils.newPortfolioHistory(
      history: history,
      summary: summary,
      now: _now,
    );

    test('bought today: from what was paid to what it is worth now', () {
      final points = of(_summary([DateTime(2026, 12, 27)], price: 103))!;
      expect(points.map((p) => p.date), [DateTime(2026, 12, 27), _now]);
      expect(points.map((p) => p.totalValue), [200, 206]);
      expect(HomeChartUtils.periodPnlFromHistory(points).absolute, 6);
    });

    test('bought on Friday, with a single close over the weekend', () {
      final friday = DateTime(2026, 12, 25);
      final points = of(_summary([friday]), history: [_point(friday)])!;
      expect(points.first.date, friday);
    });

    test('with two closes the real history wins', () {
      final history = [
        _point(DateTime(2026, 12, 24)),
        _point(DateTime(2026, 12, 25)),
      ];
      expect(of(_summary([DateTime(2026, 12, 24)]), history: history), isNull);
    });

    test('an old or undated purchase without history is missing data: no '
        'made-up line', () {
      expect(of(_summary([DateTime(2026, 6, 1), _now])), isNull);
      expect(of(_summary([_now], known: false)), isNull);
      expect(of(_summary(const [])), isNull);
      expect(of(null), isNull);
    });
  });

  testWidgets('the Home draws the chart for stocks added today', (
    tester,
  ) async {
    PortyAvatar.ambientMotion = false;
    addTearDown(() => PortyAvatar.ambientMotion = true);
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(500, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await withClock(Clock.fixed(_now), () async {
      final h = HomeTestHarness();
      await tester.pumpWidget(h.app(reduceMotion: true));
      await tester.pump();
      h.summary.complete(
        _summary([DateTime(2026, 12, 27), DateTime(2026, 12, 27)], price: 101),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }

      final chart = tester.widget<PortfolioAreaLineChart>(
        find.byType(PortfolioAreaLineChart).first,
      );
      expect(chart.values, [400, 404]);
      expect(find.text('home_range_all'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  test('range labels follow the app language', () {
    addTearDown(() => AppLanguage.set('es'));
    AppLanguage.set('en');
    expect(
      [for (final r in ChartTimeRange.values) r.label],
      ['1D', '1W', '1M', '3M', '6M', '1Y', 'All'],
    );
    expect(
      [for (final r in PriceChartRange.values) r.label],
      ['1D', '1W', '1M', '3M', '1Y', 'All'],
    );
    AppLanguage.set('es');
    expect(ChartTimeRange.w1.label, '1S');
    expect(PriceChartRange.all.label, 'Todo');
  });
}
