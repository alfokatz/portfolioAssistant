import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/legal/legal_links.dart';
import 'package:portfolio_assistant/features/ai_consent/providers/ai_consent_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre una URL afuera de la app (inyectable en tests).
final aiConsentLinkLauncherProvider = Provider<Future<bool> Function(Uri uri)>(
  (ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Pide el permiso para mandarle datos a OpenAI: dice quién es, qué se
/// manda, para qué y cómo sacarlo. Cerrarla sin elegir es "Ahora no".
abstract final class AiConsentSheet {
  static const confirmKey = 'ai_consent_accept';

  /// `true` si ya había permiso o lo da ahora.
  static Future<bool> ensure(BuildContext context, WidgetRef ref) async {
    if (ref.read(aiConsentProvider).isGranted) return true;
    final notifier = ref.read(aiConsentProvider.notifier);
    final accepted = await ConfirmSheet.show(
      context,
      title: 'ai_consent_title'.tr(),
      body: 'ai_consent_body'.tr(),
      confirmLabel: confirmKey.tr(),
      cancelLabel: 'ai_consent_skip'.tr(),
      destructive: false,
      notice: const _PolicyLink(),
    );
    // Cambió la cuenta con la hoja abierta: la respuesta no es de esta.
    if (!notifier.mounted) return false;
    await (accepted ? notifier.grant() : notifier.decline());
    return accepted && notifier.mounted && notifier.isGranted;
  }
}

class _PolicyLink extends ConsumerWidget {
  const _PolicyLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    return Center(
      child: TextButton(
        onPressed: () async {
          final alerts = ref.read(alertProvider.notifier);
          final opened = await ref.read(aiConsentLinkLauncherProvider)(
            Uri.parse(LegalLinks.privacy),
          );
          if (!opened) alerts.showError(message: 'settings_link_error'.tr());
        },
        style: TextButton.styleFrom(
          foregroundColor: colors.textPrimary,
          minimumSize: const Size(0, AppDimens.touchTarget),
        ),
        child: Text(
          'ai_consent_policy'.tr(),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.underline,
            decorationColor: colors.textPrimary,
          ),
        ),
      ),
    );
  }
}
