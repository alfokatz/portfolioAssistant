/// De dónde viene una fila de "Lo que hizo Porty" (`porty_activity.source`).
enum PortyActivitySource {
  /// Una acción que el usuario aprobó en el chat.
  chat('chat'),

  /// Una corrida de fondo de Porty (revisión, aviso, pedido agendado).
  background('background');

  const PortyActivitySource(this.wire);
  final String wire;

  static PortyActivitySource? parse(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

/// Claves de texto (`label_key`) de las corridas de fondo. La acción del chat
/// trae la suya (`porty_action_*`).
abstract final class PortyRunLabels {
  static const silent = 'activity_run_silent';
  static const heartbeat = 'activity_run_heartbeat';
  static const followup = 'activity_run_followup';
  static const dream = 'activity_run_dream';
  static const skipped = 'activity_run_skipped';
  static const failed = 'activity_run_failed';

  /// Las que tienen texto en `es-ES.json` / `en-US.json`. Otra clave:
  /// texto genérico.
  static const known = {silent, heartbeat, followup, dream, skipped, failed};
}

Map<String, Object?> _map(Object? v) =>
    v is Map ? Map<String, Object?>.from(v) : <String, Object?>{};

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v');

/// Una fila de la vista `porty_activity`: acciones del chat y corridas de
/// fondo con la misma forma.
class PortyActivityItem {
  const PortyActivityItem({
    required this.id,
    required this.at,
    required this.source,
    required this.kind,
    required this.labelKey,
    required this.status,
    this.labelArgs = const {},
    this.reason,
    this.undoable = false,
    this.undoUntil,
  });

  final String id;
  final DateTime at;
  final PortyActivitySource source;

  /// Acción: `buy`, `sell`, `alert`...; corrida: `followup`, `heartbeat`,
  /// `dream`.
  final String kind;
  final String labelKey;
  final Map<String, Object?> labelArgs;

  /// Acción: `done`, `undone`, `undo_failed`. Corrida: `silent`, `delivered`,
  /// `degraded`, `skipped`, `failed`, `done`.
  final String status;
  final String? reason;
  final bool undoable;
  final DateTime? undoUntil;

  bool get isChat => source == PortyActivitySource.chat;

  /// La corrida de dreaming ("Ordené tu memoria").
  bool get isDream =>
      source == PortyActivitySource.background && kind == 'dream';

  /// Cuántas memorias juntó / reescribió / borró el dreaming.
  int get dreamMerged => _count('merged_from');
  int get dreamUpdated => _count('updated');
  int get dreamDeleted => _count('deleted');

  int _count(String key) {
    final n = labelArgs[key];
    return n is num && n > 0 ? n.toInt() : 0;
  }

  /// Una corrida que revisó y no tenía nada para avisar.
  bool get isSilentRun =>
      source == PortyActivitySource.background && status == 'silent';

  /// Cuántas cosas revisó una corrida silenciosa (0 si no se sabe).
  int get itemsChecked {
    final n = labelArgs['items'];
    if (n is num && n > 0) return n.toInt();
    return 0;
  }

  /// Argumentos del texto, listos para `tr(namedArgs: ...)`.
  Map<String, String> get namedArgs => {
    for (final e in labelArgs.entries) e.key: '${e.value}',
  };

  /// Se ofrece "Deshacer" ahora: la base lo marcó vigente y la ventana sigue
  /// abierta a la hora [now].
  bool canUndo(DateTime now) =>
      (isChat || isDream) &&
      undoable && (undoUntil == null || now.isBefore(undoUntil!));

  PortyActivityItem copyWith({
    String? status,
    String? reason,
    bool? undoable,
  }) =>
      PortyActivityItem(
        id: id,
        at: at,
        source: source,
        kind: kind,
        labelKey: labelKey,
        labelArgs: labelArgs,
        status: status ?? this.status,
        reason: reason ?? this.reason,
        undoable: undoable ?? this.undoable,
        undoUntil: undoUntil,
      );

  /// `null` si la fila está rota (se salta).
  static PortyActivityItem? fromRow(Map<String, dynamic> row) {
    final id = row['id'] as String?;
    final at = _date(row['at']);
    final source = PortyActivitySource.parse(row['source']);
    final kind = row['kind'] as String?;
    final labelKey = row['label_key'] as String?;
    final status = row['status'] as String?;
    if (id == null ||
        at == null ||
        source == null ||
        kind == null ||
        labelKey == null ||
        status == null) {
      return null;
    }
    return PortyActivityItem(
      id: id,
      at: at,
      source: source,
      kind: kind,
      labelKey: labelKey,
      labelArgs: _map(row['label_args']),
      status: status,
      reason: row['reason'] as String?,
      undoable: row['undoable'] == true,
      undoUntil: _date(row['undo_until']),
    );
  }
}
