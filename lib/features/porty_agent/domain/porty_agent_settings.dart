/// Largo de respuesta que prefiere el usuario (lo aprende el dreaming, F6).
enum PortyAnswerLength {
  short('short'),
  medium('medium'),
  long('long');

  const PortyAnswerLength(this.wire);
  final String wire;

  static PortyAnswerLength? parse(Object? v) => _parse(values, v, (e) => e.wire);
}

enum PortyAnswerLevel {
  basic('basic'),
  intermediate('intermediate'),
  advanced('advanced');

  const PortyAnswerLevel(this.wire);
  final String wire;

  static PortyAnswerLevel? parse(Object? v) => _parse(values, v, (e) => e.wire);
}

enum PortyAnswerTone {
  casual('casual'),
  neutral('neutral');

  const PortyAnswerTone(this.wire);
  final String wire;

  static PortyAnswerTone? parse(Object? v) => _parse(values, v, (e) => e.wire);
}

/// Quién fijó el estilo: el dreaming de Porty o el usuario.
enum PortyStyleSource {
  dream('dream'),
  user('user');

  const PortyStyleSource(this.wire);
  final String wire;

  static PortyStyleSource? parse(Object? v) => _parse(values, v, (e) => e.wire);
}

T? _parse<T>(List<T> values, Object? v, String Function(T) wire) {
  for (final e in values) {
    if (wire(e) == v) return e;
  }
  return null;
}

/// Preferencias del agente de Porty: una fila de `porty_agent_settings` por
/// usuario (RLS: select/insert/update propios).
///
/// Defaults de la fila vacía (spec 2026-12-09-porty-agente-base.md, F7a, con
/// S1 de la revisión de compliance): `remember_conversations` en true pero
/// efectivo solo con el aviso reconocido; `heartbeat_enabled` y
/// `proactive_push` apagados (opt-in explícito).
class PortyAgentSettings {
  const PortyAgentSettings({
    this.rememberConversations = true,
    this.heartbeatEnabled = false,
    this.proactivePush = false,
    this.timezone = defaultTimezone,
    this.rememberNoticeVersion,
    this.rememberNoticeAt,
    this.answerLength,
    this.answerLevel,
    this.answerTone,
    this.styleNotes,
    this.styleSource,
    this.styleUpdatedAt,
    this.updatedAt,
  });

  /// Lo mismo que el default de la columna.
  static const defaultTimezone = 'America/Argentina/Buenos_Aires';

  /// Versión vigente del aviso de "Recordar mis charlas". Si cambia el texto
  /// de fondo, se sube y todos tienen que reconocerlo de nuevo (el servidor
  /// exige la versión vigente, S2).
  static const currentRememberNoticeVersion = 1;

  /// Tope de `style_notes` en la base.
  static const maxStyleNotes = 140;

  /// Sin fila todavía: lo que el servidor asume.
  static const defaults = PortyAgentSettings();

  /// El usuario quiere que Porty recuerde sus charlas. Solo es efectivo con
  /// [rememberNoticeAcknowledged] (ver [rememberEffective]).
  final bool rememberConversations;

  /// Efectivo solo si el plan lo incluye (`PlanFeature.portyHeartbeat`).
  final bool heartbeatEnabled;
  final bool proactivePush;

  /// Zona horaria IANA del teléfono; la app la actualiza al abrir.
  final String timezone;

  final int? rememberNoticeVersion;
  final DateTime? rememberNoticeAt;

  final PortyAnswerLength? answerLength;
  final PortyAnswerLevel? answerLevel;
  final PortyAnswerTone? answerTone;
  final String? styleNotes;
  final PortyStyleSource? styleSource;
  final DateTime? styleUpdatedAt;
  final DateTime? updatedAt;

  /// Reconoció el aviso vigente (S1/S2). Sin esto no se manda nada.
  bool get rememberNoticeAcknowledged =>
      rememberNoticeAt != null &&
      (rememberNoticeVersion ?? 0) >= currentRememberNoticeVersion;

  /// Si Porty puede guardar y usar resúmenes de charlas ahora.
  bool get rememberEffective =>
      rememberConversations && rememberNoticeAcknowledged;

  static PortyAgentSettings fromRow(Map<String, dynamic> row) {
    final version = row['remember_notice_version'];
    final notes = (row['style_notes'] as String?)?.trim();
    return PortyAgentSettings(
      rememberConversations: row['remember_conversations'] != false,
      heartbeatEnabled: row['heartbeat_enabled'] == true,
      proactivePush: row['proactive_push'] == true,
      timezone:
          (row['timezone'] as String?)?.trim().isNotEmpty == true
              ? (row['timezone'] as String).trim()
              : defaultTimezone,
      rememberNoticeVersion: version is num ? version.toInt() : null,
      rememberNoticeAt: _date(row['remember_notice_at']),
      answerLength: PortyAnswerLength.parse(row['answer_length']),
      answerLevel: PortyAnswerLevel.parse(row['answer_level']),
      answerTone: PortyAnswerTone.parse(row['answer_tone']),
      styleNotes: notes == null || notes.isEmpty ? null : notes,
      styleSource: PortyStyleSource.parse(row['style_source']),
      styleUpdatedAt: _date(row['style_updated_at']),
      updatedAt: _date(row['updated_at']),
    );
  }

