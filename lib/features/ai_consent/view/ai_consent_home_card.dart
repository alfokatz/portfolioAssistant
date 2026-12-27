import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/ai_consent/providers/ai_consent_provider.dart';
import 'package:portfolio_assistant/features/ai_consent/view/ai_consent_sheet.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// En la Home, hasta que decida: sin su permiso Porty no escribe el brief ni
/// el informe semanal, y quien nunca abre el chat no se enteraría. Abre
/// [AiConsentSheet]; con cualquier respuesta deja de aparecer. Trae su
/// propio espacio inferior; si no corresponde, no ocupa lugar.
class AiConsentHomeCard extends ConsumerWidget {
  const AiConsentHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(aiConsentProvider) != AiConsent.undecided) {
      return const SizedBox.shrink();
    }
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        AppDimens.sectionGap,
      ),
      child: Semantics(
        button: true,
        child: Material(
          color: colors.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDimens.radiusLg),
            side: BorderSide(color: colors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              PortyHapticsService.maybeOf(context)?.selectionTap();
              AiConsentSheet.ensure(context, ref);
            },
            child: Padding(
              padding: const EdgeInsets.all(AppDimens.sp16),
              child: Row(
                children: [
                  const ExcludeSemantics(child: PortyAvatar(size: 40)),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ai_consent_card_title'.tr(),
                          style: tt.titleMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'ai_consent_card_body'.tr(),
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp8),
                  ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
