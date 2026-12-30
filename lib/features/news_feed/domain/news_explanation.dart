/// El resumen de Porty de una nota (edge function `news-explain`, spec
/// docs/specs/2026-12-15-news-explain.md): qué pasó y por qué puede
/// importar. Se arma en el servidor desde el comunicado de la SEC o la
/// nota del medio, y se comparte entre usuarios.
class NewsExplanation {
  const NewsExplanation({
    required this.summary,
    this.points = const [],
    this.short,
  });

  final String summary;

  /// Hasta 3 hechos concretos.
  final List<String> points;

  /// Qué pasó en pocas palabras, sin el nombre de la empresa ("Contó que
  /// sufrió un ciberataque"): para el widget. `null` en resúmenes viejos.
  final String? short;

  /// Solo un `ok` con resumen: `unavailable` / `failed` / basura → null (la
  /// tarjeta deja la frase de siempre).
  static NewsExplanation? tryParse(Object? raw) {
    if (raw is! Map || raw['status'] != 'ok') return null;
    final summary = raw['summary'];
    if (summary is! String || summary.trim().isEmpty) return null;
    final points = raw['points'];
    final short = raw['short'];
    return NewsExplanation(
      summary: summary.trim(),
      points: [
        if (points is List)
          for (final p in points.take(3))
            if (p is String && p.trim().isNotEmpty) p.trim(),
      ],
      short: short is String && short.trim().isNotEmpty ? short.trim() : null,
    );
  }
}
