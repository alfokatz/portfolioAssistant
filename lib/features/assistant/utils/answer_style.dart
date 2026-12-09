import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';

/// El `answer_style` del PORTFOLIO_BRIEF (F6): largo, nivel y tono que
/// prefiere el usuario. Lo fija el dreaming de Porty o el propio usuario.
///
/// `notes` es texto no confiable (lo escribe un modelo a partir de charlas):
/// viaja siempre como dato dentro del brief, nunca en el system prompt (ver
/// `answerStyleGuidance` y `[W:STYLE]`), limpio y corto.
abstract final class AnswerStyle {
  static const maxNoteChars = 140;

  /// Lo que va en `answer_style`, o null si no hay ninguna preferencia (el
  /// brief queda como antes).
  static Map<String, Object?>? brief(PortyAgentSettings settings) {
    final notes = cleanNotes(settings.styleNotes);
    final map = <String, Object?>{
      if (settings.answerLength case final v?) 'length': v.wire,
      if (settings.answerLevel case final v?) 'level': v.wire,
      if (settings.answerTone case final v?) 'tone': v.wire,
      if (notes != null) 'notes': notes,
    };
    return map.isEmpty ? null : map;
  }

  /// Una sola línea, sin caracteres de control, sin marcas que parezcan
  /// estructura (llaves, ángulos, comillas invertidas), sin links y sin datos
  /// personales conocidos, de hasta [maxNoteChars]. Null si no queda nada.
  static String? cleanNotes(String? raw) {
    if (raw == null) return null;
    var text =
        raw
            .replaceAll(RegExp(r'[\u0000-\u001F\u007F  ]+'), ' ')
            .replaceAll(RegExp(r'[{}<>`\[\]]'), '')
            .replaceAll(
              RegExp(r'(?:https?://|www\.)\S*', caseSensitive: false),
              '',
            )
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    text = PortyPiiScrubber.clean(text);
    if (text.length > maxNoteChars) text = text.substring(0, maxNoteChars);
    text = text.trim();
    return text.isEmpty ? null : text;
  }
}
