import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/utils/price_on_date.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';

/// Lo que se sabe de un ticker para ponerle precio a una compra: sus cierres
/// diarios (en dólares), sus splits y el precio de hoy.
class TickerHistory {
  const TickerHistory({
    this.candles = const [],
    this.splits = const [],
    this.today,
  });

  final List<PriceCandle> candles;
  final List<StockSplit> splits;
  final double? today;
}

/// Completa una fila con lo que sale de su fecha: el precio de ese día, la
/// cantidad que compraba un monto y las dudas que hay que preguntar. Puro.
///
/// Regla: el precio de hoy solo se usa para una compra de hoy o para un
/// monto que es "lo que vale hoy".
abstract final class ImportPricing {
  /// Cuánto se puede alejar un precio del rango de cierres desde la compra
  /// (compras durante el día, promedios, comisiones, otro tipo de cambio).
  static const oddTolerance = 0.25;

  /// [amountRate]: unidades de la moneda del monto por dólar (1 si es en
  /// dólares; `null` si no se sabe). [asksSplits]: la cantidad la dijo el
  /// usuario y puede ser la de antes de un split (el listado de un bróker
  /// trae la de hoy).
  static ImportRow settle(
    ImportRow row,
    TickerHistory history, {
    required DateTime today,
    required double? amountRate,
    required bool asksSplits,
  }) {
    var r = row;
    final date = r.purchaseDate;
    if (date != null) {
      final isToday =
          !date.isBefore(DateTime(today.year, today.month, today.day));
      final close =
          isToday && history.today != null
              ? history.today
              : PriceOnDate.closeOn(history.candles, date);
      r = r.copyWith(closeOnDate: close);
      if (r.priceFromDate || (r.purchasePrice == null && r.filePrice == null)) {
        r = r.copyWith(purchasePrice: close, priceFromDate: close != null);
      }
      final split = PriceOnDate.splitFactorSince(history.splits, date);
      final odd = _isOdd(r, history.candles, date);
      // Un precio de antes del split también avisa que la cantidad lo es.
      final explained =
          odd &&
          split != 1 &&
          !_isOdd(
            r.copyWith(purchasePrice: r.purchasePrice! / split),
            history.candles,
            date,
          );
      r = r.copyWith(
        priceOdd: odd,
        splitFactor: (asksSplits && !r.dateApprox) || explained ? split : 1,
      );
    }
    return _withAmount(r, history.today, amountRate);
  }

  static bool _isOdd(ImportRow r, List<PriceCandle> candles, DateTime date) {
    final price = r.purchasePrice;
    if (price == null || r.priceFromDate || r.priceConfirmed || r.dateApprox) {
      return false;
    }
    final range = PriceOnDate.rangeSince(candles, date);
    return range != null &&
        (price < range.low * (1 - oddTolerance) ||
            price > range.high * (1 + oddTolerance));
  }

  static ImportRow _withAmount(ImportRow r, double? today, double? rate) {
    if (!r.usesAmount) return r;
    final price = switch (r.amountKind) {
      AmountKind.invested => r.purchasePrice,
      AmountKind.currentValue => today,
      null => null,
    };
    if (price == null || !(price > 0) || rate == null || !(rate > 0)) {
      return r.copyWith(quantity: 0);
    }
    return r.copyWith(
      quantity: (r.amount! / rate / price * 1e8).roundToDouble() / 1e8,
      quantityFromAmount: true,
    );
  }

  /// La cantidad (y el precio, si lo dijo) eran de antes del split: se pasan
  /// a acciones de hoy.
  static ImportRow applySplit(ImportRow r) => r.copyWith(
    quantity: r.quantity * r.splitFactor,
    purchasePrice:
        r.priceFromDate || r.purchasePrice == null
            ? r.purchasePrice
            : r.purchasePrice! / r.splitFactor,
    filePrice: r.filePrice == null ? null : r.filePrice! / r.splitFactor,
    splitConfirmed: true,
    priceOdd: false,
  );
}
