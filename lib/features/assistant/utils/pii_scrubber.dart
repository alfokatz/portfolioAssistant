/// Tapa los datos personales conocidos de un texto antes de que salga del
/// teléfono (episodios de charla y muestras que el usuario elige mandar):
/// mails, cuentas CBU/CVU, CUIT/CUIL, DNI, tarjetas y teléfonos. Es una red
/// de mejor esfuerzo, no una anonimización: no cubre nombres, salud,
/// empleador ni direcciones. En los textos al usuario se dice "tapamos datos
/// personales conocidos", nunca "anónimo".
///
/// Es el port a Dart de `supabase/functions/_shared/porty_agent/pii.ts`. Los
/// dos recorren los mismos casos
/// (`supabase/functions/tests/fixtures/porty_pii_cases.json`) y usan los
/// mismos marcadores: `[email]`, `[phone]`, `[account]`, `[id]`, `[card]`. Si
/// cambia una regla, cambia el fixture y las dos implementaciones.
///
/// Los montos y porcentajes normales ("1.234,56", "US$ 3.200", "12 %") no se
/// tocan: los patrones piden largo, separadores, la palabra del documento o
/// un dígito verificador válido (CUIT, tarjeta).
abstract final class PortyPiiScrubber {
  static const email = '[email]';
  static const phone = '[phone]';
  static const account = '[account]';
  static const id = '[id]';
  static const card = '[card]';

  static final _email = RegExp(
    r'[\p{L}\p{N}._%+-]+@[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)+',
    unicode: true,
  );

  // 22 dígitos seguidos o separados por espacios o guiones (CBU/CVU).
  static final _account = RegExp(r'(?<!\d)(?:\d[ -]?){21}\d(?!\d)');

  // 13 a 19 dígitos con espacios o guiones, validados con Luhn.
  static final _card = RegExp(r'(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)');

  // CUIT/CUIL con o sin guiones (validado por dígito verificador).
  static final _cuit = RegExp(r'(?<![\d.,])\d{2}[ -]?\d{8}[ -]?\d(?!\d)');

  // DNI y otros documentos: solo con la palabra clave adelante (un número de
  // 8 dígitos solo es, la mayoría de las veces, un monto).
  static final _docKeyword = RegExp(
    r'(?<![\p{L}\p{N}])(dni|d\.n\.i\.?|documento(?: de identidad)?|cuil|cuit|pasaporte|passport|ssn|tax id)(?![\p{L}\p{N}])([^\d\n]{0,15})(\d{1,2}(?:[. ]?\d{3}){2}|\d{7,9})(?!\d)',
    caseSensitive: false,
    unicode: true,
  );

  // Teléfonos. A: internacional con "+". B: con característica
  // (011 4567-8901, 11 5555-1234, (0351) 15-555-1234). C: ocho dígitos en dos
  // grupos de cuatro. D: con una palabra clave adelante (tel, cel, phone...).
  static final _phoneIntl = RegExp(
    r'(?<![\p{L}\p{N}])\+\d[\d\s().-]{7,16}\d(?!\d)',
    unicode: true,
  );
  static final _phoneArea = RegExp(
    r'(?<![\p{L}\p{N}.,/-])\(?0?\d{2,4}\)?[ -]+(?:15[ -]+)?\d{3,4}[ -]\d{4}(?!\d)',
    unicode: true,
  );
  static final _phone8 = RegExp(
    r'(?<![\p{L}\p{N}.,/-])\d{4}[ -]\d{4}(?![\p{N}]|[.,]\d)',
    unicode: true,
  );
  static final _phoneKeyword = RegExp(
    r'((?<![\p{L}\p{N}])(?:tel[eé]fono|tel|cel(?:ular)?|whats?app|wsp|phone|mobile|llamame al|call me at)(?![\p{L}\p{N}])\W{0,5})(\+?\d[\d ().-]{6,18}\d)(?!\d)',
    caseSensitive: false,
    unicode: true,
  );

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  static bool _isYear(String s) => RegExp(r'^(?:19|20)\d{2}$').hasMatch(s);

  /// Luhn (tarjetas).
  static bool _luhn(String digits) {
    var sum = 0;
    var dbl = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var d = digits.codeUnitAt(i) - 48;
      if (dbl) {
        d *= 2;
        if (d > 9) d -= 9;
      }
      sum += d;
      dbl = !dbl;
    }
    return sum % 10 == 0;
  }

  static const _cuitPrefixes = {
    '20',
    '23',
    '24',
    '25',
    '26',
    '27',
    '30',
    '33',
    '34',
  };

  /// CUIT/CUIL: 11 dígitos con prefijo válido y dígito verificador módulo 11.
  static bool _validCuit(String digits) {
    if (digits.length != 11) return false;
    if (!_cuitPrefixes.contains(digits.substring(0, 2))) return false;
    const w = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];
    var sum = 0;
    for (var i = 0; i < 10; i++) {
      sum += (digits.codeUnitAt(i) - 48) * w[i];
    }
    var check = 11 - (sum % 11);
    if (check == 11) check = 0;
    if (check == 10) return false;
    return check == digits.codeUnitAt(10) - 48;
  }

  static String clean(String text) {
    var out = text.replaceAll(_email, email);
    out = out.replaceAllMapped(
      _account,
      (m) => _digits(m[0]!).length == 22 ? account : m[0]!,
    );
    out = out.replaceAllMapped(
      _cuit,
      (m) => _validCuit(_digits(m[0]!)) ? id : m[0]!,
    );
    out = out.replaceAllMapped(_docKeyword, (m) => '${m[1]}${m[2]}$id');
    out = out.replaceAllMapped(_card, (m) {
      final d = _digits(m[0]!);
      return d.length >= 13 && d.length <= 19 && _luhn(d) ? card : m[0]!;
    });
    out = out.replaceAllMapped(
      _phoneIntl,
      (m) => _digits(m[0]!).length >= 8 ? phone : m[0]!,
    );
    out = out.replaceAllMapped(_phoneKeyword, (m) => '${m[1]}$phone');
    out = out.replaceAllMapped(
      _phoneArea,
      (m) => _digits(m[0]!).length >= 9 ? phone : m[0]!,
    );
    out = out.replaceAllMapped(_phone8, (m) {
      final parts = m[0]!.split(RegExp(r'[ -]'));
      // "2025-2026" o "2025 2026" son períodos, no teléfonos.
      return _isYear(parts[0]) && _isYear(parts[1]) ? m[0]! : phone;
    });
    return out;
  }
}
