import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/presentation/flows/position/states/price_entry.dart';

/// En qué monedas se puede escribir el precio de [ticker] el día [date].
/// Mantiene lo que ya había elegido el usuario. Si no se sabe la moneda o el
/// cambio de ese día, solo dólares.
Future<PriceEntry> loadPriceEntry(
  FxRates fx, {
  required String ticker,
  required DateTime date,
  required bool inNative,
}) async {
  final currency = await fx.currencyOf(ticker);
  if (currency == null || currency == 'USD') {
    return PriceEntry(inNative: inNative);
  }
  return PriceEntry(
    native: currency,
    rate: await fx.unitsPerUsd(currency, on: date),
    inNative: inNative,
  );
}
