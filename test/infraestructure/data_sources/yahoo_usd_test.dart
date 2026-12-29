import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/yahoo_quote_remote_data_source.dart';
import 'package:yahoo_finance_data_reader/yahoo_finance_data_reader.dart';

final _days = [DateTime(2026, 1, 5, 12), DateTime(2026, 1, 6, 12)];

/// Yahoo de mentira: moneda y cierres de dos días por símbolo.
class _Yahoo extends YahooFinanceDailyReader {
  _Yahoo(this.data);

  final Map<String, (String?, List<double>)> data;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> getDailyData(
    String ticker, {
    int? startTimestamp,
  }) async {
    calls.add(ticker);
    final row = data[ticker];
    if (row == null) throw Exception('404 $ticker');
    final (currency, closes) = row;
    return {
      'meta': {'currency': currency},
      'timestamp': [for (final d in _days) d.millisecondsSinceEpoch ~/ 1000],
      'indicators': {
        'quote': [
          {
            for (final k in ['open', 'close', 'low', 'high']) k: closes,
            'volume': [1, 1],
          },
        ],
        'adjclose': [
          {'adjclose': closes},
        ],
      },
    };
  }
}

const _mep = <String, (String?, List<double>)>{
  'ARS=X': ('ARS', [950, 1000]),
  'SPY.BA': ('ARS', [10000, 14000]),
  'SPYD.BA': ('USD', [10, 10]),
};

void main() {
  YahooQuoteRemoteDataSource source(_Yahoo y) =>
      YahooQuoteRemoteDataSource(reader: y, cacheTtl: const Duration(hours: 1));

  test('the case that inflated portfolios: AAPL + GGAL.BA', () async {
    final s = source(
      _Yahoo({
        ..._mep,
        'AAPL': ('USD', [190, 200]),
        'GGAL.BA': ('ARS', [5000, 7000]),
      }),
    );
    Future<PositionValuation> value(String ticker, double quantity) async =>
        PortfolioCalculator.valuate(
          position: Position(
            id: ticker,
            ticker: ticker,
            quantity: quantity,
            purchasePrice: 5,
            purchaseDate: DateTime(2026),
          ),
          currentPrice: await s.getCurrentPrice(ticker),
        );
    final summary = PortfolioCalculator.summarize([
      await value('AAPL', 10),
      await value('GGAL.BA', 100),
    ]);
    // 10 × 200 + 100 × 7000 / 1400. Antes daba 702.000.
    expect(summary.totalValue, closeTo(2500, 1e-9));
  });

  test('history uses the rate of each day', () async {
    final s = source(
      _Yahoo({
        ..._mep,
        'GGAL.BA': ('ARS', [5000, 7000]),
      }),
    );
    final h = await s.getHistoricalDaily('GGAL.BA');
    expect(h.map((c) => c.close), [5, 5]);
  });

  test('pence, FX and indexes', () async {
    final s = source(
      _Yahoo({
        'BP.L': ('GBp', [400, 500]),
        'GBP=X': ('GBP', [0.8, 0.8]),
        '^MERV': ('ARS', [1, 2]),
      }),
    );
    expect(await s.getCurrentPrice('BP.L'), closeTo(6.25, 1e-9));
    expect(await s.getCurrentPrice('GBP=X'), 0.8);
    expect(await s.getCurrentPrice('^MERV'), 2);
    expect(await s.currencyOf('BP.L'), 'GBP');
  });

  test('without a rate there is no price, never pesos as dollars', () async {
    final s = source(
      _Yahoo({
        'GGAL.BA': ('ARS', [5000, 7000]),
      }),
    );
    await expectLater(s.getCurrentPrice('GGAL.BA'), throwsException);
    final unknown = source(
      _Yahoo({
        'GGAL.BA': (null, [5000, 7000]),
      }),
    );
    await expectLater(unknown.getCurrentPrice('GGAL.BA'), throwsException);
  });

  test('US tickers do not ask for any exchange rate', () async {
    final y = _Yahoo({
      'AAPL': ('USD', [190, 200]),
    });
    final s = source(y);
    expect(await s.currencyOf('AAPL'), 'USD');
    expect(await s.getCurrentPrice('AAPL'), 200);
    expect(y.calls, ['AAPL']);
  });

  test('unitsPerUsd: by date, and null before the first known rate', () async {
    final s = source(_Yahoo(_mep));
    expect(await s.unitsPerUsd('ARS', on: DateTime(2026, 1, 5)), 1000);
    expect(await s.unitsPerUsd('ARS'), 1400);
    expect(await s.unitsPerUsd('ARS', on: DateTime(2020)), isNull);
    expect(await s.unitsPerUsd('USD'), 1);
    expect(await s.unitsPerUsd('EUR'), isNull);
  });
}
