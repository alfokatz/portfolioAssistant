/// Tapa los datos personales conocidos de un texto antes de que salga del
/// teléfono (muestras que el usuario elige mandar): mails, cuentas CBU/CVU,
/// CUIT/CUIL, DNI, tarjetas y teléfonos. Es una red de mejor esfuerzo, no
/// una garantía: por eso la hoja de consentimiento le muestra al usuario
/// exactamente lo que se manda.
///
/// Los montos y porcentajes normales ("1.234,56", "US$ 3.200", "12 %") no
/// se tocan: los patrones piden largo, separadores o la palabra del
/// documento.
abstract final class PortyPiiScrubber {
  static final _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
  // Antes que las tarjetas: 22 dígitos seguidos.
  static final _bankAccount = RegExp(r'(?<!\d)\d{22}(?!\d)');
  static final _cuit = RegExp(r'(?<!\d)\d{2}-\d{8}-\d(?!\d)|(?<!\d)\d{11}(?!\d)');
  static final _dni = RegExp(
    r'\b(dni|documento|doc\.?|d\.n\.i\.?)\s*(?:n[°ºo.]*\s*)?[:#]?\s*\d{1,2}[.\s]?\d{3}[.\s]?\d{3}\b',
    caseSensitive: false,
  );
  static final _card = RegExp(r'(?<![\d.,])(?:\d[ -]?){12,18}\d(?![\d.,])');
  static final _plusPhone = RegExp(r'\+\d[\d\s().-]{7,}\d');
  static final _phone = RegExp(
    r'(?<![\d.,])\(?\d{2,4}\)?[\s-]\d{3,4}[\s-]\d{4}(?![\d.,])',
  );

  static String clean(String text) {
    var out = text.replaceAll(_email, '[mail]');
    out = out.replaceAll(_bankAccount, '[cuenta]');
    out = out.replaceAllMapped(_dni, (m) => '${m.group(1)} [documento]');
    out = out.replaceAll(_cuit, '[documento]');
    out = out.replaceAll(_plusPhone, '[teléfono]');
    out = out.replaceAll(_card, '[tarjeta]');
    out = out.replaceAll(_phone, '[teléfono]');
    return out;
  }
}
