/// Qué tipo de acción registró Porty (`porty_actions.kind`).
enum PortyActionKind {
  buy('buy'),
  sell('sell'),
  delete('delete'),
  alert('alert'),
  watch('watch'),
  manage('manage');

  const PortyActionKind(this.wire);
  final String wire;

  static PortyActionKind? parse(Object? v) {
    for (final k in values) {
      if (k.wire == v) return k;
    }
    return null;
  }
}

/// Cómo terminó el deshacer (`porty_actions.status`).
enum PortyActionStatus {
  /// Hecha y todavía vigente.
  done('done'),

  /// El usuario la deshizo.
  undone('undone'),

  /// Se intentó deshacer pero lo que había ya cambió.
  undoFailed('undo_failed');

  const PortyActionStatus(this.wire);
  final String wire;

  static PortyActionStatus parse(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return PortyActionStatus.done;
  }
}

/// Claves de texto (`label_key`) de cada acción. La fila guarda la clave y
/// sus argumentos, nunca texto libre: se traduce al mostrarla, en el idioma
/// de ese momento. Los argumentos van como texto ya formateado
/// (`{ticker}`, `{quantity}`, `{goal}`, `{title}`).
abstract final class PortyActionLabels {
  static const buy = 'porty_action_buy';
  static const sell = 'porty_action_sell';
  static const delete = 'porty_action_delete';
  static const alertCreate = 'porty_action_alert_create';
  static const watch = 'porty_action_watch';

  /// Clave para la acción [kind] / [op] (`ManageOp.wire`). Para `manage` es
  /// `porty_action_<op>`; todas están en `es-ES.json` y `en-US.json`.
  static String keyFor(PortyActionKind kind, {String? op}) => switch (kind) {
    PortyActionKind.buy => buy,
    PortyActionKind.sell => sell,
    PortyActionKind.delete => delete,
    PortyActionKind.alert => alertCreate,
    PortyActionKind.watch => watch,
    PortyActionKind.manage => 'porty_action_${op ?? 'unknown'}',
  };

  /// Las `op` de `manage` que tienen clave de texto.
  static const manageOps = [
    'unwatch',
    'watch_notify_on',
    'watch_notify_off',
    'alert_pause',
    'alert_resume',
    'alert_delete',
    'goal_delete',
    'goal_achieved',
    'goal_holdings',
    'goal_outside_savings',
    'goal_contribution',
    'allocation_save',
    'settings_change',
    'memory_clear',
    'broker_sync',
    'broker_connect',
    'broker_disconnect',
    'schedule_create',
    'schedule_pause',
    'schedule_resume',
    'schedule_cancel',
    'watch_add',
    'watch_remove',
  ];

  static final _pattern = RegExp(r'^[a-z0-9_]{3,80}$');

  /// Lo que exige la columna (`label_key ~ '^[a-z0-9_]{3,80}$'`).
  static bool isValidKey(String key) => _pattern.hasMatch(key);
}

Map<String, Object?> _map(Object? v) =>
    v is Map ? Map<String, Object?>.from(v) : <String, Object?>{};

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v');

/// Una acción que Porty hizo por el usuario después de que la confirmó (fila
/// de `porty_actions`).
class PortyActionRecord {
  const PortyActionRecord({
    required this.id,
    required this.proposalId,
    required this.kind,
    required this.labelKey,
    required this.createdAt,
    this.conversationId,
    this.turnId,
    this.batchId,
    this.op,
    this.labelArgs = const {},
    this.targetRef = const {},
    this.undo,
    this.undoUntil,
    this.status = PortyActionStatus.done,
    this.undoneAt,
  });

  final String id;
  final String? conversationId;
  final String? turnId;
  final String proposalId;

  /// Las acciones de una misma hoja comparten lote.
  final String? batchId;
  final PortyActionKind kind;

  /// `ManageOp.wire` cuando [kind] es `manage`.
  final String? op;
  final String labelKey;
  final Map<String, Object?> labelArgs;
  final Map<String, Object?> targetRef;

  /// El inverso (`ActionUndo` v1, JSON opaco: lo interpreta quien lo ejecuta).
  /// `null` = no se puede deshacer.
  final Map<String, Object?>? undo;
  final DateTime? undoUntil;
  final PortyActionStatus status;
  final DateTime createdAt;
  final DateTime? undoneAt;

