import 'package:portfolio_assistant/domain/entities/price_candle.dart';

/// Porty valúa todo en dólares. Acá está cómo se llega de lo que informa el
/// mercado (pesos, euros, peniques…) a dólares. Puro, sin red.
abstract final class UsdConversion {
  /// Símbolo propio (no es de Yahoo) del dólar MEP: pesos por dólar, el que
  /// usa quien invierte en Argentina. Ver [mepPairs].
  static const mepSymbol = 'ARS=MEP';

  /// El mismo papel en Buenos Aires, en pesos y en dólares: el cociente ES
  /// el dólar MEP (sin ratios de conversión de por medio). Son la fuente del
  /// tipo de cambio, como `EUR=X` para el euro; no una lista de activos. Se
  /// usa la mediana de los tres para que un día con pocas operaciones en uno
  /// no lo mueva.
  static const mepPairs = [
    ('SPY.BA', 'SPYD.BA'),
    ('YPFD.BA', 'YPFDD.BA'),
    ('GGAL.BA', 'GGALD.BA'),
  ];

  /// Dólar oficial: hasta la primera cotización del MEP (en esos años valían
  /// casi lo mismo) y para descartar cocientes imposibles.
  static const officialArsSymbol = 'ARS=X';

  /// Dónde se busca el tipo de cambio de [currency] (unidades por dólar).
  static String rateSymbol(String currency) {
    final c = currency.toUpperCase();
    return c == 'ARS' ? mepSymbol : '$c=X';
  }

  /// Índices y tipos de cambio: son puntos o cambios, no un precio en una
  /// moneda. No se convierten.
  static bool isNotMoney(String symbol) =>
      symbol.startsWith('^') || symbol.contains('=');

  /// Yahoo informa algunas monedas en centavos (`GBp`, `ZAc`, `ILA`):
  /// devuelve la moneda entera y por cuánto hay que dividir.
  static ({String currency, double divisor}) major(String yahooCurrency) =>
      switch (yahooCurrency.trim()) {
        'GBp' || 'GBX' => (currency: 'GBP', divisor: 100),
        'ZAc' => (currency: 'ZAR', divisor: 100),
        'ILA' => (currency: 'ILS', divisor: 100),
        final c => (currency: c.toUpperCase(), divisor: 1),
      };

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// El cambio del día [date] o del último anterior. `null` si [date] es
  /// anterior a todo [rates] (ordenadas por fecha).
  static double? rateOn(List<PriceCandle> rates, DateTime date) {
    final day = _day(date);
    var low = 0;
    var high = rates.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_day(rates[mid].date).isAfter(day)) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return low == 0 ? null : rates[low - 1].close;
  }

  /// [candles] en dólares, cada día con el cambio de ese día. Lo anterior al
  /// primer cambio conocido se descarta.
  static List<PriceCandle> toUsd(
    List<PriceCandle> candles,
    List<PriceCandle> rates, {
    double divisor = 1,
  }) => [
    for (final c in candles)
      if (rateOn(rates, c.date) case final rate? when rate > 0)
        PriceCandle(date: c.date, close: c.close / divisor / rate),
  ];

  /// El MEP de cada día: la mediana de los cocientes de [pairs] (pesos,
  /// dólares). Antes del primero, el oficial.
  static List<PriceCandle> mep(
    List<(List<PriceCandle>, List<PriceCandle>)> pairs,
    List<PriceCandle> official,
  ) {
    final byDay = <DateTime, List<double>>{};
    for (final (pesos, dollars) in pairs) {
      final usd = {
        for (final c in dollars)
          if (c.close > 0) _day(c.date): c.close,
      };
      for (final c in pesos) {
        final day = _day(c.date);
        final d = usd[day];
        if (d == null || !(c.close > 0)) continue;
        final ratio = c.close / d;
        // Un split que Yahoo ajustó en una punta y no en la otra da el doble
        // o la mitad. La brecha más grande de los últimos años fue ~160 %.
        final reference = rateOn(official, day);
        if (reference != null &&
            (ratio < reference * 0.8 || ratio > reference * 3.5)) {
          continue;
        }
        (byDay[day] ??= []).add(ratio);
      }
    }
    final days = byDay.keys.toList()..sort();
    if (days.isEmpty) return const [];
    return [
      for (final c in official)
        if (_day(c.date).isBefore(days.first)) c,
      for (final d in days)
        PriceCandle(
          // Fecha local, como el resto de las velas diarias.
          date: DateTime(d.year, d.month, d.day),
          close: _median(byDay[d]!),
        ),
    ];
  }

  static double _median(List<double> values) {
    final v = [...values]..sort();
    final mid = v.length ~/ 2;
    return v.length.isOdd ? v[mid] : (v[mid - 1] + v[mid]) / 2;
  }
}
