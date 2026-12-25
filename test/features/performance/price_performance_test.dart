// Cubre el cálculo de "Tu rendimiento (por precio)" (B2): acumulado, cortes
// O2, comparación con el S&P 500 y el contrato JSON de la tool.
// Correr: flutter test test/features/performance/price_performance_test.dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';

final _now = DateTime(2026, 12, 9);

Position _lot(
  String ticker, {
  required double qty,
  required double price,
  required DateTime date,
  bool known = true,
  String id = '',
}) => Position(
  id: id.isEmpty ? '$ticker-${date.toIso8601String()}' : id,
  ticker: ticker,
  quantity: qty,
  purchasePrice: price,
  purchaseDate: date,
  purchaseDateKnown: known,
);

DateTime _ago(int days) => DateTime(2026, 12, 9).subtract(Duration(days: days));

/// Serie diaria con crecimiento compuesto constante desde [from] hasta hoy.
List<PriceCandle> _series({required DateTime from, double yearly = 0.12}) {
  final out = <PriceCandle>[];
  var d = from;
  while (!d.isAfter(_now)) {
    final years = d.difference(from).inDays / 365;
    out.add(PriceCandle(date: d, close: 4000 * _pow(1 + yearly, years)));
    d = d.add(const Duration(days: 1));
  }
  return out;
}

double _pow(double b, double e) => math.pow(b, e).toDouble();

PricePerformanceInputs _in(
  List<Position> lots, {
  Map<String, double> prices = const {},
  bool annual = true,
  Sp500Loader? sp,
  List<ClosedLot> closed = const [],
  Set<String> nonUsd = const {},
}) => PricePerformanceInputs(
  lots: lots,
  priceUsd: prices,
  now: _now,
  annualAllowed: annual,
  sp500Loader: sp,
  closed: closed,
  nonUsdTickers: nonUsd,
);

