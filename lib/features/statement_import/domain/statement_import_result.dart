/// Desde dónde se abrió la importación (parámetro `source` de la ruta).
enum StatementImportSource {
  /// Desde la Home, Ajustes o el onboarding (el flujo de siempre).
  app,

  /// Desde el botón "Importar resumen o captura" del chat.
  chat;

  static StatementImportSource parse(Object? v) =>
      v == 'chat' ? StatementImportSource.chat : StatementImportSource.app;
}

/// Lo ÚNICO que vuelve al chat cuando la importación se abrió desde ahí (O4):
/// la imagen, el texto extraído y las filas no salen del flujo ni entran en
/// la charla. Sin tickers ni montos.
class StatementImportResult {
  const StatementImportResult({
    required this.saved,
    this.capped = false,
    this.max,
  });

  /// Posiciones guardadas (0 si canceló).
  final int saved;

  /// Se quedó afuera por el tope de posiciones del plan (Free).
  final bool capped;

  /// El tope del plan cuando [capped]; si no, `null`.
  final int? max;

  /// `started` no existe acá: el chat lo emite al abrir.
  String get eventStatus => saved > 0 ? 'saved' : 'cancelled';

  /// La línea local del chat (fuera del catálogo, sin urgencia): clave y
  /// argumentos de traducción. `null` si no hay nada que contar.
  ({String key, Map<String, String> args})? get chatLine {
    if (saved <= 0) return null;
    if (capped && max != null) {
      return (
        key: 'import_chat_done_capped',
        args: {'count': '$saved', 'max': '$max'},
      );
    }
    return (key: 'import_chat_done', args: {'count': '$saved'});
  }

  @override
  bool operator ==(Object other) =>
      other is StatementImportResult &&
      other.saved == saved &&
      other.capped == capped &&
      other.max == max;

  @override
  int get hashCode => Object.hash(saved, capped, max);
}
