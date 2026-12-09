import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

/// Cuerpo de la tarjeta de dividendos estimados (B5): total a 12 meses y su
/// equivalencia sobre el valor, una fila por activo (las que no pagan
/// quedan, con su texto), las de otra moneda aparte y fuera del total, las
/// próximas fechas ex-dividendo y el pie `div_note` con fecha y fuente.
/// Nunca "ingreso pasivo" ni "vas a cobrar". Los chips vienen armados.
class DividendEstimateView extends StatelessWidget {
  const DividendEstimateView({super.key, required this.estimate, this.chips});

  final DividendEstimate estimate;
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    if (estimate.isEmpty) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final date = DateFormat.yMMMd();

    String rowCaption(DividendRow r) {
      final shares = 'position_shares'.tr(
        namedArgs: {
          'count': AppNumberFormat.shares(r.quantity, maxDecimals: 2),
        },
      );
      if (r.unavailable) return '$shares · ${'div_row_unavailable'.tr()}';
      if (r.perShare12m == null) return '$shares · ${'div_row_none'.tr()}';
      return '$shares · ${'div_row_per_share'.tr(namedArgs: {'amount': _amount(r.perShare12m!, r.currency)})}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'div_title'.tr(),
            style: tt.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (estimate.totalUsd12m != null) ...[
          const SizedBox(height: AppDimens.sp8),
          Text(
            'div_total'.tr(
              namedArgs: {
                'amount': AppNumberFormat.money(estimate.totalUsd12m!),
              },
            ),
            style: tt.headlineSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (estimate.portfolioYieldPct != null)
            Padding(
              padding: const EdgeInsets.only(top: AppDimens.sp4),
              child: FactNote(
                'div_yield'.tr(
                  namedArgs: {
                    'pct': AppNumberFormat.percent(
                      estimate.portfolioYieldPct!,
                      signed: false,
                    ),
                  },
                ),
              ),
            ),
        ],
        if (estimate.rows.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp16),
          FactSection(
            children: [
              for (final r in estimate.rows)
                FactRow(
                  label: r.ticker,
                  caption: rowCaption(r),
                  value:
                      r.estimate12m == null
                          ? null
                          : AppNumberFormat.money(r.estimate12m!),
                ),
            ],
          ),
        ],
        if (estimate.otherCurrency.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp24),
          FactSection(
            title: 'div_other_currency_title'.tr(),
            children: [
              for (final r in estimate.otherCurrency)
                FactRow(
                  label: r.ticker,
                  caption:
                      '${rowCaption(r)} · ${'div_other_currency_row'.tr(namedArgs: {'currency': r.currency})}',
                  value: '${_plain(r.estimate12m!)} ${r.currency}',
                ),
            ],
          ),
        ],
        if (estimate.upcoming.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp24),
          FactSection(
            title: 'div_upcoming_title'.tr(),
            children: [
              for (final e in estimate.upcoming)
                FactRow(label: e.ticker, value: date.format(e.date)),
            ],
          ),
          const SizedBox(height: AppDimens.sp8),
          FactNote('div_exdate_explain'.tr()),
        ],
        const SizedBox(height: AppDimens.sp16),
        FactNote(
          'div_note'.tr(namedArgs: {'date': date.format(estimate.asOf)}),
        ),
        const SizedBox(height: AppDimens.sp4),
        FactNote('div_source'.tr()),
        if (chips != null) ...[const SizedBox(height: AppDimens.sp16), chips!],
      ],
    );
  }

  static String _plain(double v) => NumberFormat('#,##0.00').format(v);

  /// Dólares con símbolo; otra moneda con su código (sin convertir).
  static String _amount(double v, String currency) =>
      currency == 'USD' ? AppNumberFormat.money(v) : '${_plain(v)} $currency';
}
