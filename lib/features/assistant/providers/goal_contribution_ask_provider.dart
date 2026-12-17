import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';

/// Una compra que trajo la sincronización y que podría ser un aporte a una
/// meta, lista para preguntarla en la apertura del chat (B6.2, H13c).
class GoalContributionAsk {
  const GoalContributionAsk({required this.candidate, required this.goalLabel});

  final GoalContributionCandidate candidate;

  /// El nombre de la meta, buscado en el teléfono por `goal_id`: nunca viaja
  /// desde el servidor.
  final String goalLabel;
}

/// La pregunta de aporte detectado para la apertura del chat; `null` si no
/// hay nada que preguntar. Solo con el flag `porty_goal_contributions`
/// prendido (el servidor también devuelve `[]` apagado) y con la meta
/// activa en el teléfono. Nunca tira: sin pregunta, el chat abre como siempre.
///
/// Solo lee: guardar un aporte lo decide el usuario en la hoja. Nada de push
/// ni de bandeja (decisión del 09/12: la detección vive solo acá).
final goalContributionAskProvider =
    FutureProvider.autoDispose<GoalContributionAsk?>((ref) async {
      try {
        if (!await ref.watch(portyGoalContributionsEnabledProvider.future)) {
          return null;
        }
        final candidates =
            await ref.read(goalContributionsRepositoryProvider).candidates();
        if (candidates.isEmpty) return null;
        final goals = await ref.read(goalsProvider.notifier).ensureLoaded();
        for (final c in candidates) {
          final goal = goals.where((g) => g.id == c.goalId).firstOrNull;
          if (goal == null || goal.status != GoalStatus.active) continue;
          return GoalContributionAsk(candidate: c, goalLabel: goal.label);
        }
        return null;
      } catch (e) {
        debugPrint('[GoalContributionAsk] sin pregunta: $e');
        return null;
      }
    });
