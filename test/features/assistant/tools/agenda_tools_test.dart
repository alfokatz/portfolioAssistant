// Las tools de la agenda de Porty (F4a): propose_followup y get_porty_agenda.
// Correr: flutter test test/features/assistant/tools/agenda_tools_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/agenda_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';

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
}) => AssistantToolContext(
  tier: tier,
  data: fakeDataSources(),
  followupsEnabled: enabled,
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
