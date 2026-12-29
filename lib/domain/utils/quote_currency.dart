/// En qué moneda cotiza un ticker, deducido de su forma (formato de Yahoo,
/// el que usa Porty).
///
/// Es una pista por la forma del ticker, para no salir a la red cuando es de
/// EE. UU. La moneda de verdad la informa la fuente del precio, que entrega
/// todo en dólares.
abstract final class QuoteCurrency {
  static const _shareClasses = {'A', 'B', 'C'};

  /// `true` si el ticker cotiza en dólares:
  /// - sin sufijo de mercado (`AAPL`, `BRK-B`, `BRK.B`, `SPY`): EE. UU.;
  /// - par contra el dólar (`BTC-USD`, `ETH-USDT`, `SOL-USDC`).
  ///
  /// `false` para otro mercado (`GGAL.BA`, `SHOP.TO`, `VOD.L`), un par contra
  /// otra moneda (`BTC-EUR`), tipos de cambio (`EURUSD=X`) e índices (`^GSPC`).
  static bool isUsd(String ticker) {
    final t = ticker.trim().toUpperCase();
    if (t.isEmpty) return false;
    if (t.startsWith('^') || t.contains('=')) return false;
    final dot = t.lastIndexOf('.');
    if (dot > 0) {
      // Clase de acción con punto, como la escribe Finnhub (`BRK.B`).
      // Cualquier otro sufijo es un mercado de Yahoo (`.BA`, `.TO`, `.L`):
      // otra moneda, o no se sabe.
      return _shareClasses.contains(t.substring(dot + 1));
    }
    final dash = t.lastIndexOf('-');
    if (dash > 0) {
      final quote = t.substring(dash + 1);
      // Clase de acción (`BRK-B`, `BF-A`): una letra. Par de cripto: un
      // código de moneda de 3 o más letras.
      if (quote.length <= 2) return true;
      return quote == 'USD' || quote == 'USDT' || quote == 'USDC';
    }
    return true;
  }
}
