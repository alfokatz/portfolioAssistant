import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';

/// Tipos de cambio fijos: `.BA` en pesos, `.MC` en euros, `.L` en libras, el resto en
/// dólares. [past] es el cambio de antes de 2026.
class FakeFxRates implements FxRates {
  FakeFxRates({
    this.now = const {'ARS': 1000, 'EUR': 0.8, 'GBP': 0.5},
    this.past = const {'ARS': 500, 'EUR': 0.5, 'GBP': 0.5},
  });

  final Map<String, double> now;
  final Map<String, double> past;

  @override
  Future<String?> currencyOf(String ticker) async {
    final t = ticker.toUpperCase();
    if (t.endsWith('.BA')) return 'ARS';
    if (t.endsWith('.MC')) return 'EUR';
    if (t.endsWith('.L')) return 'GBP';
    return 'USD';
  }

  @override
  Future<double?> unitsPerUsd(String currency, {DateTime? on}) async {
    if (currency == 'USD') return 1;
    return (on != null && on.year < 2026 ? past : now)[currency];
  }
}
