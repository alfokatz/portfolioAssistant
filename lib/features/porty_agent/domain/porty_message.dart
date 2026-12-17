import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';

/// De dónde viene el mensaje (`porty_messages.kind`).
enum PortyMessageKind {
  followup('followup'),
  heartbeat('heartbeat'),
  dreamNote('dream_note');

  const PortyMessageKind(this.wire);
  final String wire;

  static PortyMessageKind? parse(Object? v) {
    for (final e in values) {
      if (e.wire == v) return e;
    }
    return null;
  }
}

/// Lo que el usuario hace con un mensaje (`porty_message_mark`).
enum PortyMessageAction {
  read('read'),
  dismiss('dismiss'),
  useful('useful'),
  notUseful('not_useful');

  const PortyMessageAction(this.wire);
  final String wire;
}

/// Un dato que sostiene un número del mensaje ("de dónde sale"). El modelo
/// no inventa números: cada uno está acá con su fuente y su fecha.
class PortyFact {
  const PortyFact({
    required this.id,
    required this.label,
    required this.value,
    this.unit,
    this.asOf,
    this.source,
    this.isPrivate = false,
    this.ticker,
  });

  final String id;
  final String label;

  /// Número o texto.
  final Object value;

  /// `usd`, `pct`, `shares`… o `null`.
  final String? unit;
  final DateTime? asOf;
  final String? source;

  /// Un monto del usuario (marca lo que no sale en un push sin montos).
  final bool isPrivate;

  /// El activo del dato (p. ej. el de un movimiento), si lo tiene.
  final String? ticker;

  static PortyFact? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final label = raw['label'];
    final value = raw['value'];
    if (id is! String ||
        label is! String ||
        (value is! num && value is! String)) {
      return null;
    }
    return PortyFact(
      id: id,
      label: label,
      value: value as Object,
      unit: raw['unit'] is String ? raw['unit'] as String : null,
      asOf:
          raw['as_of'] is String
              ? DateTime.tryParse(raw['as_of'] as String)
              : null,
      source: raw['source'] is String ? raw['source'] as String : null,
      isPrivate: raw['private'] == true,
      ticker: raw['ticker'] is String ? raw['ticker'] as String : null,
    );
  }
}

/// Un titular textual de "lo que se publicó sobre lo que se te movió"
/// (B1). La app lo muestra tal cual salió: título, medio, hora y enlace.
class PortyHeadline {
  const PortyHeadline({
    required this.id,
    required this.title,
    required this.source,
    required this.url,
    this.publishedAt,
  });

  final String id;
  final String title;

  /// El medio ("Reuters").
  final String source;

  /// Siempre `https` (si no, el titular se descarta al leerlo).
  final Uri url;

  /// UTC; la pantalla lo muestra en hora local.
  final DateTime? publishedAt;

  static PortyHeadline? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final source = raw['source'];
    final url =
        raw['url'] is String ? Uri.tryParse(raw['url'] as String) : null;
    if (id is! String ||
        title is! String ||
        title.trim().isEmpty ||
        source is! String ||
        source.trim().isEmpty ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty) {
      return null;
    }
    return PortyHeadline(
      id: id,
      title: title.trim(),
      source: source.trim(),
      url: url,
      publishedAt:
          raw['published_at'] is String
              ? DateTime.tryParse(raw['published_at'] as String)
              : null,
    );
  }
}

/// Un mensaje de Porty en la bandeja: una fila de `porty_messages` (RLS:
/// select propio; las marcas van por RPC). Inmutable.
class PortyMessage {
  const PortyMessage({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.question,
    this.facts = const [],
    this.chips = const [],
    this.readAt,
    this.dismissedAt,
    this.feedback,
    this.expiresAt,
    this.variant,
    this.headlines = const [],
    this.aiOrdered = false,
  });

  final String id;
  final PortyMessageKind kind;
  final String title;
  final String body;

  /// Para "Preguntale a Porty": abre el chat con esto (un turno normal).
  final String? question;
  final List<PortyFact> facts;

  /// Próximos pasos de la lista cerrada (contrato F3). Lo que no está en la
  /// lista no se muestra.
  final List<NextStep> chips;
  final DateTime createdAt;
  final DateTime? readAt;
  final DateTime? dismissedAt;

  /// `useful` | `not_useful` | `null`.
  final String? feedback;
  final DateTime? expiresAt;

  /// `'why_moved'`, `'goal_pace'` o `null` (mensaje común). Cualquier otro
  /// valor se ignora.
  final String? variant;

  /// Hasta 3 titulares textuales, en el orden que se muestra.
  final List<PortyHeadline> headlines;

  /// `true`: el modelo eligió y ordenó los titulares. El rótulo lo pone la
  /// pantalla ("Ordenado por Porty"); el servidor no manda texto de marca.
  final bool aiOrdered;

  static const whyMovedVariant = 'why_moved';
  static const goalPaceVariant = 'goal_pace';

  bool get isWhyMoved => variant == whyMovedVariant;
  bool get isGoalPace => variant == goalPaceVariant;

