import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_view.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// La parte de arriba de la pantalla "Tu rendimiento (por precio)", pensada
/// para leerse de un vistazo: el resultado grande, de dónde sale (lo que
/// tenés y lo que vendiste) en dos datos, la tasa anual contra el S&P 500
/// en dos barras y, al final de la pantalla, la letra chica
/// ([PricePerformanceFooter]).
///
/// Los rótulos de la revisión legal siguen todos (O1, O10, R14): "por
/// precio" en el título, la base del S&P 500 en su barra, la aclaración de
/// la comparación debajo de las barras, la cobertura a la vista y el aviso
/// de pie. La comparación no usa verde ni rojo: no es ganar o perder.
///
/// La tarjeta del chat sigue usando [PricePerformanceView].
class PricePerformanceSummary extends ConsumerStatefulWidget {
  const PricePerformanceSummary({super.key, required this.data});

  final PricePerformance data;

  @override
  ConsumerState<PricePerformanceSummary> createState() =>
      _PricePerformanceSummaryState();
}

/// Lo que dice Porty arriba de todo: qué posición sumó más y cuál restó
/// más, armado con los números de la pantalla (no lo escribe el modelo). No
/// juzga el resultado ni lo compara con nada; null si no hay posiciones.
@visibleForTesting
String? portyLine(PricePerformance d) {
  PerfPosition? best;
  PerfPosition? worst;
  for (final p in d.positions) {
    if (p.resultUsd > 0 && (best == null || p.resultUsd > best.resultUsd)) {
      best = p;
    }
    if (p.resultUsd < 0 && (worst == null || p.resultUsd < worst.resultUsd)) {
      worst = p;
    }
  }
  return switch ((best, worst)) {
    (final b?, final w?) => 'rr_porty_best_worst'.tr(
      namedArgs: {'best': b.ticker, 'worst': w.ticker},
    ),
    (final b?, null) => 'rr_porty_best'.tr(namedArgs: {'best': b.ticker}),
    (null, final w?) => 'rr_porty_worst'.tr(namedArgs: {'worst': w.ticker}),
    _ => null,
  };
}

class _PricePerformanceSummaryState
    extends ConsumerState<PricePerformanceSummary> {
  @override
  void initState() {
    super.initState();
    final annual = switch (widget.data.annual.status) {
      PerfAnnualStatus.ok => 'ok',
      PerfAnnualStatus.locked => 'locked',
      _ => 'not_shown',
    };
    ref.read(productEventsProvider).log(ProductEvent.pricePerformanceViewed, {
      'surface': PricePerformanceSurface.screen,
      'annual': annual,
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final total = d.total;
    final cov = d.coverage;
    final muted = tt.bodySmall?.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );
    const numbers = [FontFeature.tabularFigures()];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (portyLine(d) case final line?) ...[
          PortySays(messageKey: line, opensChat: false, message: Text(line)),
          const SizedBox(height: AppDimens.sp24),
        ],
        Text(
          'rr_result'.tr(),
          style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppDimens.sp4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                AppNumberFormat.signedMoney(total.resultUsd),
                style: tt.displayMedium?.copyWith(
                  color: colors.textPrimary,
                  fontFeatures: numbers,
                ),
              ),
              const SizedBox(width: AppDimens.sp8),
              Text(
                AppNumberFormat.percent(total.resultPct),
                style: tt.titleMedium?.copyWith(
                  color: colors.pnlColor(total.resultPct),
                  fontWeight: FontWeight.w700,
                  fontFeatures: numbers,
                ),
              ),
            ],
          ),
        ),
        if (!cov.isFull) ...[
          const SizedBox(height: AppDimens.sp8),
          Text(
            'rr_coverage'.tr(
              namedArgs: {
                'pct': _num(cov.pct, 0),
                'n': '${cov.undatedPositions}',
              },
            ),
            style: muted,
          ),
        ],
        if (cov.otherCurrencyTickers.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp4),
          Text(
            'rr_other_currency'.tr(
              namedArgs: {'tickers': cov.otherCurrencyTickers.join(', ')},
            ),
            style: muted,
          ),
        ],
        const SizedBox(height: AppDimens.sp16),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Stat(
                  label: 'rr_on_holdings'.tr(),
                  usd: total.unrealizedUsd,
                ),
              ),
              const SizedBox(width: AppDimens.sp12),
              Expanded(
                child: _Stat(label: 'rr_on_sold'.tr(), usd: total.realizedUsd),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppDimens.sp12),
        _AnnualCard(annual: d.annual),
      ],
    );
  }
}

