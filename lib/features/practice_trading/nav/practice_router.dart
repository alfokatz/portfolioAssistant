import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/config/env/app_env.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_screen.dart';

/// Pantalla Práctica (cuenta demo). En un build de prod la ruta no existe.
class PracticeRouter {
  static const routeName = 'Practice';
  static const path = '/practice';

  static List<GoRoute> getRoutes() => [
    if (!AppEnv.isProd)
      GoRoute(
        name: routeName,
        path: path,
        pageBuilder:
            (context, state) => MaterialPage<void>(
              key: state.pageKey,
              name: routeName,
              child: const PracticeScreen(),
            ),
      ),
  ];
}
