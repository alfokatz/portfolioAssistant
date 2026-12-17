import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/porty_activity/view/porty_activity_screen.dart';
import 'package:portfolio_assistant/features/porty_activity/view/sent_samples_screen.dart';

/// "Lo que hizo Porty": ruta de nivel superior que se empuja desde Ajustes
/// (y, en el chat, desde el recibo de la hoja).
class PortyActivityRouter {
  static const routeName = 'PortyActivity';
  static const path = '/porty-activity';

  static GoRoute getRoute() {
    return GoRoute(
      name: routeName,
      path: path,
      pageBuilder:
          (context, state) => MaterialPage<void>(
            key: state.pageKey,
            name: routeName,
            child: const PortyActivityScreen(),
          ),
    );
  }
}

/// "Respuestas que mandaste": las muestras que el usuario eligió mandar al
/// equipo (ver y borrar). Se empuja desde "Lo que Porty sabe de vos".
class SentSamplesRouter {
  static const routeName = 'SentSamples';
  static const path = '/porty-sent-samples';

  static GoRoute getRoute() {
    return GoRoute(
      name: routeName,
      path: path,
      pageBuilder:
          (context, state) => MaterialPage<void>(
            key: state.pageKey,
            name: routeName,
            child: const SentSamplesScreen(),
          ),
    );
  }
}
