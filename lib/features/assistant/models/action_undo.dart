import 'dart:convert';

/// Qué hace el inverso de una acción de Porty (`undo.op`, ver la tabla de
/// inversos en la spec de F2). Lo ejecuta `PortyUndoExecutor` con los mismos
/// notifiers que ejecutaron la acción.
enum UndoOp {
  /// Compra registrada: borra el lote que se creó (`position_id`).
  deletePosition('delete_position'),

  /// Alerta creada: la borra (`alert_id`).
  deleteAlert('delete_alert'),

  /// Alerta pausada o reactivada: vuelve al estado anterior (`active`).
  setAlertStatus('set_alert_status'),

  /// Alerta borrada: se vuelve a crear con los mismos campos (`alert`). El
  /// id es nuevo.
  restoreAlert('restore_alert'),

  /// Dejó de seguir un ticker: vuelve a seguirlo (`ticker`, `notify`).
  watch('watch'),

  /// Empezó a seguir un ticker: lo deja de seguir (`ticker`).
  unwatch('unwatch'),

  /// Avisos de un ticker seguido: vuelven a como estaban (`ticker`, `notify`).
  setWatchNotify('set_watch_notify'),

  /// Meta tocada: vuelve a los campos anteriores (`goal_id`, `fields`).
  restoreGoal('restore_goal'),

  /// Plan de cartera: vuelve al anterior, o queda sin plan si no había
  /// (`plan`: fila o `null`).
  restoreAllocation('restore_allocation'),

  /// Ajustes: vuelven a los valores anteriores (`changes`).
  restoreSettings('restore_settings'),

  /// Aviso agendado en el chat: lo borra (`schedule_id`).
  deleteSchedule('delete_schedule'),

  /// Aviso pausado o reactivado: vuelve al estado anterior (`schedule_id`,
  /// `active`).
  setScheduleStatus('set_schedule_status'),

  /// Vigilancia sumada en el chat: la saca (`watch_id`).
  deleteWatch('delete_watch'),

  /// Vigilancia sacada en el chat: se vuelve a sumar con los mismos campos
  /// (`kind`, `params`, `source`, `reason_key`, `reason_args`,
  /// `cooldown_days`, `enabled`). El id es nuevo.
  restoreWatch('restore_watch'),

  /// Aporte anotado en el chat (B6): lo borra (`contribution_id`, `goal_id`).
  /// Con el saldo de afuera que el aporte sumó: la RPC lo resta.
  deleteGoalContribution('delete_goal_contribution');

  const UndoOp(this.wire);

  final String wire;

  static UndoOp? parse(Object? v) {
    for (final op in values) {
      if (op.wire == v) return op;
    }
    return null;
  }
}

/// El inverso de una acción, capturado **antes** de escribir (salvo lo que
/// solo se sabe después, como el id del lote creado). Viaja en
/// `porty_actions.undo` como JSON plano, versión 1:
///
/// ```json
/// {"v": 1, "op": "delete_position", "position_id": "…",
///  "expect": {"ticker": "VOO", "quantity": 3, "purchase_price": 520.0}}
/// ```
///
/// [expect] es la precondición: lo que tiene que seguir siendo cierto para
/// que deshacer no pise un cambio posterior del usuario. Si no se cumple,
/// no se escribe nada ("Ya cambió desde entonces").
class ActionUndo {
  const ActionUndo({
    required this.op,
    this.args = const {},
    this.expect = const {},
  });

  static const version = 1;

  /// La columna `undo` admite 4096 bytes; con margen.
  static const maxJsonBytes = 3500;

  final UndoOp op;

  /// Los datos propios del [op] (ver [UndoOp]).
  final Map<String, Object?> args;

  /// Precondición: cada clave tiene que coincidir con el estado actual.
  final Map<String, Object?> expect;

  Map<String, Object?> toJson() => {
    'v': version,
    'op': op.wire,
    ...args,
    if (expect.isNotEmpty) 'expect': expect,
  };

  /// Lo que se guarda en `porty_actions.undo`; `null` si no entra en la
  /// columna (la acción queda sin deshacer, nunca con un inverso cortado).
  Map<String, Object?>? toColumn() {
    final json = toJson();
    return utf8.encode(jsonEncode(json)).length <= maxJsonBytes ? json : null;
  }

  /// `null` si [json] no es un inverso que esta versión entienda.
  static ActionUndo? fromJson(Object? json) {
    if (json is! Map) return null;
    if (json['v'] != version) return null;
    final op = UndoOp.parse(json['op']);
    if (op == null) return null;
    final expect = json['expect'];
    return ActionUndo(
      op: op,
      expect: expect is Map ? Map<String, Object?>.from(expect) : const {},
      args: {
        for (final e in json.entries)
          if (e.key != 'v' && e.key != 'op' && e.key != 'expect')
            '${e.key}': e.value,
      },
    );
  }

  /// ¿El estado actual [actual] cumple la precondición? Las claves de más
  /// en [actual] no importan; una clave que falta, sí.
  bool expectationMet(Map<String, Object?> actual) {
    for (final e in expect.entries) {
      if (!actual.containsKey(e.key)) return false;
      if (!_same(e.value, actual[e.key])) return false;
    }
    return true;
  }

  static bool _same(Object? a, Object? b) {
    if (a is num && b is num) return (a - b).abs() <= 1e-6;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final k in a.keys) {
        if (!b.containsKey(k) || !_same(a[k], b[k])) return false;
      }
      return true;
    }
    return a == b;
  }
}
