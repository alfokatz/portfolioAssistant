import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/benchmark_point.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/performance/nav/performance_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/nav/portfolio_diagnosis_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/providers/portfolio_diagnosis_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_inbox_section.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/weekly_report/nav/weekly_report_router.dart';
import 'package:portfolio_assistant/features/weekly_report/providers/weekly_report_controller.dart';
import 'package:portfolio_assistant/features/weekly_report/view/weekly_report_card.dart';
import 'package:portfolio_assistant/features/weekly_report/view/weekly_report_format.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/models/chart_time_range.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/benchmark_comparison_card.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/benchmark_locked_card.dart';
import 'package:portfolio_assistant/presentation/flows/home/ui/widgets/pnl_distribution_card.dart';
import 'package:portfolio_assistant/presentation/flows/home/utils/home_chart_utils.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';

/// La pestaña Insights de la Home en mosaicos de dos columnas: cada uno
/// muestra el dato principal en una línea y abre su detalle (una hoja con
/// la tarjeta de siempre, o su pantalla). Antes eran cinco tarjetas
/// desplegadas una debajo de la otra y la Home se sentía sobrecargada.
///
/// Un mosaico sin datos no aparece; la grilla se reacomoda sola.
class InsightsOverview extends ConsumerWidget {
  const InsightsOverview({
    super.key,
    required this.valuations,
    required this.benchmarkAllowed,
    required this.portfolioPercent,
    required this.benchmarkPoints,
    required this.range,
    required this.closedCount,
    required this.onOpenClosed,
  });

  final List<PositionValuation> valuations;
  final bool benchmarkAllowed;

  /// La variación de la cartera en el período del gráfico.
  final double portfolioPercent;
  final List<BenchmarkPoint> benchmarkPoints;
  final ChartTimeRange range;
  final int? closedCount;
  final VoidCallback onOpenClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final weekly = ref.watch(weeklyReportControllerProvider);
    final report =
        weekly.status == WeeklyReportStatus.ready && weekly.seen
            ? weekly.report?.forLanguage(
              Localizations.localeOf(context).languageCode,
            )
            : null;
    final marks = ref.watch(portyStandingInsightsProvider);
    final diagnosisSeen = ref.watch(diagnosisSeenProvider);
    final performance =
        ref.watch(portyPricePerformanceEnabledProvider).value ?? false;
    final returns =
        benchmarkAllowed
            ? HomeChartUtils.benchmarkComparisonReturns(
              portfolioPercent: portfolioPercent,
              benchmarkPoints: benchmarkPoints,
            )
            : null;
    final best =
        valuations.isEmpty
            ? null
            : valuations.reduce(
              (a, b) => a.pnlAbsolute >= b.pnlAbsolute ? a : b,
            );

