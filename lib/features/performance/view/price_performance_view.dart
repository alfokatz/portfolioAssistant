import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';

/// De dónde se ve (prop `surface` de `price_performance_viewed`).
abstract final class PricePerformanceSurface {
  static const chat = 'chat';
  static const screen = 'screen';
  static const home = 'home';
}

/// El cuerpo de "Tu rendimiento (por precio)": lo usan la pantalla y la
/// tarjeta del chat. Sin card propia (el que lo envuelve decide). Lleva
/// siempre el título y el aviso de pie; con comparación, la aclaración y la
/// base del S&P 500 (O1, O10, R14).
class PricePerformanceView extends ConsumerStatefulWidget {
  const PricePerformanceView({
    super.key,
    required this.data,
    this.surface = PricePerformanceSurface.screen,
    this.showTitle = true,
  });

  final PricePerformance data;
  final String surface;

  /// La pantalla ya lo pone en la barra: ahí se oculta el título repetido.
  final bool showTitle;

  @override
  ConsumerState<PricePerformanceView> createState() =>
      _PricePerformanceViewState();
}

class _PricePerformanceViewState extends ConsumerState<PricePerformanceView> {
  bool _methodOpen = false;

  @override
  void initState() {
    super.initState();
    final annual = switch (widget.data.annual.status) {
      PerfAnnualStatus.ok => 'ok',
      PerfAnnualStatus.locked => 'locked',
      _ => 'not_shown',
    };
    ref.read(productEventsProvider).log(ProductEvent.pricePerformanceViewed, {
      'surface': widget.surface,
      'annual': annual,
    });
  }

  static String _num(double v, [int decimals = 1]) =>
      NumberFormat.decimalPatternDigits(decimalDigits: decimals).format(v);

  static String _diff(double v) => '${v > 0 ? '+' : ''}${_num(v)}';

  String _day(DateTime d) => DateFormat.yMMMd(
    Localizations.localeOf(context).toLanguageTag(),
  ).format(d);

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
    final numbers = const [FontFeature.tabularFigures()];

    Widget gap([double h = AppDimens.sp12]) => SizedBox(height: h);

    Widget resultRow(String label, double usd) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ),
          Text(
            AppNumberFormat.signedMoney(usd),
            style: tt.bodyMedium?.copyWith(
              color: colors.pnlColor(usd),
              fontFeatures: numbers,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showTitle) ...[
          Semantics(
            header: true,
            child: Text(
              'rr_title'.tr(),
              style: tt.titleMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          gap(),
        ],
        Text(
          'rr_result'.tr(),
          style: tt.bodySmall?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppDimens.sp4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                AppNumberFormat.signedMoney(total.resultUsd),
                style: tt.headlineSmall?.copyWith(
                  color: colors.pnlColor(total.resultUsd),
                  fontWeight: FontWeight.w700,
                  fontFeatures: numbers,
                ),
              ),
            ),
            const SizedBox(width: AppDimens.sp8),
            Text(
              AppNumberFormat.percent(total.resultPct),
              style: tt.titleSmall?.copyWith(
                color: colors.pnlColor(total.resultPct),
                fontFeatures: numbers,
              ),
            ),
          ],
        ),
        gap(AppDimens.sp8),
        resultRow('rr_on_holdings'.tr(), total.unrealizedUsd),
        resultRow('rr_on_sold'.tr(), total.realizedUsd),
        if (!cov.isFull) ...[
          gap(),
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
          gap(AppDimens.sp4),
          Text(
            'rr_other_currency'.tr(
              namedArgs: {'tickers': cov.otherCurrencyTickers.join(', ')},
            ),
            style: muted,
          ),
        ],
        gap(AppDimens.sp20),
        _annual(context, d.annual, muted),
        gap(AppDimens.sp20),
        Text('rr_disclaimer'.tr(), style: muted),
        gap(AppDimens.sp4),
        Text(
          'rr_as_of'.tr(
            namedArgs: {'fecha': _day(d.asOf), 'source': 'Yahoo Finance'},
          ),
          style: muted,
        ),
        gap(AppDimens.sp4),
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

  Widget _annual(BuildContext context, PerfAnnual a, TextStyle? muted) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    switch (a.status) {
      case PerfAnnualStatus.locked:
        return Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppDimens.radiusMd),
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimens.touchTarget,
              ),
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
                        color: colors.textSecondary,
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
        return Text(key.tr(), style: muted);
      case PerfAnnualStatus.ok:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'rr_annual_title'.tr(),
              style: tt.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppDimens.sp4),
            if (a.hasComparison) ...[
              Text(
                'rr_compare'.tr(
                  namedArgs: {
                    'x': _num(a.portfolioPct!),
                    'y': _num(a.sp500Pct!),
                    'd': _diff(a.diffPts!),
                  },
                ),
                style: tt.bodyMedium?.copyWith(
                  color: colors.textPrimary,
                  height: 1.4,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: AppDimens.sp8),
              Text('rr_sp500_basis'.tr(), style: muted),
              const SizedBox(height: AppDimens.sp4),
              Text('rr_compare_note'.tr(), style: muted),
            ] else ...[
              Text(
                AppNumberFormat.percent(a.portfolioPct!, signed: false),
                style: tt.titleMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (a.reason == PerfReason.seriesShort) ...[
                const SizedBox(height: AppDimens.sp4),
                Text('rr_series_short'.tr(), style: muted),
              ] else if (a.reason == PerfReason.sp500Unavailable) ...[
                const SizedBox(height: AppDimens.sp4),
                Text('rr_sp500_unavailable'.tr(), style: muted),
              ],
            ],
            if (a.since != null) ...[
              const SizedBox(height: AppDimens.sp4),
              Text(
                'rr_since'.tr(namedArgs: {'fecha': _day(a.since!)}),
                style: muted,
              ),
            ],
          ],
        );
    }
  }
}