  /// Argumentos del texto, listos para `tr(namedArgs: ...)`.
  Map<String, String> get namedArgs => {
    for (final e in labelArgs.entries) e.key: '${e.value}',
  };

  /// Esta acción nunca se va a poder deshacer (venta, borrado, bróker...).
  bool get neverUndoable => undo == null;

  /// Se puede deshacer ahora: vigente, con inverso y dentro de la ventana.
  bool canUndo(DateTime now) =>
      status == PortyActionStatus.done &&
      undo != null &&
      undoUntil != null &&
      now.isBefore(undoUntil!);

  static PortyActionRecord? fromRow(Map<String, dynamic> row) {
    final id = row['id'] as String?;
    final proposalId = row['proposal_id'] as String?;
    final kind = PortyActionKind.parse(row['kind']);
    final labelKey = row['label_key'] as String?;
    final createdAt = _date(row['created_at']);
    if (id == null ||
        proposalId == null ||
        kind == null ||
        labelKey == null ||
        createdAt == null) {
      return null;
    }
    final undo = row['undo'];
    return PortyActionRecord(
      id: id,
      conversationId: row['conversation_id'] as String?,
      turnId: row['turn_id'] as String?,
      proposalId: proposalId,
      batchId: row['batch_id'] as String?,
      kind: kind,
      op: row['op'] as String?,
      labelKey: labelKey,
      labelArgs: _map(row['label_args']),
      targetRef: _map(row['target_ref']),
      undo: undo is Map ? Map<String, Object?>.from(undo) : null,
      undoUntil: _date(row['undo_until']),
      status: PortyActionStatus.parse(row['status']),
      createdAt: createdAt,
      undoneAt: _date(row['undone_at']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'conversation_id': conversationId,
    'turn_id': turnId,
    'proposal_id': proposalId,
    'batch_id': batchId,
    'kind': kind.wire,
    'op': op,
    'label_key': labelKey,
    'label_args': labelArgs,
    'target_ref': targetRef,
    'undo': undo,
    'undo_until': undoUntil?.toUtc().toIso8601String(),
    'status': status.wire,
    'created_at': createdAt.toUtc().toIso8601String(),
    'undone_at': undoneAt?.toUtc().toIso8601String(),
  };

  PortyActionRecord copyWith({PortyActionStatus? status, DateTime? undoneAt}) =>
      PortyActionRecord(
        id: id,
        conversationId: conversationId,
        turnId: turnId,
        proposalId: proposalId,
        batchId: batchId,
        kind: kind,
        op: op,
        labelKey: labelKey,
        labelArgs: labelArgs,
        targetRef: targetRef,
        undo: undo,
        undoUntil: undoUntil,
        status: status ?? this.status,
        createdAt: createdAt,
        undoneAt: undoneAt ?? this.undoneAt,
      );
}

/// Lo que la app registra al ejecutar una acción (insert en `porty_actions`).
/// El inverso se captura **antes** de escribir.
class PortyActionDraft {
  PortyActionDraft({
    required this.proposalId,
    required this.kind,
    required this.labelKey,
    this.conversationId,
    this.turnId,
    this.batchId,
    this.op,
    this.labelArgs = const {},
    this.targetRef = const {},
    this.undo,
    DateTime? now,
  }) : assert(proposalId.length <= 64, 'proposal_id: máximo 64'),
       assert(PortyActionLabels.isValidKey(labelKey), 'label_key inválida'),
       undoUntil = undo == null ? null : (now ?? DateTime.now()).add(undoWindow);

  /// Cuánto tiempo se puede deshacer.
  static const undoWindow = Duration(days: 7);

  final String? conversationId;
  final String? turnId;
  final String proposalId;
  final String? batchId;
  final PortyActionKind kind;
  final String? op;
  final String labelKey;
  final Map<String, Object?> labelArgs;
  final Map<String, Object?> targetRef;
  final Map<String, Object?>? undo;
  final DateTime? undoUntil;

  /// El cuerpo del insert. Sin `user_id` (la base usa `auth.uid()`) ni
  /// `status` (default `done`).
  Map<String, Object?> toJson() => {
    'conversation_id': conversationId,
    'turn_id': turnId,
    'proposal_id': proposalId,
    'batch_id': batchId,
    'kind': kind.wire,
    'op': op,
    'label_key': labelKey,
    'label_args': labelArgs,
    'target_ref': targetRef,
    'undo': undo,
    'undo_until': undoUntil?.toUtc().toIso8601String(),
  };
}
