import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/notifications/providers/push_controller.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';

/// Le cuenta al servidor en qué idioma está la app: una vez por apertura y
/// cada vez que cambia. Sin esto, a quien no activó las notificaciones Porty
/// le escribía en español aunque usara la app en inglés.
class AppLanguageSync {
  AppLanguageSync({required this.save, required this.updatePush});

  final Future<void> Function(String code) save;

  /// Vuelve a registrar el dispositivo: las notificaciones usan ese idioma.
  final Future<void> Function() updatePush;

  String? _last;

  void onLanguage(String languageCode) {
    final code = AppLanguage.normalize(languageCode);
    if (code == _last) return;
    final changed = _last != null;
    _last = code;
    _sync(code, changed);
  }

  Future<void> _sync(String code, bool changed) async {
    // Se llama desde un `build`: nada de tocar providers en ese momento.
    await Future<void>.delayed(Duration.zero);
    try {
      await save(code);
    } catch (e) {
      debugPrint('[AppLanguage] no se pudo guardar: $e');
    }
    // Al abrir ya lo registra `pushAuthSyncProvider`.
    if (changed) await updatePush();
  }
}

/// Uno por sesión de usuario: con otra cuenta se manda de nuevo.
final appLanguageSyncProvider = Provider<AppLanguageSync>((ref) {
  ref.watch(authSessionProvider.select((s) => s.valueOrNull?.user.id));
  return AppLanguageSync(
    save:
        (code) =>
            ref.read(portyAgentSettingsRepositoryProvider).setLanguage(code),
    updatePush: () => ref.read(pushControllerProvider.notifier).syncToken(),
  );
});
