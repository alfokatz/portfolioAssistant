import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/performance/providers/price_performance_provider.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/assistant/view/porty_chat_sheet.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_summary.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/nav/position_router.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_status_message.dart';

/// "Tu rendimiento (por precio)": el total, la tasa anual (si el plan y los
/// cortes la permiten), todas las posiciones con su resultado acumulado y las
/// que no tienen fecha de compra. Nunca hay tasa anual por posición.
class PricePerformanceScreen extends ConsumerWidget {
  const PricePerformanceScreen({super.key, this.focusUndated = false});

  /// Llegó desde "ver posiciones sin fecha": solo esa lista.
  final bool focusUndated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(pricePerformanceProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text('rr_title'.tr()),
        actions: const [
          PortyAskButton(
            screen: PortyScreenContext(PortyScreen.pricePerformance),
          ),
        ],
      ),
      body: LoadingSwitcher(
        loading: async.isLoading && !async.hasValue,
        placeholder:
            (_) => Center(
              child: PortyLoader(messages: LoaderPhrases.performance.lines()),
            ),
        child: (_) {
          final data = async.value;
          if (data == null || data.status == PerfStatus.failed) {
            return PortyStatusMessage(
              title: 'rr_title'.tr(),
              body: 'rr_load_failed'.tr(),
              actionLabel: 'retry'.tr(),
              onAction: () => ref.invalidate(pricePerformanceProvider),
            );
          }
          if (data.status == PerfStatus.empty) {
            return PortyStatusMessage(
              title: 'rr_title'.tr(),
              body: 'rr_empty'.tr(),
            );
          }
          return RefreshIndicator(
            color: context.customColors.accentBlue,
            backgroundColor: context.customColors.surfaceCard,
            onRefresh: () => ref.refresh(pricePerformanceProvider.future),
            child: _Body(data: data, focusUndated: focusUndated),
          );
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.data, required this.focusUndated});

  final PricePerformance data;
  final bool focusUndated;

  @override
  Widget build(BuildContext context) {
    final undated = data.undated;
    final rest = [
      for (final p in data.positions)
        if (p.dated || p.closedOnly) p,
    ];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        AppDimens.sp8,
        AppDimens.pageHorizontal,
        AppDimens.sp32,
      ),
      children: [
        if (!focusUndated) PricePerformanceSummary(data: data),
        if (undated.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sectionGap),
          _Section(
            title: 'rr_undated_title'.tr(),
            hint: 'rr_undated_hint'.tr(),
            rows: undated,
          ),
        ],
        if (rest.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sectionGap),
          _Section(title: 'rr_positions_title'.tr(), rows: rest),
        ],
        // La letra chica al pie, donde no interrumpe la lectura.
        const SizedBox(height: AppDimens.sectionGap),
        PricePerformanceFooter(asOf: data.asOf),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows, this.hint});

  final String title;
  final String? hint;
  final List<PerfPosition> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: tt.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: AppDimens.sp4),
          Text(
            hint!,
            style: tt.bodySmall?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: AppDimens.sp8),
        for (var i = 0; i < rows.length; i++) ...[
          _Row(position: rows[i]),
          if (i < rows.length - 1)
            Divider(height: 1, thickness: 1, color: colors.border),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.position});

  final PerfPosition position;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final p = position;
    const numbers = [FontFeature.tabularFigures()];
    return InkWell(
      onTap:
          p.closedOnly
              ? null
              : () => context.pushNamed(
                PositionRouter.detailRouteName,
                extra: {'ticker': p.ticker},
              ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppDimens.touchTarget + 8),
        child: Row(
          children: [
            ExcludeSemantics(child: QaTickerAvatar(ticker: p.ticker, size: 32)),
            const SizedBox(width: AppDimens.sp12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    p.ticker,
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (p.closedOnly)
                    Text(
                      'rr_closed_only_tag'.tr(),
                      style: tt.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppNumberFormat.signedMoney(p.resultUsd),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.pnlColor(p.resultUsd),
                    fontWeight: FontWeight.w600,
                    fontFeatures: numbers,
                  ),
                ),
                Text(
                  AppNumberFormat.percent(p.resultPct),
                  style: tt.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    fontFeatures: numbers,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
