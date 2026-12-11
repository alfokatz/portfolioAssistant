import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/features/performance/data/price_performance_repository.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

/// "Tu rendimiento (por precio)". La tasa anual y la comparación se piden con
/// `PlanFeature.benchmark`; el total, para todos los planes.
final pricePerformanceProvider = FutureProvider.autoDispose<PricePerformance>((
  ref,
) {
  final tier = ref.watch(subscriptionProvider.select((s) => s.tier));
  return ref
      .watch(pricePerformanceRepositoryProvider)
      .load(
        annualAllowed: SubscriptionPolicy.allows(tier, PlanFeature.benchmark),
      );
});