/// Un dato chico en su tarjeta: "De lo que tenés hoy +$1,867.79".
class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.usd});

  final String label;
  final double usd;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: tt.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppDimens.sp4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppNumberFormat.signedMoney(usd),
              style: tt.titleMedium?.copyWith(
                color: colors.pnlColor(usd),
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// La tasa anual: con comparación, dos barras (tu cartera y el S&P 500 en
/// la misma base), la diferencia en puntos y la aclaración; sin ella, el
/// motivo o el candado del plan.
class _AnnualCard extends ConsumerWidget {
  const _AnnualCard({required this.annual});

  final PerfAnnual annual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final a = annual;
    final muted = tt.bodySmall?.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );
    final title = Text(
      'rr_annual_title'.tr(),
      style: tt.labelLarge?.copyWith(
        color: colors.textSecondary,
        fontWeight: FontWeight.w600,
      ),
    );

    switch (a.status) {
      case PerfAnnualStatus.locked:
        return Semantics(
          button: true,
          child: Material(
            color: colors.surfaceCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppDimens.radiusLg),
              side: BorderSide(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                PortyHapticsService.maybeOf(context)?.lockedTap();
                SubscriptionPaywallSheet.show(
                  context,
                  ref,
                  reason: PaywallReason.benchmark,
                  source: PaywallSource.pricePerformance,
                  lockedFeature: PlanFeature.benchmark,
                );
              },
              child: Padding(
                padding: const EdgeInsets.all(AppDimens.sp16),
                child: Row(
                  children: [
                    Icon(
                      Icons.lock_outline,
                      color: colors.textSecondary,
                      size: AppDimens.iconSm + 2,
                    ),
                    const SizedBox(width: AppDimens.sp12),
                    Expanded(
                      child: Text(
                        'rr_paywall'.tr(),
                        style: tt.bodyMedium?.copyWith(
                          color: colors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: AppDimens.iconMd,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      case PerfAnnualStatus.notShown:
      case PerfAnnualStatus.failed:
        final key = switch (a.reason) {
          PerfReason.underOneYear => 'rr_no_annual',
          PerfReason.lowCoverage => 'rr_low_coverage',
          PerfReason.noSolution => 'rr_no_solution',
          PerfReason.noDatedLots => 'rr_undated_hint',
          _ => 'rr_no_solution',
        };
        return _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 6),
              Text(key.tr(), style: muted),
            ],
          ),
        );
      case PerfAnnualStatus.ok:
        final mine = a.portfolioPct!;
        final sp = a.sp500Pct;
        final maxAbs = math.max(mine.abs(), (sp ?? 0).abs());
        return _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              if (a.since != null)
                Text(
                  'rr_since'.tr(namedArgs: {'fecha': _day(context, a.since!)}),
                  style: muted,
                ),
              const SizedBox(height: AppDimens.sp16),
              _Bar(
                label: 'rr_portfolio_label'.tr(),
                pct: mine,
                maxAbs: maxAbs,
                strong: true,
              ),
              if (a.hasComparison) ...[
                const SizedBox(height: AppDimens.sp12),
                _Bar(
                  label: 'rr_sp500_basis'.tr(),
                  pct: sp!,
                  maxAbs: maxAbs,
                  strong: false,
                  caption: 'rr_sp500_same_money'.tr(),
                ),
                const SizedBox(height: AppDimens.sp16),
                Text(
                  'rr_diff'.tr(namedArgs: {'d': _diff(a.diffPts!)}),
                  style: tt.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: AppDimens.sp8),
                Text('rr_compare_note'.tr(), style: muted),
              ] else if (a.reason == PerfReason.seriesShort) ...[
                const SizedBox(height: AppDimens.sp12),
                Text('rr_series_short'.tr(), style: muted),
              ] else if (a.reason == PerfReason.sp500Unavailable) ...[
                const SizedBox(height: AppDimens.sp12),
                Text('rr_sp500_unavailable'.tr(), style: muted),
              ],
            ],
          ),
        );
    }
  }
}

/// Una barra de la tasa anual: el rótulo, el % y una barra proporcional.
/// Tinta y gris, nunca verde o rojo (la comparación no es ganar o perder).
class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.pct,
    required this.maxAbs,
    required this.strong,
    this.caption,
  });

  final String label;

  /// Una línea debajo del rótulo (cómo se armó la serie del S&P 500).
  final String? caption;
  final double pct;
  final double maxAbs;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final fraction = maxAbs <= 0 ? 0.0 : (pct.abs() / maxAbs).clamp(0.0, 1.0);
    final ink = strong ? colors.textPrimary : colors.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: tt.bodyMedium?.copyWith(
                  color: strong ? colors.textPrimary : colors.textSecondary,
                  fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              'rr_annual_value'.tr(namedArgs: {'x': _num(pct)}),
              style: tt.titleSmall?.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (caption != null)
          Text(
            caption!,
            style: tt.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Stack(
            children: [
              Container(height: 6, color: colors.inset),
              FractionallySizedBox(
                widthFactor: fraction,
                child: Container(
                  height: 6,
                  color: strong ? ink : ink.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// La letra chica, al pie de la pantalla: el aviso, la fecha y la fuente de
/// los precios, y "Cómo lo calculamos" desplegable.
class PricePerformanceFooter extends StatefulWidget {
  const PricePerformanceFooter({super.key, required this.asOf});

  final DateTime asOf;

  @override
  State<PricePerformanceFooter> createState() => _PricePerformanceFooterState();
}

class _PricePerformanceFooterState extends State<PricePerformanceFooter> {
  bool _methodOpen = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final muted = tt.bodySmall?.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(height: 1, thickness: 1, color: colors.border),
        const SizedBox(height: AppDimens.sp16),
        Text('rr_disclaimer'.tr(), style: muted),
        const SizedBox(height: AppDimens.sp4),
        Text(
          'rr_as_of'.tr(namedArgs: {'fecha': _day(context, widget.asOf)}),
          style: muted,
        ),
        InkWell(
          onTap: () {
            PortyHapticsService.maybeOf(context)?.selectionTap();
            setState(() => _methodOpen = !_methodOpen);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppDimens.touchTarget),
            child: Row(
              children: [
                Text(
                  'rr_method_link'.tr(),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.accentBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Icon(
                  _methodOpen
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: colors.accentBlue,
                  size: AppDimens.iconMd,
                ),
              ],
            ),
          ),
        ),
        if (_methodOpen) Text('rr_method'.tr(), style: muted),
      ],
    );
  }
}

/// Superficie de las tarjetas de la pantalla.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Container(
      padding: const EdgeInsets.all(AppDimens.sp16),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      child: child,
    );
  }
}

String _num(double v, [int decimals = 1]) =>
    NumberFormat.decimalPatternDigits(decimalDigits: decimals).format(v);

String _diff(double v) => '${v > 0 ? '+' : ''}${_num(v)}';

String _day(BuildContext context, DateTime d) =>
    DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag()).format(d);
