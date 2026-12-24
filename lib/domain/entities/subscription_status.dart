import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';

class SubscriptionStatus {
  const SubscriptionStatus({
    required this.tier,
    required this.queriesUsed,
    required this.queriesLimit,
    required this.month,
    this.isTrial = false,
  });

  final SubscriptionTier tier;
  final int queriesUsed;
  final int queriesLimit;
  final String month;

  /// En la prueba gratis de la tienda: el cupo es menor que el del plan.
  final bool isTrial;

  int get queriesRemaining =>
      (queriesLimit - queriesUsed).clamp(0, queriesLimit);
}
