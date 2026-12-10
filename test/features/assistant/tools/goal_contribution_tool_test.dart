// `propose_goal_change` con `add_contribution` (B6): solo con el flag, la nota
// solo si la dictó el usuario, el monto lo tiene que haber escrito él, y
// `saved_goals` suma el ritmo de aportes. Nada se escribe en la tool.
// Correr: flutter test test/features/assistant/tools/goal_contribution_tool_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/tools/advice_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/manage_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/action_request_check.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution_pace.dart';

import '../../goals/goal_contributions_fakes.dart';
import '../fakes/assistant_fakes.dart';

AssistantToolContext _ctx({
  bool flag = true,
  List<String> userTexts = const [],
  Map<String, GoalContributionPace> pace = const {},
}) => AssistantToolContext(
  tier: SubscriptionTier.premium,
  data: fakeDataSources(),
  summary: heldSummary,
  savedGoals: [contribGoal()],
  goalContributionsEnabled: flag,
  goalPace: pace,
  userTexts: userTexts,
  now: DateTime(2026, 12, 9),
);

Future<Map<String, Object?>> _run(
  AssistantToolContext ctx,
  Map<String, Object?> args,
) => ProposeGoalChangeTool(ctx).run({'goal_id': 'g1', ...args});

Map<String, Object?> _params(Map<String, Object?> result) =>
    ActionProposal.fromToolResult(result)!.params;

