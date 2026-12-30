import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/trading/view/trading_messages.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// "Cuenta real · tu plata" o "Práctica · dinero virtual": va en toda
/// pantalla, tarjeta y resultado, para que nunca haya dudas de cuál es.
class TradingLabel extends StatelessWidget {
  const TradingLabel({super.key, required this.demo});

  final bool demo;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.sp8,
          vertical: AppDimens.sp4,
        ),
        decoration: BoxDecoration(
          color: colors.inset,
          borderRadius: BorderRadius.circular(AppDimens.radiusSm),
        ),
        child: Text(
          TradingMessages.account('trading_label', demo: demo),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
