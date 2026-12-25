import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

/// El resultado de "¿y si sumo/vendo X?": lo usan la hoja y la tarjeta del
/// chat. Muestra cómo cambian los pesos, la posición más grande antes y
/// después y, si tiene plan, la distancia a sus objetivos. Los cambios van
/// con signo y en color neutro: nunca verde/rojo ni flechas de juicio. El
/// pie `sim_note` está siempre, con la fecha del precio. Sin "Registrar
/// compra" ni ninguna acción de compra o venta.
class SimulationResultView extends StatelessWidget {
  const SimulationResultView({super.key, required this.result, this.chips});

  final SimResult result;
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    String pct(double v) => AppNumberFormat.percent(v, signed: false);
    String pts(double v) => 'sim_points'.tr(
      namedArgs: {'value': _signedPoints.format((v * 10).round() / 10)},
    );
    final isAdd = result.side == SimSide.add;
    final change = AppNumberFormat.money(result.changeUsd);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            (isAdd ? 'sim_title_add' : 'sim_title_sell').tr(
              namedArgs: {'ticker': result.ticker},
            ),
            style: tt.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp4),
        Text(
          (isAdd ? 'sim_change_add' : 'sim_change_sell').tr(
            namedArgs: {'amount': change},
          ),
          style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppDimens.sp16),
        FactSection(
          title: 'sim_weights_title'.tr(),
          children: [
            for (final w in result.weights)
              FactRow(
                label: w.ticker,
                caption: '${'sim_before'.tr()} ${pct(w.beforePct)}',
                value: '${'sim_after'.tr()} ${pct(w.afterPct)}',
                valueCaption: pts(w.afterPct - w.beforePct),
              ),
          ],
        ),
        const SizedBox(height: AppDimens.sp24),
        FactSection(
          title: 'sim_top_title'.tr(),
          children: [
            if (result.topBefore != null)
              FactRow(
                label: 'sim_top_before'.tr(
                  namedArgs: {
                    'ticker': result.topBefore!.ticker,
                    'pct': pct(result.topBefore!.beforePct),
                  },
                ),
              ),
            FactRow(
              label:
                  result.topAfter == null
                      ? 'sim_top_none'.tr()
                      : 'sim_top_after'.tr(
                        namedArgs: {
                          'ticker': result.topAfter!.ticker,
                          'pct': pct(result.topAfter!.afterPct),
                        },
                      ),
            ),
          ],
        ),
        if (result.planDrift != null && result.planDrift!.isNotEmpty) ...[
          const SizedBox(height: AppDimens.sp24),
          FactSection(
            title: 'sim_plan_title'.tr(),
            children: [
              for (final d in result.planDrift!)
                FactRow(
                  label: d.ticker,
                  caption: 'sim_plan_target'.tr(
                    namedArgs: {'pct': pct(d.targetPct)},
                  ),
                  value: pts(d.afterDevPts),
                  valueCaption: '${'sim_before'.tr()} ${pts(d.beforeDevPts)}',
                ),
            ],
          ),
          if (result.planThresholdPts != null) ...[
            const SizedBox(height: AppDimens.sp8),
            FactNote(
              'sim_plan_threshold'.tr(
                namedArgs: {
                  'pts': NumberFormat(
                    '#,##0.#',
                  ).format(result.planThresholdPts),
                },
              ),
            ),
          ],
        ],
        const SizedBox(height: AppDimens.sp16),
        FactNote(
          'sim_note'.tr(
            namedArgs: {'date': DateFormat.yMMMd().format(result.priceAsOf)},
          ),
        ),
        if (result.priceDelayed) ...[
          const SizedBox(height: AppDimens.sp4),
          FactNote('sim_price_delayed'.tr()),
        ],
        if (chips != null) ...[const SizedBox(height: AppDimens.sp16), chips!],
      ],
    );
  }

  /// Puntos con signo (+1.2 / -0.4 / 0.0), en color neutro.
  static final _signedPoints = NumberFormat('+#,##0.0;-#,##0.0;0.0');
}