void main() {
  group('schema', () {
    test('flag off: the tool is the one from before (no add_contribution, '
        'no extra params)', () {
      final tool = ProposeGoalChangeTool(_ctx(flag: false));
      final props = tool.parameters['properties']! as Map;
      final change = props['change']! as Map;
      expect(change['enum'], isNot(contains('add_contribution')));
      expect(props.keys, [
        'goal_id',
        'change',
        'tickers',
        'outside_savings_usd',
      ]);
      expect(tool.description, isNot(contains('add_contribution')));
    });

    test('flag on: add_contribution with its four params, and the description '
        'tells it apart from set_outside_savings', () {
      final tool = ProposeGoalChangeTool(_ctx());
      final props = tool.parameters['properties']! as Map;
      expect((props['change']! as Map)['enum'], contains('add_contribution'));
      expect(props.keys, containsAll(['amount', 'date', 'kind', 'note']));
      expect(tool.description, contains('"puse 200"'));
      expect(
        tool.description,
        contains('"tengo 1000 afuera" = set_outside_savings'),
      );
    });
  });

  group('run', () {
    test('proposes a card with the amount, kind and currency; nothing is '
        'written by the tool', () async {
      final r = await _run(_ctx(), {
        'change': 'add_contribution',
        'amount': 200,
      });
      expect(r['status'], 'ok');
      final p = ActionProposal.fromToolResult(r)!;
      expect(p.manageOp, ManageOp.goalContribution);
      expect(p.targetId, 'g1');
      expect(p.targetLabel, 'Auto');
      expect(p.params, {'amount': 200.0, 'kind': 'outside', 'currency': 'USD'});
    });

    test(
      '"tengo 1.000 afuera" is set_outside_savings, not a contribution',
      () async {
        final r = await _run(_ctx(), {
          'change': 'set_outside_savings',
          'outside_savings_usd': 1000,
        });
        final p = ActionProposal.fromToolResult(r)!;
        expect(p.manageOp, ManageOp.goalOutsideSavings);
        expect(p.params, {'amount': 1000.0});
      },
    );

    test('flag off: add_contribution proposes nothing', () async {
      final r = await _run(_ctx(flag: false), {
        'change': 'add_contribution',
        'amount': 200,
      });
      expect(r['status'], 'needs_input');
      expect(ActionProposal.fromToolResult(r), isNull);
    });

    test('keeps a valid date and the invested kind', () async {
      final r = await _run(_ctx(), {
        'change': 'add_contribution',
        'amount': 80.5,
        'kind': 'invested',
        'date': '2026-12-01',
      });
      expect(_params(r), {
        'amount': 80.5,
        'kind': 'invested',
        'currency': 'USD',
        'date': '2026-12-01',
      });
    });

    test('a withdrawal (negative) is only valid as outside', () async {
      final ok = await _run(_ctx(), {
        'change': 'add_contribution',
        'amount': -50,
      });
      expect(ok['status'], 'ok');
      final bad = await _run(_ctx(), {
        'change': 'add_contribution',
        'amount': -50,
        'kind': 'invested',
      });
      expect(bad['status'], 'failed');
    });

    test('missing amount asks for it; zero, huge, future or impossible '
        'dates are invalid', () async {
      final missing = await _run(_ctx(), {'change': 'add_contribution'});
      expect(missing['status'], 'needs_input');
      expect(missing['missing'], ['amount']);
      for (final args in <Map<String, Object?>>[
        {'amount': 0},
        {'amount': 1e8},
        {'amount': 10, 'date': '2026-12-10'},
        {'amount': 10, 'date': '2026-02-31'},
        {'amount': 10, 'date': 'ayer'},
      ]) {
        final r = await _run(_ctx(), {'change': 'add_contribution', ...args});
        expect(r['status'], 'failed', reason: '$args');
      }
      // Hoy sí.
      final today = await _run(_ctx(), {
        'change': 'add_contribution',
        'amount': 10,
        'date': '2026-12-09',
      });
      expect(today['status'], 'ok');
    });

    test(
      'a note the model made up is dropped; one the user dictated stays',
      () async {
        final invented = await _run(
          _ctx(userTexts: ['Registrá que puse 200 en la meta Auto']),
          {
            'change': 'add_contribution',
            'amount': 200,
            'note': 'Ahorro del sueldo',
          },
        );
        expect(_params(invented).containsKey('note'), isFalse);

        final dictated = await _run(
          _ctx(
            userTexts: [
              'Registrá que puse 200 en la meta Auto, nota: bono de diciembre',
            ],
          ),
          {
            'change': 'add_contribution',
            'amount': 200,
            'note': 'bono de diciembre',
          },
        );
        expect(_params(dictated)['note'], 'bono de diciembre');
      },
    );

    test('a tiny note never counts as dictated', () async {
      final r = await _run(_ctx(userTexts: ['puse 200 en Auto']), {
        'change': 'add_contribution',
        'amount': 200,
        'note': 'a',
      });
      expect(_params(r).containsKey('note'), isFalse);
    });
  });

  group('the amount has to be the user\'s', () {
    ActionProposal proposal(num amount) =>
        ActionProposal.fromToolResult({
          'status': 'ok',
          'proposal_id': 'p',
          'kind': 'manage',
          'ticker': '',
          'op': 'goal_contribution',
          'target_id': 'g1',
          'target_label': 'Auto',
          'params': {'amount': amount, 'kind': 'outside'},
        })!;

    test('written by the user: yes (any format, withdrawals by absolute '
        'value); invented by the model: no', () {
      expect(
        ActionRequestCheck.valuesFromUser(
          proposal(200),
          'Registrá que puse US\$ 200 en la meta Auto',
        ),
        isTrue,
      );
      expect(
        ActionRequestCheck.valuesFromUser(proposal(1500), 'puse 1.500 en Auto'),
        isTrue,
      );
      expect(
        ActionRequestCheck.valuesFromUser(proposal(-50), 'saqué 50 de Auto'),
        isTrue,
      );
      expect(
        ActionRequestCheck.valuesFromUser(proposal(300), 'puse algo en Auto'),
        isFalse,
      );
    });

    test('"puse 200 en Auto" is a request for that goal', () {
      expect(
        ActionRequestCheck.requested(proposal(200), 'puse 200 en Auto'),
        isTrue,
      );
      expect(
        ActionRequestCheck.requested(
          proposal(200),
          'I put 200 into my Auto goal',
        ),
        isTrue,
      );
    });
  });

  group('saved_goals', () {
    test('with the flag: contributed_last_28d and needed_28d, no notes', () {
      final ctx = _ctx(
        pace: {'g1': const GoalContributionPace(done: 120.4, needed: 280)},
      );
      final goal = GoalTools.brief(ctx).single;
      expect(goal['contributed_last_28d'], 120);
      expect(goal['needed_28d'], 280);
      expect(goal.keys.where((k) => k.contains('note')), isEmpty);
    });

    test('without the flag the brief is the one from before', () {
      final ctx = _ctx(
        flag: false,
        pace: {'g1': const GoalContributionPace(done: 120, needed: 280)},
      );
      final goal = GoalTools.brief(ctx).single;
      expect(goal.containsKey('contributed_last_28d'), isFalse);
      expect(goal.containsKey('needed_28d'), isFalse);
    });

    test('a goal with nothing to measure has no such fields (null, not 0)', () {
      final goal = GoalTools.brief(_ctx()).single;
      expect(goal.containsKey('contributed_last_28d'), isFalse);
      expect(goal.containsKey('needed_28d'), isFalse);
    });
  });
}
