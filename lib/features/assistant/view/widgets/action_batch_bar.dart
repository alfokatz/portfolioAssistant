import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// La barra debajo de una respuesta con 2 o más propuestas: "3 acciones ·
/// Revisar y aprobar". Abre la hoja con todas. Fuera del catálogo: la pone
/// la app, no el modelo.
class ActionBatchBar extends StatelessWidget {
  const ActionBatchBar({super.key, required this.count, required this.onReview});

  final int count;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final summary = 'batch_bar_count'.tr(namedArgs: {'n': '$count'});
    final review = 'batch_bar_review'.tr();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp12),
      child: Semantics(
        button: true,
        label: '$summary. $review',
        excludeSemantics: true,
        child: InkWell(
          key: const Key('action_batch_bar'),
          onTap: onReview,
          borderRadius: BorderRadius.circular(AppDimens.radiusLg),
          child: Container(
            constraints: const BoxConstraints(minHeight: AppDimens.touchTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimens.sp12,
              vertical: AppDimens.sp8,
            ),
            decoration: BoxDecoration(
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(AppDimens.radiusLg),
            ),
            child: Row(
              children: [
                Text(
                  summary,
                  style: tt.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  ' · ',
                  style: tt.titleSmall?.copyWith(color: colors.textSecondary),
                ),
                Expanded(
                  child: Text(
                    review,
                    // Texto en tinta (AA en claro); el acento va en el ícono.
                    style: tt.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.accentBlue,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
