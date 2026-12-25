// Los eventos de aportes (goal_contrib_logged, goal_contrib_ask_answered)
// salen solo con sus props cerradas: nunca un monto, una nota ni el nombre de
// la meta (O12).
// Correr: flutter test test/features/assistant/providers/goal_contribution_events_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/providers/goal_contributions_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';

import '../../goals/goal_contributions_fakes.dart';

List<String> _wire(FakeEvents e) => [
  for (final (event, props) in e.logged) '${event.wire} $props',
];

void main() {
  late FakeEvents events;
  late GoalContributionActions actions;

  setUp(() {
    events = FakeEvents();
    final container = ProviderContainer(
      overrides: contribOverrides(
        goals: FakeGoals([contribGoal()]),
        repo: FakeContributionsRepo(),
        events: events,
      ),
    );
    addTearDown(container.dispose);
    actions = container.read(goalContributionActionsProvider);
  });

  bool leaks(String text) => RegExp(r'1234|bono|Auto').hasMatch(text);

  test('a contribution from the chat logs only source and kind', () async {
    await actions.add(
      goalId: 'g1',
      amount: 1234.5,
      note: 'bono',
      source: GoalContributionSource.porty,
    );
    expect(_wire(events), [
      'goal_contrib_logged {source: porty, kind: outside}',
    ]);
    expect(leaks(events.logged.join()), isFalse);
  });

  test('a confirmed sync purchase logs the contribution and the answer '
      '"logged", both without amounts', () async {
    await actions.add(
      goalId: 'g1',
      amount: 1234.5,
      kind: GoalContributionKind.invested,
      source: GoalContributionSource.sync,
      positionId: 'p1',
    );
    expect(_wire(events), [
      'goal_contrib_logged {source: sync, kind: invested}',
      'goal_contrib_ask_answered {answer: logged}',
    ]);
    expect(leaks(events.logged.join()), isFalse);
  });

  test('a failed write logs nothing', () async {
    final failing =
        FakeContributionsRepo()
          ..addFailure = const GoalContributionFailure(
            GoalContributionFailureType.insufficientSavings,
          );
    final container = ProviderContainer(
      overrides: contribOverrides(
        goals: FakeGoals([contribGoal()]),
        repo: failing,
        events: events,
      ),
    );
    addTearDown(container.dispose);
    await expectLater(
      container
          .read(goalContributionActionsProvider)
          .add(goalId: 'g1', amount: -9999),
      throwsA(isA<GoalContributionFailure>()),
    );
    expect(events.logged, isEmpty);
  });
}
