// Cubre el cálculo de dividendos estimados a 12 meses (B5, tanda 3a).
// Correr: flutter test test/features/dividends/dividend_estimate_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';

final _today = DateTime(2026, 12, 9);

PositionValuation _pos(String ticker, double qty, double price) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: qty,
        purchasePrice: price,
        purchaseDate: DateTime(2025, 1, 2),
      ),
      currentPrice: price,
    );

DividendEstimate _build(
  List<PositionValuation> v,
  Map<String, Map<String, Object?>> data,
) => DividendEstimateBuilder.build(
  DividendInputs(valuations: v, byTicker: data, today: _today),
);

void main() {
  group('DividendEstimateBuilder', () {
    test('TTM rate times quantity, total and yield', () {
      final e = _build(
        [_pos('KO', 30, 60), _pos('PEP', 10, 150)],
        {
          'KO': {
            'status': 'ok',
            'currency': 'USD',
            'dividend_per_share_ttm': 1.94,
          },
          'PEP': {
            'status': 'ok',
            'currency': 'USD',
            'dividend_per_share_ttm': 5.0,
          },
        },
      );
      expect(e.totalUsd12m, closeTo(30 * 1.94 + 10 * 5.0, 1e-9));
      expect(
        e.portfolioYieldPct,
        closeTo((58.2 + 50) / (1800 + 1500) * 100, 1e-9),
      );
      // Orden por aporte: PEP (50) < KO (58.2).
      expect(e.rows.map((r) => r.ticker), ['KO', 'PEP']);
      expect(e.rows.first.method, DividendMethod.ttmRate);
    });

    test('fund without TTM rate falls back to yield times price', () {
      final e = _build(
        [_pos('VYM', 10, 100)],
        {
          'VYM': {'status': 'ok', 'currency': 'USD', 'trailing_yield_pct': 3.0},
        },
      );
      expect(e.rows.single.method, DividendMethod.ttmYield);
      expect(e.rows.single.estimate12m, closeTo(30, 1e-9));
    });

    test('indicated annual rate is never used', () {
      final e = _build(
        [_pos('KO', 10, 60)],
        {
          'KO': {
            'status': 'ok',
            'currency': 'USD',
            'dividend_per_share_annual': 2.0,
          },
        },
      );
      expect(e.rows.single.method, DividendMethod.none);
      expect(e.totalUsd12m, isNull);
    });

    test(
      'no dividends: the row stays, last, flagged none (not unavailable)',
      () {
        final e = _build(
          [_pos('NVDA', 5, 100), _pos('KO', 30, 60)],
          {
            'NVDA': {'status': 'ok', 'currency': 'USD'},
            'KO': {
              'status': 'ok',
              'currency': 'USD',
              'dividend_per_share_ttm': 1.94,
            },
          },
        );
        expect(e.rows.map((r) => r.ticker), ['KO', 'NVDA']);
        final nvda = e.rows.last;
        expect(nvda.method, DividendMethod.none);
        expect(nvda.estimate12m, isNull);
        expect(nvda.unavailable, isFalse);
        // La que no paga cuenta con cero en el rendimiento.
        expect(e.portfolioYieldPct, closeTo(58.2 / (1800 + 500) * 100, 1e-9));
      },
    );

    test('missing or failed data is "unavailable", not "no dividends"', () {
      final e = _build(
        [_pos('AAA', 1, 10), _pos('BBB', 1, 10)],
        {
          'BBB': {'status': 'failed'},
        },
      );
      expect(e.rows.every((r) => r.unavailable), isTrue);
      expect(e.portfolioYieldPct, isNull);
    });

    test('other currency stays out of the total, with its currency', () {
      final e = _build(
        [_pos('KO', 10, 60), _pos('GGAL.BA', 100, 5000)],
        {
          'KO': {
            'status': 'ok',
            'currency': 'USD',
            'dividend_per_share_ttm': 2.0,
          },
          'GGAL.BA': {
            'status': 'ok',
            'currency': 'ARS',
            'dividend_per_share_ttm': 153.0,
          },
        },
      );
      expect(e.totalUsd12m, closeTo(20, 1e-9));
      expect(e.otherCurrency.single.ticker, 'GGAL.BA');
      expect(e.otherCurrency.single.currency, 'ARS');
      expect(e.otherCurrency.single.estimate12m, closeTo(15300, 1e-9));
    });

    test('past ex-dates are dropped; future ones sorted and capped at 5', () {
      final data = <String, Map<String, Object?>>{};
      final vals = <PositionValuation>[];
      for (var i = 0; i < 7; i++) {
        final t = 'T$i';
        vals.add(_pos(t, 1, 10));
        data[t] = {
          'status': 'ok',
          'currency': 'USD',
          'ex_dividend_date':
              i == 0
                  ? '2026-12-08'
                  : '2026-12-${(20 - i).toString().padLeft(2, '0')}',
        };
      }
      final e = _build(vals, data);
      expect(e.upcoming.length, 5);
      expect(e.upcoming.any((x) => x.ticker == 'T0'), isFalse);
      final dates = e.upcoming.map((x) => x.date).toList();
      expect([...dates]..sort(), dates);
    });

    test('ex-date today still counts', () {
      final e = _build(
        [_pos('KO', 1, 10)],
        {
          'KO': {'status': 'ok', 'ex_dividend_date': '2026-12-09'},
        },
      );
      expect(e.upcoming.single.ticker, 'KO');
    });

    test('tickers the user does not hold never show up', () {
      final e = _build(
        [_pos('KO', 1, 10)],
        {
          'KO': {'status': 'ok'},
          'AAPL': {
            'status': 'ok',
            'dividend_per_share_ttm': 1.0,
            'ex_dividend_date': '2026-12-20',
          },
        },
      );
      expect(e.rows.map((r) => r.ticker), ['KO']);
      expect(e.upcoming, isEmpty);
    });

    test('tool json round trips', () {
      final e = _build(
        [_pos('KO', 30, 60), _pos('GGAL.BA', 100, 5000), _pos('NVDA', 5, 100)],
        {
          'KO': {
            'status': 'ok',
            'currency': 'USD',
            'dividend_per_share_ttm': 1.94,
            'ex_dividend_date': '2026-12-14',
          },
          'GGAL.BA': {
            'status': 'ok',
            'currency': 'ARS',
            'dividend_per_share_ttm': 153.0,
          },
          'NVDA': {'status': 'ok', 'currency': 'USD'},
        },
      );
      final json = e.toToolJson();
      expect(json['status'], 'ok');
      expect(json['source'], 'yahoo');
      expect(DividendEstimate.fromToolJson(json)!.toToolJson(), json);
    });

    test('empty portfolio gives an empty result', () {
      final e = _build(const [], const {});
      expect(e.isEmpty, isTrue);
      expect(e.toToolJson()['status'], 'empty');
    });
  });
}
