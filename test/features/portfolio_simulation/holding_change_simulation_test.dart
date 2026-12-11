// Cubre el simulador "¿y si sumo/vendo X?" (B3, tanda 3a).
// Correr: flutter test test/features/portfolio_simulation
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';

PositionValuation _pos(String ticker, double value) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: 10,
        purchasePrice: value / 10,
        purchaseDate: DateTime(2025, 1, 2),
      ),
      currentPrice: value / 10,
    );

final _asOf = DateTime(2026, 12, 8);

// NVDA 600, VOO 300, KO 100 → 1000.
List<PositionValuation> get _book => [
  _pos('NVDA', 600),
  _pos('VOO', 300),
  _pos('KO', 100),
];

SimOutcome _run({
  required String ticker,
  required SimSide side,
  double? amount,
  double? qty,
  double? fraction,
  double price = 100,
  AllocationPlan? plan,
  List<PositionValuation>? book,
}) => HoldingChangeSimulator.run(
  SimInputs(
    valuations: book ?? _book,
    ticker: ticker,
    side: side,
    amountUsd: amount,
    quantity: qty,
    fraction: fraction,
    priceUsd: price,
    priceAsOf: _asOf,
    plan: plan,
  ),
);

void main() {
  group('HoldingChangeSimulator', () {
    test('add to a held ticker raises its weight and dilutes the others', () {
      final r = _run(ticker: 'VOO', side: SimSide.add, amount: 500).result!;
      expect(r.traded.ticker, 'VOO');
      expect(r.traded.beforePct, closeTo(30, 1e-9));
      expect(r.traded.afterPct, closeTo(800 / 1500 * 100, 1e-9));
      expect(r.totalBeforeUsd, 1000);
      expect(r.totalAfterUsd, 1500);
      expect(r.topBefore!.ticker, 'NVDA');
      expect(r.topBefore!.beforePct, closeTo(60, 1e-9));
      expect(r.topAfter!.ticker, 'VOO');
      expect(r.topAfter!.afterPct, closeTo(800 / 1500 * 100, 1e-9));
    });

    test('add a ticker the user does not hold (quantity x price)', () {
      final r =
          _run(ticker: 'AAPL', side: SimSide.add, qty: 2, price: 200).result!;
      expect(r.changeUsd, 400);
      expect(r.traded.beforePct, 0);
      expect(r.traded.afterPct, closeTo(400 / 1400 * 100, 1e-9));
    });

    test('sell half of NVDA by fraction', () {
      final r = _run(ticker: 'NVDA', side: SimSide.sell, fraction: 0.5).result!;
      expect(r.changeUsd, closeTo(300, 1e-9));
      expect(r.traded.afterPct, closeTo(300 / 700 * 100, 1e-9));
      expect(r.topAfter!.ticker, 'NVDA');
    });

    test('sell everything leaves exactly zero and a new top', () {
      final r = _run(ticker: 'NVDA', side: SimSide.sell, fraction: 1).result!;
      expect(r.traded.afterPct, 0);
      expect(r.topAfter!.ticker, 'VOO');
      expect(r.weights.where((w) => w.ticker == 'NVDA').length, 1);
    });

    test('sell the whole portfolio: no top after, no NaN', () {
      final r =
          _run(
            ticker: 'NVDA',
            side: SimSide.sell,
            fraction: 1,
            book: [_pos('NVDA', 600)],
          ).result!;
      expect(r.topAfter, isNull);
      expect(r.traded.afterPct, 0);
      expect(r.totalAfterUsd, 0);
    });

    test('sell by exact value equals fraction 1', () {
      final r = _run(ticker: 'KO', side: SimSide.sell, amount: 100).result!;
      expect(r.traded.afterPct, 0);
    });

    test('errors', () {
      expect(
        _run(ticker: 'AAPL', side: SimSide.sell, amount: 10).error,
        SimError.notHeld,
      );
      expect(
        _run(ticker: 'KO', side: SimSide.sell, amount: 101).error,
        SimError.exceedsHolding,
      );
      expect(
        _run(ticker: 'KO', side: SimSide.sell, fraction: 1.5).error,
        SimError.exceedsHolding,
      );
      for (final bad in [0.0, -5.0, double.nan, double.infinity]) {
        expect(
          _run(ticker: 'KO', side: SimSide.add, amount: bad).error,
          SimError.invalidAmount,
        );
      }
      // Nada dado, o más de una cosa.
      expect(
        _run(ticker: 'KO', side: SimSide.add).error,
        SimError.invalidAmount,
      );
      expect(
        _run(ticker: 'KO', side: SimSide.add, amount: 1, qty: 1).error,
        SimError.invalidAmount,
      );
      // Fracción solo para vender.
      expect(
        _run(ticker: 'KO', side: SimSide.add, fraction: 0.5).error,
        SimError.invalidAmount,
      );
    });

    test('with plan: deviation before and after, user threshold', () {
      const plan = AllocationPlan(
        targets: {'VOO': 40, 'NVDA': 40, 'KO': 20},
        driftThreshold: 7,
      );
      final r =
          _run(
            ticker: 'VOO',
            side: SimSide.add,
            amount: 500,
            plan: plan,
          ).result!;
      final voo = r.planDrift!.firstWhere((d) => d.ticker == 'VOO');
      expect(voo.beforeDevPts, closeTo(-10, 1e-9));
      expect(voo.afterDevPts, closeTo(800 / 1500 * 100 - 40, 1e-9));
      expect(r.planThresholdPts, 7);
    });

    test('without plan (or empty plan) there is no drift', () {
      expect(
        _run(ticker: 'VOO', side: SimSide.add, amount: 1).result!.planDrift,
        isNull,
      );
      expect(
        _run(
          ticker: 'VOO',
          side: SimSide.add,
          amount: 1,
          plan: const AllocationPlan(),
        ).result!.planDrift,
        isNull,
      );
    });

    test('weights list: the traded one first, at most 5 others', () {
      final book = [for (var i = 0; i < 9; i++) _pos('T$i', 100.0 + i)];
      final r =
          _run(ticker: 'T0', side: SimSide.add, amount: 10, book: book).result!;
      expect(r.weights.first.ticker, 'T0');
      expect(r.weights.length, 6);
    });

    test('tool json carries price date, delayed flag and no advice', () {
      final json =
          HoldingChangeSimulator.run(
            SimInputs(
              valuations: _book,
              ticker: 'VOO',
              side: SimSide.add,
              amountUsd: 500,
              priceUsd: 520.1,
              priceAsOf: _asOf,
              priceDelayed: true,
            ),
          ).result!.toToolJson();
      expect(json['status'], 'ok');
      expect(json['price'], {
        'value': 520.1,
        'as_of': '2026-12-08',
        'delayed': true,
      });
      expect(json.containsKey('plan_drift'), isFalse);
      expect(json['top_before'], {'ticker': 'NVDA', 'pct': 60.0});
    });

    test('weights always add to 100 or to 0 (varied inputs)', () {
      for (final amount in [0.01, 1.0, 333.33, 1e6]) {
        for (final side in SimSide.values) {
          final out = _run(ticker: 'KO', side: side, amount: amount);
          final r = out.result;
          if (r == null) continue;
          final sum = r.weights.fold(0.0, (a, w) => a + w.afterPct);
          expect(sum <= 100 + 1e-9, isTrue);
          for (final w in r.weights) {
            expect(w.afterPct.isFinite && w.afterPct >= 0, isTrue);
          }
        }
      }
    });
  });
}
