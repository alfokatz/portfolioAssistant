import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/display_currency/domain/display_currency.dart';
import 'package:portfolio_assistant/features/display_currency/providers/display_currency_provider.dart';
import 'package:portfolio_assistant/features/notifications/domain/notification_preferences.dart';
import 'package:portfolio_assistant/features/notifications/providers/notification_preferences_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_mode_provider.dart';

/// Leer y aplicar los ajustes de la app que Porty puede cambiar
/// ([AppSettingKeys]), con los mismos notifiers que la pantalla de Ajustes.
/// Lo usan el chat (al confirmar un cambio) y el deshacer (al restaurar los
/// valores anteriores): así los dos hablan el mismo formato.
abstract final class AppSettingsGateway {
  /// Los valores de hoy, con las claves de [AppSettingKeys].
  static Future<Map<String, Object?>> read(Ref ref) async {
    final prefsNotifier = ref.read(notificationPreferencesProvider.notifier);
    if (!ref.read(notificationPreferencesProvider).loaded) {
      await prefsNotifier.load();
    }
    final p = ref.read(notificationPreferencesProvider).preferences;
    final theme = ref.read(themeModeProvider);
    return {
      AppSettingKeys.notifications: p.enabled,
      AppSettingKeys.priceAlerts: p.priceAlerts,
      AppSettingKeys.bigMoves: p.bigMoves,
      AppSettingKeys.portfolioMoves: p.portfolioMoves,
      AppSettingKeys.weeklyReport: p.weeklyReport,
      AppSettingKeys.earnings: p.earnings,
      AppSettingKeys.showAmounts: p.showAmounts,
      AppSettingKeys.sensitivity: p.bigMoveSensitivity.name,
      AppSettingKeys.quietHours:
          p.hasQuietHours
              ? '${NotificationPreferences.formatClock(p.quietStartMinutes)}-'
                  '${NotificationPreferences.formatClock(p.quietEndMinutes)}'
              : 'off',
      AppSettingKeys.currency: ref.read(displayCurrencyProvider).code,
      AppSettingKeys.theme: switch (theme) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        _ => 'system',
      },
      AppSettingKeys.haptics: ref.read(hapticsEnabledProvider),
      AppSettingKeys.language: AppLanguage.code,
    };
  }

  /// Aplica [changes] y devuelve el error para el usuario, o `null`. El
  /// idioma lo cambia la pantalla (necesita su `BuildContext`).
  static Future<String?> apply(Ref ref, Map<String, Object?> changes) async {
    bool? flag(String key) =>
        changes[key] is bool ? changes[key] as bool : null;
    final touchesNotifications = changes.keys.any(
      (key) =>
          key.startsWith('notif') ||
          key == AppSettingKeys.sensitivity ||
          key == AppSettingKeys.quietHours,
    );
    if (touchesNotifications) {
      final prefs = ref.read(notificationPreferencesProvider.notifier);
      if (!ref.read(notificationPreferencesProvider).loaded) {
        await prefs.load();
      }
      int? start;
      int? end;
      final quiet = changes[AppSettingKeys.quietHours];
      if (quiet == 'off') {
        start = 0;
        end = 0;
      } else if (quiet is String) {
        final parts = quiet.split('-');
        int? clock(String v) {
          final hm = v.trim().split(':');
          final h = int.tryParse(hm.first);
          final m = hm.length > 1 ? int.tryParse(hm[1]) : 0;
          return h == null || m == null ? null : h * 60 + m;
        }

        start = parts.isNotEmpty ? clock(parts.first) : null;
        end = parts.length > 1 ? clock(parts[1]) : null;
      }
      await prefs.update(
        (p) => p.copyWith(
          enabled: flag(AppSettingKeys.notifications),
          priceAlerts: flag(AppSettingKeys.priceAlerts),
          bigMoves: flag(AppSettingKeys.bigMoves),
          portfolioMoves: flag(AppSettingKeys.portfolioMoves),
          weeklyReport: flag(AppSettingKeys.weeklyReport),
          earnings: flag(AppSettingKeys.earnings),
          showAmounts: flag(AppSettingKeys.showAmounts),
          bigMoveSensitivity:
              changes[AppSettingKeys.sensitivity] == null
                  ? null
                  : BigMoveSensitivity.parse(
                    changes[AppSettingKeys.sensitivity],
                  ),
          quietStartMinutes: start,
          quietEndMinutes: end,
        ),
      );
      if (ref.read(notificationPreferencesProvider).saveFailed) {
        return 'qa_pv_notif_save_failed'.tr();
      }
    }
    final currency = changes[AppSettingKeys.currency];
    if (currency is String) {
      await ref
          .read(displayCurrencyProvider.notifier)
          .set(DisplayCurrency.fromCode(currency));
    }
    final theme = changes[AppSettingKeys.theme];
    if (theme is String) {
      await ref.read(themeModeProvider.notifier).setThemeMode(switch (theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      });
    }
    final haptics = flag(AppSettingKeys.haptics);
    if (haptics != null) {
      await ref.read(hapticsEnabledProvider.notifier).setEnabled(haptics);
    }
    return null;
  }
}
