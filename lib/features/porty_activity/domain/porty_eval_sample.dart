/// Consentimiento por muestra (S12 de la revisión de compliance): la
/// versión del aviso que el usuario vio al mandarla. Si el texto cambia de
/// fondo, se sube. 1 = hoja con "Mandar" / "No mandar"; 2 = la línea
/// `answer_feedback_notice` arriba de los motivos (tocar uno la manda).
abstract final class EvalSampleConsent {
  static const currentVersion = 2;

  /// Retención de la base (`porty_eval_samples`): 90 días.
  static const retention = Duration(days: 90);
}

String _clip(String text, int max) {
  final runes = text.trim().runes;
  return runes.length <= max
      ? text.trim()
      : String.fromCharCodes(runes.take(max));
}

Map<String, Object?>? _asMap(Object? v) =>
    v is Map ? Map<String, Object?>.from(v) : null;

/// Una respuesta que el usuario eligió mandar al equipo (fila de
/// `porty_eval_samples` con `source = 'chat_consented'`).
class PortyEvalSample {
  const PortyEvalSample({
    required this.id,
    required this.question,
    required this.answer,
    required this.createdAt,
    this.turnId,
    this.language,
    this.reason,
    this.consentVersion,
    this.consentedAt,
  });

  final String id;
  final String? turnId;
  final String? language;
  final String question;
  final String answer;
  final String? reason;
  final int? consentVersion;
  final DateTime? consentedAt;
  final DateTime createdAt;

  /// Cuándo la borra la base sola.
  DateTime get expiresAt => createdAt.add(EvalSampleConsent.retention);

  static PortyEvalSample? fromRow(Map<String, dynamic> row) {
    final id = row['id'] as String?;
    final createdAt = DateTime.tryParse('${row['created_at']}');
    if (id == null || createdAt == null) return null;
    final version = row['consent_version'];
    return PortyEvalSample(
      id: id,
      turnId: row['turn_id'] as String?,
      language: row['language'] as String?,
      question: (row['question'] as String?) ?? '',
      answer: (row['answer'] as String?) ?? '',
      reason: row['reason'] as String?,
      consentVersion: version is num ? version.toInt() : null,
      consentedAt:
          row['consented_at'] == null
              ? null
              : DateTime.tryParse('${row['consented_at']}'),
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'turn_id': turnId,
    'language': language,
    'question': question,
    'answer': answer,
    'reason': reason,
    'consent_version': consentVersion,
    'consented_at': consentedAt?.toUtc().toIso8601String(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

/// Lo que se sube cuando el usuario elige un motivo de "No era eso". Los
/// textos ya tienen que venir con los datos personales tapados.
///
/// El consentimiento es parte del tipo: no se puede armar un borrador sin
/// versión y fecha (la base también lo exige para `chat_consented`).
class PortyEvalSampleDraft {
  PortyEvalSampleDraft({
    required String question,
    required String answer,
    required this.consentedAt,
    this.turnId,
    this.language,
    this.reason,
    this.tools = const [],
    this.consentVersion = EvalSampleConsent.currentVersion,
  }) : question = _clip(question, maxQuestion),
       answer = _clip(answer, maxAnswer);

  static const maxQuestion = 500;
  static const maxAnswer = 2000;

  final String? turnId;

  /// `es` | `en`.
  final String? language;
  final String question;
  final String answer;

  /// `[{name, status}]`: qué tools usó la respuesta, sin argumentos.
  final List<Map<String, Object?>> tools;
  final String? reason;
  final int consentVersion;
  final DateTime consentedAt;

  Map<String, Object?> toJson(String userId) => {
    'user_id': userId,
    'source': 'chat_consented',
    'turn_id': turnId,
    'language': language,
    'question': question,
    'answer': answer,
    'tools': tools,
    'reason': reason,
    'consent_version': consentVersion,
    'consented_at': consentedAt.toUtc().toIso8601String(),
  };

  static PortyEvalSampleDraft? fromJson(Map<String, Object?> json) {
    final at = DateTime.tryParse('${json['consented_at']}');
    final q = json['question'];
    final a = json['answer'];
    if (at == null || q is! String || a is! String) return null;
    final tools = json['tools'];
    final version = json['consent_version'];
    return PortyEvalSampleDraft(
      question: q,
      answer: a,
      consentedAt: at,
      turnId: json['turn_id'] as String?,
      language: json['language'] as String?,
      reason: json['reason'] as String?,
      tools: [
        if (tools is List)
          for (final t in tools)
            if (_asMap(t) case final m?) m,
      ],
      consentVersion:
          version is num ? version.toInt() : EvalSampleConsent.currentVersion,
    );
  }
}
