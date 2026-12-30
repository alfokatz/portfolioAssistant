import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/utils/price_on_date.dart';

void main() {
  PriceCandle day(int d, double close) =>
      PriceCandle(date: DateTime.utc(2024, 2, d), close: close);
  final candles = [day(22, 465.1), day(23, 466.78), day(26, 465)];

  test('el cierre de ese día, o el anterior si no hubo mercado', () {
    expect(PriceOnDate.closeOn(candles, DateTime(2024, 2, 23)), 466.78);
    expect(PriceOnDate.closeOn(candles, DateTime(2024, 2, 24)), 466.78);
    expect(PriceOnDate.closeOn(candles, DateTime(2024, 2, 26)), 465);
  });

  test('sin datos de esa fecha no inventa: ni el primero ni el último', () {
    expect(PriceOnDate.closeOn(candles, DateTime(2020, 1, 1)), isNull);
    expect(PriceOnDate.closeOn(candles, DateTime(2024, 6, 1)), isNull);
    expect(PriceOnDate.closeOn(const [], DateTime(2024, 2, 23)), isNull);
  });

  test('splits: solo los posteriores a la compra', () {
    final splits = [
      StockSplit(date: DateTime.utc(2021, 7, 20), ratio: 4),
      StockSplit(date: DateTime.utc(2024, 6, 10), ratio: 10),
    ];
    expect(PriceOnDate.splitFactorSince(splits, DateTime(2020, 1, 1)), 40);
    expect(PriceOnDate.splitFactorSince(splits, DateTime(2024, 3, 1)), 10);
    expect(PriceOnDate.splitFactorSince(splits, DateTime(2024, 6, 10)), 1);
  });
}
