import 'package:genui/genui.dart' show SurfaceDefinition;

/// La prosa visible de una respuesta: el texto de sus `QaAnswerText`, en
/// orden. Es lo que se manda (ya limpio) cuando el usuario elige mandar una
/// respuesta al equipo; las cards no viajan.
abstract final class AnswerProse {
  static String of(SurfaceDefinition? definition) {
    final components = definition?.components;
    if (components == null) return '';
    return [
      for (final c in components.values)
        if (c.type == 'QaAnswerText' && c.properties['text'] is String)
          (c.properties['text'] as String).trim(),
    ].where((t) => t.isNotEmpty).join('\n\n');
  }
}
