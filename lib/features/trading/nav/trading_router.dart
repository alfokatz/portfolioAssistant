import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/config/env/app_env.dart';
import 'package:portfolio_assistant/features/trading/view/trading_screen.dart';

/// Pantalla de comprar y vender. En un build de prod la ruta no existe.
class TradingRouter {
  static const routeName = 'Trading';
  static const path = '/trading';

  static List<GoRoute> getRoutes() => [
    if (!AppEnv.isProd)
      GoRoute(
        name: routeName,
        path: path,
        pageBuilder:
            (context, state) => MaterialPage<void>(
              key: state.pageKey,
              name: routeName,
              child: const TradingScreen(),
            ),
      ),
  ];
}
