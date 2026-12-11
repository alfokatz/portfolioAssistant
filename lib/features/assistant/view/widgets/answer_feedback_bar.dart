import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// Debajo de cada respuesta final: "Útil" / "No era eso". Con "No era eso",
/// un motivo opcional (lista cerrada) y el enlace "Mandar esta respuesta
/// para mejorar a Porty", que abre la hoja de consentimiento: nada se manda
/// sin ese toque. Fuera del catálogo; lo que se contestó vive en
/// `AssistantState.feedback`.
class AnswerFeedbackBar extends StatelessWidget {
  const AnswerFeedbackBar({
    super.key,
    required this.choice,
    required this.onRate,
    required this.onReason,
    required this.onSendSample,
    this.allowSample = true,
  });

  final AnswerFeedbackChoice? choice;
  final ValueChanged<AnswerFeedbackRating> onRate;
  final ValueChanged<AnswerFeedbackReason> onReason;

  /// Abre la hoja de consentimiento (no sube nada por sí mismo).
  final VoidCallback onSendSample;

  /// `false` en el turno de `offer_statement_import`: ahí no se ofrece
  /// mandar la respuesta como muestra (O4).
  final bool allowSample;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final c = choice;
    final small = tt.bodySmall?.copyWith(color: colors.textSecondary);
    // Los botones llevan 12 px de padding: los textos sueltos, el mismo
    // margen, para que todo arranque en la misma línea.
    const inset = AppDimens.sp12;

    Widget text(String key, {required VoidCallback onTap, required Key k, bool selected = false}) =>
        TextButton(
          key: k,
          onPressed: onTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(AppDimens.touchTarget, 44),
            padding: const EdgeInsets.symmetric(horizontal: AppDimens.sp12),
            foregroundColor: colors.textSecondary,
          ),
          child: Text(
            key.tr(),
            style: tt.labelLarge?.copyWith(
              color: selected ? colors.textPrimary : colors.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp8),
      child: Column(
        key: const Key('answer_feedback_bar'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c == null)
            Row(
              children: [
                text(
                  AnswerFeedbackRating.useful.labelKey,
                  k: const Key('feedback_useful'),
                  onTap: () => onRate(AnswerFeedbackRating.useful),
                ),
                text(
                  AnswerFeedbackRating.notIt.labelKey,
                  k: const Key('feedback_not_it'),
                  onTap: () => onRate(AnswerFeedbackRating.notIt),
                ),
              ],
            )
          else if (c.rating == AnswerFeedbackRating.useful)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimens.sp8,
                horizontal: inset,
              ),
              child: Text('answer_feedback_thanks'.tr(), style: small),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(
                top: AppDimens.sp8,
                left: inset,
              ),
              child: Text('answer_feedback_reason_title'.tr(), style: small),
            ),
            Wrap(
              spacing: AppDimens.sp4,
              // Cada botón ya mide 44 px: sin aire extra entre renglones.
              runSpacing: 0,
              children: [
                for (final r in AnswerFeedbackReason.values)
                  text(
                    r.labelKey,
                    k: Key('feedback_reason_${r.wire}'),
                    selected: c.reason == r,
                    onTap: () => onReason(r),
                  ),
              ],
            ),
            if (c.sampleSent)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimens.sp8,
                  horizontal: inset,
                ),
                child: Text('sample_sent_done'.tr(), style: small),
              )
            else if (allowSample)
              TextButton(
                key: const Key('feedback_send_sample'),
                onPressed: onSendSample,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: inset),
                  minimumSize: const Size(AppDimens.touchTarget, 44),
                  alignment: Alignment.centerLeft,
                  foregroundColor: colors.textPrimary,
                  iconColor: colors.accentBlue,
                ),
                // Texto en tinta (AA en claro); el acento va en el ícono.
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'sample_consent_link'.tr(),
                        style: tt.labelLarge?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppDimens.sp4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: colors.accentBlue,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
