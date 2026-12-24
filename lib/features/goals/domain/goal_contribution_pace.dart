import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';

/// El ritmo de aportes de una meta, con los mismos números que usa el
/// servidor en `goal_pace` v2: lo aportado en 28 días contra el aporte
/// mensual del plan prorrateado a 28 días. Solo describe: sin tramo bueno ni
/// malo.
class GoalContributionPace {
  const GoalContributionPace({required this.done, required this.needed});

  final double done;
  final double needed;

  /// 28 días sobre un mes medio.
  static const _monthDays = 30.44;

  /// `null` si no hay con qué medir: la meta sin aporte mensual en el plan o
  /// sin ningún aporte en los últimos 90 días (como el servidor).
  static GoalContributionPace? of(
    List<GoalContribution> contributions, {
    required double? monthlyNeeded,
    required DateTime now,
  }) {
    if (monthlyNeeded == null || monthlyNeeded <= 0) return null;
    final today = DateTime.utc(now.year, now.month, now.day);
    bool within(GoalContribution c, int days) {
      final d = DateTime.utc(
        c.contributedOn.year,
        c.contributedOn.month,
        c.contributedOn.day,
      );
      return d.isAfter(today.subtract(Duration(days: days)));
    }

    if (!contributions.any((c) => within(c, 90))) return null;
    final done = contributions
        .where((c) => within(c, 28))
        .fold<double>(0, (s, c) => s + c.amount);
    return GoalContributionPace(
      done: done,
      needed: monthlyNeeded * 28 / _monthDays,
    );
  }
}
