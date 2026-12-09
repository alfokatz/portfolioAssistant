// GoalContributionsRepository con el HTTP falso: nombres y parámetros exactos
// de las RPC de la migración 20261209120000, parseo y fallas tipadas.
// Correr con: flutter test test/features/goals/goal_contributions_repository_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';

import '../../helpers/supabase_http_fake.dart';

http.Response _pgError(String message, {int status = 400}) => http.Response(
  jsonEncode({'code': 'P0001', 'message': message, 'details': null}),
  status,
  headers: {'content-type': 'application/json'},
);

/// Una sesión con JWT sin vencer: `currentUser` queda cargado sin red.
Future<void> _signIn(SupabaseHttpFake fake) async {
  String b64(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1));
  final seconds = exp.millisecondsSinceEpoch ~/ 1000;
  final jwt =
      '${b64({'alg': 'none'})}.${b64({'sub': 'u1', 'exp': seconds})}.sig';
  await fake.client.auth.recoverSession(
    jsonEncode({
      'access_token': jwt,
      'refresh_token': 'r',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': seconds,
      'user': {
        'id': 'u1',
        'aud': 'authenticated',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }),
  );
}

void main() {
  late SupabaseHttpFake http_;
  late GoalContributionsRepository repo;

  setUp(() async {
    http_ = SupabaseHttpFake();
    repo = GoalContributionsRepository(client: () => http_.client);
  });
  tearDown(() => http_.dispose());

  group('add', () {
    test(
      'sends the exact RPC params, omitting p_on and p_note when absent',
      () async {
        await _signIn(http_);
        http_.respond =
            (_) => SupabaseHttpFake.ok({'id': 'c1', 'external_savings': 1500});
        final added = await repo.add(goalId: 'g1', amount: 500);
        expect(added.id, 'c1');
        expect(added.externalSavings, 1500.0);
        final req = http_.requests.single;
        expect(req.method, 'POST');
        expect(req.path, 'rpc/goal_contribution_add');
        expect(req.json, {
          'p_goal_id': 'g1',
          'p_amount': 500,
          'p_kind': 'outside',
          'p_source': 'app',
        });
      },
    );

    test(
      'formats the date as yyyy-MM-dd, trims the note and sends sync data',
      () async {
        await _signIn(http_);
        http_.respond =
            (_) => SupabaseHttpFake.ok({'id': 'c2', 'external_savings': 0});
        await repo.add(
          goalId: 'g1',
          amount: 120.5,
          on: DateTime(2026, 3, 7, 23, 59),
          kind: GoalContributionKind.invested,
          note: '  de la quincena ',
          source: GoalContributionSource.sync,
          positionId: 'p9',
        );
        expect(http_.requests.single.json, {
          'p_goal_id': 'g1',
          'p_amount': 120.5,
          'p_on': '2026-03-07',
          'p_kind': 'invested',
          'p_note': 'de la quincena',
          'p_source': 'sync',
          'p_position_id': 'p9',
        });
      },
    );

    test('a blank note is not sent', () async {
      await _signIn(http_);
      http_.respond =
          (_) => SupabaseHttpFake.ok({'id': 'c3', 'external_savings': 10});
      await repo.add(goalId: 'g1', amount: 10, note: '   ');
      expect(
        (http_.requests.single.json as Map).containsKey('p_note'),
        isFalse,
      );
    });

    test('maps server messages to typed failures', () async {
      await _signIn(http_);
      const cases = {
        'goal_not_found': GoalContributionFailureType.goalNotFound,
        'future_date': GoalContributionFailureType.futureDate,
        'insufficient_savings': GoalContributionFailureType.insufficientSavings,
        'position_not_eligible':
            GoalContributionFailureType.positionNotEligible,
        'already_logged': GoalContributionFailureType.alreadyLogged,
        'contribution_limit_reached': GoalContributionFailureType.limitReached,
        'invalid_argument': GoalContributionFailureType.invalid,
        'algo_raro': GoalContributionFailureType.unavailable,
      };
      for (final e in cases.entries) {
        http_.respond = (_) => _pgError(e.key);
        await expectLater(
          repo.add(goalId: 'g1', amount: 5),
          throwsA(
            isA<GoalContributionFailure>().having(
              (f) => f.type,
              'type',
              e.value,
            ),
          ),
          reason: e.key,
        );
      }
    });

    test(
      'without a signed-in user it fails as unavailable and sends nothing',
      () async {
        await expectLater(
          repo.add(goalId: 'g1', amount: 5),
          throwsA(
            isA<GoalContributionFailure>().having(
              (f) => f.type,
              'type',
              GoalContributionFailureType.unavailable,
            ),
          ),
        );
        expect(http_.requests, isEmpty);
      },
    );
  });

  group('delete', () {
    test(
      'calls goal_contribution_delete and returns external_savings',
      () async {
        await _signIn(http_);
        http_.respond = (_) => SupabaseHttpFake.ok({'external_savings': 250});
        expect(await repo.delete('c1'), 250.0);
        final req = http_.requests.single;
        expect(req.path, 'rpc/goal_contribution_delete');
        expect(req.json, {'p_id': 'c1'});
      },
    );

    test('not_found and savings_changed are typed', () async {
      await _signIn(http_);
      http_.respond = (_) => _pgError('not_found');
      await expectLater(
        repo.delete('c1'),
        throwsA(
          isA<GoalContributionFailure>().having(
            (f) => f.type,
            'type',
            GoalContributionFailureType.notFound,
          ),
        ),
      );
      http_.respond = (_) => _pgError('savings_changed');
      await expectLater(
        repo.delete('c1'),
        throwsA(
          isA<GoalContributionFailure>().having(
            (f) => f.type,
            'type',
            GoalContributionFailureType.savingsChanged,
          ),
        ),
      );
    });
  });

  group('list', () {
    test(
      'sends p_goal_id and p_limit and parses, skipping broken rows',
      () async {
        await _signIn(http_);
        http_.respond =
            (_) => SupabaseHttpFake.ok([
              {
                'id': 'c2',
                'amount': -50,
                'contributed_on': '2026-12-08',
                'kind': 'outside',
                'source': 'porty',
                'note': null,
              },
              {'id': 'roto'},
              {
                'id': 'c1',
                'amount': 100.5,
                'contributed_on': '2026-12-01',
                'kind': 'invested',
                'source': 'sync',
                'note': 'ETF',
              },
            ]);
        final list = await repo.list('g1', limit: 5);
        final req = http_.requests.single;
        expect(req.path, 'rpc/goal_contributions_list');
        expect(req.json, {'p_goal_id': 'g1', 'p_limit': 5});
        expect(list.map((c) => c.id), ['c2', 'c1']);
        expect(list.first.amount, -50.0);
        expect(list.first.source, GoalContributionSource.porty);
        expect(list.last.kind, GoalContributionKind.invested);
        expect(list.last.note, 'ETF');
      },
    );

    test(
      'default limit is 20; signed out returns empty without calls',
      () async {
        expect(await repo.list('g1'), isEmpty);
        expect(http_.requests, isEmpty);
        await _signIn(http_);
        http_.respond = (_) => SupabaseHttpFake.ok([]);
        await repo.list('g1');
        expect((http_.requests.single.json as Map)['p_limit'], 20);
      },
    );

    test('a server failure is unavailable', () async {
      await _signIn(http_);
      http_.respond = (_) => _pgError('boom', status: 500);
      await expectLater(
        repo.list('g1'),
        throwsA(isA<GoalContributionFailure>()),
      );
    });
  });

  group('candidates and ask mark', () {
    test(
      'candidates parses rows and drops broken ones; errors give empty',
      () async {
        await _signIn(http_);
        http_.respond =
            (_) => SupabaseHttpFake.ok([
              {
                'goal_id': 'g1',
                'position_id': 'p1',
                'ticker': 'VT',
                'quantity': 2,
                'amount_usd': 230.4,
                'purchase_date': '2026-12-05',
              },
              {'goal_id': 'g1'},
            ]);
        final list = await repo.candidates();
        expect(http_.requests.single.path, 'rpc/goal_contribution_candidates');
        expect(list, hasLength(1));
        expect(list.single.ticker, 'VT');
        expect(list.single.amountUsd, 230.4);
        http_.respond = (_) => _pgError('boom', status: 500);
        expect(await repo.candidates(), isEmpty);
      },
    );

    test(
      'markAsk sends seen or not_contribution and swallows errors',
      () async {
        await _signIn(http_);
        http_.respond = (_) => SupabaseHttpFake.ok(null, status: 204);
        await repo.markAsk('g1', 'p1', notContribution: false);
        await repo.markAsk('g1', 'p1', notContribution: true);
        expect(http_.requests.map((r) => r.path).toSet(), {
          'rpc/goal_contribution_ask_mark',
        });
        expect(http_.requests[0].json, {
          'p_goal_id': 'g1',
          'p_position_id': 'p1',
          'p_event': 'seen',
        });
        expect((http_.requests[1].json as Map)['p_event'], 'not_contribution');
        http_.respond = (_) => _pgError('boom', status: 500);
        await repo.markAsk('g1', 'p1', notContribution: false);
      },
    );
  });

  test('formatDate pads year, month and day', () {
    expect(
      GoalContributionsRepository.formatDate(DateTime(2026, 1, 5)),
      '2026-01-05',
    );
  });
}
