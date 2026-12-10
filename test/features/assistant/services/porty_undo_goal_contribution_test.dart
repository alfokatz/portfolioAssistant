// Deshacer un aporte anotado desde el chat (B6): se borra ese aporte, sin
// pisar un cambio posterior del usuario.
// Correr: flutter test test/features/assistant/services/porty_undo_goal_contribution_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_undo_executor.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';

import '../../goals/goal_contributions_fakes.dart';

PortyActionRecord _record(ActionUndo undo) => PortyActionRecord(
  id: 'rec',
  proposalId: 'p',
  kind: PortyActionKind.manage,
  op: 'goal_contribution',
  labelKey: 'porty_action_goal_contribution',
  createdAt: DateTime(2026, 12, 9),
  undo: undo.toJson(),
  undoUntil: DateTime(2099),
);

const _undo = ActionUndo(
  op: UndoOp.deleteGoalContribution,
  args: {'contribution_id': 'c1', 'goal_id': 'g1'},
  expect: {'exists': true},
);

void main() {
  // SharedPreferences.getInstance necesita el binding; en CI no hay otro test
  // que lo inicialice antes en este isolate.
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeContributionsRepo repo;
  late FakeGoals goals;

  PortyActionUndoer start(List items) {
    repo = FakeContributionsRepo(items: [...items]);
    goals = FakeGoals([contribGoal()]);
    final container = ProviderContainer(
      overrides: contribOverrides(goals: goals, repo: repo),
    );
    addTearDown(container.dispose);
    return container.read(portyUndoProvider);
  }

  test('the wire name of the op', () {
    expect(UndoOp.deleteGoalContribution.wire, 'delete_goal_contribution');
    expect(
      UndoOp.parse('delete_goal_contribution'),
      UndoOp.deleteGoalContribution,
    );
  });

  test('deletes the contribution Porty logged and reloads the goal', () async {
    final undoer = start([contrib('c1', 200, DateTime(2026, 12, 8))]);
    expect(await undoer.undo(_record(_undo)), PortyUndoResult.done);
    expect(repo.deletes, ['c1']);
    expect(goals.reloaded, ['g1']);
  });

  test('if the user already deleted it: changed, nothing is written', () async {
    final undoer = start([contrib('other', 50, DateTime(2026, 12, 8))]);
    expect(await undoer.undo(_record(_undo)), PortyUndoResult.changed);
    expect(repo.deletes, isEmpty);
    expect(goals.reloaded, isEmpty);
  });

  test('a delete that would leave the balance negative is changed (it '
      'raced with a later withdrawal)', () async {
    final undoer = start([contrib('c1', 200, DateTime(2026, 12, 8))]);
    repo.deleteFailure = const GoalContributionFailure(
      GoalContributionFailureType.savingsChanged,
    );
    expect(await undoer.undo(_record(_undo)), PortyUndoResult.changed);
  });

  test('gone between the read and the delete: changed', () async {
    final undoer = start([contrib('c1', 200, DateTime(2026, 12, 8))]);
    repo.deleteFailure = const GoalContributionFailure(
      GoalContributionFailureType.notFound,
    );
    expect(await undoer.undo(_record(_undo)), PortyUndoResult.changed);
  });

  test('a list that cannot be read is a failure, not "changed"', () async {
    final undoer = start([contrib('c1', 200, DateTime(2026, 12, 8))]);
    repo.listFails = true;
    expect(await undoer.undo(_record(_undo)), PortyUndoResult.failed);
    expect(repo.deletes, isEmpty);
  });

  test('a network failure on delete is a failure', () async {
    final undoer = start([contrib('c1', 200, DateTime(2026, 12, 8))]);
    repo.deleteFailure = const GoalContributionFailure(
      GoalContributionFailureType.unavailable,
    );
    expect(await undoer.undo(_record(_undo)), PortyUndoResult.failed);
  });

  test('an inverse without ids is a failure and writes nothing', () async {
    final undoer = start([contrib('c1', 200, DateTime(2026, 12, 8))]);
    const broken = ActionUndo(
      op: UndoOp.deleteGoalContribution,
      args: {'contribution_id': 'c1'},
      expect: {'exists': true},
    );
    expect(await undoer.undo(_record(broken)), PortyUndoResult.failed);
    expect(repo.deletes, isEmpty);
  });
}
