/// En qué moneda se escribe el precio de una compra o venta a mano. Porty
/// guarda siempre dólares: quien compró en pesos escribe los pesos y acá se
/// pasan con el tipo de cambio de ese día.
class PriceEntry {
  const PriceEntry({this.native, this.rate, this.inNative = true});

  /// En dólares, sin otra opción (lo que cotiza en EE. UU.).
  static const usd = PriceEntry();

  /// Moneda en la que cotiza (`ARS`), si no es el dólar.
  final String? native;

  /// Unidades de [native] por dólar el día de la operación.
  final double? rate;

  /// Lo que eligió el usuario: escribir en [native] o en dólares.
  final bool inNative;

  /// Hay dos monedas para elegir.
  bool get hasChoice => native != null && rate != null && rate! > 0;

  /// Cotiza en otra moneda pero no se pudo traer el cambio de ese día: solo
  /// se puede escribir en dólares, y hay que decirlo.
  bool get lacksRate => native != null && !hasChoice;

  /// El precio y el monto se están escribiendo en [native].
  bool get isNative => hasChoice && inNative;

  String get code => isNative ? native! : 'USD';

  double toUsd(double entered) => isNative ? entered / rate! : entered;
  double fromUsd(double usd) => isNative ? usd * rate! : usd;

  /// Un precio en dólares, como texto del campo.
  String textFromUsd(double usd) {
    final v = fromUsd(usd);
    // Un CEDEAR puede valer centavos de dólar: con dos decimales se pierde.
    return v.toStringAsFixed(v < 1 ? 4 : 2);
  }

  PriceEntry withChoice(bool native) =>
      PriceEntry(native: this.native, rate: rate, inNative: native);
}
