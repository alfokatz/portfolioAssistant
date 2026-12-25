import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_nav.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';

/// Hace que tocar a Porty (su avatar, fuera del chat) abra el chat. Porty
/// está en muchas pantallas; donde aparece, es también la puerta a hablarle.
///
/// No se activa solo dentro de una hoja o un diálogo ([PopupRoute]): ir al
/// chat desde ahí dejaría la hoja abierta encima. Las pantallas a mitad de
/// una tarea (un formulario, una importación) lo apagan con [enabled], para
/// no perder lo que el usuario venía cargando.
class PortyChatLink extends StatelessWidget {
  const PortyChatLink({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  /// Si en este lugar tocar a Porty abre el chat.
  static bool activeIn(BuildContext context, {bool enabled = true}) =>
      enabled && ModalRoute.of(context) is! PopupRoute;

  @override
  Widget build(BuildContext context) {
    if (!activeIn(context, enabled: enabled)) return child;
    return Semantics(
      button: true,
      label: 'home_open_porty'.tr(),
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('porty_chat_link'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          PortyHapticsService.maybeOf(context)?.selectionTap();
          GotoAssistant().navigate(context: context);
        },
        child: child,
      ),
    );
  }
}
