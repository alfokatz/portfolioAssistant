import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/porty_inbox/view/porty_message_screen.dart';

/// El detalle de un mensaje de Porty (bandeja de la Home o push
/// `porty_message`). El id viaja en la ruta: un push solo trae el id.
class PortyMessageRouter {
  static const routeName = 'PortyMessage';
  static const path = '/porty-message/:id';

  static Map<String, String> params(String id) => {'id': id};

  static GoRoute getRoute() {
    return GoRoute(
      name: routeName,
      path: path,
      pageBuilder:
          (context, state) => MaterialPage<void>(
            key: state.pageKey,
            name: routeName,
            child: PortyMessageScreen(messageId: state.pathParameters['id']!),
          ),
    );
  }
}
