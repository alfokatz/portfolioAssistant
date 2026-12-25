import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

/// Cuerpo de la tarjeta de dividendos estimados (B5). Arriba, Porty dice el
/// total y de dónde sale la mayor parte; después el total grande con su
/// equivalencia sobre el valor, una barra por activo que paga (cuánto
/// aporta al total), los que no pagaron juntos en un grupo que se despliega,
/// los de otra moneda aparte y fuera del total, las próximas fechas
/// ex-dividendo como fechas de calendario y el pie `div_note` con fecha y
/// fuente. Nunca "ingreso pasivo" ni "vas a cobrar". Los chips vienen
/// armados.
class DividendEstimateView extends StatelessWidget {
  const DividendEstimateView({super.key, required this.estimate, this.chips});

  final DividendEstimate estimate;
  final Widget? chips;

  String _shares(DividendRow r) => 'position_shares'.tr(
    namedArgs: {'count': AppNumberFormat.shares(r.quantity, maxDecimals: 2)},
  );

  String _rowCaption(DividendRow r) {
    final shares = _shares(r);
    if (r.unavailable) return '$shares · ${'div_row_unavailable'.tr()}';
    if (r.perShare12m == null) return '$shares · ${'div_row_none'.tr()}';
    return '$shares · ${'div_row_per_share'.tr(namedArgs: {'amount': _amount(r.perShare12m!, r.currency)})}';
  }

  String _portyLine(List<DividendRow> paying) {
    final total = estimate.totalUsd12m;
    if (total == null || total <= 0 || paying.isEmpty) {
      return 'div_porty_none'.tr();
    }
    final top = paying.first;
    if (paying.length == 1) {
      return 'div_porty_total_single'.tr(
        namedArgs: {
          'amount': AppNumberFormat.money(total),
          'ticker': top.ticker,
        },
      );
    }
    return 'div_porty_total'.tr(
      namedArgs: {
        'amount': AppNumberFormat.money(total),
        'ticker': top.ticker,
        'share': AppNumberFormat.percent(
          top.estimate12m! / total * 100,
          decimals: 0,
          signed: false,
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (estimate.isEmpty) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final date = DateFormat.yMMMd();

    final paying = [
      for (final r in estimate.rows)
        if (r.estimate12m != null && r.estimate12m! > 0) r,
    ]..sort((a, b) => b.estimate12m!.compareTo(a.estimate12m!));
    final unavailable = [
      for (final r in estimate.rows)
        if (r.unavailable && !paying.contains(r)) r,
    ];
    final none = [
      for (final r in estimate.rows)
        if (!paying.contains(r) && !r.unavailable) r,
    ];
    final total = estimate.totalUsd12m;
    final max = paying.isEmpty ? 0.0 : paying.first.estimate12m!;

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
        const SizedBox(height: AppDimens.sp12),
        FactPortyLine(text: _portyLine(paying), messageKey: 'div'),
        if (total != null) ...[
          const SizedBox(height: AppDimens.sp16),
          Text(
            'div_total'.tr(namedArgs: {'amount': AppNumberFormat.money(total)}),
            style: tt.headlineSmall?.copyWith(
              fontSize: 26,
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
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
        if (paying.isNotEmpty || unavailable.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp8),
          FactExpandableList(
            children: [
              for (final r in paying)
                FactBarRow(
                  label: r.ticker,
                  value: AppNumberFormat.money(r.estimate12m!),
                  valueCaption:
                      total == null || total <= 0
                          ? null
                          : 'div_row_share'.tr(
                            namedArgs: {
                              'pct': AppNumberFormat.percent(
                                r.estimate12m! / total * 100,
                                decimals: 0,
                                signed: false,
                              ),
                            },
                          ),
                  fraction: max <= 0 ? 0 : r.estimate12m! / max,
                  caption: _rowCaption(r),
                ),
              for (final r in unavailable)
                FactRow(label: r.ticker, caption: _rowCaption(r)),
            ],
          ),
        ],
        if (none.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp4),
          _NoneGroup(rows: none, captionOf: _rowCaption),
        ],
        if (estimate.otherCurrency.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp20),
          FactSection(
            title: 'div_other_currency_title'.tr(),
            children: [
              for (final r in estimate.otherCurrency)
                FactRow(
                  label: r.ticker,
                  caption:
                      '${_rowCaption(r)} · ${'div_other_currency_row'.tr(namedArgs: {'currency': r.currency})}',
                  value: '${_plain(r.estimate12m!)} ${r.currency}',
                ),
            ],
          ),
        ],
        if (estimate.upcoming.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp20),
          Semantics(
            header: true,
            child: Text(
              'div_upcoming_title'.tr(),
              style: tt.titleSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp8),
          for (final e in estimate.upcoming)
            _ExDateRow(
              ticker: e.ticker,
              date: e.date,
              asOf: estimate.asOf,
              label: date.format(e.date),
            ),
          const SizedBox(height: AppDimens.sp4),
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

/// Los activos sin dividendos en 12 meses, juntos en una línea ("DUOL ·
/// NFLX") que se despliega para ver cada uno con su cantidad.
class _NoneGroup extends StatefulWidget {
  const _NoneGroup({required this.rows, required this.captionOf});

  final List<DividendRow> rows;
  final String Function(DividendRow) captionOf;

  @override
  State<_NoneGroup> createState() => _NoneGroupState();
}

class _NoneGroupState extends State<_NoneGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final tickers = widget.rows.map((r) => r.ticker).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: colors.border),
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const Key('div_none_group'),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimens.touchTarget + 8,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppDimens.sp8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'div_none_group'.tr(
                              namedArgs: {'n': '${widget.rows.length}'},
                            ),
                            style: tt.bodyMedium?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (!_open)
                            Text(
                              tickers,
                              style: tt.bodySmall?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      _open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_open)
          for (final r in widget.rows)
            Padding(
              padding: const EdgeInsets.only(left: AppDimens.sp12),
              child: FactRow(label: r.ticker, caption: widget.captionOf(r)),
            ),
      ],
    );
  }
}

/// Una fecha ex-dividendo como hoja de calendario: el día grande y el mes
/// arriba, el ticker y cuánto falta al lado.
class _ExDateRow extends StatelessWidget {
  const _ExDateRow({
    required this.ticker,
    required this.date,
    required this.asOf,
    required this.label,
  });

  final String ticker;
  final DateTime date;
  final DateTime asOf;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final days =
        DateTime(
          date.year,
          date.month,
          date.day,
        ).difference(DateTime(asOf.year, asOf.month, asOf.day)).inDays;
    final when = switch (days) {
      <= 0 => 'div_exdate_today'.tr(),
      1 => 'div_exdate_tomorrow'.tr(),
      _ => 'div_exdate_in_days'.tr(namedArgs: {'n': '$days'}),
    };
    return Semantics(
      label: '$ticker, $label, $when',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimens.sp6),
        child: Row(
          children: [
            Container(
              width: 48,
              padding: const EdgeInsets.symmetric(vertical: AppDimens.sp6),
              decoration: BoxDecoration(
                color: colors.inset,
                borderRadius: BorderRadius.circular(AppDimens.radiusLg - 4),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                children: [
                  Text(
                    DateFormat.MMM().format(date).replaceAll('.', ''),
                    style: tt.labelSmall?.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${date.day}',
                    style: tt.titleMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppDimens.sp12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ticker,
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$label · $when',
                    style: tt.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
