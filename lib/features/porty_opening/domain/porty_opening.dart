import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';

enum OpeningKind {
  holdingMove,
  alertTriggered,
  planDrift,
  goalBehind,
  exDividend,
  portyMessages,
}

/// Una línea de la apertura: una plantilla de la lista aprobada por
/// compliance (revisión §5.5) con sus datos ya formateados. La app la
/// arma sin el modelo.
class OpeningLine {
  const OpeningLine({
    required this.kind,
    required this.textKey,
    this.args = const {},
    this.upsell,
  });

  final OpeningKind kind;
  final String textKey;
  final Map<String, String> args;

  /// Solo en Free (O8): en vez del chip `askWhyMoved`, un texto sobrio con
  /// acceso tranquilo a Premium. Sin urgencia, sin cuenta regresiva.
  final OpeningUpsell? upsell;
}

/// El texto `why_moved_free` y a qué paywall lleva (`PaywallSource.whyMoved`).
class OpeningUpsell {
  const OpeningUpsell({
    required this.textKey,
    required this.args,
    required this.paywallSource,
  });

  final String textKey;
  final Map<String, String> args;
  final String paywallSource;
}

/// Un pendiente de la última charla ("Quedó pendiente: ... ¿Lo retomamos?").
class OpeningLoop {
  const OpeningLoop({
    required this.episodeId,
    required this.loopId,
    required this.text,
  });

  static const textKey = 'opening_loop';

  final String episodeId;
  final String loopId;
  final String text;

  /// Los argumentos de [textKey].
  Map<String, String> get args => {'text': text};

  /// Con qué clave se cuentan las apariciones (máximo
  /// [PortyOpening.maxLoopShows], S10).
  String get countKey => '$episodeId/$loopId';
}

/// Lo que Porty le muestra al abrir el chat si pasó un rato: hasta 3
/// líneas de lo que cambió, como mucho 1 pendiente y como mucho 2 chips.
/// Si no cambió nada, [quiet] y la línea "Nada importante cambió desde el
/// jueves" ([quietTextKey] con [quietArgs]).
class PortyOpening {
  const PortyOpening({
    required this.since,
    this.lines = const [],
    this.loop,
    this.chips = const [],
    this.quietArgs = const {},
  });

  static const maxLines = 3;
  static const maxChips = NextStepCatalog.maxInOpening;

  /// Cuántas veces como máximo aparece el mismo pendiente (S10).
  static const maxLoopShows = 2;
  static const quietTextKey = 'opening_quiet';

  /// Desde cuándo mira: el cierre de la última charla.
  final DateTime since;
  final List<OpeningLine> lines;
  final OpeningLoop? loop;
  final List<NextStep> chips;

  /// `{day}` de [quietTextKey].
  final Map<String, String> quietArgs;

  bool get quiet => lines.isEmpty && loop == null;
}
