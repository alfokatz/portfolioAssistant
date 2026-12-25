import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/sector_display_name.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';

/// Las tres miradas de la tarjeta, una por pestaña.
enum XrayTab { companies, sectors, costs }

/// Cuerpo de la tarjeta de rayos X y costos (B4): exposición por empresa
/// (directa y "vía" cada fondo), sectores y costo anual estimado, cada uno
/// en su pestaña para que la tarjeta no sea una lista eterna. Arriba, Porty
/// dice la conclusión de la pestaña con los números de la tarjeta. Cada
/// pestaña lleva su pie obligatorio (`xray_note` en empresas y sectores,
/// `costs_note` en costos). Barras en tinta, sin colores de bueno o malo.
class PortfolioXrayView extends StatefulWidget {
  const PortfolioXrayView({
    super.key,
    required this.xray,
    this.chips,
    this.initialTab = XrayTab.companies,
  });

  final PortfolioXray xray;

  /// Los próximos pasos (`NextStepChips`), ya armados por quien muestra la
  /// tarjeta.
  final Widget? chips;
  final XrayTab initialTab;

  @override
  State<PortfolioXrayView> createState() => _PortfolioXrayViewState();
}

class _PortfolioXrayViewState extends State<PortfolioXrayView> {
  late XrayTab _tab = widget.initialTab;

  PortfolioXray get xray => widget.xray;

  static String _pct(double v) => AppNumberFormat.percent(v, signed: false);

  List<XrayTab> get _tabs => [
    if (xray.companies.isNotEmpty) XrayTab.companies,
    if (xray.sectors.isNotEmpty) XrayTab.sectors,
    XrayTab.costs,
  ];

  String _portyLine(XrayTab tab) => switch (tab) {
    XrayTab.companies => 'xray_porty_companies'.tr(
      namedArgs: {
        'ticker': xray.companies.first.ticker,
        'pct': _pct(xray.companies.first.totalPct),
      },
    ),
    XrayTab.sectors => 'xray_porty_sectors'.tr(
      namedArgs: {
        'sector': SectorDisplayName.localize(xray.sectors.first.sector),
        'pct': _pct(xray.sectors.first.pct),
      },
    ),
    XrayTab.costs =>
      xray.annualCostUsd == null
          ? 'xray_porty_costs_none'.tr()
          : 'xray_porty_costs'.tr(
            namedArgs: {'amount': AppNumberFormat.money(xray.annualCostUsd!)},
          ),
  };

  @override
  Widget build(BuildContext context) {
    if (xray.isEmpty) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final tabs = _tabs;
    final tab = tabs.contains(_tab) ? _tab : tabs.first;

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
        const SizedBox(height: AppDimens.sp12),
        FactPortyLine(text: _portyLine(tab), messageKey: tab),
        if (tabs.length > 1) ...[
          const SizedBox(height: AppDimens.sp16),
          SegmentedChoice<XrayTab>(
            options: [
              for (final t in tabs)
                (
                  value: t,
                  label: switch (t) {
                    XrayTab.companies => 'xray_tab_companies'.tr(),
                    XrayTab.sectors => 'xray_tab_sectors'.tr(),
                    XrayTab.costs => 'xray_tab_costs'.tr(),
                  },
                ),
            ],
            selected: tab,
            onChanged: (t) => setState(() => _tab = t),
          ),
        ],
        const SizedBox(height: AppDimens.sp8),
        AnimatedSwitcher(
          duration:
              MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          layoutBuilder:
              (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, if (current != null) current],
              ),
          child: KeyedSubtree(
            key: ValueKey(tab),
            child: switch (tab) {
              XrayTab.companies => _Companies(xray: xray),
              XrayTab.sectors => _Sectors(xray: xray),
              XrayTab.costs => _Costs(xray: xray),
            },
          ),
        ),
        if (widget.chips != null) ...[
          const SizedBox(height: AppDimens.sp16),
          widget.chips!,
        ],
      ],
    );
  }
}

/// El pie de empresas y sectores: sobre qué se calculó y que no es una
/// recomendación.
class _XrayNotes extends StatelessWidget {
  const _XrayNotes({required this.xray});

  final PortfolioXray xray;

  @override
  Widget build(BuildContext context) {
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
        const SizedBox(height: AppDimens.sp12),
        if (xray.holdingsStale) ...[
          FactNote('xray_stale'.tr()),
          const SizedBox(height: AppDimens.sp8),
        ],
        FactNote(note),
      ],
    );
  }
}

