import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';

/// La variación del día en una píldora de su color.
class WatchDayPill extends StatelessWidget {
  const WatchDayPill({super.key, required this.pct});

  final double pct;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final color = colors.pnlColor(pct);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp6,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: pct >= 0 ? colors.profitContainer : colors.lossContainer,
        borderRadius: BorderRadius.circular(AppDimens.radiusPill),
      ),
      child: Text(
        AppNumberFormat.percent(pct),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Un ícono en un círculo teñido, como en Ajustes.
class WatchBubble extends StatelessWidget {
  const WatchBubble({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: colors.chip, shape: BoxShape.circle),
      child: Icon(icon, size: 18, color: colors.onChip),
    );
  }
}
