/// Tipos de cambio contra el dólar, para pasar a dólares lo que el usuario
/// pagó en otra moneda. Los precios del mercado no pasan por acá: llegan ya
/// en dólares del `QuoteRepository`.
abstract class FxRates {
  /// Moneda en la que cotiza [ticker] (ISO: `USD`, `ARS`, `GBP`). `null` si
  /// no se pudo averiguar.
  Future<String?> currencyOf(String ticker);

  /// Unidades de [currency] por dólar el día [on] (o el último hábil
  /// anterior); sin fecha, lo último que haya. `null` si no se sabe: nunca
  /// se completa con el cambio de otra época.
  Future<double?> unitsPerUsd(String currency, {DateTime? on});
}

/// Sin fuente de tipos de cambio (tests, fuentes que no los dan).
class NoFxRates implements FxRates {
  const NoFxRates();

  @override
  Future<String?> currencyOf(String ticker) async => null;

  @override
  Future<double?> unitsPerUsd(String currency, {DateTime? on}) async =>
      currency.toUpperCase() == 'USD' ? 1 : null;
}
