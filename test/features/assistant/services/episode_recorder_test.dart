// EpisodeRecorder (F1): cuándo manda la charla a porty-episode, qué queda
// pendiente, los reintentos con tope y que sin el aviso reconocido no sale
// nada. Correr: flutter test test/features/assistant/services/episode_recorder_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/services/episode_recorder.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode_request.dart';

class _Harness {
  _Harness({this.permission = EpisodePermission.allowed, this.uid = 'u1'}) {
    recorder = _make();
  }

  EpisodePermission permission;
  String? uid;
  DateTime now = DateTime.utc(2026, 12, 9, 12);
  final sent = <PortyEpisodeRequest>[];
  Object? failWith;
  PortyEpisodeSendResult? result;
  final store = EpisodePendingStore();
  late EpisodeRecorder recorder;

  EpisodeRecorder _make({String? id}) => EpisodeRecorder(
    send: (request) async {
      sent.add(request);
      final f = failWith;
      if (f != null) throw f;
      return result ??
          PortyEpisodeSaved(
            episode: PortyEpisode(
              id: 'e',
              conversationId: 'c',
              endedAt: _epoch,
              summary: 's',
            ),
          );
    },
    permission: () async => permission,
    userId: () => uid,
    language: () => 'es',
    store: store,
    snapshot:
        () => EpisodeSnapshot(
          asOf: now,
          totalValueUsd: 1000,
          holdings: const [
            EpisodeHolding(ticker: 'VOO', price: 500, weightPct: 50),
          ],
        ),
    actionStatus: (_) => 'pending',
    clock: () => now,
    newId: () => id ?? 'conv-1',
  );

  void turn([String user = '¿VOO o QQQ?', String porty = 'Depende.']) =>
      recorder.recordTurn(user: user, porty: porty, tools: const ['get_quote']);
}

final _epoch = DateTime.utc(2026);

