import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';

/// Los últimos aportes de una meta (el más reciente primero).
final goalContributionsProvider = FutureProvider.autoDispose.family<
  List<GoalContribution>,
  String
>((ref, goalId) => ref.watch(goalContributionsRepositoryProvider).list(goalId));

/// Altas y bajas de aportes: después de escribir se vuelve a leer la meta
/// (cambia `external_savings`) y la lista. Los eventos no llevan monto ni
/// nombre de la meta.
class GoalContributionActions {
  GoalContributionActions(this._ref);

  final Ref _ref;

  Future<GoalContributionAdded> add({
    required String goalId,
    required double amount,
    DateTime? on,
    GoalContributionKind kind = GoalContributionKind.outside,
    String? note,
    GoalContributionSource source = GoalContributionSource.app,
    String? positionId,
  }) async {
    final added = await _ref
        .read(goalContributionsRepositoryProvider)
        .add(
          goalId: goalId,
          amount: amount,
          on: on,
          kind: kind,
          note: note,
          source: source,
          positionId: positionId,
        );
    _ref.read(productEventsProvider).log(ProductEvent.goalContribLogged, {
      'source': source.name,
      'kind': kind.name,
    });
    if (positionId != null) {
      _ref.read(productEventsProvider).log(
        ProductEvent.goalContribAskAnswered,
        {'answer': 'logged'},
      );
    }
    await _refresh(goalId);
    return added;
  }

  Future<void> delete(String goalId, String contributionId) async {
    await _ref.read(goalContributionsRepositoryProvider).delete(contributionId);
    await _refresh(goalId);
  }

  Future<void> _refresh(String goalId) async {
    _ref.invalidate(goalContributionsProvider(goalId));
    await _ref.read(goalsProvider.notifier).afterContribution(goalId);
  }
}

final goalContributionActionsProvider = Provider<GoalContributionActions>(
  GoalContributionActions.new,
);
