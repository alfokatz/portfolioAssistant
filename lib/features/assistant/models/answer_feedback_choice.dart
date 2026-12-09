import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';

/// Lo que el usuario contestó en "Útil" / "No era eso" de una respuesta.
/// Vive en `AssistantState` (por turno), no en el `State` de la barra: la
/// fila se desmonta al scrollear y no puede volver a preguntar.
class AnswerFeedbackChoice {
  const AnswerFeedbackChoice(
    this.rating, {
    this.reason,
    this.sampleSent = false,
  });

  final AnswerFeedbackRating rating;

  /// Solo con [AnswerFeedbackRating.notIt], y si lo eligió.
  final AnswerFeedbackReason? reason;

  /// Mandó esta respuesta al equipo (después de la hoja de consentimiento).
  final bool sampleSent;

  AnswerFeedbackChoice copyWith({
    AnswerFeedbackReason? reason,
    bool? sampleSent,
  }) => AnswerFeedbackChoice(
    rating,
    reason: reason ?? this.reason,
    sampleSent: sampleSent ?? this.sampleSent,
  );
}
