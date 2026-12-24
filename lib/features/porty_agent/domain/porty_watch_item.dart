import 'dart:convert';

/// Qué mira Porty (`porty_watch_items.check_kind`).
enum PortyWatchKind {
  concentration('concentration'),
  goalPace('goal_pace'),
  alertNear('alert_near'),
  topicMove('topic_move'),
  planDrift('plan_drift'),
  earningsSoon('earnings_soon'),
  bigMove('big_move');

  const PortyWatchKind(this.wire);
  final String wire;

  static PortyWatchKind? parse(Object? v) {
    for (final e in values) {
      if (e.wire == v) return e;
    }
    return null;
  }
}

/// Quién puso el ítem: lo sembró el servidor, lo propuso Porty o lo pidió el
/// usuario. En el alta directa solo valen `porty` y `user`.
enum PortyWatchSource {
  defaults('default'),
  porty('porty'),
  user('user');

  const PortyWatchSource(this.wire);
  final String wire;

  static PortyWatchSource? parse(Object? v) {
    for (final e in values) {
      if (e.wire == v) return e;
    }
    return null;
  }
}

/// Un ítem de "lo que Porty vigila": una fila de `porty_watch_items` (RLS:
/// cada usuario los suyos). Inmutable.
class PortyWatchItem {
  const PortyWatchItem({
    required this.id,
    required this.kind,
    this.params = const {},
    this.enabled = true,
    this.source = PortyWatchSource.defaults,
    this.reasonKey,
    this.reasonArgs = const {},
    this.cooldownDays = defaultCooldownDays,
    this.lastCheckedAt,
    this.lastFiredAt,
    required this.createdAt,
  });

  static const defaultCooldownDays = 7;

  final String id;
  final PortyWatchKind kind;
  final Map<String, Object?> params;
  final bool enabled;
  final PortyWatchSource source;

  /// Clave del "por qué lo vigilo" (la app la traduce; si no la conoce, no
  /// muestra motivo).
  final String? reasonKey;
  final Map<String, String> reasonArgs;
  final int cooldownDays;
  final DateTime? lastCheckedAt;
  final DateTime? lastFiredAt;
  final DateTime createdAt;

  String? get ticker => _text(params['ticker']);
  String? get goalId => _text(params['goal_id']);
  int? get threshold {
    final v = params['threshold'];
    return v is num ? v.toInt() : null;
  }

  /// Misma identidad que el índice único del servidor (`check_kind` +
  /// `params`).
  String get identity => identityOf(kind, params);

  static String identityOf(PortyWatchKind kind, Map<String, Object?> params) {
    final keys = params.keys.toList()..sort();
    return '${kind.wire}:${jsonEncode({for (final k in keys) k: params[k]})}';
  }

  /// `null` si la fila no se entiende (tipo desconocido: el servidor puede
  /// sumar tipos antes que la app).
  static PortyWatchItem? fromRow(Map<String, dynamic> row) {
    final id = row['id'];
    final kind = PortyWatchKind.parse(row['check_kind']);
    final created = DateTime.tryParse('${row['created_at']}');
    if (id is! String || kind == null || created == null) return null;
    final params = row['params'];
    final args = row['reason_args'];
    final cooldown = row['cooldown_days'];
    final reason = _text(row['reason_key']);
    return PortyWatchItem(
      id: id,
      kind: kind,
      params: params is Map ? Map<String, Object?>.from(params) : const {},
      enabled: row['enabled'] != false,
      source:
          PortyWatchSource.parse(row['source']) ?? PortyWatchSource.defaults,
      reasonKey: reason,
      reasonArgs:
          args is Map
              ? {
                for (final e in args.entries)
                  if (e.value != null) '${e.key}': '${e.value}',
              }
              : const {},
      cooldownDays: cooldown is num ? cooldown.toInt() : defaultCooldownDays,
      lastCheckedAt: _date(row['last_checked_at']),
      lastFiredAt: _date(row['last_fired_at']),
      createdAt: created,
    );
  }

  PortyWatchItem copyWith({bool? enabled, int? cooldownDays}) => PortyWatchItem(
    id: id,
    kind: kind,
    params: params,
    enabled: enabled ?? this.enabled,
    source: source,
    reasonKey: reasonKey,
    reasonArgs: reasonArgs,
    cooldownDays: cooldownDays ?? this.cooldownDays,
    lastCheckedAt: lastCheckedAt,
    lastFiredAt: lastFiredAt,
    createdAt: createdAt,
  );

  static String? _text(Object? v) {
    final s = v is String ? v.trim() : null;
    return s == null || s.isEmpty ? null : s;
  }

  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.tryParse('$v');
}

/// Lo que la app manda para vigilar algo nuevo (alta directa: el servidor
/// valida `params`, el tope de 20 y el flag).
class PortyWatchDraft {
  const PortyWatchDraft({
    required this.kind,
    this.params = const {},
    this.source = PortyWatchSource.user,
    this.reasonKey,
    this.reasonArgs = const {},
    this.cooldownDays = PortyWatchItem.defaultCooldownDays,
  });

  final PortyWatchKind kind;
  final Map<String, Object?> params;

  /// Solo `porty` o `user`; `default` lo pone el servidor.
  final PortyWatchSource source;
  final String? reasonKey;
  final Map<String, String> reasonArgs;
  final int cooldownDays;

  String get identity => PortyWatchItem.identityOf(kind, params);

  Map<String, Object?> toRow() => {
    'check_kind': kind.wire,
    'params': params,
    'enabled': true,
    'source':
        source == PortyWatchSource.defaults
            ? PortyWatchSource.user.wire
            : source.wire,
    'reason_key': reasonKey,
    'reason_args': reasonArgs,
    'cooldown_days': cooldownDays,
  };
}
