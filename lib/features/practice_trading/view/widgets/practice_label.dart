import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// "Práctica · dinero virtual": va en toda pantalla, tarjeta y resultado de
/// práctica, para que nadie la confunda con su cartera.
class PracticeLabel extends StatelessWidget {
  const PracticeLabel({super.key});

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
          'practice_label'.tr(),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
