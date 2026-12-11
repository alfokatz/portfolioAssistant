// PortyAgentRepository con el HTTP falso: qué tabla, qué filtros, qué
// cuerpo, y fallas tipadas (tope del plan, flag apagado).
// Correr con: flutter test test/features/porty_agent/porty_agent_repository_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';

import '../../helpers/supabase_http_fake.dart';

Map<String, Object?> _schedule({String id = 's1'}) => {
  'id': id,
  'template': 'reminder',
  'title': 'Revisar el aporte',
  'note': '',
  'params': <String, Object?>{},
  'cadence': 'daily',
  'weekday': null,
  'monthday': null,
  'local_time': '09:00:00',
  'run_on': null,
  'event': null,
  'timezone': 'America/Argentina/Buenos_Aires',
  'status': 'active',
  'created_at': '2026-12-09T10:00:00Z',
};

Map<String, Object?> _message({String id = 'm1'}) => {
  'id': id,
  'kind': 'followup',
  'title': 'Hola',
  'body': 'Algo cambió',
  'created_at': '2026-12-09T10:00:00Z',
};

http.Response _pgError(String message, {int status = 400}) => http.Response(
  jsonEncode({'code': 'P0001', 'message': message, 'details': null}),
  status,
  headers: {'content-type': 'application/json'},
);

const _draft = PortyScheduleDraft(
  template: PortyScheduleTemplate.reminder,
  title: 'Revisar el aporte',
  cadence: PortyScheduleCadence.daily,
  timezone: 'America/Argentina/Buenos_Aires',
);

void main() {
  late SupabaseHttpFake http_;
  late PortyAgentRepository repo;

  setUp(() {
    http_ = SupabaseHttpFake();
    repo = PortyAgentRepository(
      client: () => http_.client,
      userId: () => 'u1',
      clock: () => DateTime.utc(2026, 12, 9, 15),
    );
  });
  tearDown(() => http_.dispose());

  group('schedules', () {
    test('list reads active, paused and failed, newest first', () async {
      http_.respond =
          (_) => SupabaseHttpFake.ok([
            _schedule(id: 's2'),
            {'id': 'roto'},
            _schedule(),
          ]);
      final list = await repo.listSchedules();
      expect(list.map((s) => s.id), ['s2', 's1']);
      final req = http_.requests.single;
      expect(req.method, 'GET');
      expect(req.path, 'porty_schedules');
      expect(
        req.url.queryParameters['status'],
        'in.("active","paused","failed")',
      );
      expect(req.url.queryParameters['order'], startsWith('created_at.desc'));
    });

    test('without a session nothing is sent', () async {
      final out = PortyAgentRepository(
        client: () => http_.client,
        userId: () => null,
      );
      expect(await out.listSchedules(), isEmpty);
      expect(await out.listMessages(), isEmpty);
      await expectLater(
        out.createSchedule(_draft),
        throwsA(isA<PortyAgentUnavailable>()),
      );
      expect(http_.requests, isEmpty);
    });

    test('create posts the draft and returns the saved row', () async {
      http_.respond = (_) => SupabaseHttpFake.ok(_schedule(), status: 201);
      final saved = await repo.createSchedule(_draft);
      expect(saved.id, 's1');
      final req = http_.requests.single;
      expect(req.method, 'POST');
      expect(req.path, 'rpc/porty_schedule_create');
      final body = (req.json as Map)['p'] as Map;
      expect(body['template'], 'reminder');
      expect(body['timezone'], 'America/Argentina/Buenos_Aires');
      expect(body['source'], 'chat');
    });

    test('create maps the plan limit and the flag to typed failures', () async {
      http_.respond = (_) => _pgError('porty_schedule_limit_reached');
      await expectLater(
        repo.createSchedule(_draft),
        throwsA(isA<PortyAgentLimitReached>()),
      );
      http_.respond = (_) => _pgError('porty_followups_disabled');
      await expectLater(
        repo.createSchedule(_draft),
        throwsA(isA<PortyAgentDisabled>()),
      );
      http_.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      await expectLater(
        repo.createSchedule(_draft),
        throwsA(isA<PortyAgentRequestFailed>()),
      );
    });

    test('pause, resume and cancel go through the status RPC', () async {
      await repo.pauseSchedule('s1');
      await repo.resumeSchedule('s1');
      await repo.cancelSchedule('s1');
      expect(
        http_.requests.every((r) => r.path == 'rpc/porty_schedule_set_status'),
        isTrue,
      );
      expect(
        [for (final r in http_.requests) (r.json as Map)['p_action']],
        ['pause', 'resume', 'cancel'],
      );
      expect((http_.requests.first.json as Map)['p_id'], 's1');
    });

    test('resume over the limit is a typed failure', () async {
      http_.respond = (_) => _pgError('porty_schedule_limit_reached');
      await expectLater(
        repo.resumeSchedule('s1'),
        throwsA(isA<PortyAgentLimitReached>()),
      );
    });

    test('setLocalTime uses the update RPC; delete removes the row', () async {
      await repo.setLocalTime('s1', '18:30');
      await repo.deleteSchedule('s1');
      expect(http_.requests[0].path, 'rpc/porty_schedule_update');
      expect(http_.requests[0].json, {
        'p_id': 's1',
        'p': {'local_time': '18:30'},
      });
      expect(http_.requests[1].method, 'DELETE');
      expect(http_.requests[1].url.queryParameters['id'], 'eq.s1');
    });
  });

  group('messages', () {
    test('list skips dismissed and expired, newest first', () async {
      http_.respond =
          (_) => SupabaseHttpFake.ok([
            _message(),
            {'id': 'roto'},
          ]);
      final list = await repo.listMessages();
      expect(list, hasLength(1));
      final q = http_.requests.single.url.queryParameters;
      expect(http_.requests.single.path, 'porty_messages');
      expect(q['dismissed_at'], 'is.null');
      expect(q['expires_at'], 'gt.2026-12-09T15:00:00.000Z');
      expect(q['order'], startsWith('created_at.desc'));
    });

    test('getMessage returns null when the row is gone', () async {
      http_.respond = (_) => SupabaseHttpFake.ok(null);
      expect(await repo.getMessage('m9'), isNull);
    });

    test('mark calls the RPC with the wire action', () async {
      await repo.markMessage('m1', PortyMessageAction.notUseful);
      final req = http_.requests.single;
      expect(req.path, 'rpc/porty_message_mark');
      expect(req.json, {'p_id': 'm1', 'p_action': 'not_useful'});
    });

    test('mark failure is typed', () async {
      http_.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      await expectLater(
        repo.markMessage('m1', PortyMessageAction.read),
        throwsA(isA<PortyAgentRequestFailed>()),
      );
    });
  });
}
