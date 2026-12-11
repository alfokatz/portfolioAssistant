// "Lo que Porty vigila": modelo (fromRow, identidad, alta) y repositorio con
// el HTTP falso (columnas explícitas, cuerpo del alta, fallas tipadas).
// Correr con: flutter test test/features/porty_agent/porty_watch_repository_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:portfolio_assistant/features/porty_agent/data/porty_agenda_contract.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';

import '../../helpers/supabase_http_fake.dart';

Map<String, Object?> _row({String id = 'w1', String kind = 'big_move'}) => {
  'id': id,
  'check_kind': kind,
  'params': {'ticker': 'NVDA', 'threshold': 8},
  'enabled': true,
  'source': 'porty',
  'reason_key': 'default_concentration',
  'reason_args': {'ticker': 'NVDA'},
  'cooldown_days': 7,
  'last_checked_at': null,
  'last_fired_at': '2026-12-08T10:00:00Z',
  'created_at': '2026-12-09T10:00:00Z',
};

http.Response _pgError(
  String message, {
  String? details,
  String? hint,
  String code = 'P0001',
}) => http.Response(
  jsonEncode({
    'code': code,
    'message': message,
    'details': details,
    'hint': hint,
  }),
  400,
  headers: {'content-type': 'application/json'},
);

const _draft = PortyWatchDraft(
  kind: PortyWatchKind.bigMove,
  params: {'ticker': 'NVDA', 'threshold': 8},
  source: PortyWatchSource.porty,
  reasonKey: 'user_asked',
  reasonArgs: {'ticker': 'NVDA'},
);

void main() {
  group('PortyWatchItem', () {
    test('fromRow reads params, reason and dates', () {
      final i = PortyWatchItem.fromRow(_row())!;
      expect(i.kind, PortyWatchKind.bigMove);
      expect(i.ticker, 'NVDA');
      expect(i.threshold, 8);
      expect(i.source, PortyWatchSource.porty);
      expect(i.reasonArgs, {'ticker': 'NVDA'});
      expect(i.lastFiredAt, DateTime.utc(2026, 12, 8, 10));
      expect(i.lastCheckedAt, isNull);
    });

    test('an unknown kind or a broken row is dropped', () {
      expect(PortyWatchItem.fromRow(_row(kind: 'nuevo')), isNull);
      expect(PortyWatchItem.fromRow({'id': 'x'}), isNull);
    });

    test('identity ignores the order of the params', () {
      expect(
        PortyWatchItem.identityOf(PortyWatchKind.bigMove, {'a': 1, 'b': 2}),
        PortyWatchItem.identityOf(PortyWatchKind.bigMove, {'b': 2, 'a': 1}),
      );
    });

    test('the draft never sends source default', () {
      const d = PortyWatchDraft(
        kind: PortyWatchKind.planDrift,
        source: PortyWatchSource.defaults,
      );
      expect(d.toRow()['source'], 'user');
    });
  });

  group('repository', () {
    late SupabaseHttpFake http_;
    late PortyAgentRepository repo;

    setUp(() {
      http_ = SupabaseHttpFake();
      repo = PortyAgentRepository(
        client: () => http_.client,
        userId: () => 'u1',
      );
    });
    tearDown(() => http_.dispose());

    test('list selects explicit columns (never a bare select)', () async {
      http_.respond =
          (_) => SupabaseHttpFake.ok([
            _row(id: 'a'),
            {'id': 'roto'},
            _row(id: 'b'),
          ]);
      final list = await repo.listWatchItems();
      expect(list.map((i) => i.id), ['a', 'b']);
      final req = http_.requests.single;
      expect(req.path, PortyAgendaContract.watchTable);
      final select = req.url.queryParameters['select'];
      expect(select, PortyAgendaContract.watchColumns);
      expect(select, isNot(contains('last_signal')));
      expect(select, isNot(contains('params_key')));
    });

    test('without a session nothing is sent', () async {
      final out = PortyAgentRepository(
        client: () => http_.client,
        userId: () => null,
      );
      expect(await out.listWatchItems(), isEmpty);
      await expectLater(
        out.addWatchItem(_draft),
        throwsA(isA<PortyAgentUnavailable>()),
      );
      expect(http_.requests, isEmpty);
    });

    test('add inserts the draft and reads back explicit columns', () async {
      http_.respond = (_) => SupabaseHttpFake.ok(_row(), status: 201);
      final saved = await repo.addWatchItem(_draft);
      expect(saved.id, 'w1');
      final req = http_.requests.single;
      expect(req.method, 'POST');
      expect(req.path, 'porty_watch_items');
      expect(
        req.url.queryParameters['select'],
        PortyAgendaContract.watchColumns,
      );
      final body = req.json as Map;
      expect(body['check_kind'], 'big_move');
      expect(body['source'], 'porty');
      expect(body['params'], {'ticker': 'NVDA', 'threshold': 8});
      expect(body['cooldown_days'], 7);
      expect(body.containsKey('user_id'), isFalse);
    });

    test('add maps the server errors to typed failures', () async {
      http_.respond = (_) => _pgError('porty_heartbeat_disabled');
      await expectLater(
        repo.addWatchItem(_draft),
        throwsA(isA<PortyHeartbeatDisabled>()),
      );
      http_.respond =
          (_) => _pgError('porty_watch_limit_reached', details: '{"limit": 20}');
      await expectLater(
        repo.addWatchItem(_draft),
        throwsA(
          isA<PortyWatchLimitReached>().having((e) => e.limit, 'limit', 20),
        ),
      );
      http_.respond =
          (_) => _pgError('porty_watch_invalid', hint: 'invalid_threshold');
      await expectLater(
        repo.addWatchItem(_draft),
        throwsA(
          isA<PortyWatchInvalid>().having(
            (e) => e.reason,
            'reason',
            'invalid_threshold',
          ),
        ),
      );
      http_.respond = (_) => _pgError('duplicate key', code: '23505');
      await expectLater(
        repo.addWatchItem(_draft),
        throwsA(isA<PortyWatchAlreadyExists>()),
      );
      http_.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      await expectLater(
        repo.addWatchItem(_draft),
        throwsA(isA<PortyAgentRequestFailed>()),
      );
    });

    test('remove deletes by id and setEnabled only sends enabled', () async {
      await repo.removeWatchItem('w1');
      await repo.setWatchEnabled('w1', false);
      expect(http_.requests[0].method, 'DELETE');
      expect(http_.requests[0].url.queryParameters['id'], 'eq.w1');
      expect(http_.requests[1].method, 'PATCH');
      expect(http_.requests[1].json, {'enabled': false});
      expect(http_.requests[1].url.queryParameters['id'], 'eq.w1');
    });
  });
}
