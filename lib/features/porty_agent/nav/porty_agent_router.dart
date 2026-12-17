import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/porty_agent/view/porty_agent_screen.dart';

/// "Lo que Porty agenda": ruta de nivel superior que se empuja desde Ajustes.
class PortyAgentRouter {
  static const routeName = 'PortyAgent';
  static const path = '/porty-agent';

  static GoRoute getRoute() {
    return GoRoute(
      name: routeName,
      path: path,
      pageBuilder:
          (context, state) => MaterialPage<void>(
            key: state.pageKey,
            name: routeName,
            child: const PortyAgentScreen(),
          ),
    );
  }
}
