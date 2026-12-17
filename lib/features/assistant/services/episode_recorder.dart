import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode_request.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Si la app puede mandar la charla a `porty-episode` ahora (F1, S2, H1).
enum EpisodePermission {
  /// Flag prendido, aviso reconocido y "Recordar mis charlas" prendido.
  allowed,

  /// El usuario apagó "Recordar mis charlas" (con las preferencias ya
  /// cargadas): no se manda y se borra lo que hubiera guardado en el
  /// teléfono.
  denied,

  /// Todo lo demás (flag apagado, aviso sin reconocer, sin sesión o sin
  /// poder leer las preferencias): no se manda nada, pero tampoco se borra.
  blocked,
}

/// Por qué se manda la charla.
enum EpisodeFlushReason {
  /// El usuario salió del chat (se cerró la hoja o la pantalla).
  closed,

  /// La app pasó a segundo plano.
  paused,

  /// Pasaron [EpisodeRecorder.flushEveryTurns] turnos desde el último envío.
  periodic,
}

/// La transcripción que quedó sin mandar (`porty_episode_pending`,
/// `SharedPreferences`, hasta [EpisodePendingStore.maxBytes]). Ya viene con
/// los datos personales conocidos tapados.
class PendingEpisode {
  const PendingEpisode({
    required this.userId,
    required this.request,
    required this.savedAt,
    this.attempts = 0,
  });

  final String userId;
  final Map<String, Object?> request;
  final DateTime savedAt;
  final int attempts;

  String get conversationId => '${request['conversation_id']}';

  int get turnCount {
    final n = request['turn_count'];
    if (n is num) return n.toInt();
    final turns = request['turns'];
    return turns is List ? turns.length : 0;
  }

  PendingEpisode withAttempts(int n) => PendingEpisode(
    userId: userId,
    request: request,
    savedAt: savedAt,
    attempts: n,
  );

  String encode() => jsonEncode({
    'user_id': userId,
    'saved_at': savedAt.toUtc().toIso8601String(),
    'attempts': attempts,
    'request': request,
  });

