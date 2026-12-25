import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';

/// Un turno de la charla que viaja a `porty-episode` (ya sin datos
/// personales conocidos: la limpieza la hace quien arma el pedido).
class EpisodeTurn {
  const EpisodeTurn({
    required this.at,
    required this.user,
    required this.porty,
    this.tools = const [],
  });

  /// Topes del contrato (el servidor igual recorta).
  static const maxUserChars = 500;
  static const maxPortyChars = 1200;

  final DateTime at;
  final String user;
  final String porty;
  final List<String> tools;

  Map<String, Object?> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'user': _cut(user, maxUserChars),
    'porty': _cut(porty, maxPortyChars),
    'tools': tools,
  };

  static String _cut(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}

/// Una acción de la charla (determinista, de la app).
class EpisodeAction {
  const EpisodeAction({
    required this.kind,
    required this.status,
    this.op,
    this.ticker = '',
  });

  final String kind;
  final String? op;
  final String ticker;
  final String status;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'op': op,
    'ticker': ticker,
    'status': status,
  };
}

/// El pedido a `POST /functions/v1/porty-episode` (hasta 48 KB).
class PortyEpisodeRequest {
  const PortyEpisodeRequest({
    required this.conversationId,
    required this.startedAt,
    required this.endedAt,
    required this.language,
    required this.turns,
    this.turnCount,
    this.actions = const [],
    this.snapshot,
  });

  /// El servidor usa solo los últimos 30 turnos.
  static const maxTurns = 30;
  static const maxActions = 10;

  final String conversationId;
  final DateTime startedAt;
  final DateTime endedAt;

  /// `es` o `en`.
  final String language;
  final List<EpisodeTurn> turns;

  /// El total de turnos de la charla, si se mandan solo los últimos 30.
  final int? turnCount;
  final List<EpisodeAction> actions;
  final EpisodeSnapshot? snapshot;

  Map<String, Object?> toJson() {
    final last =
        turns.length <= maxTurns
            ? turns
            : turns.sublist(turns.length - maxTurns);
    return {
      'conversation_id': conversationId,
      'started_at': startedAt.toUtc().toIso8601String(),
      'ended_at': endedAt.toUtc().toIso8601String(),
      'language': language,
      if (turnCount != null) 'turn_count': turnCount,
      'turns': [for (final t in last) t.toJson()],
      'actions': [for (final a in actions.take(maxActions)) a.toJson()],
      if (snapshot != null) 'snapshot': snapshot!.toJson(),
    };
  }
}
