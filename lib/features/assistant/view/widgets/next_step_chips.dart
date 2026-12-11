import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/allocation/nav/allocation_router.dart';
import 'package:portfolio_assistant/features/goals/nav/goals_router.dart';
import 'package:portfolio_assistant/features/goals/view/goal_contribution_sheet.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/notifications/nav/notifications_router.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/notifications/view/create_price_alert_sheet.dart';
import 'package:portfolio_assistant/features/performance/nav/performance_router.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/view/simulate_holding_sheet.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/features/watchlist/nav/watchlist_router.dart';
import 'package:portfolio_assistant/features/watchlist/providers/watchlist_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/nav/home_router.dart';

/// Dónde se muestra una fila de chips (prop `surface` de los eventos).
enum NextStepSurface { opening, answer, inbox }

/// Los chips de próximos pasos (F3): `ask` manda una pregunta al chat
/// (consume una consulta y lo dice con el ícono de chat), `open` navega y
/// `sheet` abre una hoja nativa (los dos, gratis).
///
/// Los textos salen de la lista cerrada que aprobó compliance
/// ([NextStepCatalog]), nunca de la prosa del modelo (S9). Acá se vuelve a
/// verificar lo que llega: un rótulo fuera de la lista o un ticker que no
/// pasa [NextStepTickerPolicy] no se muestra. Máximo
/// [NextStepCatalog.maxPerAnswer] chips.
class NextStepChips extends ConsumerStatefulWidget {
  const NextStepChips({
    super.key,
    required this.steps,
    required this.surface,
    required this.onAsk,
    this.policy,
    this.askEnabled = true,
    this.beforeNavigate,
  });

  final List<NextStep> steps;
  final NextStepSurface surface;

  /// Manda [question] al chat: el mismo camino que un seguimiento de una
  /// card (`QaFollowUpScope`).
  final ValueChanged<String> onAsk;

  /// Qué tickers puede llevar un chip. Sin esto, los de la cartera, la
  /// watchlist y las alertas (más lo que se pase en [userNamed]).
  final NextStepTickerPolicy? policy;

  /// `false` con un turno en curso: los `ask` no se pueden mandar.
  final bool askEnabled;

  /// Se llama antes de cambiar de pantalla (p. ej. cerrar la hoja del chat).
  final VoidCallback? beforeNavigate;

  /// Los chips que de verdad se muestran: de la lista cerrada, con ticker
  /// permitido y con una hoja o pantalla a la que llevar.
  static List<NextStep> visible(
    List<NextStep> steps,
    NextStepTickerPolicy policy,
  ) {
    final out = <NextStep>[];
    for (final s in steps) {
      if (!NextStepCatalog.allLabels.contains(s.labelKey)) continue;
      final ticker = tickerOf(s);
      if (ticker != null && !policy.allows(ticker, labelKey: s.labelKey)) {
        continue;
      }
      out.add(s);
      if (out.length >= NextStepCatalog.maxPerAnswer) break;
    }
    return out;
  }

  static String? tickerOf(NextStep s) => switch (s) {
    NextStepAsk() => s.args['ticker'] ?? s.labelArgs['ticker'],
    NextStepOpen() => s.args['ticker'] ?? s.labelArgs['ticker'],
    NextStepSheet() =>
      (s.prefill['ticker'] as String?) ?? s.labelArgs['ticker'],
  };

  @override
  ConsumerState<NextStepChips> createState() => _NextStepChipsState();
}

class _NextStepChipsState extends ConsumerState<NextStepChips> {
  bool _shownLogged = false;

  NextStepTickerPolicy _policy() {
    final given = widget.policy;
    if (given != null) return given;
    return NextStepTickerPolicy(
      held: ref.watch(goalHoldingsProvider).keys,
      watched: [for (final i in ref.watch(watchlistProvider).items) i.symbol],
      alerted: [
        for (final a in ref.watch(priceAlertsProvider).alerts) a.symbol,
      ],
    );
  }

  Map<String, Object?> _props(NextStep s) => {
    'kind': s.kind,
    'surface': widget.surface.name,
  };

  bool _locked(NextStep s) {
    final feature = s.requires;
    return feature != null &&
        !PlanMatrix.allows(ref.read(subscriptionProvider).tier, feature);
  }

  Future<void> _tap(NextStep step) async {
    ref
        .read(productEventsProvider)
        .log(ProductEvent.assistantNextStepTapped, _props(step));
    final feature = step.requires;
    if (_locked(step)) {
      await SubscriptionPaywallSheet.show(
        context,
        ref,
        reason: PaywallReason.plans,
        source: PaywallSource.chatNextStep,
        lockedFeature: feature,
      );
      return;
    }
    switch (step) {
      case NextStepAsk():
        if (!widget.askEnabled) return;
        widget.onAsk(step.questionKey.tr(namedArgs: step.args));
      case NextStepOpen():
        _open(step);
      case NextStepSheet():
        await _sheet(step);
    }
  }

