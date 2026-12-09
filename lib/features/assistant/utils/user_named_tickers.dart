/// Un `search_symbol` resuelto: el nombre que escribió el modelo (o el
/// usuario) y el ticker al que llegó.
class SymbolSearch {
  const SymbolSearch({required this.query, required this.ticker});

  final String query;
  final String ticker;
}

/// Qué tickers nombró el USUARIO en la charla (B3, O3.1 de la revisión de
/// compliance). Lo garantiza código, no el prompt: `simulate_holding_change`
/// y el chip `simulate` solo valen con un ticker que el usuario escribió.
///
/// Cuenta como nombrado un ticker que:
/// - aparece literal (palabra completa, sin importar mayúsculas) en algún
///   mensaje del usuario de la sesión; los tickers de 1 o 2 letras ("A",
///   "V", "GE") solo cuentan en mayúsculas o con `$`, porque si no
///   cualquier "a" del español los nombraría; o
/// - salió de un `search_symbol` resuelto cuya `query` aparece literal en un
///   mensaje del usuario ("¿y si sumo Apple?").
///
/// NO cuenta: "ese", "el primero", un ticker de noticias, del fondo (B1), de
/// la watchlist o que el propio Porty nombró antes.
abstract final class UserNamedTickers {
  static String _norm(String t) =>
      t.trim().replaceFirst(RegExp(r'^\$'), '').toUpperCase();

  /// Variantes de escritura de un mismo símbolo (`BRK.B` / `BRK-B`).
  static Set<String> _variants(String ticker) {
    final t = _norm(ticker);
    return {t, t.replaceAll('.', '-'), t.replaceAll('-', '.')};
  }

  static bool _literal(String ticker, String text) {
    for (final variant in _variants(ticker)) {
      final short = variant.replaceAll(RegExp(r'[.\-]'), '').length <= 2;
      final pattern = RegExp(
        // Palabra completa: sin letra, dígito, "." ni "-" pegados. Los
        // tickers cortos solo en mayúsculas (o con `$`: la variante ya es
        // mayúscula).
        r'(?<![A-Za-z0-9.\-])\$?' +
            RegExp.escape(variant) +
            r'(?![A-Za-z0-9]|[.\-][A-Za-z0-9])',
        caseSensitive: short,
      );
      if (pattern.hasMatch(text)) return true;
    }
    return false;
  }

  static bool _containsPhrase(String text, String query) {
    final q = query.trim();
    if (q.length < 2) return false;
    return RegExp(
      r'(?<![\p{L}\p{N}])' + RegExp.escape(q) + r'(?![\p{L}\p{N}])',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(text);
  }

  /// De [candidates], los que el usuario nombró en [userTexts] (directo o
  /// por un [searches] cuya consulta escribió él).
  static Set<String> of(
    Iterable<String> userTexts,
    Iterable<SymbolSearch> searches, {
    required Iterable<String> candidates,
  }) {
    final texts = [for (final t in userTexts) t];
    final resolvedBy = <String>{};
    for (final s in searches) {
      if (texts.any((t) => _containsPhrase(t, s.query))) {
        resolvedBy.addAll(_variants(s.ticker));
      }
    }
    final out = <String>{};
    for (final c in candidates) {
      final ticker = _norm(c);
      if (ticker.isEmpty) continue;
      if (_variants(ticker).any(resolvedBy.contains) ||
          texts.any((t) => _literal(ticker, t))) {
        out.add(ticker);
      }
    }
    return out;
  }

  /// Si [ticker] lo nombró el usuario.
  static bool isNamed(
    String ticker,
    Iterable<String> userTexts,
    Iterable<SymbolSearch> searches,
  ) => of(userTexts, searches, candidates: [ticker]).isNotEmpty;
}
