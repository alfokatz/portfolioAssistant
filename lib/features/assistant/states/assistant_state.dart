import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/assistant/models/portfolio_qa_message.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

class AssistantArgs {
  const AssistantArgs({this.initialQuestion, this.initialScreen});

  /// La conversación de Porty de la sesión: la misma en la pestaña y en el
  /// chat que se abre como hoja sobre otra pantalla (`PortyChatSheet`).
  /// Las preguntas de afuera llegan por `askFromOutside`, no por acá.
  static const session = AssistantArgs();

  final String? initialQuestion;

  /// Desde qué pantalla llegó [initialQuestion] (ver [PortyScreenContext]).
  final PortyScreenContext? initialScreen;
}

/// Una pregunta para Porty que llega desde fuera del chat (chips de Home,
/// detalle de una posición, informe semanal). Es un objeto nuevo en cada
/// toque a propósito, sin `==` por valor: la pestaña de Porty queda montada
/// en el shell, así que la pantalla se entera por `didUpdateWidget` y tiene
/// que distinguir un toque nuevo aunque repita la misma pregunta.
class AssistantQuestionRequest {
  AssistantQuestionRequest(this.question, {this.screen, this.origin});

  final String question;

  /// Quién la tocó, si hace falta medirlo (hoy, solo el widget de la
  /// pantalla de inicio). `null` en el resto de las preguntas de afuera.
  final AssistantQuestionOrigin? origin;

  /// La pantalla desde donde se preguntó; `null` si no es de una en
  /// particular (Home, una notificación).
  final PortyScreenContext? screen;
}

/// De dónde vino una pregunta de afuera, para medir qué pasa con ella
/// (`widget_question_result` al cerrar el turno). No cambia lo que Porty
/// responde ni lo que cuesta: la cuota se descuenta como en cualquier turno.
sealed class AssistantQuestionOrigin {
  const AssistantQuestionOrigin();

  /// Una pregunta tocada en el widget; [questionId] es el id estable del
  /// widget (`today`, `top_mover`), nunca el texto.
  const factory AssistantQuestionOrigin.widget(String questionId) =
      WidgetQuestionOrigin;
}

class WidgetQuestionOrigin extends AssistantQuestionOrigin {
  const WidgetQuestionOrigin(this.questionId);

  final String questionId;
}

/// Estado del asistente: un único hilo de conversación con Porty.
class AssistantState {
  final List<PortfolioQaMessage> messages;
  final String? error;
  final String lastMessage;
  final bool isWaiting;
  final bool bootstrapped;
  final int turnCounter;
  final bool isServiceReady;
  final PaywallReason? paywallReason;

  /// Desde dónde se pidió [paywallReason] (`PaywallSource`). Se setean y
  /// se limpian juntos.
  final String? paywallSource;

  /// La capacidad que el plan no incluyó, para `locked_feature` en
  /// `paywall_viewed`. Se limpia junto con [paywallReason].
  final PlanFeature? paywallFeature;

  /// `true` una vez que la cascada de entrada del saludo inicial + chips de
  /// sugerencia (ver `FadeSlideIn` en `AssistantScreen`) ya se mostró al
  /// menos una vez. Vive acá (no en el `State` de ningún widget) por la
  /// misma razón que `PortfolioQaMessage.hasRevealed`: esos widgets son
  /// items del `ListView` del chat, que los desmonta si scrollean fuera del
  /// cache extent — sin este flag persistente, volver a scrollear hasta
  /// arriba del todo reproduce la cascada de nuevo.
  final bool introRevealed;

  /// En qué quedó cada operación que propuso Porty, por `proposal_id`. Una
  /// propuesta que no está acá sigue pendiente (ver [actionProgress]).
  final Map<String, ActionProposalProgress> actionProposals;

  /// Las propuestas de cada respuesta, agrupadas por `surfaceId` (hoja de
  /// varias acciones y recibo). Solo con el flag `porty_action_batch`.
  final Map<String, ActionBatch> actionBatches;

  /// Lo que contestó el usuario en "Útil" / "No era eso", por `turn_id`.
  final Map<String, AnswerFeedbackChoice> feedback;

  /// La pregunta que espera el permiso de OpenAI (ver `submitMessage`): no
  /// se mandó nada todavía. La pantalla muestra la hoja y contesta con
  /// `resolveAiConsent`.
  final String? awaitingAiConsent;

  const AssistantState({
    this.messages = const [],
    this.error,
    this.lastMessage = '',
    this.isWaiting = false,
    this.bootstrapped = false,
    this.turnCounter = 0,
    this.isServiceReady = false,
    this.paywallReason,
    this.paywallSource,
    this.paywallFeature,
    this.introRevealed = false,
    this.actionProposals = const {},
    this.actionBatches = const {},
    this.feedback = const {},
    this.awaitingAiConsent,
  }) : assert(
         paywallReason == null || paywallSource != null,
         'paywallReason sin paywallSource: pasá un PaywallSource',
       );

  ActionProposalProgress actionProgress(String proposalId) =>
      actionProposals[proposalId] ?? ActionProposalProgress.pending;

  /// El grupo de propuestas de la respuesta [surfaceId], si lo hay.
  ActionBatch? batchOf(String surfaceId) => actionBatches[surfaceId];

  /// El grupo al que pertenece la propuesta [proposalId].
  ActionBatch? batchWithProposal(String proposalId) {
    for (final b in actionBatches.values) {
      if (b.contains(proposalId)) return b;
    }
    return null;
  }

  /// Las propuestas que hoy están "en la hoja" (la barra se ofrece y no se
  /// ejecutó): su card dice "Incluida en la hoja" en vez de sus botones.
  Set<String> get batchedProposalIds => {
    for (final b in actionBatches.values)
      if (b.showsBar(actionProgress))
        for (final i in b.openSheetItems(actionProgress)) i.proposal.id,
  };

  AssistantState copyWith({
    List<PortfolioQaMessage>? messages,
    String? error,
    String? lastMessage,
    bool? isWaiting,
    bool? bootstrapped,
    int? turnCounter,
    bool? isServiceReady,
    PaywallReason? paywallReason,
    String? paywallSource,
    PlanFeature? paywallFeature,
    bool? introRevealed,
    Map<String, ActionProposalProgress>? actionProposals,
    Map<String, ActionBatch>? actionBatches,
    Map<String, AnswerFeedbackChoice>? feedback,
    String? awaitingAiConsent,
    bool clearAwaitingAiConsent = false,
    bool clearError = false,
    bool clearPaywallReason = false,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      error: clearError ? null : (error ?? this.error),
      lastMessage: lastMessage ?? this.lastMessage,
      isWaiting: isWaiting ?? this.isWaiting,
      bootstrapped: bootstrapped ?? this.bootstrapped,
      turnCounter: turnCounter ?? this.turnCounter,
      isServiceReady: isServiceReady ?? this.isServiceReady,
      paywallReason:
          clearPaywallReason ? null : (paywallReason ?? this.paywallReason),
      paywallSource:
          clearPaywallReason
              ? null
              : paywallReason != null
              ? paywallSource
              : this.paywallSource,
      paywallFeature:
          clearPaywallReason
              ? null
              : paywallReason != null
              ? paywallFeature
              : this.paywallFeature,
      introRevealed: introRevealed ?? this.introRevealed,
      actionProposals: actionProposals ?? this.actionProposals,
      actionBatches: actionBatches ?? this.actionBatches,
      feedback: feedback ?? this.feedback,
      awaitingAiConsent:
          clearAwaitingAiConsent
              ? null
              : (awaitingAiConsent ?? this.awaitingAiConsent),
    );
  }
}