class _Companies extends StatelessWidget {
  const _Companies({required this.xray});

  final PortfolioXray xray;

  @override
  Widget build(BuildContext context) {
    String pct(double v) => AppNumberFormat.percent(v, signed: false);
    final max = xray.companies
        .map((c) => c.totalPct)
        .fold<double>(0, (a, b) => b > a ? b : a);
    final hasVia = xray.companies.any((c) => c.via.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasVia) ...[const SizedBox(height: AppDimens.sp4), const _Legend()],
        FactExpandableList(
          children: [
            for (final c in xray.companies)
              FactBarRow(
                label: c.ticker,
                value: pct(c.totalPct),
                fraction: max <= 0 ? 0 : c.directPct / max,
                secondary:
                    max <= 0
                        ? 0
                        : (c.totalPct - c.directPct).clamp(0, max) / max,
                caption: _caption(c, pct),
              ),
          ],
        ),
        _XrayNotes(xray: xray),
      ],
    );
  }

  String? _caption(XrayCompany c, String Function(double) pct) {
    final parts = [
      if (c.directPct > 0)
        'xray_direct'.tr(namedArgs: {'pct': pct(c.directPct)}),
      for (final v in c.via)
        'xray_via'.tr(namedArgs: {'fund': v.fund, 'pct': pct(v.pctOfFund)}),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Qué es cada tono de la barra: lo que tenés directo y lo que llega por
/// tus fondos.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.textSecondary);
    Widget dot(Color c) => Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.sp4),
      child: Wrap(
        spacing: AppDimens.sp16,
        runSpacing: AppDimens.sp4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              dot(colors.chartLine),
              const SizedBox(width: AppDimens.sp6),
              Text('xray_legend_direct'.tr(), style: style),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              dot(colors.chartLine.withValues(alpha: 0.35)),
              const SizedBox(width: AppDimens.sp6),
              Text('xray_legend_funds'.tr(), style: style),
            ],
          ),
        ],
      ),
    );
  }
}

class _Sectors extends StatelessWidget {
  const _Sectors({required this.xray});

  final PortfolioXray xray;

  @override
  Widget build(BuildContext context) {
    String pct(double v) => AppNumberFormat.percent(v, signed: false);
    final max = xray.sectors
        .map((s) => s.pct)
        .fold<double>(0, (a, b) => b > a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactExpandableList(
          divided: false,
          children: [
            for (final s in xray.sectors)
              FactBarRow(
                label: SectorDisplayName.localize(s.sector),
                value: pct(s.pct),
                fraction: max <= 0 ? 0 : s.pct / max,
              ),
          ],
        ),
        _XrayNotes(xray: xray),
      ],
    );
  }
}

class _Costs extends StatelessWidget {
  const _Costs({required this.xray});

  final PortfolioXray xray;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    String pct(double v) => AppNumberFormat.percent(v, signed: false);
    final costs = [
      for (final f in xray.funds)
        if (f.annualCostUsd != null) f.annualCostUsd!,
    ];
    final max = costs.fold<double>(0, (a, b) => b > a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (xray.annualCostUsd != null) ...[
          const SizedBox(height: AppDimens.sp8),
          Text(
            'xray_costs_total'.tr(
              namedArgs: {'amount': AppNumberFormat.money(xray.annualCostUsd!)},
            ),
            style: tt.headlineSmall?.copyWith(
              fontSize: 26,
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (xray.coveredFundsPct < 99.95) ...[
            const SizedBox(height: AppDimens.sp4),
            FactNote(
              'xray_costs_coverage'.tr(
                namedArgs: {'pct': pct(xray.coveredFundsPct)},
              ),
            ),
          ],
          const SizedBox(height: AppDimens.sp4),
        ],
        FactExpandableList(
          children: [
            for (final f in xray.funds)
              if (f.annualCostUsd != null)
                FactBarRow(
                  label: f.ticker,
                  value: AppNumberFormat.money(f.annualCostUsd!),
                  fraction: max <= 0 ? 0 : f.annualCostUsd! / max,
                  caption: _fee(f),
                )
              else
                FactRow(label: f.ticker, caption: _fee(f)),
          ],
        ),
        const SizedBox(height: AppDimens.sp12),
        FactNote('costs_note'.tr()),
      ],
    );
  }

  String _fee(XrayFund f) =>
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
          );
}
