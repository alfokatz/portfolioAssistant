import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/legal/legal_links.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/button_spinner.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre una URL afuera de la app (inyectable en tests).
final rememberNoticeLinkLauncherProvider =
    Provider<Future<bool> Function(Uri uri)>(
      (ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
    );

/// La tarjeta de primer uso de "Recordar mis charlas" (S7, revisión de
/// compliance §4.1): le explica al usuario qué se guarda y qué se manda a
/// OpenAI **antes** del primer resumen. Se muestra una sola vez; no tiene
/// cierre por deslizamiento ni se descarta sola: solo la cierran sus dos
/// botones.
///
/// - "Entendido" deja el interruptor prendido y reconoce el aviso
///   (`acknowledgeRememberNotice`).
/// - "Apagar" apaga el interruptor: no se manda nada.
///
/// Quien la monta decide cuándo (flag `porty_episodes` y
/// [rememberNoticePendingProvider]); si ya no corresponde, [build] devuelve
/// un hueco.
class RememberNoticeCard extends ConsumerStatefulWidget {
  const RememberNoticeCard({super.key});

  @override
  ConsumerState<RememberNoticeCard> createState() => _RememberNoticeCardState();
}

class _RememberNoticeCardState extends ConsumerState<RememberNoticeCard> {
  bool _saving = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
    } catch (_) {
      // El aviso sigue pendiente: no se manda nada.
      ref
          .read(alertProvider.notifier)
          .showError(message: 'remember_notice_error'.tr());
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _openPolicy() async {
    final opened = await ref.read(rememberNoticeLinkLauncherProvider)(
      Uri.parse(LegalLinks.privacy),
    );
    if (!opened && mounted) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'settings_link_error'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('remember_notice_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimens.cardPadding),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'remember_notice_title'.tr(),
              style: tt.titleMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                height: 1.25,
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp8),
          for (final key in const [
            'remember_notice_saved',
            'remember_notice_provider',
            'remember_notice_duration',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: AppDimens.sp8),
              child: Text(
                key.tr(),
                style: tt.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
          const SizedBox(height: AppDimens.sp4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _openPolicy,
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, AppDimens.touchTarget),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'remember_notice_link'.tr(),
                      style: tt.bodyMedium?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: colors.accentBlue,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp4),
                  Icon(
                    Icons.arrow_outward_rounded,
                    size: AppDimens.iconSm,
                    color: colors.accentBlue,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp8),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed:
                  _saving
                      ? null
                      : () => _run(
                        () =>
                            ref
                                .read(portyAgentSettingsProvider.notifier)
                                .acknowledgeRememberNotice(),
                      ),
              style: FilledButton.styleFrom(
                backgroundColor: colors.textPrimary,
                foregroundColor: colors.surfaceCard,
                disabledBackgroundColor: colors.textPrimary.withValues(
                  alpha: 0.35,
                ),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppDimens.radiusLg),
                ),
              ),
              child: LoadingButtonContent(
                loading: _saving,
                spinnerColor: colors.surfaceCard,
                label: Text(
                  'remember_notice_accept'.tr(),
                  style: tt.titleSmall?.copyWith(
                    color: colors.surfaceCard,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp4),
          SizedBox(
            width: double.infinity,
            height: AppDimens.touchTarget + 4,
            child: TextButton(
              onPressed:
                  _saving
                      ? null
                      : () => _run(
                        () => ref
                            .read(portyAgentSettingsProvider.notifier)
                            .setRememberConversations(false),
                      ),
              style: TextButton.styleFrom(
                foregroundColor: colors.textSecondary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppDimens.radiusLg),
                ),
              ),
              child: Text(
                'remember_notice_off'.tr(),
                style: tt.titleSmall?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
