/// Cómo calificó el usuario una respuesta (prop `rating` de
/// `assistant_feedback`).
enum AnswerFeedbackRating {
  useful('useful', 'answer_feedback_useful'),
  notIt('not_it', 'answer_feedback_not_it');

  const AnswerFeedbackRating(this.wire, this.labelKey);

  final String wire;
  final String labelKey;
}

/// Por qué "No era eso" (prop `reason`, opcional). Lista cerrada.
enum AnswerFeedbackReason {
  tooLong('too_long', 'answer_feedback_reason_too_long'),
  didntUnderstand('didnt_understand', 'answer_feedback_reason_didnt_understand'),
  wrongData('wrong_data', 'answer_feedback_reason_wrong_data'),
  notWhatIAsked('not_what_i_asked', 'answer_feedback_reason_not_what_i_asked');

  const AnswerFeedbackReason(this.wire, this.labelKey);

  final String wire;
  final String labelKey;
}

/// Cuánto después de una respuesta cuenta una repregunta como señal de que
/// no alcanzó (`assistant_rephrased`).
const Duration answerRephraseWindow = Duration(seconds: 60);

/// Las props de `assistant_feedback`. Nunca el texto de la respuesta.
Map<String, Object?> answerFeedbackProps({
  required String turnId,
  required AnswerFeedbackRating rating,
  AnswerFeedbackReason? reason,
}) => {
  'turn_id': turnId,
  'rating': rating.wire,
  if (reason != null) 'reason': reason.wire,
};