void main() {
  group('PricePerformanceBuilder annual rate', () {
    test(
      '2 years 1000 -> 1210 gives about 10 percent and the S&P on same flows',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
            prices: {'VOO': 121},
            sp: () async => _series(from: _ago(800), yearly: 0.12),
          ),
        );
        expect(r.annual.status, PerfAnnualStatus.ok);
        expect(r.annual.portfolioPct, closeTo(10.0, 0.05));
        expect(r.annual.sp500Pct, closeTo(12.0, 0.1));
        expect(
          r.annual.diffPts,
          closeTo(r.annual.portfolioPct! - r.annual.sp500Pct!, 1e-9),
        );
        expect(r.total.resultUsd, closeTo(210, 1e-9));
        expect(r.total.resultPct, closeTo(21, 1e-9));
      },
    );

    test(
      'oldest lot of 5 months: no annual rate, cumulative visible (O2.1)',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [_lot('VOO', qty: 10, price: 100, date: _ago(150))],
            prices: {'VOO': 108},
          ),
        );
        expect(r.annual.status, PerfAnnualStatus.notShown);
        expect(r.annual.reason, PerfReason.underOneYear);
        expect(r.total.resultPct, closeTo(8, 1e-9));
      },
    );

    test(
      'weighted period under a year even with an old small lot (O2.1)',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [
              _lot('VOO', qty: 1, price: 100, date: _ago(400)),
              _lot('VOO', qty: 50, price: 100, date: _ago(30)),
            ],
            prices: {'VOO': 110},
          ),
        );
        expect(r.annual.reason, PerfReason.underOneYear);
      },
    );

    test('coverage 65 percent: low_coverage, no rate nor S&P (O2.2)', () async {
      var calls = 0;
      final r = await PricePerformanceBuilder.build(
        _in(
          [
            _lot('VOO', qty: 65, price: 10, date: _ago(800)),
            _lot('QQQ', qty: 35, price: 10, date: _ago(800), known: false),
          ],
          prices: {'VOO': 10, 'QQQ': 10},
          sp: () async {
            calls++;
            return _series(from: _ago(900));
          },
        ),
      );
      expect(r.coverage.pct, closeTo(65, 1e-9));
      expect(r.annual.reason, PerfReason.lowCoverage);
      expect(r.annual.portfolioPct, isNull);
      expect(calls, 0);
    });

    test(
      'coverage 85 percent shows the rate and counts undated (O2.2, O2.4)',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [
              _lot('VOO', qty: 85, price: 10, date: _ago(800)),
              _lot('QQQ', qty: 15, price: 10, date: _ago(10), known: false),
            ],
            prices: {'VOO': 12, 'QQQ': 12},
          ),
        );
        expect(r.coverage.pct, closeTo(85, 1e-9));
        expect(r.coverage.undatedPositions, 1);
        expect(r.annual.status, PerfAnnualStatus.ok);
        // El no fechado suma al no realizado.
        expect(r.total.unrealizedUsd, closeTo(85 * 2 + 15 * 2, 1e-9));
        // Pero no a la tasa: 850 -> 1020 en ~2,19 años.
        final years = 800 / 365;
        expect(
          r.annual.portfolioPct,
          closeTo((_pow(1.2, 1 / years) - 1) * 100, 0.05),
        );
        expect(r.undated.map((p) => p.ticker), ['QQQ']);
      },
    );

    test(
      'non USD ticker stays out of the totals and lowers coverage (O2.5)',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [
              _lot('VOO', qty: 10, price: 100, date: _ago(800)),
              _lot('GGAL.BA', qty: 100, price: 10, date: _ago(800)),
            ],
            prices: {'VOO': 110, 'GGAL.BA': 5000},
            nonUsd: {'GGAL.BA'},
          ),
        );
        expect(r.total.unrealizedUsd, closeTo(100, 1e-9));
        expect(r.coverage.otherCurrencyTickers, ['GGAL.BA']);
        expect(r.coverage.pct, lessThan(100));
        expect(r.positions.map((p) => p.ticker), ['VOO']);
      },
    );

    test(
      'closed positions add to realized and to the base, never to the rate',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
            prices: {'VOO': 121},
            closed: [
              ClosedLot(
                ticker: 'AAPL',
                quantity: 5,
                avgPurchasePrice: 100,
                closePrice: 120,
                closeDate: _ago(20),
              ),
            ],
          ),
        );
        expect(r.total.realizedUsd, closeTo(100, 1e-9));
        expect(r.total.resultUsd, closeTo(310, 1e-9));
        expect(r.total.resultPct, closeTo(310 / 1500 * 100, 1e-9));
        expect(r.annual.portfolioPct, closeTo(10.0, 0.05));
        final aapl = r.positions.firstWhere((p) => p.ticker == 'AAPL');
        expect(aapl.closedOnly, isTrue);
        expect(r.undated, isEmpty);
      },
    );
  });

  group('PricePerformanceBuilder plan gating', () {
    test(
      'Free over a year with coverage: locked and the series is not requested',
      () async {
        var calls = 0;
        final r = await PricePerformanceBuilder.build(
          _in(
            [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
            prices: {'VOO': 121},
            annual: false,
            sp: () async {
              calls++;
              return _series(from: _ago(800));
            },
          ),
        );
        expect(r.annual.status, PerfAnnualStatus.locked);
        expect(r.annual.requiredPlan, 'premium');
        expect(calls, 0);
        expect(r.total.resultUsd, closeTo(210, 1e-9));
      },
    );

    test('Free under a year: not_shown, no paywall', () async {
      final r = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(100))],
          prices: {'VOO': 105},
          annual: false,
        ),
      );
      expect(r.annual.status, PerfAnnualStatus.notShown);
      expect(r.annual.reason, PerfReason.underOneYear);
    });

    test(
      'series that starts after the oldest lot: series_short, own rate visible',
      () async {
        final r = await PricePerformanceBuilder.build(
          _in(
            [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
            prices: {'VOO': 121},
            sp: () async => _series(from: _ago(300)),
          ),
        );
        expect(r.annual.status, PerfAnnualStatus.ok);
        expect(r.annual.portfolioPct, closeTo(10.0, 0.05));
        expect(r.annual.sp500Pct, isNull);
        expect(r.annual.reason, PerfReason.seriesShort);
      },
    );

    test('series that fails: sp500_unavailable, own rate visible', () async {
      final r = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
          prices: {'VOO': 121},
          sp: () async => throw Exception('red'),
        ),
      );
      expect(r.annual.reason, PerfReason.sp500Unavailable);
      expect(r.annual.portfolioPct, isNotNull);
    });

    test('no root in the bisection: no_solution, no exception', () async {
      final r = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
          prices: {'VOO': 0.0000001},
        ),
      );
      expect(r.annual.status, PerfAnnualStatus.notShown);
      expect(r.annual.reason, PerfReason.noSolution);
    });
  });

  group('PricePerformanceBuilder edges', () {
    test('no positions is empty', () async {
      final r = await PricePerformanceBuilder.build(_in(const []));
      expect(r.status, PerfStatus.empty);
      expect(r.toToolJson(), {'status': 'empty', 'reason': 'no_positions'});
    });

    test('positions without any price is failed', () async {
      final r = await PricePerformanceBuilder.build(
        _in([_lot('VOO', qty: 1, price: 100, date: _ago(10))]),
      );
      expect(r.status, PerfStatus.failed);
      expect(r.toToolJson(), {'status': 'failed'});
    });

    test('positions come ordered by absolute result', () async {
      final r = await PricePerformanceBuilder.build(
        _in(
          [
            _lot('AAA', qty: 1, price: 100, date: _ago(10)),
            _lot('BBB', qty: 1, price: 100, date: _ago(10)),
          ],
          prices: {'AAA': 110, 'BBB': 50},
        ),
      );
      expect(r.positions.map((p) => p.ticker), ['BBB', 'AAA']);
    });
  });

  group('PricePerformance tool JSON', () {
    test('serialises the contract and round-trips', () async {
      final r = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
          prices: {'VOO': 121},
          sp: () async => _series(from: _ago(800)),
        ),
      );
      final json = r.toToolJson();
      expect(json['status'], 'ok');
      expect(json['basis'], 'price_only');
      expect(json['currency'], 'USD');
      expect((json['annual'] as Map)['sp500'], isA<Map>());
      expect(((json['annual'] as Map)['sp500'] as Map)['basis'], 'price_index');
      final back = PricePerformance.fromToolJson(json);
      expect(back.toToolJson(), json);
    });

    test('locked and not_shown shapes', () async {
      final locked = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
          prices: {'VOO': 121},
          annual: false,
        ),
      );
      expect(locked.toToolJson()['annual'], {
        'status': 'locked',
        'required_plan': 'premium',
      });
      final cut = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(30))],
          prices: {'VOO': 121},
        ),
      );
      expect(cut.toToolJson()['annual'], {
        'status': 'not_shown',
        'reason': 'under_one_year',
      });
      expect(
        PricePerformance.fromToolJson(cut.toToolJson()).annual.reason,
        'under_one_year',
      );
    });

    test('caps positions in the tool output', () async {
      final lots = [
        for (var i = 0; i < 20; i++)
          _lot('T$i', qty: 1, price: 100, date: _ago(10)),
      ];
      final r = await PricePerformanceBuilder.build(
        _in(lots, prices: {for (var i = 0; i < 20; i++) 'T$i': 100.0 + i}),
      );
      expect(r.positions, hasLength(20));
      expect((r.toToolJson()['positions'] as List), hasLength(15));
    });

    test('no JSON text names the result as real', () async {
      final r = await PricePerformanceBuilder.build(
        _in(
          [_lot('VOO', qty: 10, price: 100, date: _ago(730))],
          prices: {'VOO': 121},
        ),
      );
      expect(r.toToolJson().toString().toLowerCase(), isNot(contains('real_')));
    });
  });

  group('PricePerformanceBuilder properties', () {
    test(
      'property: the rate reproduces the final value for any single lot',
      () async {
        final rnd = math.Random(20261209);
        for (var i = 0; i < 200; i++) {
          final ratio = 0.2 + rnd.nextDouble() * 3;
          final days = 366 + rnd.nextInt(3000);
          final r = await PricePerformanceBuilder.build(
            _in(
              [_lot('X', qty: 10, price: 100, date: _ago(days))],
              prices: {'X': 100 * ratio},
            ),
          );
          expect(r.annual.status, PerfAnnualStatus.ok, reason: '$ratio $days');
          final back = _pow(1 + r.annual.portfolioPct! / 100, days / 365);
          expect(back, closeTo(ratio, 1e-4), reason: '$ratio $days');
        }
      },
    );
  });
}
