// Cubre el cálculo de rayos X y costos de fondos (B4, tanda 3a).
// Correr: flutter test test/features/portfolio_diagnosis/portfolio_xray_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_diagnosis.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';

final _now = DateTime(2026, 12, 9);

PositionValuation _pos(String ticker, double value) =>
    PortfolioCalculator.valuate(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: 1,
        purchasePrice: value,
        purchaseDate: DateTime(2025, 1, 2),
      ),
      currentPrice: value,
    );

PortfolioXray _build(
  List<PositionValuation> v, {
  Map<String, FundLook> funds = const {},
  Map<String, String> sectors = const {},
  DateTime? holdingsAsOf,
}) => PortfolioXrayBuilder.build(
  XrayInputs(
    valuations: v,
    funds: funds,
    sectorByTicker: sectors,
    holdingsAsOf: holdingsAsOf,
    now: _now,
  ),
);

const _voo = FundLook(
  holdings: {'AAPL': 6.8, 'MSFT': 6.0},
  sectors: {'Tecnología': 40, 'Finanzas': 60},
  expenseRatioPct: 0.03,
  stockPct: 100,
);
const _qqq = FundLook(
  holdings: {'AAPL': 8.9},
  sectors: {'Tecnología': 100},
  expenseRatioPct: 0.2,
  stockPct: 100,
);

void main() {
  group('PortfolioXrayBuilder', () {
    test('direct plus through-fund exposure adds up exactly', () {
      // AAPL 3 %, VOO 20 %, QQQ 15 %, KO 62 % de 1000.
      final x = _build(
        [_pos('AAPL', 30), _pos('VOO', 200), _pos('QQQ', 150), _pos('KO', 620)],
        funds: {'VOO': _voo, 'QQQ': _qqq},
      );
      final aapl = x.companies.firstWhere((c) => c.ticker == 'AAPL');
      expect(aapl.directPct, closeTo(3, 1e-9));
      expect(aapl.totalPct, closeTo(3 + 20 * 0.068 + 15 * 0.089, 1e-9));
      expect(aapl.via.map((v) => v.fund), ['QQQ', 'VOO']);
      expect(aapl.via.first.pctOfFund, 8.9);
      // KO pesa más que todo lo demás y va primero.
      expect(x.companies.first.ticker, 'KO');
      // Los fondos no son una "empresa".
      expect(x.companies.any((c) => c.ticker == 'VOO'), isFalse);
    });

    test('without funds: empty / no_funds', () {
      final x = _build([_pos('AAPL', 30)]);
      expect(x.isEmpty, isTrue);
      expect(x.reason, XrayEmptyReason.noFunds);
      expect(x.toToolJson()['status'], 'empty');
      expect(x.toToolJson()['reason'], 'no_funds');
    });

    test('without positions: empty / no_positions', () {
      final x = _build(const []);
      expect(x.reason, XrayEmptyReason.noPositions);
    });

    test('a fund the user does not hold is ignored', () {
      final x = _build([_pos('AAPL', 30)], funds: {'VOO': _voo});
      expect(x.reason, XrayEmptyReason.noFunds);
    });

    test('missing TER lowers covered_funds_pct and skips that fund cost', () {
      const noTer = FundLook(holdings: {'AAPL': 5}, stockPct: 100);
      final x = _build(
        [_pos('VOO', 300), _pos('XYZ', 100), _pos('KO', 600)],
        funds: {'VOO': _voo, 'XYZ': noTer},
      );
      expect(x.coveredFundsPct, closeTo(75, 1e-9));
      expect(x.annualCostUsd, closeTo(300 * 0.03 / 100, 1e-9));
      final fund = x.funds.firstWhere((f) => f.ticker == 'XYZ');
      expect(fund.terPct, isNull);
      expect(fund.annualCostUsd, isNull);
    });

    test('no fund has TER: annual cost is null, not zero', () {
      const noTer = FundLook(holdings: {'AAPL': 5});
      final x = _build([_pos('XYZ', 100)], funds: {'XYZ': noTer});
      expect(x.annualCostUsd, isNull);
      expect(x.coveredFundsPct, 0);
    });

    test('fund without stockPct scales sectors as 100 % stock', () {
      const fund = FundLook(sectors: {'Tecnología': 50}, expenseRatioPct: 0.1);
      final x = _build([_pos('XYZ', 100)], funds: {'XYZ': fund});
      expect(x.sectors.single.pct, closeTo(50, 1e-9));
    });

    test('stockPct scales the fund sectors', () {
      const fund = FundLook(sectors: {'Tecnología': 50}, stockPct: 60);
      final x = _build([_pos('XYZ', 100)], funds: {'XYZ': fund});
      expect(x.sectors.single.pct, closeTo(30, 1e-9));
    });

    test('direct stock without a known sector is "Sin clasificar"', () {
      final x = _build(
        [_pos('VOO', 500), _pos('ZZZZ', 500)],
        funds: {'VOO': _voo},
      );
      expect(x.sectors.any((s) => s.sector == 'Sin clasificar'), isTrue);
      expect(
        x.sectors.firstWhere((s) => s.sector == 'Sin clasificar').pct,
        closeTo(50, 1e-9),
      );
    });

    test('lists are capped and sorted descending', () {
      final holdings = {for (var i = 0; i < 12; i++) 'T$i': 10.0 - i * 0.5};
      final x = _build(
        [_pos('BIG', 100)],
        funds: {'BIG': FundLook(holdings: holdings)},
      );
      expect(x.companies.length, PortfolioXray.maxCompanies);
      final pcts = x.companies.map((c) => c.totalPct).toList();
      expect([...pcts]..sort((a, b) => b.compareTo(a)), pcts);
    });

    test('stale holdings date is flagged after 90 days', () {
      final fresh = _build(
        [_pos('VOO', 100)],
        funds: {'VOO': _voo},
        holdingsAsOf: DateTime(2026, 11, 1),
      );
      final old = _build(
        [_pos('VOO', 100)],
        funds: {'VOO': _voo},
        holdingsAsOf: DateTime(2026, 6, 1),
      );
      final unknown = _build([_pos('VOO', 100)], funds: {'VOO': _voo});
      expect(fresh.holdingsStale, isFalse);
      expect(old.holdingsStale, isTrue);
      expect(unknown.holdingsStale, isFalse);
    });

    test('tool json round trips', () {
      final x = _build(
        [_pos('AAPL', 30), _pos('VOO', 200), _pos('KO', 770)],
        funds: {'VOO': _voo},
        holdingsAsOf: DateTime(2026, 12, 1),
      );
      final json = x.toToolJson();
      final back = PortfolioXray.fromToolJson(json)!;
      expect(back.toToolJson(), json);
      expect(json['as_of'], '2026-12-09');
      expect(json['holdings_as_of'], '2026-12-01');
    });

    test('never emits NaN or infinity', () {
      final x = _build(
        [_pos('VOO', 1e-9), _pos('KO', 1e12)],
        funds: {'VOO': _voo},
      );
      for (final c in x.companies) {
        expect(c.totalPct.isFinite, isTrue);
      }
      expect(x.annualCostUsd!.isFinite, isTrue);
    });
  });
}