    final tiles = <Widget>[
      // "Tu semana" ya leída (sin leer va en la Home).
      if (report != null)
        InsightTile(
          key: const ValueKey('tile-week'),
          leading: PortyAvatar(
            size: 22,
            state: WeeklyReportCard.moodFor(report.changePct),
          ),
          label: 'weekly_report_title'.tr(),
          value: WeeklyReportFormat.pct(report.changePct),
          valueColor: colors.pnlColor(report.changePct),
          caption: WeeklyReportFormat.range(context, report),
          onTap: () => context.pushNamed(WeeklyReportRouter.routeName),
        ),
      // Lo que Porty marca que sigue igual día tras día.
      if (marks.isNotEmpty)
        InsightTile(
          key: const ValueKey('tile-marks'),
          leading: Icon(
            Icons.flag_outlined,
            size: AppDimens.iconSm,
            color: colors.accentWarm,
          ),
          label: 'insights_tile_marks'.tr(),
          value: (marks.length == 1
                  ? 'insights_tile_marks_one'
                  : 'insights_tile_marks_many')
              .tr(namedArgs: {'count': '${marks.length}'}),
          caption: PortyInsightCopy.title(marks.first),
          onTap:
              () => showInsightSheet(
                context,
                const PortyInboxSection(
                  scope: PortyInboxScope.standing,
                  bottomSpacing: AppDimens.sp16,
                ),
              ),
        ),
      if (diagnosisSeen && valuations.isNotEmpty)
        InsightTile(
          key: const ValueKey('tile-diagnosis'),
          leading: const PortyAvatar(size: 22),
          label: 'insights_tile_diagnosis'.tr(),
          value: 'insights_tile_diagnosis_value'.tr(),
          textValue: true,
          caption: 'insights_tile_diagnosis_caption'.tr(),
          onTap: () => context.pushNamed(PortfolioDiagnosisRouter.routeName),
        ),
      if (!benchmarkAllowed)
        InsightTile(
          key: const ValueKey('tile-benchmark'),
          leading: Icon(
            Icons.lock_outline,
            size: AppDimens.iconSm,
            color: colors.textSecondary,
          ),
          label: 'home_benchmark_title'.tr(),
          value: 'S&P 500',
          caption: 'insights_tile_benchmark_locked'.tr(),
          onTap: () => showInsightSheet(context, const BenchmarkLockedCard()),
        )
      else if (returns != null)
        InsightTile(
          key: const ValueKey('tile-benchmark'),
          leading: Icon(
            Icons.compare_arrows_rounded,
            size: AppDimens.iconSm,
            color: colors.textSecondary,
          ),
          label: 'home_benchmark_title'.tr(),
          value: 'insights_tile_points'.tr(
            namedArgs: {
              'points': AppNumberFormat.percent(
                returns.differencePercent,
              ).replaceAll('%', ''),
            },
          ),
          valueColor: colors.pnlColor(returns.differencePercent),
          caption: 'insights_tile_benchmark_caption'.tr(
            namedArgs: {'range': range.periodLabel},
          ),
          onTap:
              () => showInsightSheet(
                context,
                BenchmarkComparisonCard(
                  portfolioPercent: portfolioPercent,
                  benchmarkPoints: benchmarkPoints,
                  range: range,
                ),
              ),
        ),
      if (best != null)
        InsightTile(
          key: const ValueKey('tile-pnl'),
          leading: Icon(
            Icons.bar_chart_rounded,
            size: AppDimens.iconSm,
            color: colors.textSecondary,
          ),
          label: 'chart_pnl_by_asset'.tr(),
          value:
              '${best.pnlAbsolute >= 0 ? '+' : '-'}'
              '${AppNumberFormat.money(best.pnlAbsolute.abs())}',
          valueColor: colors.pnlColor(best.pnlAbsolute),
          caption: 'insights_tile_pnl_caption'.tr(
            namedArgs: {'ticker': best.position.ticker},
          ),
          onTap:
              () => showInsightSheet(
                context,
                PnlDistributionCard(valuations: valuations),
              ),
        ),
      if (performance)
        InsightTile(
          key: const ValueKey('tile-performance'),
          leading: Icon(
            Icons.show_chart_rounded,
            size: AppDimens.iconSm,
            color: colors.textSecondary,
          ),
          label: 'insights_tile_performance'.tr(),
          value: 'insights_tile_performance_value'.tr(),
          textValue: true,
          caption: 'insights_tile_performance_caption'.tr(),
          onTap: () => PerformanceRouter.open(context),
        ),
      // Al final: es historial, no el estado actual de la cartera.
      InsightTile(
        key: const ValueKey('tile-closed'),
        leading: Icon(
          Icons.history_rounded,
          size: AppDimens.iconSm,
          color: colors.textSecondary,
        ),
        label: 'closed_positions_entry_title'.tr(),
        value: '${closedCount ?? 0}',
        caption: 'insights_tile_closed_caption'.tr(),
        onTap: onOpenClosed,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        AppDimens.sp16,
      ),
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i += 2) ...[
            if (i > 0) const SizedBox(height: AppDimens.sp12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child:
                        i + 1 < tiles.length
                            ? tiles[i + 1]
                            : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un mosaico de Insights: qué es, el dato principal y una línea de
/// contexto. Tocarlo abre el detalle.
class InsightTile extends StatelessWidget {
  const InsightTile({
    super.key,
    required this.leading,
    required this.label,
    required this.value,
    required this.caption,
    required this.onTap,
    this.valueColor,
    this.textValue = false,
  });

  final Widget leading;
  final String label;

  /// El dato principal: un número (grande) o, con [textValue], una frase
  /// corta.
  final String value;
  final Color? valueColor;
  final bool textValue;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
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
            PortyHapticsService.maybeOf(context)?.selectionTap();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.all(AppDimens.sp16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ExcludeSemantics(child: leading),
                    const SizedBox(width: AppDimens.sp8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelMedium?.copyWith(
                          color: colors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimens.sp12),
                if (textValue)
                  Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  )
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: tt.titleLarge?.copyWith(
                        fontSize: 22,
                        color: valueColor ?? colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                const Spacer(),
                const SizedBox(height: AppDimens.sp4),
                Text(
                  caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El detalle de un mosaico: la tarjeta de siempre en una hoja desde abajo.
Future<void> showInsightSheet(BuildContext context, Widget card) =>
    showModalBottomSheet<void>(
      context: context,
      // Por encima de la barra de pestañas y del botón +, que viven en el
      // shell: con el navegador de la pestaña, la hoja queda debajo de ellos.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder:
          (_) => SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: AppDimens.sp24),
            child: card,
          ),
    );