void main() {
  group('EpisodeRecorder.flush', () {
    test('sends the conversation once, with the snapshot and no new turns '
        'means no second send', () async {
      final h = _Harness();
      h.turn();
      h.turn('¿Y QQQ?', 'Mirá los datos.');
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.sent, hasLength(1));
      final json = h.sent.single.toJson();
      expect(json['conversation_id'], 'conv-1');
      expect(json['turn_count'], 2);
      expect((json['turns'] as List), hasLength(2));
      expect(json['snapshot'], isNotNull);
      expect(h.store.read(), isNull, reason: 'se guardó: no queda pendiente');

      await h.recorder.flush(EpisodeFlushReason.paused);
      expect(h.sent, hasLength(1));
    });

    test('masks personal data in what leaves the phone', () async {
      final h = _Harness();
      h.turn('Mi mail es ana@mail.com', 'Anotado, no guardo tus datos.');
      await h.recorder.flush(EpisodeFlushReason.closed);
      final turn = (h.sent.single.toJson()['turns'] as List).single as Map;
      expect(turn['user'], 'Mi mail es [email]');
    });

    test('with no turns there is nothing to send', () async {
      final h = _Harness();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.sent, isEmpty);
    });

    test('sends again once 10 turns pile up', () async {
      final h = _Harness();
      for (var i = 0; i < EpisodeRecorder.flushEveryTurns; i++) {
        h.turn('pregunta $i');
      }
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(h.sent, hasLength(1));
      expect(h.sent.single.toJson()['turn_count'], 10);
    });

    test('with 30+ turns only the last 30 travel, with the total count', () async {
      final h = _Harness(permission: EpisodePermission.blocked);
      for (var i = 0; i < 35; i++) {
        h.recorder.recordTurn(user: 'p$i', porty: 'r$i');
      }
      await Future<void>.delayed(Duration.zero);
      h.permission = EpisodePermission.allowed;
      await h.recorder.flush(EpisodeFlushReason.closed);
      final json = h.sent.last.toJson();
      expect(json['turn_count'], 35);
      expect(json['turns'] as List, hasLength(30));
      expect(((json['turns'] as List).first as Map)['user'], 'p5');
    });
  });

  group('EpisodeRecorder size', () {
    test('what is sent is the trimmed request that was stored (<= 46 KB), '
        'not the full one', () async {
      final h = _Harness(permission: EpisodePermission.blocked);
      final user = List.filled(500, 'a').join();
      final porty = List.filled(1200, 'b').join();
      for (var i = 0; i < 30; i++) {
        h.recorder.recordTurn(user: user, porty: porty);
      }
      await Future<void>.delayed(Duration.zero);
      h.permission = EpisodePermission.allowed;
      await h.recorder.flush(EpisodeFlushReason.closed);
      final json = h.sent.last.toJson();
      expect(utf8.encode(jsonEncode(json)).length,
          lessThanOrEqualTo(EpisodePendingStore.maxBytes));
      // Los más viejos se descartaron, el total sigue siendo el real.
      expect((json['turns'] as List).length, lessThan(30));
      expect(json['turn_count'], 30);
    });
  });

  group('EpisodeRecorder permission (S2, S7)', () {
    test('notice not acknowledged: nothing is sent or stored', () async {
      final h = _Harness(permission: EpisodePermission.blocked);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.sent, isEmpty);
      expect(h.store.read(), isNull);
    });

    test('once acknowledged, what was already said goes out', () async {
      final h = _Harness(permission: EpisodePermission.blocked);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.paused);
      expect(h.sent, isEmpty);
      h.permission = EpisodePermission.allowed;
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.sent, hasLength(1));
    });

    test('remember off: nothing is sent, and the pending one is erased', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.network);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.store.read(), isNotNull);

      h.permission = EpisodePermission.denied;
      h.turn();
      h.sent.clear();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.sent, isEmpty);
      expect(h.store.read(), isNull);
      expect(h.recorder.unsentTurns, 0);
    });

    test('without a session nothing is sent', () async {
      final h = _Harness(uid: null);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.sent, isEmpty);
    });
  });

  group('EpisodeRecorder pending and retries', () {
    test('a retryable failure keeps the transcript pending', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.server);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      final pending = h.store.read()!;
      expect(pending.userId, 'u1');
      expect(pending.attempts, 1);
      expect(h.recorder.unsentTurns, 1, reason: 'el próximo cierre reintenta');
    });

    test('a non retryable failure drops it', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.invalidBody);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.store.read(), isNull);
      expect(h.recorder.unsentTurns, 0);
    });

    test('skipped: daily_cap stays pending, other reasons clear it', () async {
      final h = _Harness();
      h.result = const PortyEpisodeSkipped('daily_cap');
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.store.read(), isNotNull);

      final h2 = _Harness();
      h2.result = const PortyEpisodeSkipped('too_short');
      h2.turn();
      await h2.recorder.flush(EpisodeFlushReason.closed);
      expect(h2.store.read(), isNull);
    });

    test('attempts are capped', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.network);
      h.turn();
      for (var i = 0; i < EpisodeRecorder.maxAttempts; i++) {
        await h.recorder.flush(EpisodeFlushReason.closed);
      }
      expect(h.store.read(), isNull, reason: 'tope: se descarta');
      expect(h.sent, hasLength(EpisodeRecorder.maxAttempts));
    });

    test('retryPending sends what a previous session left', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.network);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      expect(h.store.read(), isNotNull);

      // Sesión nueva: otro recorder, mismo store.
      h.failWith = null;
      h.sent.clear();
      h.recorder = h._make(id: 'conv-2');
      await h.recorder.retryPending();
      expect(h.sent, hasLength(1));
      expect(h.sent.single.conversationId, 'conv-1');
      expect(h.store.read(), isNull);
    });

    test('retryPending drops what is too old or belongs to someone else', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.network);
      h.turn();
      await h.recorder.flush(EpisodeFlushReason.closed);
      h.failWith = null;
      h.sent.clear();

      h.now = h.now.add(EpisodeRecorder.maxPendingAge + const Duration(hours: 1));
      h.recorder = h._make(id: 'conv-2');
      await h.recorder.retryPending();
      expect(h.sent, isEmpty);
      expect(h.store.read(), isNull);

      final h2 = _Harness();
      h2.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.network);
      h2.turn();
      await h2.recorder.flush(EpisodeFlushReason.closed);
      h2.failWith = null;
      h2.uid = 'u2';
      h2.recorder = h2._make(id: 'conv-2');
      await h2.recorder.retryPending();
      expect(h2.sent, hasLength(1), reason: 'solo el intento fallido original');
      expect(h2.store.read(), isNull);
    });

    test('the pending request stays under 48 KB', () async {
      final h = _Harness();
      h.failWith = const PortyEpisodeSendFailure(PortyEpisodeSendFailureType.network);
      final long = 'x' * 1500;
      for (var i = 0; i < 30; i++) {
        h.recorder.recordTurn(user: long, porty: long);
      }
      await h.recorder.flush(EpisodeFlushReason.closed);
      final raw = h.store.read()!.encode();
      expect(raw.length, lessThan(48 * 1024));
      expect(h.store.read()!.turnCount, 30);
    });
  });
}
