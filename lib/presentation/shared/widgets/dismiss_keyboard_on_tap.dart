import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Si lo enfocado ahora es un campo de texto.
bool _editingText() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>() !=
    null;

/// Baja un teclado que quedó arriba sin ningún campo enfocado: sacar el foco
/// ya no alcanza (no hay foco que sacar), se le pide a la plataforma.
void hideOrphanKeyboard() {
  if (!_editingText()) SystemChannels.textInput.invokeMethod('TextInput.hide');
}

/// Al volver de una pantalla con el teclado abierto, el teclado se va con
/// ella. En el iPhone, el numérico de "Agregar posición" quedaba fijo sobre
/// la Home, sin campo ni tecla para cerrarlo.
///
/// Solo mira pantallas completas: cerrar un diálogo (elegir la fecha) no le
/// saca el teclado al formulario. Si la pantalla a la que se vuelve recupera
/// su propio campo (el chat), no se toca.
class HideKeyboardOnPop extends NavigatorObserver {
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _leave(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _leave(route);

  void _leave(Route<dynamic> route) {
    if (route is! PageRoute) return;
    // El campo de la pantalla que se va suelta el foco ya, sin esperar a que
    // termine la animación.
    final focus = FocusManager.instance.primaryFocus;
    final focused = focus?.context;
    if (focused != null &&
        focused.mounted &&
        ModalRoute.of(focused) == route &&
        _editingText()) {
      focus!.unfocus();
    }
    _hideAfterFrame();
    // Y otra vez cuando terminó de irse: ahí se desarma el campo.
    route.completed.then((_) => _hideAfterFrame());
  }

  void _hideAfterFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) => hideOrphanKeyboard());
    SchedulerBinding.instance.ensureVisualUpdate();
  }
}

/// Tocar afuera de un campo de texto baja el teclado, en toda la app.
///
/// En iOS el teclado numérico (montos, cantidades, precios) no tiene tecla
/// para cerrarlo, y en Flutter tocar afuera de un campo no le saca el foco en
/// el celular: el teclado quedaba tapando la pantalla. Va una sola vez en el
/// `builder` de la app (ver `main.dart`), así cubre cada campo, actual o
/// futuro, sin acordarse de ponerle `onTapOutside`.
///
/// Solo reacciona a un toque que no reclamó nadie: un botón, una fila o el
/// mismo campo ganan el gesto y se comportan como siempre; tocar el fondo, un
/// texto o un espacio vacío baja el teclado. Scrollear no lo baja.
class DismissKeyboardOnTap extends StatelessWidget {
  const DismissKeyboardOnTap({super.key, required this.child});

  final Widget child;

  static void _dismiss(BuildContext context) {
    // Solo si lo enfocado es un campo de texto: no tocar el foco de otras
    // cosas (navegación por teclado, lectores de pantalla).
    if (_editingText()) {
      FocusManager.instance.primaryFocus?.unfocus();
    } else if (View.of(context).viewInsets.bottom > 0) {
      // Teclado arriba sin campo: que un toque alcance para sacarlo.
      hideOrphanKeyboard();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _dismiss(context),
      excludeFromSemantics: true,
      child: child,
    );
  }
}
