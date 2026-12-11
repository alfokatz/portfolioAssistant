// Fakes y helpers de los tests de aportes a metas (B6). No es un test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

/// Meta "Auto" con aporte mensual de 304.4 (28 días = 280 exactos).
UserGoal contribGoal() => UserGoal(
  id: 'g1',
  label: 'Auto',
  type: GoalType.purchase,
  targetAmount: 25000,
  targetDate: DateTime(2029, 12, 9),
  snapshot: GoalPlanSnapshot(
    inputs: SavingsPlanInputs(
      targetAmount: 25000,
      months: 36,
      currentAmount: 0,
      risk: RiskTolerance.aggressive,
      startDate: DateTime(2026, 6, 9),
      monthlyContribution: 304.4,
    ),
  ),
  status: GoalStatus.active,
  createdAt: DateTime(2026, 6, 9),
);

GoalContribution contrib(
  String id,
  double amount,
  DateTime on, {
  GoalContributionKind kind = GoalContributionKind.outside,
  GoalContributionSource source = GoalContributionSource.app,
  String? note,
}) => GoalContribution(
  id: id,
  amount: amount,
  contributedOn: on,
  kind: kind,
  source: source,
  note: note,
);

/// Un [GoalsNotifier] que anota cuántas veces se rehizo la meta.
class FakeGoals extends GoalsNotifier {
  FakeGoals(List<UserGoal> goals) : super(GoalsRepository(client: () => null)) {
    state = GoalsState(goals: goals, loaded: true);
  }

  final reloaded = <String>[];

  @override
  Future<void> afterContribution(String goalId) async => reloaded.add(goalId);
}

class AddCall {
  AddCall(
    this.goalId,
    this.amount,
    this.on,
    this.kind,
    this.note,
    this.source,
    this.positionId,
  );
  final String goalId;
  final double amount;
  final DateTime? on;
  final GoalContributionKind kind;
  final String? note;
  final GoalContributionSource source;
  final String? positionId;
}

class FakeContributionsRepo extends GoalContributionsRepository {
  FakeContributionsRepo({List<GoalContribution> items = const []})
    : items = [...items],
      super(client: () => null);

  List<GoalContribution> items;
  GoalContributionFailure? addFailure;
  GoalContributionFailure? deleteFailure;
  bool listFails = false;
  final adds = <AddCall>[];
  final deletes = <String>[];
  int lists = 0;

  @override
  Future<GoalContributionAdded> add({
    required String goalId,
    required double amount,
    DateTime? on,
    GoalContributionKind kind = GoalContributionKind.outside,
    String? note,
    GoalContributionSource source = GoalContributionSource.app,
    String? positionId,
  }) async {
    if (addFailure != null) throw addFailure!;
    adds.add(AddCall(goalId, amount, on, kind, note, source, positionId));
    return const GoalContributionAdded(id: 'new', externalSavings: 0);
  }

  @override
  Future<double> delete(String id) async {
    if (deleteFailure != null) throw deleteFailure!;
    deletes.add(id);
    items = items.where((c) => c.id != id).toList();
    return 0;
  }

  @override
  Future<List<GoalContribution>> list(String goalId, {int limit = 20}) async {
    lists++;
    if (listFails) {
      throw const GoalContributionFailure(
        GoalContributionFailureType.unavailable,
      );
    }
    return items;
  }
}

class FakeEvents extends ProductEvents {
  FakeEvents() : super(client: () => null, prefs: () => null);
  final logged = <(ProductEvent, Map<String, Object?>)>[];

  @override
  void log(ProductEvent event, [Map<String, Object?> props = const {}]) =>
      logged.add((event, props));
}

List<Override> contribOverrides({
  required FakeGoals goals,
  required FakeContributionsRepo repo,
  FakeEvents? events,
  bool flag = true,
}) => [
  goalsProvider.overrideWith((ref) => goals),
  goalContributionsRepositoryProvider.overrideWithValue(repo),
  productEventsProvider.overrideWithValue(events ?? FakeEvents()),
  portyGoalContributionsEnabledProvider.overrideWith((ref) async => flag),
];

ThemeData contribTheme({bool dark = false}) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(dark ? themeDataDarkProvider : themeDataLightProvider);
}

/// Pantalla de 375 de ancho (iPhone SE), alta para no scrollear.
Future<void> contribSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(375, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}
