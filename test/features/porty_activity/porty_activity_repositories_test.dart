// Repositorios de porty_activity con el HTTP falso: qué tabla, qué filtros,
// qué cuerpo, y fallas tipadas. Correr con: flutter test test/features/porty_activity
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/porty_activity/data/eval_samples_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';

import '../../helpers/supabase_http_fake.dart';

final _now = DateTime.utc(2026, 12, 9, 15);

Map<String, Object?> _action({String id = 'a1', String proposal = 'p1'}) => {
  'id': id,
  'proposal_id': proposal,
  'kind': 'alert',
  'label_key': 'porty_action_alert_create',
  'label_args': {'ticker': 'MELI'},
  'undo': {'v': 1, 'op': 'delete_alert'},
  'undo_until': '2026-12-16T15:00:00Z',
  'status': 'done',
  'created_at': '2026-12-09T14:00:00Z',
};

PortyActionDraft _draft() => PortyActionDraft(
  proposalId: 'p1',
  kind: PortyActionKind.alert,
  labelKey: PortyActionLabels.alertCreate,
  labelArgs: const {'ticker': 'MELI'},
  undo: const {'v': 1, 'op': 'delete_alert'},
  now: _now,
);

void main() {
  group('PortyActivityRepository', () {
    late SupabaseHttpFake http;
    late PortyActivityRepository repo;

    setUp(() {
      http = SupabaseHttpFake();
      repo = PortyActivityRepository(
        client: () => http.client,
        userId: () => 'u1',
      );
    });
    tearDown(() => http.dispose());

    test(
      'list reads newest first, with a limit, skipping broken rows',
      () async {
        http.respond =
            (_) => SupabaseHttpFake.ok([
              _action(id: 'a2'),
              {'id': 'broken'},
              _action(),
            ]);
        final list = await repo.list();
        expect(list.map((r) => r.id), ['a2', 'a1']);
        final req = http.requests.single;
        expect(req.method, 'GET');
        expect(req.path, 'porty_actions');
        expect(req.url.queryParameters['order'], startsWith('created_at.desc'));
        expect(req.url.queryParameters['limit'], '100');
      },
    );

    test('list without a session is empty and sends nothing', () async {
      final out = PortyActivityRepository(
        client: () => http.client,
        userId: () => null,
      );
      expect(await out.list(), isEmpty);
      expect(http.requests, isEmpty);
    });

    test('list failure is typed', () async {
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      expect(repo.list(), throwsA(isA<PortyActivityRequestFailed>()));
    });

    test(
      'listActivity reads the view with explicit columns, newest first',
      () async {
        http.respond =
            (_) => SupabaseHttpFake.ok([
              {
                'id': 'r1',
                'at': '2026-12-09T08:00:00Z',
                'source': 'background',
                'kind': 'heartbeat',
                'label_key': 'activity_run_silent',
                'label_args': {'items': 4},
                'status': 'silent',
                'reason': 'no_signal',
                'undoable': false,
                'undo_until': null,
              },
              {'id': 'broken'},
              {
                'id': 'a1',
                'at': '2026-12-09T07:00:00Z',
                'source': 'chat',
                'kind': 'alert',
                'label_key': 'porty_action_alert_create',
                'label_args': {'ticker': 'MELI'},
                'status': 'done',
                'reason': null,
                'undoable': true,
                'undo_until': '2026-12-16T07:00:00Z',
              },
            ]);
        final list = await repo.listActivity();
        expect(list.map((i) => i.id), ['r1', 'a1']);
        expect(list.first.isSilentRun, isTrue);
        expect(list.first.itemsChecked, 4);
        expect(list.last.undoable, isTrue);
        expect(list.last.undoUntil, DateTime.utc(2026, 12, 16, 7));
        final req = http.requests.single;
        expect(req.path, 'porty_activity');
        expect(req.url.queryParameters['select'], isNot('*'));
        expect(req.url.queryParameters['select'], contains('label_key'));
        expect(req.url.queryParameters['select'], isNot(contains('user_id')));
        expect(req.url.queryParameters['order'], startsWith('at.desc'));
        expect(req.url.queryParameters['limit'], '100');
      },
    );

    test('listActivity failure is typed and no session is empty', () async {
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      expect(repo.listActivity(), throwsA(isA<PortyActivityRequestFailed>()));
      final out = PortyActivityRepository(
        client: () => http.client,
        userId: () => null,
      );
      expect(await out.listActivity(), isEmpty);
    });

    test('actionById reads the full action', () async {
      http.respond = (_) => SupabaseHttpFake.ok(_action());
      final r = await repo.actionById('a1');
      expect(r?.undo, isNotNull);
      expect(http.requests.single.path, 'porty_actions');
      expect(http.requests.single.url.queryParameters['id'], 'eq.a1');
    });

    test('insert posts the draft and returns the saved row', () async {
      http.respond = (_) => SupabaseHttpFake.ok(_action(), status: 201);
      final saved = await repo.insert(_draft());
      expect(saved.id, 'a1');
      final req = http.requests.single;
      expect(req.method, 'POST');
      expect(req.path, 'porty_actions');
      final body = req.json as Map;
      expect(body['proposal_id'], 'p1');
      expect(body['label_key'], 'porty_action_alert_create');
      expect(body.containsKey('user_id'), isFalse);
    });

    test(
      'insert is idempotent: a duplicate proposal returns the existing row',
      () async {
        http.respond = (req) {
          if (req.method == 'POST') {
            return SupabaseHttpFake.error('23505', status: 409);
          }
          return SupabaseHttpFake.ok(_action());
        };
        final saved = await repo.insert(_draft());
        expect(saved.proposalId, 'p1');
        expect(http.requests.last.url.queryParameters['proposal_id'], 'eq.p1');
      },
    );

    test('insert failure and no session are typed', () async {
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      expect(repo.insert(_draft()), throwsA(isA<PortyActivityRequestFailed>()));
      final out = PortyActivityRepository(
        client: () => http.client,
        userId: () => null,
      );
      expect(out.insert(_draft()), throwsA(isA<PortyActivityUnavailable>()));
    });

    test('markUndone calls the rpc', () async {
      await repo.markUndone('a1', ok: false);
      final req = http.requests.single;
      expect(req.path, 'rpc/porty_action_mark_undone');
      expect(req.json, {'p_id': 'a1', 'p_ok': false});
    });

    test('markUndone failure is typed', () async {
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      expect(
        repo.markUndone('a1', ok: true),
        throwsA(isA<PortyActivityRequestFailed>()),
      );
    });
  });

  group('EvalSamplesRepository', () {
    late SupabaseHttpFake http;
    late EvalSamplesRepository repo;

    setUp(() {
      http = SupabaseHttpFake();
      repo = EvalSamplesRepository(
        client: () => http.client,
        userId: () => 'u1',
      );
    });
    tearDown(() => http.dispose());

    test('list only reads the consented samples', () async {
      http.respond =
          (_) => SupabaseHttpFake.ok([
            {
              'id': 's1',
              'question': 'q',
              'answer': 'a',
              'created_at': '2026-12-09T14:00:00Z',
            },
            {'id': 'bad'},
          ]);
      final list = await repo.list();
      expect(list.map((s) => s.id), ['s1']);
      final req = http.requests.single;
      expect(req.path, 'porty_eval_samples');
      expect(req.url.queryParameters['source'], 'eq.chat_consented');
      expect(req.url.queryParameters['order'], startsWith('created_at.desc'));
    });

    test(
      'submit inserts the consented draft with user, version and date',
      () async {
        await repo.submit(
          PortyEvalSampleDraft(question: 'q', answer: 'a', consentedAt: _now),
        );
        final req = http.requests.single;
        expect(req.method, 'POST');
        final body = req.json as Map;
        expect(body['user_id'], 'u1');
        expect(body['source'], 'chat_consented');
        expect(body['consent_version'], EvalSampleConsent.currentVersion);
        expect(body['consented_at'], '2026-12-09T15:00:00.000Z');
      },
    );

    test(
      'delete filters by id and source; deleteAll by user and source',
      () async {
        await repo.delete('s1');
        expect(http.requests.last.method, 'DELETE');
        expect(http.requests.last.url.queryParameters['id'], 'eq.s1');
        expect(
          http.requests.last.url.queryParameters['source'],
          'eq.chat_consented',
        );
        await repo.deleteAll();
        expect(http.requests.last.url.queryParameters['user_id'], 'eq.u1');
        expect(
          http.requests.last.url.queryParameters['source'],
          'eq.chat_consented',
        );
      },
    );

    test('undo deletes by turn; sending the same turn twice is not an error',
        () async {
      await repo.deleteTurn('turn-0001');
      final query = http.requests.last.url.queryParameters;
      expect(http.requests.last.method, 'DELETE');
      expect(query['turn_id'], 'eq.turn-0001');
      expect(query['source'], 'eq.chat_consented');
      final draft = PortyEvalSampleDraft(
        question: 'q',
        answer: 'a',
        consentedAt: _now,
      );
      http.respond = (_) => SupabaseHttpFake.error('23505', status: 409);
      await repo.submit(draft);
      http.respond = (_) => SupabaseHttpFake.error('P0001', status: 400);
      await expectLater(
        repo.submit(draft),
        throwsA(isA<EvalSamplesRequestFailed>()),
      );
    });

    test('failures and no session are typed', () async {
      http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
      expect(repo.list(), throwsA(isA<EvalSamplesRequestFailed>()));
      expect(repo.delete('s1'), throwsA(isA<EvalSamplesRequestFailed>()));
      final out = EvalSamplesRepository(
        client: () => http.client,
        userId: () => null,
      );
      expect(await out.list(), isEmpty);
      expect(
        out.submit(
          PortyEvalSampleDraft(question: 'q', answer: 'a', consentedAt: _now),
        ),
        throwsA(isA<EvalSamplesUnavailable>()),
      );
      expect(out.deleteAll(), throwsA(isA<EvalSamplesUnavailable>()));
    });
  });
}