  /// B6: el `goal_id` del chip de la hoja de aportes. El nombre de la meta
  /// nunca viaja en el mensaje: la app lo busca con este id.
  String? get goalPaceGoalId {
    for (final c in chips) {
      if (c is NextStepSheet && c.sheet == NextStepSheetKind.goalContribution) {
        final id = c.prefill['goal_id'];
        if (id is String && id.isNotEmpty) return id;
      }
    }
    return null;
  }

  /// `(aportado, necesario)` de las últimas 4 semanas, de los datos `f1` y
  /// `f2`; `null` si falta alguno.
  ({double done, double needed})? get goalPaceAmounts {
    double? at(String id) {
      for (final f in facts) {
        if (f.id == id && f.value is num) return (f.value as num).toDouble();
      }
      return null;
    }

    final done = at('f1');
    final needed = at('f2');
    return done == null || needed == null
        ? null
        : (done: done, needed: needed);
  }

  /// El ticker del dato `ticker` de [facts] (el del movimiento), si viene.
  String? get whyMovedTicker {
    for (final f in facts) {
      if (f.ticker != null) return f.ticker;
    }
    return null;
  }

  bool get isUnread => readAt == null && dismissedAt == null;

  /// `null` si la fila viene rota.
  static PortyMessage? fromRow(Map<String, dynamic> row) {
    final kind = PortyMessageKind.parse(row['kind']);
    final id = row['id'];
    final title = row['title'];
    final body = row['body'];
    final created = DateTime.tryParse('${row['created_at']}');
    if (kind == null ||
        id is! String ||
        title is! String ||
        body is! String ||
        created == null) {
      return null;
    }
    DateTime? at(String key) =>
        row[key] is String ? DateTime.tryParse(row[key] as String) : null;
    final question = row['question'];
    final feedback = row['feedback'];
    return PortyMessage(
      id: id,
      kind: kind,
      title: title,
      body: body,
      question:
          question is String && question.trim().isNotEmpty
              ? question.trim()
              : null,
      facts: [
        if (row['facts'] is List)
          for (final f in row['facts'] as List)
            if (PortyFact.fromJson(f) case final fact?) fact,
      ],
      chips: parseChips(row['chips']),
      createdAt: created,
      readAt: at('read_at'),
      dismissedAt: at('dismissed_at'),
      feedback:
          feedback == 'useful' || feedback == 'not_useful'
              ? feedback as String
              : null,
      expiresAt: at('expires_at'),
      variant:
          row['variant'] == whyMovedVariant || row['variant'] == goalPaceVariant
              ? row['variant'] as String
              : null,
      headlines: [
        if (row['variant'] == whyMovedVariant && row['headlines'] is List)
          for (final h in (row['headlines'] as List).take(maxHeadlines))
            if (PortyHeadline.fromJson(h) case final headline?) headline,
      ],
      aiOrdered: row['ai_ordered'] == true,
    );
  }

  static const maxHeadlines = 3;

  /// Los chips del JSON de `porty_messages.chips` (contrato F3). Sin
  /// rótulo de la lista cerrada, sin ruta o sin hoja conocida: se descarta.
  static List<NextStep> parseChips(Object? raw) {
    if (raw is! List) return const [];
    final out = <NextStep>[];
    for (final c in raw) {
      if (c is! Map) continue;
      final label = c['label_key'];
      if (label is! String || !NextStepCatalog.allLabels.contains(label)) {
        continue;
      }
      final args = {
        if (c['args'] is Map)
          for (final e in (c['args'] as Map).entries) '${e.key}': '${e.value}',
      };
      final step = switch (c['kind']) {
        'ask'
            when c['question_key'] is String &&
                NextStepCatalog.askQuestions.contains(c['question_key']) =>
          NextStepAsk(
            labelKey: label,
            questionKey: c['question_key'] as String,
            labelArgs: args,
            args: args,
          ),
        'open' when c['route'] is String && _routes.contains(c['route']) =>
          NextStepOpen(
            labelKey: label,
            routeName: c['route'] as String,
            labelArgs: args,
            args: args,
          ),
        'sheet' when _sheet(c['sheet']) != null => NextStepSheet(
          labelKey: label,
          sheet: _sheet(c['sheet'])!,
          labelArgs: args,
          prefill:
              c['prefill'] is Map
                  ? Map<String, Object?>.from(c['prefill'] as Map)
                  : const {},
        ),
        _ => null,
      };
      if (step != null) out.add(step);
    }
    return out;
  }

  static const _routes = {
    NextStepRoute.portfolio,
    NextStepRoute.allocation,
    NextStepRoute.goalDetail,
    NextStepRoute.alerts,
  };

  static NextStepSheetKind? _sheet(Object? v) {
    for (final e in NextStepSheetKind.values) {
      if (e.wire == v) return e;
    }
    return null;
  }

  PortyMessage copyWith({
    DateTime? readAt,
    DateTime? dismissedAt,
    String? feedback,
  }) => PortyMessage(
    id: id,
    kind: kind,
    title: title,
    body: body,
    question: question,
    facts: facts,
    chips: chips,
    createdAt: createdAt,
    readAt: readAt ?? this.readAt,
    dismissedAt: dismissedAt ?? this.dismissedAt,
    feedback: feedback ?? this.feedback,
    expiresAt: expiresAt,
    variant: variant,
    headlines: headlines,
    aiOrdered: aiOrdered,
  );
}
