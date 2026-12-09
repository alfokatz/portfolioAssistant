// Las tools de la agenda de Porty (F4a): propose_followup y get_porty_agenda.
// Correr: flutter test test/features/assistant/tools/agenda_tools_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/agenda_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';

import '../fakes/assistant_fakes.dart';

Map<String, Object?> _row(
  String id, {
  String status = 'active',
  String template = 'reminder',
}) => {
  'schedule_id': id,
  'template': template,
  'title': 'Pedido $id',
  'status': status,
};

AssistantToolContext _ctx({
  SubscriptionTier tier = SubscriptionTier.premium,
  bool enabled = true,
  List<Map<String, Object?>> agenda = const [],
  bool failAgenda = false,
  bool heartbeat = false,
  List<PortyWatchItem> watching = const [],
  bool failWatch = false,
}) => AssistantToolContext(
  tier: tier,
  data: fakeDataSources(),
  followupsEnabled: enabled,
  heartbeatEnabled: heartbeat,
  loadPortyWatch:
      failWatch ? () async => throw StateError('boom') : () async => watching,
  now: DateTime(2026, 12, 9, 10, 0),
  loadPortyAgenda:
      failAgenda ? () async => throw StateError('boom') : () async => agenda,
);

Future<Map<String, Object?>> _run(
  AssistantToolContext ctx,
  Map<String, Object?> args,
) => ProposeFollowupTool(ctx).run(args);

const _weekly = <String, Object?>{
  'op': 'create',
  'template': 'weekly_recap',
  'title': 'Cómo cerró tu semana',
  'cadence': 'weekly',
  'weekday': 1,
  'local_time': '09:00',
};