  static PendingEpisode? decode(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final saved = DateTime.tryParse('${m['saved_at']}');
      final request = m['request'];
      final user = m['user_id'];
      if (saved == null || request is! Map || user is! String) return null;
      return PendingEpisode(
        userId: user,
        request: Map<String, Object?>.from(request),
        savedAt: saved,
        attempts: m['attempts'] is int ? m['attempts'] as int : 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Rearma el pedido para reintentar. `null` si quedó ilegible.
  PortyEpisodeRequest? toRequest() {
    try {
      final turns = request['turns'];
      final actions = request['actions'];
      final started = DateTime.tryParse('${request['started_at']}');
      final ended = DateTime.tryParse('${request['ended_at']}');
      if (started == null || ended == null || turns is! List) return null;
      return PortyEpisodeRequest(
        conversationId: conversationId,
        startedAt: started,
        endedAt: ended,
        language: request['language'] == 'en' ? 'en' : 'es',
        turnCount: request['turn_count'] is num
            ? (request['turn_count'] as num).toInt()
            : null,
        turns: [
          for (final t in turns)
            if (t is Map && DateTime.tryParse('${t['at']}') != null)
              EpisodeTurn(
                at: DateTime.parse('${t['at']}'),
                user: '${t['user'] ?? ''}',
                porty: '${t['porty'] ?? ''}',
                tools: [
                  if (t['tools'] is List)
                    for (final n in t['tools'] as List) '$n',
                ],
              ),
        ],
        actions: [
          if (actions is List)
            for (final a in actions)
              if (a is Map)
                EpisodeAction(
                  kind: '${a['kind']}',
                  op: a['op'] as String?,
                  ticker: '${a['ticker'] ?? ''}',
                  status: '${a['status']}',
                ),
        ],
        snapshot: EpisodeSnapshot.fromJson(request['snapshot']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// El lugar donde queda la transcripción pendiente. Sin `SharedPreferences`
/// (tests de otras pantallas) vive en memoria.
class EpisodePendingStore {
  EpisodePendingStore([this._prefs]);

  static const prefsKey = 'porty_episode_pending';

  /// El servidor acepta 48 KB: se guarda y se manda como mucho esto.
  static const maxBytes = 46 * 1024;

  final SharedPreferences? _prefs;
  String? _memory;

  PendingEpisode? read() =>
      PendingEpisode.decode(_prefs?.getString(prefsKey) ?? _memory);

  Future<void> write(PendingEpisode pending) async {
    final raw = pending.encode();
    _memory = raw;
    try {
      await _prefs?.setString(prefsKey, raw);
    } catch (_) {}
  }

  Future<void> clear() async {
    _memory = null;
    try {
      await _prefs?.remove(prefsKey);
    } catch (_) {}
  }

  /// Para cerrar sesión y eliminar la cuenta (S6): borra la transcripción
  /// pendiente sin construir el recorder.
  static Future<void> clearIn(SharedPreferences prefs) async {
    try {
      await prefs.remove(prefsKey);
    } catch (_) {}
  }
}

class _ProposedAction {
  _ProposedAction(this.kind, this.op, this.ticker);

  final String kind;
  final String? op;
  final String ticker;
}

/// Arma el episodio de la charla y decide cuándo mandarlo a `porty-episode`
/// (F1). Nunca frena el chat: no tira, y ante cualquier duda no manda.
///
/// - Los textos del usuario y de Porty salen del teléfono ya sin datos
///   personales conocidos ([PortyPiiScrubber]).
/// - Nada se manda (ni se guarda en el teléfono) mientras el aviso de
///   "Recordar mis charlas" no esté reconocido (S2, S7): lo decide
///   [permission].
/// - Se manda al salir del chat, al pasar la app a segundo plano y cada
///   [flushEveryTurns] turnos. Si falla de forma reintentable, la
///   transcripción queda pendiente y se reintenta al abrir el chat, con
///   tope de [maxAttempts] y de [maxPendingAge].
class EpisodeRecorder {
  EpisodeRecorder({
    required this.send,
    required this.permission,
    required this.userId,
    required this.language,
    required this.store,
    required this.snapshot,
    required this.actionStatus,
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? (() => const Uuid().v4()),
       _startedAt = (clock ?? DateTime.now)() {
    conversationId = _newId();
  }

  static const flushEveryTurns = 10;
  static const maxAttempts = 5;
  static const maxPendingAge = Duration(days: 3);

  final Future<PortyEpisodeSendResult> Function(PortyEpisodeRequest request)
  send;
  final Future<EpisodePermission> Function() permission;
  final String? Function() userId;

  /// `es` o `en`.
  final String Function() language;
  final EpisodePendingStore store;

  /// La foto de la cartera de ahora (determinista).
  final EpisodeSnapshot? Function() snapshot;

  /// `confirmed` | `pending` | `cancelled` de una propuesta por su id.
  final String Function(String proposalId) actionStatus;
  final DateTime Function() _clock;
  final String Function() _newId;

  /// Una charla por recorder: el chat arma uno nuevo al abrirse (no hay
  /// "charla nueva" dentro de la misma pantalla), así que un envío en vuelo
  /// nunca puede pisar el estado de otra charla.
  late final String conversationId;
  final DateTime _startedAt;

  final _turns = <EpisodeTurn>[];
  final _proposals = <String, _ProposedAction>{};
  var _total = 0;
  var _sent = 0;
  var _flushing = false;
  var _flushAgain = false;

  /// Turnos de la charla (con respuesta final).
  int get turnCount => _total;

  /// Turnos que todavía no se mandaron.
  int get unsentTurns => _total - _sent;

  /// Anota un turno con respuesta final. [porty] es la prosa visible (sin
  /// cards); [proposals], las propuestas que dejó el turno (para las
  /// acciones del episodio).
  void recordTurn({
    required String user,
    required String porty,
    List<String> tools = const [],
    List<ActionProposal> proposals = const [],
  }) {
    final u = user.trim();
    if (u.isEmpty) return;
    _turns.add(
      EpisodeTurn(
        at: _clock(),
        user: PortyPiiScrubber.clean(u),
        porty: PortyPiiScrubber.clean(porty.trim()),
        tools: tools,
      ),
    );
    if (_turns.length > PortyEpisodeRequest.maxTurns) _turns.removeAt(0);
    _total++;
    for (final p in proposals) {
      _proposals.putIfAbsent(
        p.id,
        () => _ProposedAction(p.kind.name, p.manageOp?.wire, p.ticker),
      );
    }
    if (unsentTurns >= flushEveryTurns) {
      unawaited(flush(EpisodeFlushReason.periodic));
    }
  }

  PortyEpisodeRequest _build() {
    final actions = [
      for (final MapEntry(key: id, value: a) in _proposals.entries)
        EpisodeAction(
          kind: a.kind,
          op: a.op,
          ticker: a.ticker,
          status: actionStatus(id),
        ),
    ];
    return PortyEpisodeRequest(
      conversationId: conversationId,
      startedAt: _startedAt,
      endedAt: _clock(),
      language: language() == 'en' ? 'en' : 'es',
      turnCount: _total,
      turns: List.of(_turns),
      actions: actions.take(PortyEpisodeRequest.maxActions).toList(),
      snapshot: snapshot(),
    );
  }

  /// Los turnos más viejos se descartan hasta que el pedido entra en
  /// [EpisodePendingStore.maxBytes] (`turn_count` sigue siendo el total).
  static Map<String, Object?> _fit(PortyEpisodeRequest request) {
    var turns = request.turns;
    while (true) {
      final json =
          PortyEpisodeRequest(
            conversationId: request.conversationId,
            startedAt: request.startedAt,
            endedAt: request.endedAt,
            language: request.language,
            turnCount: request.turnCount,
            turns: turns,
            actions: request.actions,
            snapshot: request.snapshot,
          ).toJson();
      if (utf8.encode(jsonEncode(json)).length <= EpisodePendingStore.maxBytes ||
          turns.length <= 1) {
        return json;
      }
      turns = turns.sublist(1);
    }
  }

  /// Manda lo que haya sin mandar. Nunca tira.
  Future<void> flush(EpisodeFlushReason reason) async {
    if (_flushing) {
      _flushAgain = true;
      return;
    }
    if (_total == 0 || unsentTurns <= 0) return;
    _flushing = true;
    try {
      do {
        _flushAgain = false;
        await _flushOnce();
      } while (_flushAgain && unsentTurns > 0);
    } catch (e) {
      if (kDebugMode) debugPrint('[EpisodeRecorder] flush failed: $e');
    } finally {
      _flushing = false;
    }
  }

  Future<void> _flushOnce() async {
    final allowed = await permission();
    if (allowed == EpisodePermission.denied) {
      _discard();
      await store.clear();
      return;
    }
    if (allowed != EpisodePermission.allowed) return;
    final uid = userId();
    if (uid == null) return;

    // Una pendiente de otra charla no se pisa sin intentar mandarla.
    final old = store.read();
    if (old != null && old.conversationId != conversationId) {
      await _deliverPending(old, uid);
    }

    final request = _build();
    final json = _fit(request);
    final pending = PendingEpisode(
      userId: uid,
      request: json,
      savedAt: _clock(),
      // Los intentos de la misma charla se acumulan (tope).
      attempts: old != null && old.conversationId == conversationId
          ? old.attempts
          : 0,
    );
    // Primero queda guardada: si el proceso muere a mitad del envío, no se
    // pierde.
    await store.write(pending);
    final sentCount = _total;
    // Lo que sale es lo mismo que se guardó (recortado con `_fit`, ≤ 46 KB):
    // mandar el pedido completo daría 413 y borraría el episodio en silencio.
    final done = await _deliver(pending, pending.toRequest() ?? request);
    if (done) _sent = sentCount;
  }

  void _discard() {
    _turns.clear();
    _proposals.clear();
    _sent = _total;
  }

  /// Al abrir el chat: reintenta la transcripción que quedó pendiente de
  /// una sesión anterior.
  Future<void> retryPending() async {
    try {
      final pending = store.read();
      if (pending == null) return;
      if (pending.conversationId == conversationId && _total > 0) return;
      final allowed = await permission();
      if (allowed == EpisodePermission.denied) {
        await store.clear();
        return;
      }
      if (allowed != EpisodePermission.allowed) return;
      final uid = userId();
      if (uid == null || pending.userId != uid) {
        // De otro usuario: nunca se manda con esta sesión.
        await store.clear();
        return;
      }
      await _deliverPending(pending, uid);
    } catch (e) {
      if (kDebugMode) debugPrint('[EpisodeRecorder] retry failed: $e');
    }
  }

  Future<void> _deliverPending(PendingEpisode pending, String uid) async {
    final tooOld = _clock().difference(pending.savedAt) > maxPendingAge;
    final request = pending.toRequest();
    if (tooOld ||
        pending.attempts >= maxAttempts ||
        pending.userId != uid ||
        request == null) {
      await store.clear();
      return;
    }
    await _deliver(pending, request);
  }

  /// Manda [request]. `true` si ya no hay nada que reintentar (se guardó, el
  /// servidor decidió no guardar o el pedido no tiene arreglo); `false` si
  /// la transcripción queda pendiente.
  Future<bool> _deliver(
    PendingEpisode pending,
    PortyEpisodeRequest request,
  ) async {
    try {
      final result = await send(request);
      if (result is PortyEpisodeSkipped && result.keepPending) {
        return await _keep(pending);
      }
      await store.clear();
      return true;
    } on PortyEpisodeSendFailure catch (f) {
      if (!f.retryable) {
        await store.clear();
        return true;
      }
      return await _keep(pending);
    } catch (_) {
      return await _keep(pending);
    }
  }

  Future<bool> _keep(PendingEpisode pending) async {
    final attempts = pending.attempts + 1;
    if (attempts >= maxAttempts) {
      await store.clear();
      return true;
    }
    await store.write(pending.withAttempts(attempts));
    return false;
  }
}
