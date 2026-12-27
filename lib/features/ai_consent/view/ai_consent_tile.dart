import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/ai_consent/providers/ai_consent_provider.dart';
import 'package:portfolio_assistant/features/ai_consent/view/ai_consent_sheet.dart';
import 'package:portfolio_assistant/presentation/flows/settings/ui/widgets/settings_nav_row.dart';

/// Ajustes: ver, dar o sacar el permiso de OpenAI. Apagarlo es inmediato;
/// prenderlo muestra antes qué se manda ([AiConsentSheet]).
class AiConsentTile extends ConsumerWidget {
  const AiConsentTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsToggleRow(
    icon: Icons.privacy_tip_outlined,
    label: 'ai_consent_setting'.tr(),
    subtitle: 'ai_consent_setting_note'.tr(),
    subtitleMaxLines: null,
    value: ref.watch(aiConsentProvider).isGranted,
    onChanged: (value) {
      if (value) {
        AiConsentSheet.ensure(context, ref);
      } else {
        ref.read(aiConsentProvider.notifier).decline();
      }
    },
  );
}
