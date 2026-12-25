import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/eval_samples_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// Consentimiento por muestra (S12): la hoja que se abre al tocar "Mandar
/// esta respuesta para mejorar a Porty". Muestra exactamente lo que se va a
/// mandar (con los datos personales ya tapados) y dos botones del mismo
/// peso, ninguno preseleccionado. Cerrarla equivale a "No mandar".
///
/// Devuelve `true` solo si el usuario tocó "Mandar".
class SampleConsentSheet extends StatelessWidget {
  const SampleConsentSheet({
    super.key,
    required this.question,
    required this.answer,
  });

  /// Ya limpios de datos personales: es lo que se sube.
  final String question;
  final String answer;

  static Future<bool> show(
    BuildContext context, {
    required String question,
    required String answer,
  }) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SampleConsentSheet(question: question, answer: answer),
    );
    return sent == true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final buttonStyle = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      foregroundColor: colors.textPrimary,
      backgroundColor: colors.surfaceCard,
      side: BorderSide(color: colors.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
      ),
      textStyle: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    );
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppDimens.pageHorizontal,
                AppDimens.sp8,
                AppDimens.pageHorizontal,
                AppDimens.sp12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'sample_consent_title'.tr(),
                      style: tt.titleLarge?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp12),
                  Text(
                    'sample_consent_body'.tr(),
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp20),
                  Text(
                    'sample_consent_preview_label'.tr(),
                    style: tt.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp8),
                  Container(
                    key: const Key('sample_consent_preview'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppDimens.cardPadding),
                    decoration: BoxDecoration(
                      color: colors.inset,
                      borderRadius: BorderRadius.circular(AppDimens.radiusLg),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          question,
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: AppDimens.sp8),
                        Text(
                          answer,
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              AppDimens.sp8,
              AppDimens.pageHorizontal,
              AppDimens.sp20,
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('sample_consent_skip'),
                    style: buttonStyle,
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text('sample_consent_skip'.tr()),
                  ),
                ),
                const SizedBox(width: AppDimens.sp12),
                Expanded(
                  child: OutlinedButton(
                    key: const Key('sample_consent_send'),
                    style: buttonStyle,
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text('sample_consent_send'.tr()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El camino completo de "Mandar esta respuesta para mejorar a Porty":
/// hoja de consentimiento y, **solo si el usuario tocó "Mandar"**, la subida.
/// Avisa el resultado con un toast. Devuelve `true` si la muestra se subió.
///
/// [question] y [answer] tienen que venir con los datos personales ya
/// tapados (limpieza local del chat): es lo que se ve y lo que se sube.
Future<bool> offerSampleToTeam(
  BuildContext context,
  WidgetRef ref, {
  required String question,
  required String answer,
  String? turnId,
  String? language,
  String? reason,
  List<Map<String, Object?>> tools = const [],
  DateTime Function()? clock,
}) async {
  // La vista previa muestra lo mismo que se sube (mismo recorte).
  final draftText = PortyEvalSampleDraft(
    question: question,
    answer: answer,
    consentedAt: DateTime.now(),
  );
  final consented = await SampleConsentSheet.show(
    context,
    question: draftText.question,
    answer: draftText.answer,
  );
  if (!consented) return false;
  final alerts = ref.read(alertProvider.notifier);
  try {
    await ref
        .read(evalSamplesProvider.notifier)
        .submit(
          PortyEvalSampleDraft(
            question: draftText.question,
            answer: draftText.answer,
            turnId: turnId,
            language: language,
            reason: reason,
            tools: tools,
            consentedAt: (clock ?? DateTime.now)(),
          ),
        );
    alerts.showSuccess(message: 'sample_sent_done'.tr());
    return true;
  } catch (_) {
    alerts.showError(message: 'sample_sent_error'.tr());
    return false;
  }
}
