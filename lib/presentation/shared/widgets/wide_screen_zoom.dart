import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';

/// En un iPad grande, toda la interfaz (hojas y avisos incluidos) un poco más
/// grande: con las medidas del teléfono, las letras quedaban chicas para la
/// distancia a la que se mira. Hasta [AppDimens.zoomFromWidth] no cambia nada;
/// de ahí en más crece con el ancho, con tope en [AppDimens.maxZoom].
///
/// La app se arma en una pantalla más chica (`MediaQuery` lo informa, con sus
/// márgenes seguros y el teclado en la misma medida) y se dibuja ampliada: el
/// texto sigue siendo vectorial, no se ve borroso. El árbol es siempre el
/// mismo, así que cambiar el tamaño de la ventana no remonta nada.
class WideScreenZoom extends StatelessWidget {
  const WideScreenZoom({super.key, required this.child});

  final Widget child;

  static double factorFor(double width) =>
      (width / AppDimens.zoomFromWidth).clamp(1.0, AppDimens.maxZoom);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final zoom = factorFor(media.size.width);
    final size = media.size / zoom;
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data:
              zoom == 1
                  ? media
                  : media.copyWith(
                    size: size,
                    devicePixelRatio: media.devicePixelRatio * zoom,
                    padding: media.padding / zoom,
                    viewPadding: media.viewPadding / zoom,
                    viewInsets: media.viewInsets / zoom,
                    systemGestureInsets: media.systemGestureInsets / zoom,
                  ),
          child: child,
        ),
      ),
    );
  }
}
