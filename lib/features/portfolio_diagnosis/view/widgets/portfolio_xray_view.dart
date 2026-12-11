import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/sector_display_name.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

/// Cuerpo de la tarjeta de rayos X y costos (B4): exposición por empresa
/// (directa y "vía" cada fondo), sectores, costo anual estimado y los pies
/// obligatorios (`xray_note`, `costs_note`). Datos ordenados, sin colores de
/// bueno o malo. Lo usa la tarjeta del chat; los chips ya vienen armados.
class PortfolioXrayView extends StatelessWidget {
  const PortfolioXrayView({super.key, required this.xray, this.chips});

  final PortfolioXray xray;

  /// Los próximos pasos (`NextStepChips`), ya armados por quien muestra la
  /// tarjeta.
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    if (xray.isEmpty) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    String pct(double v) => AppNumberFormat.percent(v, signed: false);

    final asof =
        xray.holdingsAsOf != null
            ? 'xray_asof_holdings'.tr(
              namedArgs: {
                'date': DateFormat.yMMMd().format(xray.holdingsAsOf!),
              },
            )
            : 'xray_asof_queried'.tr(
              namedArgs: {'date': DateFormat.yMMMd().format(xray.asOf)},
            );
    final cover = xray.avgTop10Pct;
    final note =
        cover == null
            ? 'xray_note_short'.tr(namedArgs: {'asof': asof})
            : 'xray_note'.tr(namedArgs: {'cover': pct(cover), 'asof': asof});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'xray_title'.tr(),
            style: tt.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp16),
        FactSection(
          title: 'xray_companies_title'.tr(),
          children: [
            for (final c in xray.companies)
              FactRow(
                label: c.ticker,
                caption: _companyCaption(c, pct),
                value: pct(c.totalPct),
              ),
          ],
        ),
        if (xray.sectors.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp24),
          FactSection(
            title: 'xray_sectors_title'.tr(),
            children: [
              for (final s in xray.sectors)
                FactRow(
                  label: SectorDisplayName.localize(s.sector),
                  value: pct(s.pct),
                ),
            ],
          ),
        ],
        const SizedBox(height: AppDimens.sp24),
        FactSection(
          title: 'xray_costs_title'.tr(),
          children: [
            if (xray.annualCostUsd != null)
              FactRow(
                label: 'xray_costs_total'.tr(
                  namedArgs: {
                    'amount': AppNumberFormat.money(xray.annualCostUsd!),
                  },
                ),
              ),
            for (final f in xray.funds)
              FactRow(
                label: f.ticker,
                caption:
                    f.terPct == null
                        ? 'xray_fund_fee_missing'.tr()
                        : 'xray_fund_fee'.tr(
                          namedArgs: {
                            'pct': AppNumberFormat.percent(
                              f.terPct!,
                              decimals: 2,
                              signed: false,
                            ),
                          },
                        ),
                value:
                    f.annualCostUsd == null
                        ? null
                        : AppNumberFormat.money(f.annualCostUsd!),
              ),
          ],
        ),
        if (xray.annualCostUsd != null && xray.coveredFundsPct < 99.95) ...[
          const SizedBox(height: AppDimens.sp8),
          FactNote(
            'xray_costs_coverage'.tr(
              namedArgs: {'pct': pct(xray.coveredFundsPct)},
            ),
          ),
        ],
        const SizedBox(height: AppDimens.sp16),
        if (xray.holdingsStale) ...[
          FactNote('xray_stale'.tr()),
          const SizedBox(height: AppDimens.sp8),
        ],
        FactNote(note),
        const SizedBox(height: AppDimens.sp8),
        FactNote('costs_note'.tr()),
        if (chips != null) ...[const SizedBox(height: AppDimens.sp16), chips!],
      ],
    );
  }

  String? _companyCaption(XrayCompany c, String Function(double) pct) {
    final parts = [
      if (c.directPct > 0)
        'xray_direct'.tr(namedArgs: {'pct': pct(c.directPct)}),
      for (final v in c.via)
        'xray_via'.tr(namedArgs: {'fund': v.fund, 'pct': pct(v.pctOfFund)}),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}
