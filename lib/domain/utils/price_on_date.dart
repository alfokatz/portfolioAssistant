import 'package:portfolio_assistant/domain/entities/price_candle.dart';

/// Una división de acciones: después de [date], cada acción vieja son
/// [ratio] nuevas (10 = "10 a 1").
class StockSplit {
  const StockSplit({required this.date, required this.ratio});

  final DateTime date;
  final double ratio;
}

/// De dónde salen los splits (Yahoo los manda junto con las velas).
abstract class StockSplits {
  Future<List<StockSplit>> splitsOf(String ticker);
}

/// El precio de un día pasado. Si no se sabe, `null`: nunca el de hoy ni el
/// de otra época.
abstract final class PriceOnDate {
  /// Días que se retrocede buscando el último cierre (fines de semana,
  /// feriados largos). Más atrás, el dato ya no es "el de ese día".
  static const maxGapDays = 10;

  /// El día de la vela en UTC: la de una cripto es de las 00:00 UTC y en
  /// América, en hora local, caería en el día anterior.
  static DateTime _candleDay(DateTime d) {
    final u = d.toUtc();
    return DateTime.utc(u.year, u.month, u.day);
  }

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// El cierre de [date] o del último día con mercado anterior. `null` si la
  /// fecha es anterior a los datos o si el último cierre quedó muy atrás.
  static double? closeOn(List<PriceCandle> candles, DateTime date) {
    final target = _day(date);
    PriceCandle? best;
    for (final c in candles) {
      if (_candleDay(c.date).isAfter(target)) continue;
      if (best == null || c.date.isAfter(best.date)) best = c;
    }
    if (best == null || !(best.close > 0)) return null;
    final gap = target.difference(_candleDay(best.date)).inDays;
    return gap > maxGapDays ? null : best.close;
  }

  /// El cierre más bajo y el más alto desde [date] hasta hoy. `null` sin
  /// datos.
  static ({double low, double high})? rangeSince(
    List<PriceCandle> candles,
    DateTime date,
  ) {
    final from = _day(date).subtract(const Duration(days: maxGapDays));
    double? low;
    double? high;
    for (final c in candles) {
      if (!(c.close > 0) || _candleDay(c.date).isBefore(from)) continue;
      if (low == null || c.close < low) low = c.close;
      if (high == null || c.close > high) high = c.close;
    }
    return low == null ? null : (low: low, high: high!);
  }

  /// Por cuánto se multiplicó una acción comprada en [date] (1 = sin splits).
  static double splitFactorSince(List<StockSplit> splits, DateTime date) {
    var factor = 1.0;
    for (final s in splits) {
      if (s.ratio > 0 && _candleDay(s.date).isAfter(_day(date))) {
        factor *= s.ratio;
      }
    }
    return factor;
  }
}
