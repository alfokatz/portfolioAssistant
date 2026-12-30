import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/qa_price_chart.dart';
import 'package:portfolio_assistant/features/assistant/services/price_chart_data_loader.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_section_card.dart';
import 'package:portfolio_assistant/presentation/shared/loading/skeleton.dart';

/// El precio de la acción con el gráfico de Porty (datos reales, rangos y
/// scrub). En el skeleton, un bloque del mismo alto.
class TickerPriceCard extends StatelessWidget {
  const TickerPriceCard({
    super.key,
    required this.ticker,
    this.skeleton = false,
  });

  final String ticker;
  final bool skeleton;

  static const skeletonHeight = 290.0;

  @override
  Widget build(BuildContext context) {
    return PositionSectionCard(
      title: 'position_detail_price'.tr(),
      child:
          skeleton
              ? const SkeletonBlock(height: skeletonHeight, radius: 12)
              : QaPriceChart(
                ticker: ticker,
                initialRange: PriceChartRange.month,
                // El ticker ya está en el título de la pantalla.
                showHeader: false,
                // Sin datos de precio, la card queda con un aviso corto en
                // vez de un gráfico vacío.
                fallback: Text(
                  'position_detail_price_unavailable'.tr(),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: context.customColors.textSecondary,
                  ),
                ),
              ),
    );
  }
}
