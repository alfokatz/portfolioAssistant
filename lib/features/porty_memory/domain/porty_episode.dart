/// Un pendiente de una charla ("open loop"). Lo escribe el modelo (o la app,
/// con las propuestas sin confirmar) y el usuario lo puede descartar.
enum PortyLoopKind {
  question('question'),
  decision('decision'),
  task('task');

  const PortyLoopKind(this.wire);
  final String wire;

  static PortyLoopKind? parse(Object? v) {
    for (final k in values) {
      if (k.wire == v) return k;
    }
    return null;
  }
}

enum PortyLoopStatus {
  open('open'),
  resolved('resolved'),
  dismissed('dismissed');

  const PortyLoopStatus(this.wire);
  final String wire;

  static PortyLoopStatus? parse(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

class PortyOpenLoop {
  const PortyOpenLoop({
    required this.id,
    required this.text,
    this.kind = PortyLoopKind.question,
    this.status = PortyLoopStatus.open,
    this.fromApp = false,
  });

  final String id;
  final String text;
  final PortyLoopKind kind;
  final PortyLoopStatus status;

  /// `source = app` (determinista) en vez de `model`.
  final bool fromApp;

  bool get isOpen => status == PortyLoopStatus.open;

  /// `null` si la fila no sirve (sin id o sin texto).
  static PortyOpenLoop? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String?)?.trim();
    final text = (raw['text'] as String?)?.trim();
    if (id == null || id.isEmpty || text == null || text.isEmpty) return null;
    return PortyOpenLoop(
      id: id,
      text: text,
      kind: PortyLoopKind.parse(raw['kind']) ?? PortyLoopKind.question,
      status: PortyLoopStatus.parse(raw['status']) ?? PortyLoopStatus.open,
      fromApp: raw['source'] == 'app',
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'kind': kind.wire,
    'status': status.wire,
    'source': fromApp ? 'app' : 'model',
  };

  PortyOpenLoop copyWith({PortyLoopStatus? status}) => PortyOpenLoop(
    id: id,
    text: text,
    kind: kind,
    status: status ?? this.status,
    fromApp: fromApp,
  );

  @override
  bool operator ==(Object other) =>
      other is PortyOpenLoop &&
      other.id == id &&
      other.text == text &&
      other.kind == kind &&
      other.status == status &&
      other.fromApp == fromApp;

  @override
  int get hashCode => Object.hash(id, text, kind, status, fromApp);
}

/// Una tenencia en la foto de la cartera al cerrar la charla.
class EpisodeHolding {
  const EpisodeHolding({
    required this.ticker,
    required this.price,
    required this.weightPct,
  });

  final String ticker;
  final double price;
  final double weightPct;

  static EpisodeHolding? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final ticker = (raw['ticker'] as String?)?.trim().toUpperCase();
    final price = raw['price'];
    final weight = raw['weight_pct'];
    if (ticker == null || ticker.isEmpty || price is! num || weight is! num) {
      return null;
    }
    return EpisodeHolding(
      ticker: ticker,
      price: price.toDouble(),
      weightPct: weight.toDouble(),
    );
  }

  Map<String, Object?> toJson() => {
    'ticker': ticker,
    'price': price,
    'weight_pct': weightPct,
  };
}

/// La foto mínima de la cartera al cerrar la charla (determinista, de la
/// app). La apertura (F3) la compara con la cartera de hoy.
class EpisodeSnapshot {
  const EpisodeSnapshot({
    required this.asOf,
    required this.holdings,
    this.totalValueUsd,
  });

  /// Tope de tenencias que viajan.
  static const maxHoldings = 15;

  final DateTime asOf;
  final double? totalValueUsd;
  final List<EpisodeHolding> holdings;

  static EpisodeSnapshot? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final asOf = DateTime.tryParse('${raw['as_of']}');
    if (asOf == null) return null;
    final list = raw['holdings'];
    final total = raw['total_value_usd'];
    return EpisodeSnapshot(
      asOf: asOf,
      totalValueUsd: total is num ? total.toDouble() : null,
      holdings: [
        if (list is List)
          for (final h in list)
            if (EpisodeHolding.fromJson(h) case final holding?) holding,
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'as_of': asOf.toUtc().toIso8601String(),
    if (totalValueUsd != null) 'total_value_usd': totalValueUsd,
    'holdings': [for (final h in holdings.take(maxHoldings)) h.toJson()],
  };
}

/// Una charla resumida (fila de `porty_episodes`). Nunca la transcripción.
class PortyEpisode {
  const PortyEpisode({
    required this.id,
    required this.conversationId,
    required this.endedAt,
    required this.summary,
    this.startedAt,
    this.turnCount = 1,
    this.language = 'es',
    this.openLoops = const [],
    this.tickers = const [],
    this.snapshot,
  });

  final String id;
  final String conversationId;
  final DateTime? startedAt;
  final DateTime endedAt;
  final int turnCount;
  final String language;
  final String summary;
  final List<PortyOpenLoop> openLoops;
  final List<String> tickers;
  final EpisodeSnapshot? snapshot;

  /// Las columnas que la app lee (sin `actions` ni `prompt_version`).
  static const columns =
      'id, conversation_id, started_at, ended_at, turn_count, language, '
      'summary, open_loops, tickers, snapshot';

  /// Los pendientes abiertos.
  List<PortyOpenLoop> get activeLoops => [
    for (final l in openLoops)
      if (l.isOpen) l,
  ];

  /// `null` si la fila no sirve.
  static PortyEpisode? fromRow(Map<String, dynamic> row) {
    final id = row['id'];
    final conversationId = row['conversation_id'];
    final ended = DateTime.tryParse('${row['ended_at']}');
    final summary = (row['summary'] as String?)?.trim();
    if (id is! String || conversationId is! String || ended == null) {
      return null;
    }
    if (summary == null || summary.isEmpty) return null;
    final loops = row['open_loops'];
    final tickers = row['tickers'];
    final turns = row['turn_count'];
    return PortyEpisode(
      id: id,
      conversationId: conversationId,
      startedAt: DateTime.tryParse('${row['started_at']}'),
      endedAt: ended,
      turnCount: turns is num ? turns.toInt() : 1,
      language: row['language'] == 'en' ? 'en' : 'es',
      summary: summary,
      openLoops: [
        if (loops is List)
          for (final l in loops)
            if (PortyOpenLoop.fromJson(l) case final loop?) loop,
      ],
      tickers: [
        if (tickers is List)
          for (final t in tickers)
            if (t is String && t.trim().isNotEmpty) t.trim().toUpperCase(),
      ],
      snapshot: EpisodeSnapshot.fromJson(row['snapshot']),
    );
  }

  /// La respuesta de `porty-episode` (`episode`: id, summary, open_loops,
  /// tickers) no trae las fechas: las pone quien manda.
  static PortyEpisode? fromEndpoint(
    Object? raw, {
    required String conversationId,
    required DateTime endedAt,
    required String language,
    int turnCount = 1,
  }) {
    if (raw is! Map) return null;
    return fromRow({
      ...Map<String, dynamic>.from(raw),
      'conversation_id': conversationId,
      'ended_at': endedAt.toUtc().toIso8601String(),
      'language': language,
      'turn_count': turnCount,
    });
  }

  PortyEpisode withLoops(List<PortyOpenLoop> loops) => PortyEpisode(
    id: id,
    conversationId: conversationId,
    startedAt: startedAt,
    endedAt: endedAt,
    turnCount: turnCount,
    language: language,
    summary: summary,
    openLoops: loops,
    tickers: tickers,
    snapshot: snapshot,
  );
}