  /// Las columnas de la fila (sin `user_id` ni `updated_at`, que pone el
  /// repositorio).
  Map<String, Object?> toJson() => {
    'remember_conversations': rememberConversations,
    'heartbeat_enabled': heartbeatEnabled,
    'proactive_push': proactivePush,
    'timezone': timezone,
    'remember_notice_version': rememberNoticeVersion,
    'remember_notice_at': rememberNoticeAt?.toUtc().toIso8601String(),
    'answer_length': answerLength?.wire,
    'answer_level': answerLevel?.wire,
    'answer_tone': answerTone?.wire,
    'style_notes': styleNotes,
    'style_source': styleSource?.wire,
    'style_updated_at': styleUpdatedAt?.toUtc().toIso8601String(),
  };

  PortyAgentSettings copyWith({
    bool? rememberConversations,
    bool? heartbeatEnabled,
    bool? proactivePush,
    String? timezone,
    int? rememberNoticeVersion,
    DateTime? rememberNoticeAt,
  }) => PortyAgentSettings(
    rememberConversations: rememberConversations ?? this.rememberConversations,
    heartbeatEnabled: heartbeatEnabled ?? this.heartbeatEnabled,
    proactivePush: proactivePush ?? this.proactivePush,
    timezone: timezone ?? this.timezone,
    rememberNoticeVersion: rememberNoticeVersion ?? this.rememberNoticeVersion,
    rememberNoticeAt: rememberNoticeAt ?? this.rememberNoticeAt,
    answerLength: answerLength,
    answerLevel: answerLevel,
    answerTone: answerTone,
    styleNotes: styleNotes,
    styleSource: styleSource,
    styleUpdatedAt: styleUpdatedAt,
    updatedAt: updatedAt,
  );

  /// Estilo de respuesta editado por el usuario. Las cuatro en `null` = "que
  /// decida Porty" (el servidor deja `style_source` en null); con alguna, el
  /// trigger fuerza `user`. [styleUpdatedAt] lo calcula el servidor: acá se
  /// aproxima con [now].
  PortyAgentSettings withStyle({
    PortyAnswerLength? length,
    PortyAnswerLevel? level,
    PortyAnswerTone? tone,
    String? notes,
    required DateTime now,
  }) {
    final trimmed = notes?.trim();
    final cleanNotes = trimmed == null || trimmed.isEmpty ? null : trimmed;
    final any =
        length != null || level != null || tone != null || cleanNotes != null;
    return PortyAgentSettings(
      rememberConversations: rememberConversations,
      heartbeatEnabled: heartbeatEnabled,
      proactivePush: proactivePush,
      timezone: timezone,
      rememberNoticeVersion: rememberNoticeVersion,
      rememberNoticeAt: rememberNoticeAt,
      answerLength: length,
      answerLevel: level,
      answerTone: tone,
      styleNotes: cleanNotes,
      styleSource: any ? PortyStyleSource.user : null,
      styleUpdatedAt: any ? now : null,
      updatedAt: updatedAt,
    );
  }

  /// Hay algún valor de estilo (de Porty o del usuario).
  bool get hasStyle =>
      answerLength != null ||
      answerLevel != null ||
      answerTone != null ||
      styleNotes != null;

  @override
  bool operator ==(Object other) =>
      other is PortyAgentSettings &&
      other.rememberConversations == rememberConversations &&
      other.heartbeatEnabled == heartbeatEnabled &&
      other.proactivePush == proactivePush &&
      other.timezone == timezone &&
      other.rememberNoticeVersion == rememberNoticeVersion &&
      other.rememberNoticeAt == rememberNoticeAt &&
      other.answerLength == answerLength &&
      other.answerLevel == answerLevel &&
      other.answerTone == answerTone &&
      other.styleNotes == styleNotes &&
      other.styleSource == styleSource &&
      other.styleUpdatedAt == styleUpdatedAt;

  @override
  int get hashCode => Object.hash(
    rememberConversations,
    heartbeatEnabled,
    proactivePush,
    timezone,
    rememberNoticeVersion,
    rememberNoticeAt,
    answerLength,
    answerLevel,
    answerTone,
    styleNotes,
    styleSource,
    styleUpdatedAt,
  );

  static DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v');
}