void main() {
  group('toolset gate', () {
    List<String> names(bool on) => [
      for (final t in AssistantToolset.build(_ctx(enabled: on))) t.name,
    ];

    test('the tools exist only with the flag on, and go last', () {
      expect(names(false), isNot(contains('propose_followup')));
      expect(names(false), isNot(contains('get_porty_agenda')));
      expect(names(true).takeLast(2), ['propose_followup', 'get_porty_agenda']);
      expect(names(true).length, names(false).length + 2);
    });

    test('propose_followup counts as a proposal tool', () {
      expect(ActionTools.proposalTools, contains('propose_followup'));
    });
  });

  group('propose_followup create', () {
    test('ok: proposal with params, never writes', () async {
      final r = await _run(_ctx(), _weekly);
      expect(r['status'], 'ok');
      expect(r['op'], 'schedule_create');
      expect(r[AnswerGuide.key], AgendaGuides.ok);
      final p = ActionProposal.fromToolResult(r)!;
      expect(p.manageOp, ManageOp.scheduleCreate);
      expect(p.targetLabel, 'Cómo cerró tu semana');
      expect(p.params['cadence'], 'weekly');
      expect(p.params['weekday'], 1);
      expect(r.containsKey('time_defaulted'), isFalse);
    });

    test('time defaults to 09:00 and says so', () async {
      final r = await _run(_ctx(), {..._weekly}..remove('local_time'));
      expect(r['status'], 'ok');
      expect(r['time_defaulted'], true);
      expect(ActionProposal.fromToolResult(r)!.params['local_time'], '09:00');
    });

    test('needs_input lists what is missing', () async {
      final r = await _run(_ctx(), {
        'op': 'create',
        'template': 'weekly_recap',
      });
      expect(r['status'], 'needs_input');
      expect(r['missing'], containsAll(['title', 'cadence']));
      final w = await _run(_ctx(), {..._weekly}..remove('weekday'));
      expect(w['missing'], ['weekday']);
    });

    test('invalid: past date, bad cadence, order text', () async {
      Future<Map<String, Object?>> go(Map<String, Object?> a) =>
          _run(_ctx(tier: SubscriptionTier.gold), a);
      const once = {
        'op': 'create',
        'template': 'reminder',
        'title': 'Revisar',
        'cadence': 'once',
      };
      expect(
        (await go({...once, 'run_on': '2026-12-01'}))['reason'],
        'past_date',
      );
      expect(
        (await go({
          ...once,
          'run_on': '2026-12-09',
          'local_time': '09:00',
        }))['reason'],
        'past_date',
      );
      expect((await go({...once, 'run_on': '2026-12-10'}))['status'], 'ok');
      expect(
        (await go({
          ..._weekly,
          'cadence': 'once',
          'run_on': '2026-12-12',
        }))['reason'],
        'cadence_not_supported',
      );
      expect(
        (await go({..._weekly, 'title': 'Comprá NVDA el lunes'}))['reason'],
        'title_not_allowed',
      );
      // El recordatorio lleva el texto del usuario.
      expect(
        (await go({
          ...once,
          'title': 'Comprar VOO',
          'run_on': '2026-12-10',
        }))['status'],
        'ok',
      );
      expect(
        (await go({..._weekly, 'local_time': '25:00'}))['reason'],
        'invalid_time',
      );
    });

    test('earnings_recap: one ticker, on_event by itself, Gold only', () async {
      const args = {
        'op': 'create',
        'template': 'earnings_recap',
        'title': 'Resultados de NVDA',
        'tickers': ['nvda'],
      };
      final gold = await _run(_ctx(tier: SubscriptionTier.gold), args);
      expect(gold['status'], 'ok');
      final p = ActionProposal.fromToolResult(gold)!;
      expect(p.params['cadence'], 'on_event');
      expect(p.params['event'], 'earnings_release');
      expect(p.params['tickers'], ['NVDA']);
      final locked = await _run(_ctx(), args);
      expect(locked['status'], 'locked');
      expect(locked['required_plan'], 'gold');
      final many = await _run(_ctx(tier: SubscriptionTier.gold), {
        ...args,
        'tickers': ['NVDA', 'AAPL'],
      });
      expect(many['reason'], 'too_many_tickers');
    });

    test('ticker_check needs tickers; locked for Free', () async {
      const args = {
        'op': 'create',
        'template': 'ticker_check',
        'title': 'Cómo viene NVDA',
        'cadence': 'daily',
      };
      expect((await _run(_ctx(), args))['missing'], ['tickers']);
      final free = await _run(_ctx(tier: SubscriptionTier.free), {
        ...args,
        'tickers': ['NVDA'],
      });
      expect(free['status'], 'locked');
    });

    test('limit_reached when the active ones fill the plan', () async {
      final r = await _run(
        _ctx(tier: SubscriptionTier.free, agenda: [_row('a')]),
        _weekly,
      );
      expect(r['status'], 'limit_reached');
      expect(r['limit'], 1);
      // Una pausada no cuenta.
      final ok = await _run(
        _ctx(
          tier: SubscriptionTier.free,
          agenda: [_row('a', status: 'paused')],
        ),
        _weekly,
      );
      expect(ok['status'], 'ok');
    });

    test('flag off: failed not_available', () async {
      final r = await _run(_ctx(enabled: false), _weekly);
      expect(r['status'], 'failed');
      expect(r['reason'], 'not_available');
    });
  });

  group('propose_followup pause / resume / cancel', () {
    test('pause an active one', () async {
      final r = await _run(_ctx(agenda: [_row('a')]), {
        'op': 'pause',
        'schedule_id': 'a',
      });
      final p = ActionProposal.fromToolResult(r)!;
      expect(p.manageOp, ManageOp.schedulePause);
      expect(p.targetId, 'a');
      expect(p.targetLabel, 'Pedido a');
    });

    test('unknown id, no change, needs the id, unavailable', () async {
      final ctx = _ctx(agenda: [_row('a'), _row('b', status: 'paused')]);
      expect(
        (await _run(ctx, {'op': 'cancel', 'schedule_id': 'x'}))['reason'],
        'unknown_schedule',
      );
      expect(
        (await _run(ctx, {'op': 'pause', 'schedule_id': 'b'}))['status'],
        'no_change',
      );
      expect(
        (await _run(ctx, {'op': 'resume', 'schedule_id': 'a'}))['status'],
        'no_change',
      );
      expect((await _run(ctx, {'op': 'pause'}))['missing'], ['schedule_id']);
      expect(
        (await _run(_ctx(failAgenda: true), {
          'op': 'pause',
          'schedule_id': 'a',
        }))['status'],
        'failed',
      );
    });

    test('resume checks the limit and the template plan', () async {
      final full = _ctx(
        tier: SubscriptionTier.free,
        agenda: [_row('a'), _row('b', status: 'paused')],
      );
      expect(
        (await _run(full, {'op': 'resume', 'schedule_id': 'b'}))['status'],
        'limit_reached',
      );
      final locked = _ctx(
        tier: SubscriptionTier.premium,
        agenda: [_row('g', status: 'paused', template: 'earnings_recap')],
      );
      expect(
        (await _run(locked, {'op': 'resume', 'schedule_id': 'g'}))['status'],
        'locked',
      );
    });

    test('cancel is destructive', () async {
      final r = await _run(_ctx(agenda: [_row('a')]), {
        'op': 'cancel',
        'schedule_id': 'a',
      });
      expect(
        ActionProposal.fromToolResult(r)!.manageOp,
        ManageOp.scheduleCancel,
      );
      expect(ManageOp.scheduleCancel.destructive, isTrue);
    });
  });

  group('get_porty_agenda', () {
    test('ok, empty, failed, flag off', () async {
      final ok = await GetPortyAgendaTool(_ctx(agenda: [_row('a')])).run({});
      expect(ok['status'], 'ok');
      expect(ok['limit'], 10);
      expect(ok[AnswerGuide.key], AgendaGuides.list);
      expect((await GetPortyAgendaTool(_ctx()).run({}))['status'], 'empty');
      expect(
        (await GetPortyAgendaTool(_ctx(failAgenda: true)).run({}))['status'],
        'failed',
      );
      expect(
        (await GetPortyAgendaTool(_ctx(enabled: false)).run({}))['reason'],
        'not_available',
      );
    });
  });

  group('watch_add / watch_remove', () {
    PortyWatchItem item(
      String id,
      PortyWatchKind kind, {
      Map<String, Object?> params = const {},
      bool enabled = true,
    }) => PortyWatchItem(
      id: id,
      kind: kind,
      params: params,
      enabled: enabled,
      createdAt: DateTime.utc(2026, 12, 1),
    );

    AssistantToolContext ctx({
      SubscriptionTier tier = SubscriptionTier.premium,
      List<PortyWatchItem> watching = const [],
      bool heartbeat = true,
    }) => _ctx(tier: tier, heartbeat: heartbeat, watching: watching);

    Future<Map<String, Object?>> go(
      AssistantToolContext c,
      Map<String, Object?> a,
    ) => _run(c, {'op': 'watch_add', ...a});

    test('the schema and description grow only with the heartbeat flag', () {
      final off = ProposeFollowupTool(ctx(heartbeat: false));
      final on = ProposeFollowupTool(ctx());
      final offProps = off.parameters['properties']! as Map;
      final onProps = on.parameters['properties']! as Map;
      expect(offProps.keys, isNot(contains('check_kind')));
      expect(onProps.keys, containsAll(['check_kind', 'ticker', 'watch_id']));
      expect(
        ((onProps['op']! as Map)['enum']! as List),
        containsAll(['watch_add', 'watch_remove']),
      );
      expect(
        ((offProps['op']! as Map)['enum']! as List),
        isNot(contains('watch_add')),
      );
      expect(off.description, isNot(contains('watch_add')));
      expect(on.description, contains('watch_add'));
    });

    test(
      'watch_add ok: a proposal that never writes, with its params',
      () async {
        final r = await go(ctx(), {
          'check_kind': 'big_move',
          'ticker': 'nvda',
          'threshold': 8,
        });
        expect(r['status'], 'ok');
        expect(r[AnswerGuide.key], AgendaGuides.okWatch);
        final p = ActionProposal.fromToolResult(r)!;
        expect(p.manageOp, ManageOp.watchAdd);
        expect(p.params['check_kind'], 'big_move');
        expect(p.params['params'], {'ticker': 'NVDA', 'threshold': 8});
        expect(p.targetLabel, contains('NVDA'));
        expect(p.targetLabel, contains('8'));
        final draft = AgendaTools.watchDraftOf(p.params)!;
        expect(draft.kind, PortyWatchKind.bigMove);
        expect(draft.source, PortyWatchSource.porty);
        expect(draft.reasonKey, AgendaTools.watchReasonKey);
        expect(draft.params, {'ticker': 'NVDA', 'threshold': 8});
      },
    );

    test(
      'kinds without ticker or threshold drop what they do not use',
      () async {
        final r = await go(ctx(), {
          'check_kind': 'plan_drift',
          'ticker': 'AAPL',
          'threshold': 20,
        });
        expect(ActionProposal.fromToolResult(r)!.params['params'], isEmpty);
      },
    );

    test(
      'needs_input: kind, ticker for topic_move, goal for goal_pace',
      () async {
        expect((await go(ctx(), {}))['missing'], ['check_kind']);
        expect((await go(ctx(), {'check_kind': 'topic_move'}))['missing'], [
          'ticker',
        ]);
        expect((await go(ctx(), {'check_kind': 'goal_pace'}))['missing'], [
          'goal_id',
        ]);
      },
    );

    test('invalid: threshold range, ticker, unknown goal', () async {
      final r = await go(ctx(), {
        'check_kind': 'big_move',
        'ticker': 'NVDA',
        'threshold': 50,
      });
      expect(r['reason'], 'invalid_threshold');
      expect([r['min'], r['max']], [2, 30]);
      expect(
        (await go(ctx(), {
          'check_kind': 'concentration',
          'threshold': 5,
        }))['reason'],
        'invalid_threshold',
      );
      expect(
        (await go(ctx(), {
          'check_kind': 'big_move',
          'ticker': 'no es un ticker',
        }))['reason'],
        'invalid_ticker',
      );
      expect(
        (await go(ctx(), {
          'check_kind': 'goal_pace',
          'goal_id': 'g9',
        }))['reason'],
        'unknown_goal_id',
      );
    });

    test('goal_pace resolves the brief ref to the real goal id', () async {
      final goal = UserGoal(
        id: 'uuid-1',
        label: 'Casa',
        type: GoalType.purchase,
        targetAmount: 1000,
        targetDate: DateTime(2030, 1, 1),
        snapshot: GoalPlanSnapshot(
          inputs: SavingsPlanInputs(
            targetAmount: 1000,
            months: 12,
            currentAmount: 0,
            risk: RiskTolerance.moderate,
            startDate: DateTime(2026, 1, 1),
            shortTerm: true,
          ),
        ),
        status: GoalStatus.active,
        createdAt: DateTime(2026, 1, 1),
      );
      final c = AssistantToolContext(
        tier: SubscriptionTier.premium,
        data: fakeDataSources(),
        followupsEnabled: true,
        heartbeatEnabled: true,
        loadPortyWatch: () async => const [],
        savedGoals: [goal],
      );
      final r = await go(c, {'check_kind': 'goal_pace', 'goal_id': 'g1'});
      expect(ActionProposal.fromToolResult(r)!.params['params'], {
        'goal_id': 'uuid-1',
      });
    });

    test('Free is locked (no heartbeat in the plan), Premium is not', () async {
      final r = await go(ctx(tier: SubscriptionTier.free), {
        'check_kind': 'plan_drift',
      });
      expect(r['status'], 'locked');
      expect(r['required_plan'], 'premium');
    });

    test(
      'no_change when it is already watched (default threshold counts)',
      () async {
        final on = ctx(
          watching: [
            item('w1', PortyWatchKind.concentration, params: {'threshold': 40}),
          ],
        );
        final same = await go(on, {'check_kind': 'concentration'});
        expect(same['status'], 'no_change');
        expect(same['state'], 'watching');
        final other = await go(on, {
          'check_kind': 'concentration',
          'threshold': 30,
        });
        expect(other['status'], 'ok');
        final off = ctx(
          watching: [item('w2', PortyWatchKind.planDrift, enabled: false)],
        );
        expect(
          (await go(off, {'check_kind': 'plan_drift'}))['state'],
          'watching_but_off',
        );
      },
    );

    test('limit_reached at 20 items says scope watch', () async {
      final full = ctx(
        watching: [
          for (var i = 0; i < 20; i++)
            item('w$i', PortyWatchKind.bigMove, params: {'ticker': 'T$i'}),
        ],
      );
      final r = await go(full, {'check_kind': 'plan_drift'});
      expect(r['status'], 'limit_reached');
      expect(r['scope'], 'watch');
      expect(r['limit'], 20);
      expect(r[AnswerGuide.key], AgendaGuides.watchLimit);
    });

    test('flag off and unreadable list', () async {
      final off = await go(ctx(heartbeat: false), {'check_kind': 'plan_drift'});
      expect(off['reason'], 'not_available');
      final broken = await ProposeFollowupTool(
        _ctx(heartbeat: true, failWatch: true),
      ).run({'op': 'watch_add', 'check_kind': 'plan_drift'});
      expect(broken['status'], 'failed');
    });

    test(
      'watch_remove by id, by kind and ticker, ambiguous, unknown',
      () async {
        final c = ctx(
          watching: [
            item('a', PortyWatchKind.bigMove, params: {'ticker': 'NVDA'}),
            item('b', PortyWatchKind.bigMove, params: {'ticker': 'AAPL'}),
            item('c', PortyWatchKind.planDrift),
          ],
        );
        Future<Map<String, Object?>> rm(Map<String, Object?> a) =>
            _run(c, {'op': 'watch_remove', ...a});
        final byId = await rm({'watch_id': 'b'});
        final p = ActionProposal.fromToolResult(byId)!;
        expect(p.manageOp, ManageOp.watchRemove);
        expect(p.targetId, 'b');
        expect(p.targetLabel, contains('AAPL'));
        final byKind = await rm({'check_kind': 'big_move', 'ticker': 'nvda'});
        expect(ActionProposal.fromToolResult(byKind)!.targetId, 'a');
        final both = await rm({'check_kind': 'big_move'});
        expect(both['status'], 'needs_input');
        expect(both['missing'], ['watch_id']);
        expect(both['matches'], hasLength(2));
        expect((await rm({'watch_id': 'zzz'}))['reason'], 'unknown_watch');
        expect((await rm({}))['missing'], ['watch_id']);
        expect(ManageOp.watchRemove.destructive, isTrue);
      },
    );
  });

  group('get_porty_agenda with what Porty watches', () {
    final w = PortyWatchItem(
      id: 'w1',
      kind: PortyWatchKind.bigMove,
      params: const {'ticker': 'NVDA', 'threshold': 8},
      source: PortyWatchSource.porty,
      createdAt: DateTime.utc(2026, 12, 1),
    );

    test('lists watching next to the schedules', () async {
      final r = await GetPortyAgendaTool(
        _ctx(agenda: [_row('a')], heartbeat: true, watching: [w]),
      ).run({});
      expect(r['status'], 'ok');
      expect(r['watch_limit'], 20);
      final row = (r['watching']! as List).single as Map;
      expect(row['watch_id'], 'w1');
      expect(row['check_kind'], 'big_move');
      expect(row['params'], {'ticker': 'NVDA', 'threshold': 8});
      expect(row['source'], 'porty');
    });

    test('only watched items is still ok; nothing at all is empty', () async {
      final only = await GetPortyAgendaTool(
        _ctx(heartbeat: true, watching: [w]),
      ).run({});
      expect(only['status'], 'ok');
      expect(only['schedules'], isEmpty);
      final none = await GetPortyAgendaTool(_ctx(heartbeat: true)).run({});
      expect(none['status'], 'empty');
    });

    test('without the heartbeat flag the answer is the F4a one', () async {
      final r = await GetPortyAgendaTool(
        _ctx(agenda: [_row('a')], watching: [w]),
      ).run({});
      expect(r.containsKey('watching'), isFalse);
      expect(r.containsKey('watch_limit'), isFalse);
    });

    test('a watch list that fails makes the whole call fail', () async {
      final r = await GetPortyAgendaTool(
        _ctx(agenda: [_row('a')], heartbeat: true, failWatch: true),
      ).run({});
      expect(r['status'], 'failed');
    });
  });

  test('params round trip into a draft', () async {
    final r = await _run(_ctx(), _weekly);
    final params = ActionProposal.fromToolResult(r)!.params;
    final draft = AgendaTools.draftOf(params)!;
    expect(draft.problem, isNull);
    expect(AgendaTools.paramsOf(draft), params);
  });
}

extension on List<String> {
  List<String> takeLast(int n) => sublist(length - n);
}