  /// Las rutas son simbólicas ([NextStepRoute]): acá se vuelven rutas reales.
  void _open(NextStepOpen step) {
    switch (step.routeName) {
      case NextStepRoute.portfolio:
        widget.beforeNavigate?.call();
        context.goNamed(HomeRouter.homeRouteName);
      case NextStepRoute.allocation:
        context.pushNamed(AllocationRouter.routeName);
      case NextStepRoute.alerts:
        context.pushNamed(NotificationsRouter.alertsRouteName);
      case NextStepRoute.goalDetail:
        final id = step.args['goal_id'];
        if (id != null && id.isNotEmpty) GoalsRouter.openDetail(context, id);
      case NextStepRoute.performance:
        PerformanceRouter.open(context, undated: step.args['undated'] == '1');
    }
  }

  Future<void> _sheet(NextStepSheet step) async {
    switch (step.sheet) {
      case NextStepSheetKind.priceAlert:
        final ticker = step.prefill['ticker'] as String?;
        if (ticker == null || ticker.isEmpty) return;
        await CreatePriceAlertSheet.show(context, ref, symbol: ticker);
      case NextStepSheetKind.watchAdd:
        // Sin hoja nativa todavía: lleva a la lista de seguimiento.
        context.pushNamed(WatchlistRouter.routeName);
      case NextStepSheetKind.goalContribution:
        final id = step.prefill['goal_id'] as String?;
        if (id == null || id.isEmpty) return;
        // Con el flag de aportes prendido abre la hoja ("Registrar un
        // aporte"): sin guardar hasta que el usuario toque Guardar. Apagado
        // (o sin poder leerlo), el detalle de la meta, como antes.
        var sheet = false;
        try {
          sheet = await ref.read(portyGoalContributionsEnabledProvider.future);
        } catch (_) {}
        if (!mounted) return;
        if (sheet) {
          final amount = step.prefill['amount'];
          await goalContributionSheetShow(
            context,
            ref,
            id,
            prefill:
                amount is num
                    ? GoalContributionPrefill(amount: amount.toDouble())
                    : null,
          );
        } else {
          GoalsRouter.openDetail(context, id);
        }
      case NextStepSheetKind.simulate:
        // El ticker ya pasó la regla del chip (nombrado por el usuario).
        await SimulateHoldingSheet.show(
          context,
          ticker: step.prefill['ticker'] as String?,
        );
    }
  }

  String _label(NextStep s) {
    if (_locked(s)) {
      final tier = PlanMatrix.minimumTier(s.requires!);
      return 'next_step_locked'.tr(
        namedArgs: {'plan': 'paywall_${tier.name}_title'.tr()},
      );
    }
    return s.labelKey.tr(namedArgs: s.labelArgs);
  }

  IconData _icon(NextStep s) {
    if (_locked(s)) return Icons.lock_outline_rounded;
    return switch (s) {
      NextStepAsk() => Icons.chat_bubble_outline_rounded,
      NextStepOpen() => Icons.arrow_forward_rounded,
      NextStepSheet() => Icons.add_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final steps = NextStepChips.visible(widget.steps, _policy());
    if (steps.isEmpty) return const SizedBox.shrink();
    if (!_shownLogged) {
      _shownLogged = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final s in steps) {
          ref
              .read(productEventsProvider)
              .log(ProductEvent.assistantNextStepShown, _props(s));
        }
      });
    }
    return Wrap(
      spacing: AppDimens.sp8,
      runSpacing: AppDimens.sp8,
      children: [
        for (final s in steps)
          PortyChoiceChip(
            key: ValueKey('next_step_chip_${s.labelKey}'),
            label: _label(s),
            icon: _icon(s),
            enabled: s is! NextStepAsk || widget.askEnabled,
            onTap: () => _tap(s),
          ),
      ],
    );
  }
}

/// El chip de la app (también lo usa la pregunta de aporte de la apertura:
/// dos opciones del mismo peso).
class PortyChoiceChip extends StatelessWidget {
  const PortyChoiceChip({
    super.key,
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: colors.chip,
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppDimens.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.sp12,
                vertical: AppDimens.sp8,
              ),
              child: Opacity(
                opacity: enabled ? 1 : 0.5,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: AppDimens.iconSm, color: colors.onChip),
                    const SizedBox(width: AppDimens.sp8),
                    Flexible(
                      child: Text(
                        label,
                        // Texto en tinta (AA en claro); el acento va en el ícono.
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
