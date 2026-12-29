import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/utils/usd_conversion.dart';

PriceCandle _c(int month, int day, double close, {int hour = 0}) =>
    PriceCandle(date: DateTime(2026, month, day, hour), close: close);

void main() {
  test('each day is converted with that day\'s rate (last one before it)', () {
    final usd = UsdConversion.toUsd(
      [_c(1, 1, 999), _c(1, 2, 1000, hour: 11), _c(1, 5, 3000, hour: 11)],
      [_c(1, 2, 1000), _c(1, 3, 1500)],
    );
    // El 1/1 no tenía cambio: no se inventa.
    expect(usd.map((c) => c.close), [1, 2]);
  });

  test('pence and other minor units', () {
    expect(UsdConversion.major('GBp'), (currency: 'GBP', divisor: 100.0));
    expect(UsdConversion.major('ars'), (currency: 'ARS', divisor: 1.0));
  });

  test('indexes and FX are not money; ARS uses the MEP', () {
    expect(UsdConversion.isNotMoney('^GSPC'), isTrue);
    expect(UsdConversion.isNotMoney('ARS=X'), isTrue);
    expect(UsdConversion.isNotMoney('GGAL.BA'), isFalse);
    expect(UsdConversion.rateSymbol('ARS'), 'ARS=MEP');
    expect(UsdConversion.rateSymbol('eur'), 'EUR=X');
  });

  test('MEP: daily median, official before it, impossible ratios out', () {
    final mep = UsdConversion.mep(
      [
        ([_c(1, 5, 11000), _c(1, 6, 12000)], [_c(1, 5, 10), _c(1, 6, 10)]),
        ([_c(1, 5, 11200), _c(1, 6, 12200)], [_c(1, 5, 10), _c(1, 6, 10)]),
        // Un split ajustado en una sola punta: 10 veces de más.
        ([_c(1, 5, 110000)], [_c(1, 5, 10)]),
      ],
      [_c(1, 2, 1000), _c(1, 5, 1050), _c(1, 6, 1100)],
    );
    expect(mep.map((c) => c.close), [1000, 1110, 1210]);
  });

  test('no pair, no rate', () {
    expect(UsdConversion.mep([([], [])], [_c(1, 2, 1000)]), isEmpty);
  });
}
