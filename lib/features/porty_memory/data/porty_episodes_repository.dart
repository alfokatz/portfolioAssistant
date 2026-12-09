import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode_request.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

sealed class PortyEpisodesFailure implements Exception {
  const PortyEpisodesFailure();
}

/// Sin sesión o sin Supabase.
class PortyEpisodesUnavailable extends PortyEpisodesFailure {
  const PortyEpisodesUnavailable();
}

/// La base rechazó o no contestó.
class PortyEpisodesRequestFailed extends PortyEpisodesFailure {
  const PortyEpisodesRequestFailed();
}

/// Por qué falló el envío a `porty-episode`.
enum PortyEpisodeSendFailureType {
  /// 400: bug de la app; no reintentar.
  invalidBody,

  /// 401: sesión vencida.
  unauthorized,

  /// 413: recortar y no reintentar igual.
  bodyTooLarge,

  /// 429: más tarde.
  rateLimited,

  /// 5xx o respuesta ilegible: más tarde.
  server,

  /// Sin red, timeout o función sin configurar.
  network,
}

/// El envío del episodio falló. [retryable] dice si la transcripción
/// pendiente tiene que quedar guardada para reintentar.
class PortyEpisodeSendFailure extends PortyEpisodesFailure {
  const PortyEpisodeSendFailure(this.type);

  final PortyEpisodeSendFailureType type;

  bool get retryable => switch (type) {
    PortyEpisodeSendFailureType.invalidBody ||
    PortyEpisodeSendFailureType.bodyTooLarge => false,
    _ => true,
  };

  @override
  String toString() => 'PortyEpisodeSendFailure($type)';
}

/// Lo que contestó `porty-episode` con 200.
sealed class PortyEpisodeSendResult {
  const PortyEpisodeSendResult();
}

/// Se guardó (`degraded`: el respaldo determinista, no el resumen del
/// modelo). Hay que borrar la transcripción pendiente.
class PortyEpisodeSaved extends PortyEpisodeSendResult {
  const PortyEpisodeSaved({required this.episode, this.degraded = false});

  final PortyEpisode episode;
  final bool degraded;
}

/// El servidor decidió no guardar. [keepPending] = reintentar otro día.
class PortyEpisodeSkipped extends PortyEpisodeSendResult {
  const PortyEpisodeSkipped(this.reason);

  /// `disabled`, `remember_off`, `no_notice`, `too_short`, `daily_cap`,
  /// `budget`, `kill_switch`, `stale`.
  final String reason;

  bool get keepPending =>
      reason == 'daily_cap' || reason == 'budget' || reason == 'kill_switch';
}

/// `porty_episodes` en Supabase (RLS: select y delete propios; escribe solo
/// la función `porty-episode`) y el envío a esa función.
class PortyEpisodesRepository {
  PortyEpisodesRepository({
    required SupabaseClient? Function() client,
    required PortyEdgeClient Function() edge,
    String? Function()? userId,
  }) : _client = client,
       _edge = edge,
       _userId = userId;

  final SupabaseClient? Function() _client;
  final PortyEdgeClient Function() _edge;
  final String? Function()? _userId;

  static const _table = 'porty_episodes';
  static const _function = 'porty-episode';

  /// Cuántos se traen (la retención deja como mucho 50).
  static const pageSize = 50;

  SupabaseClient? get _signedIn {
    final client = _client();
    if (client == null) return null;
    final id = _userId != null ? _userId() : client.auth.currentUser?.id;
    return id == null ? null : client;
  }

  /// Los más recientes primero. Sin sesión, nada.
  Future<List<PortyEpisode>> list({int limit = pageSize}) async {
    final client = _signedIn;
    if (client == null) return const [];
    try {
      final rows = await client
          .from(_table)
          .select(PortyEpisode.columns)
          .order('ended_at', ascending: false)
          .limit(limit);
      return [
        for (final r in rows)
          if (PortyEpisode.fromRow(Map<String, dynamic>.from(r))
              case final episode?)
            episode,
      ];
    } catch (_) {
      throw const PortyEpisodesRequestFailed();
    }
  }

  Future<void> delete(String id) async {
    final client = _signedIn;
    if (client == null) throw const PortyEpisodesUnavailable();
    try {
      await client.from(_table).delete().eq('id', id);
    } catch (_) {
      throw const PortyEpisodesRequestFailed();
    }
  }

  /// Marca un pendiente como descartado ("Ya no").
  Future<void> dismissLoop(String episodeId, String loopId) async {
    final client = _signedIn;
    if (client == null) throw const PortyEpisodesUnavailable();
    try {
      await client.rpc(
        'porty_episode_dismiss_loop',
        params: {'p_episode_id': episodeId, 'p_loop_id': loopId},
      );
    } catch (_) {
      throw const PortyEpisodesRequestFailed();
    }
  }

  /// Borra todos los resúmenes del usuario; devuelve cuántos.
  Future<int> clear() async {
    final client = _signedIn;
    if (client == null) throw const PortyEpisodesUnavailable();
    try {
      final count = await client.rpc('porty_episodes_clear');
      return count is num ? count.toInt() : 0;
    } catch (_) {
      throw const PortyEpisodesRequestFailed();
    }
  }

  /// Manda la charla a `porty-episode`. Tira [PortyEpisodeSendFailure] si no
  /// se pudo; el que llama decide si deja la transcripción pendiente.
  Future<PortyEpisodeSendResult> send(PortyEpisodeRequest request) async {
    final response = await _edge().post(_function, request.toJson());
    final status = response.statusCode;
    if (status == 200) {
      final body = response.body;
      if (body == null) {
        throw const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.server);
      }
      if (body['status'] == 'skipped') {
        return PortyEpisodeSkipped('${body['reason'] ?? ''}');
      }
      final episode = PortyEpisode.fromEndpoint(
        body['episode'],
        conversationId: request.conversationId,
        endedAt: request.endedAt,
        language: request.language,
        turnCount: request.turnCount ?? request.turns.length,
      );
      if (body['status'] == 'ok' && episode != null) {
        return PortyEpisodeSaved(
          episode: episode,
          degraded: body['degraded'] == true,
        );
      }
      throw const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.server);
    }
    throw PortyEpisodeSendFailure(switch (status) {
      0 => PortyEpisodeSendFailureType.network,
      400 => PortyEpisodeSendFailureType.invalidBody,
      401 => PortyEpisodeSendFailureType.unauthorized,
      413 => PortyEpisodeSendFailureType.bodyTooLarge,
      429 => PortyEpisodeSendFailureType.rateLimited,
      _ => PortyEpisodeSendFailureType.server,
    });
  }
}

final portyEpisodesRepositoryProvider = Provider<PortyEpisodesRepository>(
  (ref) => PortyEpisodesRepository(
    // Sin Supabase inicializado (tests de otras pantallas): sin sesión.
    client: () {
      try {
        return ref.read(supabaseClientProvider);
      } catch (_) {
        return null;
      }
    },
    edge: PortyEdgeClient.new,
  ),
);
