import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';

/// Cómo terminó un intento de deshacer.
enum PortyUndoResult {
  /// Se revirtió.
  done,

  /// Lo que Porty cambió ya cambió de nuevo ("Ya cambió desde entonces"):
  /// no se toca nada.
  changed,

  /// Algo falló (red, base): se puede reintentar.
  failed,
}

/// Quien sabe ejecutar el inverso de una acción. Lo implementa el chat
/// (`lib/features/assistant/services/porty_undo_executor.dart`, con los mismos
/// notifiers que ejecutan las acciones) y se conecta en
/// `portyActionUndoerProvider`. Esta feature solo lo llama.
abstract interface class PortyActionUndoer {
  /// Revisa la precondición (`undo.expect`) y, si se cumple, ejecuta el
  /// inverso. No tira: devuelve el resultado.
  Future<PortyUndoResult> undo(PortyActionRecord record);
}
