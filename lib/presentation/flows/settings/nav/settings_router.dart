import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/presentation/flows/settings/ui/settings_screen.dart';

class SettingsRouter {
  static const String settingsRouteName = 'Settings';

  static GoRoute getRoute() {
    return GoRoute(
      name: settingsRouteName,
      path: '/settings',
      pageBuilder:
          (context, state) => MaterialPage<void>(
            key: state.pageKey,
            name: settingsRouteName,
            child: const SettingsScreen(),
          ),
    );
  }

  /// Abre Ajustes, la última pestaña de la barra.
  static void open(BuildContext context) {
    context.goNamed(settingsRouteName);
  }
}
