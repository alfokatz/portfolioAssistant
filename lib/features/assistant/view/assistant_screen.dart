import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_data_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:genui/genui.dart' show SurfaceDefinition;
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_streamed_text_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_text_indent_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/portfolio_qa_catalog_widgets.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/answer_text_body.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_action_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_evidence_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_follow_up_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_goal_scope.dart';
import 'package:portfolio_assistant/features/allocation/nav/allocation_router.dart';
import 'package:portfolio_assistant/features/porty_agent/nav/porty_agent_router.dart';
import 'package:portfolio_assistant/features/porty_memory/nav/porty_memory_router.dart';
import 'package:portfolio_assistant/presentation/flows/settings/nav/settings_router.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/binance/nav/binance_router.dart';
import 'package:portfolio_assistant/features/snaptrade/nav/snaptrade_router.dart';
import 'package:portfolio_assistant/features/etoro/nav/etoro_router.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_progress.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_shares.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/nav/goals_router.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/watchlist/nav/watchlist_router.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/features/subscription/providers/weekly_free_analysis_provider.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_plan_scope.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/reveal_step.dart';
import 'package:portfolio_assistant/features/assistant/models/portfolio_qa_message.dart';
import 'package:portfolio_assistant/features/assistant/providers/assistant_provider.dart';
import 'package:portfolio_assistant/features/assistant/providers/goal_contribution_ask_provider.dart';
import 'package:portfolio_assistant/features/ai_consent/view/ai_consent_sheet.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_openai_service.dart';
import 'package:portfolio_assistant/features/assistant/services/chat_dictation.dart';
import 'package:portfolio_assistant/features/assistant/states/assistant_state.dart';
import 'package:portfolio_assistant/features/assistant/utils/porty_answer_tone.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_advice_footer.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_composer_field.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_error_banner.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_quiet_notice.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/streaming_typewriter.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_market_taste_notice.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_quota_nudge.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/assistant_starter_suggestions.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/message_appear_fade.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/portfolio_qa_assistant_surface.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/portfolio_qa_chat_bubble.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/report_answer_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_header.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_mood.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/turn_activity.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/top_edge_fade.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/notifications/nav/notifications_router.dart';
import 'package:portfolio_assistant/features/notifications/view/push_permission_sheet.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/core/base_stateful_widget.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/flows/position/nav/position_nav.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fade_slide_in.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_topics_provider.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_question_pill.dart';
import 'package:portfolio_assistant/features/assistant/utils/porty_screen_suggestions.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/utils/answer_prose.dart';
import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/action_batch_bar.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/action_batch_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/action_receipt.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/answer_feedback_bar.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/eval_samples_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/assistant/services/episode_recorder.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/goal_contribution_ask_card.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_opening_card.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/view/remember_notice_card.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/porty_opening/providers/porty_opening_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';

/// `true` una vez que el avatar del header hizo su entrada en esta sesión de
/// la app: volver al chat no la repite. Global (no autoDispose) a propósito.
final portyChatEntrancePlayedProvider = StateProvider<bool>((ref) => false);

/// Ícono de cada sugerencia inicial según su tipo de pregunta (ver
/// `AssistantProvider.chipKeys`).
const _starterIcons = <String, IconData>{
  'portfolio_qa_chip_today': Icons.pie_chart_outline_rounded,
  'assistant_chip_diversified': Icons.donut_large_rounded,
  'assistant_chip_best_position': Icons.trending_up_rounded,
  'portfolio_qa_chip_risk': Icons.shield_outlined,
  'assistant_explore_chip_compare': Icons.show_chart_rounded,
  'assistant_chip_why_moved': Icons.article_outlined,
  'assistant_chip_goal': Icons.flag_outlined,
};

/// Dónde se muestra el chat: la pestaña de Porty, o una hoja sobre la
/// pantalla en la que estaba el usuario (`PortyChatSheet`). Es la misma
/// conversación ([AssistantArgs.session]).
enum AssistantPresentation { tab, sheet }

/// Si hay un chat abierto como hoja: mientras tanto, la pestaña (montada
/// debajo) no abre hojas por su cuenta (paywall), así no salen dos.
final portyChatSheetOpenProvider = StateProvider<bool>((ref) => false);

class AssistantScreen extends StatefulHookConsumerWidget {
  const AssistantScreen({
    super.key,
    this.question,
    this.presentation = AssistantPresentation.tab,
    this.screen,
  });

  /// Pregunta a enviar apenas se abre el chat (o, si la pestaña ya estaba
  /// montada, cuando llega una nueva — ver [didUpdateWidget]).
  final AssistantQuestionRequest? question;

  final AssistantPresentation presentation;

  /// Como hoja: la pantalla de abajo. Sus preguntas van arriba del campo y
  /// lo que se escriba acá viaja con ella (`screen_context`).
  final PortyScreenContext? screen;

  bool get isSheet => presentation == AssistantPresentation.sheet;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends BaseStatefulWidget<AssistantScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  late final AssistantArgs _args;

  /// Para mandar el episodio al cerrar (en `dispose` no se usa `ref`).
  late final AssistantProvider _episodeNotifier;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  // Auto-tipeo de una sugerencia tocada (ver _startAutoType). `_autoTypingText`
  // es lo último que el propio mecanismo escribió — el listener de
  // _textController lo compara contra el valor actual para detectar que el
  // usuario empezó a escribir por su cuenta y cancelar. `_autoTypeGeneration`
  // desambigua entre una corrida cancelada y una nueva que arrancó después.
  bool _isAutoTyping = false;
  String? _autoTypingText;
  int _autoTypeGeneration = 0;

  static const _autoTypeCharDelay = Duration(milliseconds: 22);

  // Scroll durante un turno: la vista se ancla a la PREGUNTA del usuario.
  // Mientras el turno crece (burbuja del usuario, espera, typewriter, widgets
  // que abren su espacio) la vista acompaña el fondo, pero nunca más allá
  // del punto en que la pregunta toca el borde superior: la pregunta queda
  // visible arriba y la respuesta de Porty empieza justo debajo. Si la
  // respuesta supera el viewport, el resto entra abajo y el usuario scrollea.
  //
  // Cada movimiento es un `animateTo` de [_followDuration] (un viaje largo,
  // con su propia duración y curva: ver [_travelCurve]); si el contenido
  // sigue creciendo mientras tanto, al terminar se encadena el siguiente
  // (nunca se reinicia uno a mitad de camino, que se sentía como tirón).
  //
  // El seguimiento se recalcula cada vez que cambia el alto del contenido
  // (`ScrollMetricsNotification`), se corta apenas el usuario arrastra la
  // lista (no se le pisa el scroll) y termina cuando la respuesta terminó
  // su reveal (`PortfolioQaAssistantSurface.onFullyRevealed`) o el turno
  // cerró sin surface (fallback, error, paywall).
  bool _followingTurn = false;
  String? _followSurfaceId;
  String? _questionTileId;
  bool _followScheduled = false;
  bool _animating = false;
  Timer? _finishFollowTimer;
  final _tileKeys = <String, GlobalKey>{};

  /// Alto del fade con que el chat se desvanece contra el header al
  /// scrollear (ver `TopEdgeFade`).
  static const _topFadeExtent = AppDimens.sp20;

  /// Aire entre el borde superior del chat y la pregunta anclada: justo
  /// debajo del fade, así la pregunta nunca queda desvanecida.
  static const _anchorGap = _topFadeExtent;
  /// Ver el `cacheExtent` de la lista: alcanza para cualquier charla.
  static const _measureWholeChat = 1e6;

  static const _followDuration = Duration(milliseconds: 400);
  static const _followCurve = Curves.easeOutCubic;

  /// Un viaje (mandó algo estando scrolleado arriba): dura según la
  /// distancia, entre estos dos, y arranca y frena suave. Antes eran 400 ms
  /// con `easeOutCubic` para cualquier distancia: arrancaba a toda velocidad
  /// y desde lejos se sentía como un tirón.
  static const _travelMin = Duration(milliseconds: 380);
  static const _travelMax = Duration(milliseconds: 900);
  static const _travelCurve = Curves.easeInOutCubic;

  /// Cuánto se alarga por cada pantalla de distancia.
  static const _travelPerViewport = Duration(milliseconds: 160);

  /// Tras el fin del reveal, el footer de avisos todavía abre su espacio
  /// ([RevealTiming.entrance]): la última pasada espera a que termine.
  static const _finishFollowDelay = Duration(milliseconds: 650);

  // Alto del composer flotante (incluye margen y safe area), medido en cada
  // layout; la lista lo usa como padding inferior. Ver `_SizeReporter`.
  double _composerInset = 0;

  // La espera de Porty (placeholder del asistente) se agrega al estado
  // en el mismo instante que el mensaje del usuario — pero visualmente debe
  // esperar a que la burbuja del usuario termine su propio typewriter antes
  // de aparecer. `_waitGateOpen` arranca en `false` en cada envío y se abre
  // desde `PortfolioQaChatBubble.onTypingComplete` de esa burbuja. Como los
  // envíos están serializados (guard de UI + `_sendGuard` del provider),
  // nunca hay más de un turno "pendiente de gate" a la vez.
  bool _waitGateOpen = true;

  // Expresión del avatar del header a lo largo del turno (ver PortyMood):
  // thinking mientras corre el turno, answering desde que la respuesta
  // empieza a tipearse hasta que termina el texto, y después answered o
  // idle según si muestra pérdidas; error si el turno no dio respuesta.
  final _mood = PortyMood();
  late final ValueListenable<TurnActivity> _activity;

  /// Surface (placeholder → respuesta) del turno en curso.
  String? _turnSurfaceId;

  /// Surface del turno en curso que está tipeándose (la única cuyo fin de
  /// texto mueve al avatar).
  String? _speakingSurfaceId;

  /// La respuesta del turno ya apareció (o el turno falló): un cambio
  /// tardío de actividad no vuelve a poner a Porty a pensar.
  bool _answerShown = false;

  late final bool _playEntrance = !ref.read(portyChatEntrancePlayedProvider);

  // See HomeScreen: this tab stays mounted alongside Home and Settings in
  // the shell's IndexedStack, so AppShell owns the single subscription.
  @override
  bool get subscribesToGlobalEvents => false;

  @override
  void initState() {
    _args = AssistantArgs.session;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _pulseAnimation = TweenSequence<double>([
      TweenSequenceItem(
        weight: 45,
        tween: Tween(
          begin: 1.0,
          end: 1.08,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
      ),
      TweenSequenceItem(
        weight: 55,
        tween: Tween(
          begin: 1.08,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
      ),
    ]).animate(_pulseController);
    _textController.addListener(_handleTextChanged);
    super.initState();
    _episodeNotifier = ref.read(assistantProvider(_args).notifier);
    WidgetsBinding.instance.addObserver(this);
    _activity =
        ref.read(assistantProvider(_args).notifier).activity
          ..addListener(_handleActivity);
    // La conversación es la de la sesión: la pregunta con la que se abrió
    // entra como una de afuera (si todavía no está lista, la toma
    // `bootstrap`).
    if (widget.question case final q?) {
      ref
          .read(assistantProvider(_args).notifier)
          .askFromOutside(
            q.question,
            screen: q.screen,
            origin: q.origin,
          );
    }
    if (_playEntrance) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(portyChatEntrancePlayedProvider.notifier).state = true;
        }
      });
    }
    runAfterPostFrameCallback(
      () => ref.read(assistantProvider(_args).notifier).bootstrap(),
    );
    // Para ofrecer retomar la última charla: ya, no al final de `bootstrap`
    // (las sugerencias esperan este dato).
    runAfterPostFrameCallback(
      () => unawaited(ref.read(portyTopicsProvider.notifier).ensureLoaded()),
    );
    runAfterPostFrameCallback(_logChatOpened);
    // La pregunta pudo salir justo antes de abrir (`PortyChatSheet`).
    runAfterPostFrameCallback(_askAiConsent);
    if (widget.isSheet) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openAtLatest());
    }
  }

  /// Como hoja, la lista es nueva y arrancaría en el saludo: se abre en lo
  /// último. Si la pregunta salió justo antes de abrir (con `question`), el
  /// turno ya empezó y nadie lo vio empezar: se sigue desde acá.
  void _openAtLatest() {
    if (!mounted) return;
    final messages = ref.read(assistantProvider(_args)).messages;
    final last = messages.lastOrNull;
    if (last != null && last.isStreaming && last.surfaceId != null) {
      final questionIndex = messages.length - 2;
      final question = questionIndex >= 0 ? messages[questionIndex] : null;
      _followTurn(
        last.surfaceId!,
        question?.role == PortfolioQaRole.user
            ? _tileIdOf(question!, questionIndex)
            : null,
      );
      return;
    }
    _jumpToBottom();
  }

  /// Al fondo, frame a frame hasta que el alto deja de cambiar (la lista
  /// arma sus filas a medida que bajan y el `maxScrollExtent` crece).
  void _jumpToBottom([int pass = 0]) {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    final bottom = position.maxScrollExtent;
    if ((position.pixels - bottom).abs() >= 1) position.jumpTo(bottom);
    if (pass >= 8) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.position.maxScrollExtent != bottom) {
        _jumpToBottom(pass + 1);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  // La pestaña de Porty queda montada en el shell: una pregunta tocada desde
  // otra pantalla con el chat ya abierto llega acá, no a `initState`.
  @override
  void didUpdateWidget(AssistantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final request = widget.question;
    if (request == null || identical(request, oldWidget.question)) return;
    // Fuera del build: enviar cambia el estado del provider en el acto.
    runAfterPostFrameCallback(() {
      if (!mounted) return;
      ref
          .read(assistantProvider(_args).notifier)
          .askFromOutside(
            request.question,
            screen: request.screen,
            origin: request.origin,
          );
    });
  }

  /// `chat_opened`: se abrió el chat y si había tarjeta de apertura. Nunca
  /// frena nada.
  Future<void> _logChatOpened() async {
    var hadOpener = false;
    try {
      final opening = await ref
          .read(portyOpeningProvider.future)
          .timeout(const Duration(seconds: 5));
      hadOpener = opening != null;
    } catch (_) {}
    if (!mounted) return;
    ref.read(productEventsProvider).log(ProductEvent.chatOpened, {
      'source': widget.isSheet ? 'sheet' : 'tab',
      'had_opener': hadOpener,
    });
  }

  // La app pasó a segundo plano con el chat abierto: se manda el episodio
  // (si hay turnos nuevos y el aviso está reconocido).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(_episodeNotifier.flushEpisode(EpisodeFlushReason.paused));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // El usuario salió del chat (cerró la hoja o se desmontó la pantalla).
    unawaited(_episodeNotifier.flushEpisode(EpisodeFlushReason.closed));
    _activity.removeListener(_handleActivity);
    _mood.dispose();
    _finishFollowTimer?.cancel();
    _startersDeadline?.cancel();
    _textController.removeListener(_handleTextChanged);
    _pulseController.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleActivity() {
    if (!_activity.value.isIdle && !_answerShown) _mood.working();
  }

  /// La respuesta del turno empezó a revelarse (la surface dejó de estar en
  /// streaming): Porty habla hasta que termina el texto.
  void _startSpeaking(String surfaceId) {
    _answerShown = true;
    _speakingSurfaceId = surfaceId;
    _mood.speaking();
  }

  /// Terminó el texto de [surfaceId] (o, si no tenía texto, su reveal).
  void _finishSpeaking(AssistantOpenAiService service, String surfaceId) {
    if (surfaceId != _speakingSurfaceId) return;
    _speakingSurfaceId = null;
    final definition = service.controller.contextFor(surfaceId).definition;
    _mood.doneSpeaking(goodNews: !PortyAnswerTone.showsLoss(definition.value));
  }

  /// Sigue el turno en el estado del chat para el avatar del header. El
  /// orden de los cambios no es fijo (el turno puede cerrarse un instante
  /// antes o después de que su respuesta deje de estar en streaming), así
  /// que se sigue la surface del turno por id:
  /// - aparece la respuesta → answering (hasta que termina el texto);
  /// - cae a texto, aviso de tope diario, error o tope de consultas → error;
  /// - el turno cierra sin respuesta ni error (p. ej. paywall de un pedido
  ///   fuera del plan) → idle.
  void _updateMood(AssistantState? previous, AssistantState next) {
    if (previous?.isWaiting != true && next.isWaiting) {
      _answerShown = false;
      _turnSurfaceId = null;
      _speakingSurfaceId = null;
    }
    final last = next.messages.lastOrNull;
    if (next.isWaiting &&
        _turnSurfaceId == null &&
        last != null &&
        last.isStreaming) {
      _turnSurfaceId = last.surfaceId;
    }
    if (_answerShown) return;

    final turn =
        _turnSurfaceId == null
            ? null
            : next.messages
                .where((m) => m.surfaceId == _turnSurfaceId)
                .lastOrNull;
    final failed =
        (next.error != null && previous?.error == null) ||
        (next.paywallReason == PaywallReason.quotaExceeded &&
            previous?.paywallReason != PaywallReason.quotaExceeded) ||
        (turn != null && (turn.isFallback || turn.notice != null));
    if (failed) {
      _answerShown = true;
      _speakingSurfaceId = null;
      _mood.failed();
    } else if (turn != null &&
        turn.isGenUiSurface &&
        !turn.isStreaming &&
        !turn.hasRevealed) {
      _startSpeaking(turn.surfaceId!);
    } else if (!next.isWaiting && (turn == null || !turn.isStreaming)) {
      // Cerró sin nada que mostrar.
      _answerShown = true;
      _mood.rest();
    }
  }

  void _handleTextChanged() {
    if (!_isAutoTyping) return;
    if (_textController.text != _autoTypingText) {
      // El usuario escribió o borró algo distinto de lo que el auto-tipeo
      // puso — se cancela ahí mismo, su texto queda como está.
      _autoTypeGeneration++;
      setState(() {
        _isAutoTyping = false;
        _autoTypingText = null;
      });
    }
  }

  /// Arranca el seguimiento del turno de [surfaceId], anclado a la
  /// pregunta [questionTileId] (id de fila, ver [_tileIdOf]).
  void _followTurn(String surfaceId, String? questionTileId) {
    _finishFollowTimer?.cancel();
    _followingTurn = true;
    _followSurfaceId = surfaceId;
    _questionTileId = questionTileId;
    _scheduleFollow();
  }

  /// Última pasada un toque después de que la respuesta terminó (el footer
  /// de avisos entra recién ahí) y fin del seguimiento.
  void _finishFollowing() {
    if (!_followingTurn) return;
    _finishFollowTimer?.cancel();
    _finishFollowTimer = Timer(_finishFollowDelay, () {
      if (!mounted) return;
      _scheduleFollow(last: true);
    });
  }

  void _stopFollowing() {
    _finishFollowTimer?.cancel();
    _followingTurn = false;
  }

  /// Una sola pasada por frame, después del layout (las posiciones y el
  /// `maxScrollExtent` ya son los finales de ese frame).
  void _scheduleFollow({bool last = false}) {
    if (!_followingTurn) return;
    if (last) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _followNow();
        _followingTurn = false;
      });
      WidgetsBinding.instance.scheduleFrame();
      return;
    }
    if (_followScheduled) return;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (mounted) _followNow();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _followNow() {
    if (!_followingTurn || !_scrollController.hasClients || _animating) {
      return;
    }
    final position = _scrollController.position;
    var target = position.maxScrollExtent;
    // Si la pregunta todavía no está montada (quedó lejos, abajo, fuera del
    // cache del ListView: el usuario estaba scrolleado arriba o la
    // respuesta anterior era larga), se va al fondo — donde está — y en la
    // próxima pasada ya se puede medir.
    final questionId = _questionTileId;
    final anchor = questionId == null ? null : _tileOffset(questionId);
    if (anchor != null) target = math.min(target, anchor);
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;

    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(target);
      return;
    }

    final viewport = position.viewportDimension;
    final distance = (target - position.pixels).abs();
    // Un paso chico (la respuesta crece) sigue como siempre; un viaje,
    // con su duración y una curva que acelera y frena.
    final travel = viewport > 0 && distance > viewport * 0.5;
    final duration =
        travel
            ? Duration(
              milliseconds: (_travelMin.inMilliseconds +
                      distance / viewport * _travelPerViewport.inMilliseconds)
                  .clamp(
                    _travelMin.inMilliseconds.toDouble(),
                    _travelMax.inMilliseconds.toDouble(),
                  )
                  .round(),
            )
            : _followDuration;
    _animating = true;
    position
        .animateTo(
          target,
          duration: duration,
          curve: travel ? _travelCurve : _followCurve,
        )
        .whenComplete(() {
          _animating = false;
          // El contenido pudo seguir creciendo durante la animación.
          if (mounted) _scheduleFollow();
        });
  }

  /// Offset de scroll que deja la fila [tileId] a [_anchorGap] del borde
  /// superior. `null` si la fila no está montada.
  double? _tileOffset(String tileId) {
    final box = _tileKeys[tileId]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;
    return viewport.getOffsetToReveal(box, 0).offset - _anchorGap;
  }

  /// Id estable de la fila de [message] en la posición [index]: el
  /// `surfaceId` para una respuesta; índice + hash del texto para un
  /// mensaje de usuario (dos mensajes con el mismo texto — p. ej. la misma
  /// sugerencia enviada dos veces — antes colisionaban solo con el hash).
  static String _tileIdOf(PortfolioQaMessage message, int index) =>
      message.surfaceId ?? 'user_${index}_${message.content.hashCode}';

  bool _handleScrollNotification(Notification notification) {
    final userDragged = switch (notification) {
      ScrollStartNotification(:final dragDetails) => dragDetails != null,
      ScrollUpdateNotification(:final dragDetails) => dragDetails != null,
      _ => false,
    };
    if (userDragged) {
      _stopFollowing();
    } else if (notification is ScrollMetricsNotification) {
      // El contenido creció (typewriter, card nueva, footer) o cambió el
      // viewport.
      _scheduleFollow();
    }
    return false;
  }

  /// "Ver planes" de la línea de cuota baja (quedan pocas consultas). Cerrarlo
  /// deja el chat donde estaba; si compra, se refresca la cuota.
  void _openQuotaLowPaywall() {
    SubscriptionPaywallSheet.show(
      context,
      ref,
      reason: PaywallReason.quotaLow,
      source: PaywallSource.quotaSoft,
      onUpgraded: () => ref.read(subscriptionProvider.notifier).refresh(),
    );
  }

  /// "Ver Premium" del aviso de consultas de mercado agotadas. Cerrarlo deja
  /// el chat donde estaba; si compra, se refresca el plan.
  void _openMarketTeaserPaywall() {
    SubscriptionPaywallSheet.show(
      context,
      ref,
      reason: PaywallReason.marketDataLocked,
      source: PaywallSource.chatMarketTeaser,
      lockedFeature: PlanFeature.marketData,
      onUpgraded: () => ref.read(subscriptionProvider.notifier).refresh(),
    );
  }

  /// Swap limpio: se limpia el input y el mensaje pasa a existir en el
  /// estado — sin desplazamiento espacial, `MessageAppearFade` en la lista
  /// se encarga del fade corto de entrada. Ambos triggers (sugerencia
  /// auto-tipeada y envío manual) pasan por acá, así se ven consistentes.
  /// La burbuja del usuario se revela con su propio typewriter (ver
  /// `PortfolioQaChatBubble`) — la espera de Porty queda cerrada
  /// (`_waitGateOpen = false`) hasta que ese typewriter avisa que terminó.
  /// Paywall de Gold pedido desde una card (bloque bloqueado, chip con
  /// candado, "Conocer Gold" del análisis de cortesía). Cerrarlo deja el
  /// chat donde estaba (la hoja no toca el scroll). Si compra, la card de
  /// donde vino se completa en el lugar ([AssistantProvider.unlockGoldData]).
  void _openGoldPaywall(AssistantProvider notifier, QaPaywallRequest request) {
    final surfaceId = request.surfaceId;
    final ticker = request.ticker;
    final feature = request.feature;
    SubscriptionPaywallSheet.show(
      context,
      ref,
      // Noticias de lo que tiene: es de Premium, no de Gold.
      reason:
          feature == PlanFeature.heldNews
              ? PaywallReason.heldNews
              : PaywallReason.goldRequired,
      source: request.source,
      lockedFeature: feature,
      preview: request.preview,
      onUpgraded:
          surfaceId == null || ticker == null
              ? null
              : () => notifier.unlockGoldData(surfaceId, ticker),
    );
  }

  /// Como hoja: ya se preguntó algo desde acá (las preguntas de la pantalla
  /// dejan de mostrarse).
  bool _askedFromSheet = false;

  bool _awaitingService = false;

  /// Espera a que `AssistantProvider` termine de preparar la conversación
  /// (ver `bootstrap`). `false` si la pantalla se cerró o no llegó a estar.
  Future<bool> _waitForService(AssistantProvider notifier) async {
    final ready = Completer<void>();
    final sub = ref.listenManual(
      assistantProvider(_args).select((s) => s.isServiceReady),
      (_, isReady) {
        if (isReady && !ready.isCompleted) ready.complete();
      },
      fireImmediately: true,
    );
    try {
      await ready.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      // Sigue abajo: sin servicio no se manda.
    } finally {
      sub.close();
    }
    return mounted && notifier.service != null;
  }

  bool _askingAiConsent = false;

  /// Pide el permiso de OpenAI para la pregunta que quedó esperando. Con el
  /// chat abierto como hoja lo muestra la hoja, no la pestaña de abajo.
  Future<void> _askAiConsent() async {
    if (!mounted ||
        _askingAiConsent ||
        ref.read(assistantProvider(_args)).awaitingAiConsent == null ||
        widget.isSheet != ref.read(portyChatSheetOpenProvider)) {
      return;
    }
    final notifier = ref.read(assistantProvider(_args).notifier);
    _askingAiConsent = true;
    await AiConsentSheet.ensure(context, ref);
    _askingAiConsent = false;
    if (!notifier.mounted) return;
    final typed = notifier.resolveAiConsent();
    if (mounted && typed != null && _textController.text.isEmpty) {
      _textController.text = typed;
    }
  }

  Future<void> _submitMessage(
    AssistantProvider notifier,
    String text, {
    bool suggested = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    // Sugerencias, mic y envío se ven habilitados desde el primer cuadro;
    // si el usuario se adelanta a que termine de prepararse la
    // conversación, el envío espera a que esté lista.
    if (notifier.service == null) {
      if (_awaitingService) return;
      _awaitingService = true;
      try {
        if (!await _waitForService(notifier)) return;
      } finally {
        _awaitingService = false;
      }
    }
    if (widget.isSheet) {
      notifier.useScreenForNextQuestion(widget.screen);
      if (!_askedFromSheet) setState(() => _askedFromSheet = true);
    }
    // Un resultado tardío del dictado no puede volver a llenar el campo.
    unawaited(ref.read(chatDictationProvider).cancel());
    _textController.clear();
    setState(() => _waitGateOpen = false);
    await notifier.submitMessage(trimmed, suggested: suggested);
  }

  // ------------------------------------------------ hoja de acciones (F2)

  /// Abre la hoja con las propuestas pendientes de [batch] y ejecuta lo que
  /// el usuario deje marcado.
  Future<void> _reviewBatch(
    AssistantProvider notifier,
    ActionBatch batch,
  ) async {
    final progress = ref.read(assistantProvider(_args)).actionProgress;
    final lines = [
      for (final item in batch.items)
        if (item.line != BatchLine.outsideSheet &&
            progress(item.proposal.id).status == ActionProposalStatus.pending)
          BatchSheetLine.of(item),
    ];
    final drafts = await ActionBatchSheet.show(context, lines: lines);
    if (drafts == null || drafts.isEmpty || !mounted) return;
    await notifier.executeBatch(batch.id, drafts);
    if (!mounted) return;
    final after = ref.read(assistantProvider(_args));
    final done = [
      for (final d in drafts)
        if (after.actionProgress(d.proposalId).status ==
            ActionProposalStatus.done)
          d,
    ];
    // El idioma necesita el contexto de la pantalla.
    for (final d in done) {
      final language = d.manageTarget.changes[AppSettingKeys.language];
      if (language is String) {
        await context.setLocale(
          language == 'en'
              ? const Locale('en', 'US')
              : const Locale('es', 'ES'),
        );
      }
    }
    if (!mounted || !done.any((d) => d.kind == ActionKind.alert)) return;
    await PushPermissionSheet.maybeShow(
      context,
      ref,
      reason: PushPromptReason.priceAlert,
    );
  }

  // ------------------------------------------- feedback por respuesta (F5a)

  /// Turnos con una muestra en camino: dos toques seguidos mandan una.
  final _sendingSamples = <String>{};

  /// Al elegir el motivo de "No era eso", la pregunta y la prosa de la
  /// respuesta van al equipo, ya sin datos personales. El aviso está arriba
  /// de los motivos y "Deshacer" la borra. Si no se puede subir no se
  /// interrumpe al usuario: la calificación y el motivo ya se registraron.
  Future<void> _sendSample(
    AssistantProvider notifier,
    PortfolioQaMessage message,
    int index,
  ) async {
    final surfaceId = message.surfaceId;
    final turnId = message.turnId;
    final service = notifier.service;
    if (surfaceId == null || turnId == null || service == null) return;
    final state = ref.read(assistantProvider(_args));
    final choice = state.feedback[turnId];
    if (choice == null || choice.sampleSent) return;
    final messages = state.messages;
    final asked =
        index > 0 && messages[index - 1].role == PortfolioQaRole.user
            ? messages[index - 1].content
            : '';
    final answer = PortyPiiScrubber.clean(
      AnswerProse.of(service.controller.contextFor(surfaceId).definition.value),
    );
    if (answer.isEmpty || !_sendingSamples.add(turnId)) return;
    try {
      await ref
          .read(evalSamplesProvider.notifier)
          .submit(
            PortyEvalSampleDraft(
              question: PortyPiiScrubber.clean(asked),
              answer: answer,
              turnId: turnId,
              language: AppLanguage.detect(answer),
              reason: choice.reason?.wire,
              tools: [
                for (final c
                    in service.evidenceListenable(surfaceId).value.turnCalls)
                  {'name': c.name, 'status': c.status},
              ],
              consentedAt: DateTime.now(),
            ),
          );
      notifier.markSampleSent(turnId);
    } catch (_) {
      // Sin red o con el tope del día: queda solo el motivo.
    } finally {
      _sendingSamples.remove(turnId);
    }
  }

  Future<void> _undoSample(AssistantProvider notifier, String turnId) async {
    final samples = ref.read(evalSamplesProvider.notifier);
    final alerts = ref.read(alertProvider.notifier);
    try {
      await samples.removeTurn(turnId);
      notifier.markSampleSent(turnId, sent: false);
    } catch (_) {
      alerts.showError(message: 'sent_samples_error'.tr());
    }
  }

  /// Lo que va debajo de una respuesta final y no es del catálogo: la barra
  /// de varias acciones, el recibo y el "Útil" / "No era eso".
  List<Widget> _answerExtras(
    AssistantProvider notifier,
    PortfolioQaMessage message,
    int index,
  ) {
    final surfaceId = message.surfaceId;
    if (surfaceId == null || !message.hasRevealed) return const [];
    final state = ref.watch(assistantProvider(_args));
    final batch = state.batchOf(surfaceId);
    final turnId = message.turnId;
    final allowSample = !message.dataCards.any((c) => c is ImportOfferCard);
    return [
      for (final card in message.dataCards)
        PortyDataCardView(
          card: card,
          onAsk: (q) => _submitMessage(notifier, q, suggested: true),
          askEnabled: !state.isWaiting,
          heldTickers: ref.read(goalHoldingsProvider).keys,
          onImportStarted: notifier.logImportStarted,
          onImportFinished:
              (o) => notifier.importFinished(
                saved: o?.saved ?? 0,
                capped: o?.capped ?? false,
                max: o?.max,
              ),
        ),
      if (batch != null && batch.showsBar(state.actionProgress))
        ActionBatchBar(
          count: batch.openSheetItems(state.actionProgress).length,
          onReview: () => _reviewBatch(notifier, batch),
        ),
      if (batch != null && batch.outcomes.isNotEmpty)
        ActionReceipt(batch: batch, progressOf: state.actionProgress),
      if (turnId != null &&
          (ref.watch(portyAnswerFeedbackEnabledProvider).valueOrNull ?? false))
        AnswerFeedbackBar(
          choice: state.feedback[turnId],
          onRate: (r) => notifier.rateAnswer(turnId, r),
          onReason: (reason) {
            notifier.rateAnswer(
              turnId,
              AnswerFeedbackRating.notIt,
              reason: reason,
            );
            if (allowSample) unawaited(_sendSample(notifier, message, index));
          },
          onUndoSample: () => _undoSample(notifier, turnId),
          allowSample: allowSample,
        ),
    ];
  }

  /// "Guardar en Metas" desde la card del plan: directo, sin el modelo.
  /// La meta guardada que nombra una card `QaGoalStatus`, con su progreso
  /// de hoy: activa primero, si no cualquiera con ese nombre.
  ({UserGoal goal, GoalProgress progress})? _goalStatus(
    WidgetRef ref,
    String label,
  ) {
    final goals = ref.read(goalsProvider);
    final key = label.trim().toLowerCase();
    final goal =
        goals.activeByLabel(label) ??
        goals.goals
            .where((g) => g.label.trim().toLowerCase() == key)
            .firstOrNull;
    if (goal == null) return null;
    final holdings = GoalShares.holdingsFor(
      goal,
      goals.goals,
      ref.read(goalHoldingsProvider),
    );
    return (
      goal: goal,
      progress: GoalProgress.of(goal, DateTime.now(), holdings: holdings),
    );
  }

  Future<UserGoal?> _saveGoal(GoalDraft draft) async {
    try {
      final goal = await ref.read(goalsProvider.notifier).save(draft);
      ref.read(alertProvider.notifier).showSuccess(message: 'goal_saved'.tr());
      return goal;
    } on GoalLimitReached {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'goal_limit_reached'.tr());
    } catch (e, stack) {
      // El cartel es genérico: el motivo real queda en la consola.
      debugPrint('[Goals/save] failed: $e\n$stack');
      ref.read(alertProvider.notifier).showError(message: 'goal_error'.tr());
    }
    return null;
  }

  /// Mic del composer: empieza o termina el dictado. Lo dictado se suma a
  /// lo que ya estaba escrito y queda en el campo para revisar y enviar.
  Future<void> _toggleDictation() async {
    final dictation = ref.read(chatDictationProvider);
    if (dictation.isListening) {
      await dictation.stop();
      return;
    }
    final current = _textController.text.trim();
    final prefix = current.isEmpty ? '' : '$current ';
    final failure = await dictation.start(
      languageCode: context.locale.languageCode,
      onText: (words) {
        if (!mounted) return;
        final text = '$prefix$words';
        _textController.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      },
    );
    if (!mounted || failure == null) return;
    ref
        .read(alertProvider.notifier)
        .showError(
          message:
              failure == DictationFailure.permission
                  ? 'assistant_mic_permission'.tr()
                  : 'assistant_mic_unavailable'.tr(),
        );
  }

  /// Escribe [suggestion] en el input carácter por carácter, simulando que
  /// alguien la tipea. Se cancela sola (ver `_handleTextChanged`) si el
  /// usuario escribe algo distinto mientras tanto. Al completarse, pulsa el
  /// botón de enviar y dispara el mismo `_submitMessage` que un envío
  /// manual.
  Future<void> _startAutoType(
    AssistantProvider notifier,
    String suggestion,
  ) async {
    if (_isAutoTyping || ref.read(assistantProvider(_args)).isWaiting) return;

    final generation = ++_autoTypeGeneration;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() => _isAutoTyping = true);

    if (reduceMotion) {
      _autoTypingText = suggestion;
      _textController.value = TextEditingValue(
        text: suggestion,
        selection: TextSelection.collapsed(offset: suggestion.length),
      );
    } else {
      for (var i = 1; i <= suggestion.length; i++) {
        await Future.delayed(_autoTypeCharDelay);
        if (generation != _autoTypeGeneration || !mounted) return;
        final partial = suggestion.substring(0, i);
        _autoTypingText = partial;
        _textController.value = TextEditingValue(
          text: partial,
          selection: TextSelection.collapsed(offset: partial.length),
        );
      }
    }

    if (generation != _autoTypeGeneration || !mounted) return;
    await _pulseSendButton();
    if (generation != _autoTypeGeneration || !mounted) return;

    _autoTypingText = null;
    setState(() => _isAutoTyping = false);
    await _submitMessage(notifier, suggestion, suggested: true);
  }

  Future<void> _pulseSendButton() async {
    if (MediaQuery.disableAnimationsOf(context)) return;
    await _pulseController.forward(from: 0);
  }

  void _openWaitGate() {
    if (!mounted || _waitGateOpen) return;
    setState(() => _waitGateOpen = true);
  }

  // Guard para no re-programar el post-frame callback de abajo en cada
  // rebuild mientras la intro sigue visible y todavía no se marcó revelada.
  bool _introRevealScheduled = false;

  /// Lo máximo que el chat vacío espera los datos de sus sugerencias.
  static const _startersMaxWait = Duration(milliseconds: 1500);
  Timer? _startersDeadline;
  bool _startersTimedOut = false;

  /// Qué lleva el chat vacío además de las sugerencias fijas. Se decide una
  /// sola vez, con los datos ya cargados (o al vencer [_startersMaxWait]):
  /// antes se mostraban las fijas y, al llegar la última charla o la
  /// apertura, la lista cambiaba a la vista del usuario.
  ({bool opening, bool goalAsk, String? resumeTicker})? _starters;

  /// `null` mientras falta algo. Una charla la reinicia: al borrarla, el chat
  /// vacío decide de nuevo.
  ({bool opening, bool goalAsk, String? resumeTicker})? _decideStarters({
    required bool emptyChat,
    required AssistantProvider notifier,
    required bool subscriptionLoading,
    required AsyncValue<PortyOpening?> opening,
    required AsyncValue<GoalContributionAsk?>? goalAsk,
    required PortyTopicsState topics,
  }) {
    if (!emptyChat) {
      _startersDeadline?.cancel();
      _startersDeadline = null;
      _startersTimedOut = false;
      return _starters = null;
    }
    if (_starters != null) return _starters;
    final loading =
        subscriptionLoading ||
        opening.isLoading ||
        !topics.loaded ||
        (goalAsk?.isLoading ?? false);
    if (loading && !_startersTimedOut) {
      _startersDeadline ??= Timer(_startersMaxWait, () {
        if (mounted) setState(() => _startersTimedOut = true);
      });
      return null;
    }
    _startersDeadline?.cancel();
    final hasOpening = opening.valueOrNull != null;
    return _starters = (
      opening: hasOpening,
      goalAsk: goalAsk?.valueOrNull != null,
      // La apertura (F3) reemplaza a "retomar la última charla" cuando hay.
      resumeTicker:
          hasOpening ? null : notifier.resumeTopic(topics.topics)?.ticker,
    );
  }

  @override
  Widget buildView(BuildContext context) {
    final state = ref.watch(assistantProvider(_args));
    final notifier = ref.read(assistantProvider(_args).notifier);
    final service = notifier.service;
    final subscription = ref.watch(subscriptionProvider);
    final dictation = ref.watch(chatDictationProvider);

    ref.listen(assistantProvider(_args), (previous, next) {
      final prevLast = previous?.messages.lastOrNull;
      final nextLast = next.messages.lastOrNull;

      _updateMood(previous, next);
      // Terminó de preparar la conversación (ver AssistantProvider.bootstrap,
      // que pone a Porty a pensar mientras tanto).
      if (previous?.isServiceReady == false &&
          next.isServiceReady &&
          !next.isWaiting) {
        _mood.rest();
      }

      // Turno nuevo (envío manual, sugerencia o pregunta inicial): aparece
      // el placeholder en streaming, justo después de la pregunta.
      final turnStarted =
          nextLast != null &&
          nextLast.isStreaming &&
          nextLast.surfaceId != prevLast?.surfaceId;
      if (turnStarted) {
        final questionIndex = next.messages.length - 2;
        final question =
            questionIndex >= 0 ? next.messages[questionIndex] : null;
        _followTurn(
          nextLast.surfaceId!,
          question?.role == PortfolioQaRole.user
              ? _tileIdOf(question!, questionIndex)
              : null,
        );
      } else if (previous?.messages.length != next.messages.length) {
        _scheduleFollow();
      }

      // El turno cerró sin una surface que todavía se esté revelando
      // (fallback de texto, error de conexión, paywall): nadie va a llamar
      // a `onFullyRevealed`, así que el seguimiento se cierra acá.
      if (previous?.isWaiting == true && !next.isWaiting) {
        final revealing =
            nextLast != null &&
            nextLast.isGenUiSurface &&
            !nextLast.hasRevealed;
        if (!revealing) _finishFollowing();
      }

      if (next.awaitingAiConsent != null &&
          previous?.awaitingAiConsent == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _askAiConsent());
      }

      final reason = next.paywallReason;
      // Con el chat abierto como hoja, la hoja lo muestra: la pestaña no.
      final sheetOpen = ref.read(portyChatSheetOpenProvider);
      if (reason != null &&
          reason != previous?.paywallReason &&
          widget.isSheet == sheetOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          SubscriptionPaywallSheet.show(
            context,
            ref,
            reason: reason,
            // Todo lugar que setea el motivo setea el source (lo chequea el
            // assert de AssistantState); el fallback solo evita perder la
            // hoja si alguno nuevo se olvida.
            source: next.paywallSource ?? 'chat_unattributed',
            lockedFeature: next.paywallFeature,
            onUpgraded: () => ref.read(subscriptionProvider.notifier).refresh(),
          ).whenComplete(notifier.clearPaywall);
        });
      }
    });

    final openingAsync = ref.watch(portyOpeningProvider);
    final topics = ref.watch(portyTopicsProvider);
    // B6.2: solo en la apertura, nunca por push.
    final goalAskAsync =
        openingAsync.valueOrNull == null
            ? null
            : ref.watch(goalContributionAskProvider);
    final starters = _decideStarters(
      emptyChat: state.messages.length <= 1,
      notifier: notifier,
      subscriptionLoading: subscription.isLoading,
      opening: openingAsync,
      goalAsk: goalAskAsync,
      topics: topics,
    );
    // Qué se muestra quedó decidido; el contenido es el de ahora (si borró su
    // memoria, no se ofrece retomar nada).
    final opening =
        starters?.opening ?? false ? openingAsync.valueOrNull : null;
    final goalAsk =
        starters?.goalAsk ?? false ? goalAskAsync?.valueOrNull : null;
    final resume =
        topics.topics
            .where((t) => t.ticker == starters?.resumeTicker)
            .firstOrNull;

    // La cascada de saludo + chips solo se muestra una vez (mientras no hay
    // más que el mensaje de bienvenida) — una vez que arrancó, la marcamos
    // revelada para que un desmontaje/remontaje posterior por scroll (ver
    // `AssistantState.introRevealed`) no la vuelva a animar.
    if (starters != null &&
        !state.introRevealed &&
        !_introRevealScheduled) {
      _introRevealScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) notifier.markIntroRevealed();
      });
    }

    final sheetQuestions =
        widget.isSheet && widget.screen != null && !_askedFromSheet
            ? [
              for (final q in PortyScreenSuggestions.forScreen(
                widget.screen!,
                subscription.tier,
              ))
                q.key.tr(namedArgs: q.args),
            ]
            : const <String>[];

    return Scaffold(
      // Como hoja, el fondo y las esquinas son los de la hoja.
      backgroundColor: widget.isSheet ? Colors.transparent : null,
      body: Column(
        children: [
          SafeArea(
            top: !widget.isSheet,
            bottom: false,
            child: PortyHeader(
              activity: notifier.activity,
              // Durante el turno actúa el avatar del mensaje; el del header
              // queda en reposo y lo que cambia es su línea de estado.
              entrance: _playEntrance,
              // Las consultas que quedan se ven en Ajustes (tarjeta del plan),
              // no en el chat.
            ),
          ),
          //const PortfolioQaDisclaimerBanner(),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.pageHorizontal,
                vertical: AppDimens.sp4,
              ),
              child: AssistantErrorBanner(
                message: state.error!,
                onRetry:
                    state.isWaiting || state.lastMessage.isEmpty
                        ? null
                        : notifier.clearErrorAndRetry,
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                TopEdgeFade(
                  controller: _scrollController,
                  extent: _topFadeExtent,
                  child: NotificationListener<Notification>(
                    onNotification: _handleScrollNotification,
                    child: ListView(
                      controller: _scrollController,
                      // Todas las filas medidas, no solo las cercanas: sin
                      // esto el final de la lista era una estimación (el
                      // promedio de lo medido) y, al mandar algo estando
                      // arriba, la animación iba a un final que no existía,
                      // quedaba en blanco y volvía a subir. La charla tiene
                      // un largo acotado y lo que no se ve no se pinta.
                      cacheExtent: _measureWholeChat,
                      // Arrastrar la conversación baja el teclado.
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        AppDimens.pageHorizontal,
                        AppDimens.sp8,
                        AppDimens.pageHorizontal,
                        AppDimens.sp8 + _composerInset,
                      ),
                      children: [
                        // Aviso de primer uso de "Recordar mis charlas": hasta
                        // que se reconoce, no se manda nada.
                        const _RememberNoticeSlot(),
                        for (final (i, m) in state.messages.indexed)
                          // Siempre la misma fila (avatar + texto), también
                          // mientras se prepara la conversación: antes el
                          // saludo salía sin avatar y saltaba al estar listo.
                          MessageAppearFade(
                            skipAnimation: m.hasRevealed,
                            child: _buildMessageTile(
                              notifier,
                              service,
                              m,
                              index: i,
                              waitGateOpen: _waitGateOpen,
                              onUserTypingComplete: () {
                                _openWaitGate();
                                notifier.markUserMessageRevealed(i);
                              },
                            ),
                          ),
                        // Como hoja con preguntas de la pantalla, esas van
                        // arriba del campo en lugar de las de siempre.
                        if (starters != null && sheetQuestions.isEmpty) ...[
                          const SizedBox(height: AppDimens.sp8),
                          if (opening != null) ...[
                            PortyOpeningCard(
                              opening: opening,
                              askEnabled:
                                  !(state.isWaiting || _isAutoTyping),
                              onAsk: (q) => _startAutoType(notifier, q),
                              beforeNavigate:
                                  widget.isSheet
                                      ? () => Navigator.of(context).maybePop()
                                      : null,
                            ),
                            const SizedBox(height: AppDimens.sp12),
                            // Sin pregunta (flag apagado, sin compras nuevas)
                            // no ocupa lugar.
                            if (goalAsk case final ask?) ...[
                              GoalContributionAskCard(
                                key: ValueKey(
                                  'goal_contrib_ask_${ask.candidate.positionId}',
                                ),
                                ask: ask,
                              ),
                              const SizedBox(height: AppDimens.sp12),
                            ],
                          ],
                          FadeSlideIn(
                            skipAnimation: state.introRevealed,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: AppDimens.sp4,
                                bottom: AppDimens.sp8,
                              ),
                              child: Text(
                                'portfolio_qa_chip_intro'.tr(),
                                style: Theme.of(
                                  context,
                                ).textTheme.labelLarge?.copyWith(
                                  color: context.customColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          FadeSlideIn(
                            skipAnimation: state.introRevealed,
                            delay: const Duration(milliseconds: 60),
                            child: AssistantStarterSuggestions(
                              suggestions: [
                                // La última charla primero, en lugar de la
                                // última sugerencia fija (siguen siendo 4).
                                if (resume case final topic?) ...[
                                  (
                                    label: 'assistant_chip_resume'.tr(
                                      namedArgs: {'ticker': topic.ticker},
                                    ),
                                    icon: Icons.history_rounded,
                                  ),
                                  for (final key in notifier.chipKeys.take(
                                    notifier.chipKeys.length - 1,
                                  ))
                                    (
                                      label: key.tr(),
                                      icon:
                                          _starterIcons[key] ??
                                          Icons.chat_bubble_outline_rounded,
                                    ),
                                ] else
                                  for (final key in notifier.chipKeys)
                                    (
                                      label: key.tr(),
                                      icon:
                                          _starterIcons[key] ??
                                          Icons.chat_bubble_outline_rounded,
                                    ),
                              ],
                              onSelected:
                                  state.isWaiting || _isAutoTyping
                                      ? null
                                      : (text) =>
                                          _startAutoType(notifier, text),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // El composer flota sobre la lista (no debajo de ella) para
                // que los mensajes scrolleen por detrás: solo la píldora y el
                // send son opacos, sin franja de fondo alrededor. La lista
                // reserva abajo el alto medido del composer (crece al pasar
                // a multilínea) para que el último mensaje quede visible.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _SizeReporter(
                    onHeightChanged: (h) {
                      if (mounted && h != _composerInset) {
                        setState(() => _composerInset = h);
                      }
                    },
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        // Más aire que el resto de la pantalla (24 vs 20
                        // lateral) para que el composer se lea flotando y no
                        // pegado al borde; ver `input-field-chat` en DESIGN.md.
                        padding: const EdgeInsets.fromLTRB(
                          AppDimens.sp24,
                          AppDimens.sp12,
                          AppDimens.sp24,
                          AppDimens.sp20,
                        ),
                        // El mic y el send cuentan como "dentro" del campo:
                        // tocarlos no baja el teclado (tocar en cualquier
                        // otro lado, sí; ver AssistantComposerField).
                        child: TextFieldTapRegion(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (sheetQuestions.isNotEmpty) ...[
                                _SheetQuestions(
                                  questions: sheetQuestions,
                                  onSelected:
                                      state.isWaiting || _isAutoTyping
                                          ? null
                                          : (q) => _startAutoType(notifier, q),
                                ),
                                const SizedBox(height: AppDimens.sp12),
                              ],
                              Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: AssistantComposerField(
                                  controller: _textController,
                                  hintText: 'portfolio_qa_input_hint'.tr(),
                                  onSubmitted:
                                      state.isWaiting || _isAutoTyping
                                          ? null
                                          : (text) =>
                                              _submitMessage(notifier, text),
                                  enabled: !state.isWaiting,
                                ),
                              ),
                              const SizedBox(width: AppDimens.sp8),
                              AssistantMicButton(
                                listening: dictation.isListening,
                                onTap:
                                    state.isWaiting || _isAutoTyping
                                        ? null
                                        : _toggleDictation,
                              ),
                              const SizedBox(width: AppDimens.sp8),
                              ScaleTransition(
                                scale: _pulseAnimation,
                                child: AssistantSendButton(
                                  onTap:
                                      state.isWaiting || _isAutoTyping
                                          ? null
                                          : () => _submitMessage(
                                            notifier,
                                            _textController.text,
                                          ),
                                ),
                              ),
                            ],
                          ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageTile(
    AssistantProvider notifier,
    AssistantOpenAiService? service,
    PortfolioQaMessage message, {
    required int index,
    required bool waitGateOpen,
    required VoidCallback onUserTypingComplete,
  }) {
    // Key estable: identifica la fila para el ListView a través de todo su
    // ciclo de vida (espera → respuesta), así el AnimatedSwitcher de abajo
    // conserva su estado entre rebuilds en vez de perder la animación. Es
    // una GlobalKey para que el scroll pueda medir la fila (ver
    // `_tileOffset`).
    final stableKey = _tileKeys.putIfAbsent(
      _tileIdOf(message, index),
      GlobalKey.new,
    );

    late final Key contentKey;
    late final Widget content;

    final notice = message.notice;
    if (notice != null) {
      contentKey = const ValueKey('notice');
      content = AssistantQuietNotice(notice: notice);
    } else if (message.isGenUiSurface && message.isStreaming && !waitGateOpen) {
      // El placeholder ya existe en el estado (se agrega junto con el
      // mensaje del usuario), pero visualmente espera a que la burbuja del
      // usuario termine su propio typewriter antes de mostrar a Porty esperando.
      contentKey = const ValueKey('gated');
      content = const SizedBox.shrink();
    } else if (message.isGenUiSurface && message.isStreaming) {
      // Mientras Porty piensa, la fila es solo su avatar (pulsando, ver
      // _MessageAvatar): el lugar exacto donde va a empezar la respuesta.
      // Con streaming, ahí mismo aparece su texto mientras lo escribe; las
      // cards llegan con la respuesta completa.
      contentKey = const ValueKey('thinking');
      content = ValueListenableBuilder<AnswerPreview?>(
        valueListenable: notifier.preview,
        builder: (context, preview, _) {
          if (preview == null || preview.surfaceId != message.surfaceId) {
            return const SizedBox(height: _MessageAvatar.size);
          }
          // Porty tipea palabra por palabra lo que va llegando, igual que
          // con la respuesta completa; la respuesta final sigue desde donde
          // iba (ver `QaStreamedTextScope`).
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: StreamingTypewriter(
              text: preview.text,
              onWordRevealed: PortyHapticsService.maybeOf(context)?.streamTick,
              onRevealed: (visible) {
                notifier.previewRevealed(preview.surfaceId, visible);
                // La fila crece: el seguimiento del scroll la acompaña.
                _scheduleFollow();
              },
              builder:
                  (context, visible) => AnswerTextBody(
                    text: AnswerTextFormat.normalize(visible),
                    style: PortfolioQaCatalogWidgets.answerTextStyle,
                  ),
            ),
          );
        },
      );
    } else if (message.isGenUiSurface && service != null) {
      contentKey = const ValueKey('surface');
      final surface = QaPlanScope(
        tier: ref.watch(subscriptionProvider).tier,
        weeklyFreeAnalysisAvailable: ref.watch(
          weeklyFreeAnalysisAvailableProvider,
        ),
        heldTickers: {
          for (final v
              in ref.watch(homeProvider).summary?.valuations ?? const [])
            v.position.ticker.toUpperCase(),
        },
        openPaywall: (request) => _openGoldPaywall(notifier, request),
        child: QaGoalScope(
          savedFor: ref.watch(goalsProvider).byPlanKey,
          existingFor: ref.watch(goalsProvider).activeByLabel,
          onSave: _saveGoal,
          onOpen: (id) => GoalsRouter.openDetail(context, id),
          editedPlan: notifier.editedPlan,
          onPlanEdited: notifier.editPlan,
          statusFor: (label) => _goalStatus(ref, label),
          child: QaFollowUpScope(
            onFollowUp: (question) => _startAutoType(notifier, question),
            child: QaEvidenceScope(
              lookup: service.evidenceListenable,
              // Confirmar una operación propuesta guarda directo, sin pasar
              // por el modelo (ver `AssistantProvider.executeAction`).
              child: QaActionScope(
                proposals: ref.watch(assistantProvider(_args)).actionProposals,
                batched: ref.watch(assistantProvider(_args)).batchedProposalIds,
                onConfirm: (draft) async {
                  await notifier.executeAction(draft);
                  // El idioma necesita el contexto de la pantalla.
                  final language =
                      draft.manageTarget.changes[AppSettingKeys.language];
                  if (language is String &&
                      mounted &&
                      ref
                              .read(assistantProvider(_args))
                              .actionProgress(draft.proposalId)
                              .status ==
                          ActionProposalStatus.done) {
                    await context.setLocale(
                      language == 'en'
                          ? const Locale('en', 'US')
                          : const Locale('es', 'ES'),
                    );
                  }
                  // Recién creada una alerta: sin permiso no sirve (plan de
                  // push §6, el momento de más intención).
                  if (draft.kind != ActionKind.alert || !mounted) return;
                  final done =
                      ref
                          .read(assistantProvider(_args))
                          .actionProgress(draft.proposalId)
                          .status ==
                      ActionProposalStatus.done;
                  if (!done) return;
                  await PushPermissionSheet.maybeShow(
                    context,
                    ref,
                    reason: PushPromptReason.priceAlert,
                  );
                },
                onCancel: notifier.cancelAction,
                priceOn: notifier.actionPriceOn,
                formOf: notifier.actionFormOf,
                onFormChanged: notifier.saveActionForm,
                onOpenPosition:
                    (ticker) => GotoPositionDetail(
                      ticker: ticker,
                    ).navigate(context: context),
                onOpenClosedPosition:
                    (sale) => GotoClosedPositionDetail.of(
                      sale,
                    ).navigate(context: context),
                onOpenAlerts:
                    () =>
                        context.pushNamed(NotificationsRouter.alertsRouteName),
                onOpenWatchlist:
                    () => context.pushNamed(WatchlistRouter.routeName),
                onOpenGoal: (id) => GoalsRouter.openDetail(context, id),
                onOpenGoals: () => context.goNamed(GoalsRouter.routeName),
                onOpenAllocation:
                    () => context.pushNamed(AllocationRouter.routeName),
                onOpenSettings:
                    ({required bool notifications}) =>
                        notifications
                            ? context.pushNamed(
                              NotificationsRouter.settingsRouteName,
                            )
                            : SettingsRouter.open(context),
                onOpenMemory:
                    () => context.pushNamed(PortyMemoryRouter.routeName),
                onOpenAgenda:
                    () => context.pushNamed(PortyAgentRouter.routeName),
                onOpenBroker:
                    (broker) => context.pushNamed(switch (broker) {
                      'binance' => BinanceRouter.routeName,
                      'snaptrade' => SnaptradeRouter.routeName,
                      _ => EtoroRouter.connectionRouteName,
                    }),
                child: PortyVoiceScope(
                  onDoneSpeaking:
                      message.surfaceId == _speakingSurfaceId
                          ? () => _finishSpeaking(service, message.surfaceId!)
                          : null,
                  child: QaStreamedTextScope(
                    text: notifier.streamedTextFor(message.surfaceId!),
                    child: PortfolioQaAssistantSurface(
                      surfaceId: message.surfaceId!,
                      surfaceContext: service.controller.contextFor(
                        message.surfaceId!,
                      ),
                      startFullyRevealed: message.hasRevealed,
                      onFullyRevealed: () {
                        if (message.surfaceId == _followSurfaceId) {
                          _finishFollowing();
                        }
                        // Respuesta sin texto: deja de hablar al terminar las cards.
                        _finishSpeaking(service, message.surfaceId!);
                        notifier.markRevealed(message.surfaceId!);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Mantener apretada la respuesta abre "reportar" (contenido de IA).
      final reportable = _ReportableAnswer(
        surfaceId: message.surfaceId,
        child: surface,
      );
      // Los avisos fijos (perfil de inversor + disclaimer) entran recién
      // cuando la respuesta terminó su reveal, para no cortar la secuencia.
      final quotaLeft = message.quotaNudgeRemaining;
      final hasMarketTaste = AssistantMarketTasteNotice.hasContent(message);
      final extras = _answerExtras(notifier, message, index);
      content =
          AssistantAdviceFooter.hasContent(message) ||
                  quotaLeft != null ||
                  hasMarketTaste ||
                  extras.isNotEmpty
              ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  reportable,
                  _AdviceFooterEntrance(
                    message: message,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (AssistantAdviceFooter.hasContent(message))
                          AssistantAdviceFooter(message: message),
                        // La de mercado va antes que la de cuota.
                        if (hasMarketTaste)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppDimens.sp12,
                            ),
                            child: AssistantMarketTasteNotice(
                              remaining: message.marketTasteRemaining,
                              teaser: message.marketTeaser,
                              tier: ref.watch(subscriptionProvider).tier,
                              onSeePremium: _openMarketTeaserPaywall,
                            ),
                          ),
                        if (quotaLeft != null)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppDimens.sp12,
                            ),
                            child: AssistantQuotaNudge(
                              remaining: quotaLeft,
                              tier: ref.watch(subscriptionProvider).tier,
                              onSeePlans: _openQuotaLowPaywall,
                            ),
                          ),
                        ...extras,
                      ],
                    ),
                  ),
                ],
              )
              : reportable;
    } else {
      contentKey = const ValueKey('bubble');
      content = PortfolioQaChatBubble(
        message: message,
        onTypingComplete:
            message.role == PortfolioQaRole.user ? onUserTypingComplete : null,
      );
    }

    // Crossfade entre lo que ocupa el lugar de la respuesta (espera →
    // respuesta, aviso o fallback), en vez de un swap instantáneo. Con
    // reduce motion el swap es instantáneo (duración cero).
    Widget fade(Key key, Widget child, {Key? switcherKey}) => AnimatedSwitcher(
      key: switcherKey,
      duration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder:
          (current, previous) => Stack(
            alignment: Alignment.topLeft,
            children: [...previous, if (current != null) current],
          ),
      transitionBuilder:
          (child, animation) =>
              FadeTransition(opacity: animation, child: child),
      child: KeyedSubtree(key: key, child: child),
    );

    if (message.role == PortfolioQaRole.user ||
        contentKey == const ValueKey('gated')) {
      return fade(contentKey, content, switcherKey: stableKey);
    }

    // Porty: su avatar a la izquierda, fijo desde que aparece la fila (el
    // mismo lugar y tamaño que en el mensaje final), y el contenido al lado.
    // El avatar del turno en curso actúa (piensa, habla, sonríe); el resto
    // del historial queda quieto.
    final live =
        message.surfaceId != null && message.surfaceId == _turnSurfaceId;
    final avatar =
        live
            ? ValueListenableBuilder<PortyAvatarState>(
              valueListenable: _mood,
              builder:
                  (context, state, _) =>
                      _MessageAvatar(state: state, animated: true),
            )
            : _MessageAvatar(state: _restingState(service, message));
    // El texto de Porty arranca al lado del avatar (con sangría); las cards
    // de la respuesta van a todo el ancho, por debajo del avatar.
    const indent = _MessageAvatar.size + _MessageAvatar.gap;
    final Widget body;
    if (contentKey == const ValueKey('surface') && service != null) {
      final leading = _leadingComponentType(
        service.controller.contextFor(message.surfaceId!).definition.value,
      );
      body = switch (leading) {
        // La respuesta abre con el texto de Porty: él toma la sangría.
        'QaAnswerText' => QaTextIndentScope(indent: indent, child: content),
        // Respuesta de respaldo (un Text suelto del catálogo base).
        'Text' => Padding(
          padding: const EdgeInsets.only(left: indent),
          child: content,
        ),
        // Abre con una card: arranca debajo del avatar, sin taparlo.
        _ => QaTextIndentScope(
          indent: indent,
          child: Padding(
            padding: const EdgeInsets.only(
              top: _MessageAvatar.size + 8 - _MessageAvatar.textInset,
            ),
            child: content,
          ),
        ),
      };
    } else {
      body = Padding(
        padding: const EdgeInsets.only(left: indent),
        child: content,
      );
    }
    return fade(
      const ValueKey('row'),
      Stack(
        clipBehavior: Clip.none,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _MessageAvatar.size),
            child: Padding(
              // Centra la primera línea del texto con el avatar.
              padding: const EdgeInsets.only(top: _MessageAvatar.textInset),
              child: fade(contentKey, body),
            ),
          ),
          Positioned(left: 0, top: 0, child: avatar),
        ],
      ),
      switcherKey: stableKey,
    );
  }
}

/// El tipo del primer componente de la respuesta (el primer hijo de la
/// `Column` raíz, o la raíz si es un componente suelto).
String? _leadingComponentType(SurfaceDefinition? definition) {
  final root = definition?.components['root'];
  if (root == null) return null;
  if (root.type != 'Column') return root.type;
  final children = root.properties['children'];
  if (children is! List || children.isEmpty) return null;
  return definition!.components['${children.first}']?.type;
}

/// Cómo queda quieto el avatar de una respuesta del historial: sonriendo si
/// respondió bien, apenas triste si trae una mala noticia sobre la cartera,
/// en error si no hubo respuesta (aviso, fallback), en reposo el saludo.
PortyAvatarState _restingState(
  AssistantOpenAiService? service,
  PortfolioQaMessage message,
) {
  if (message.isFallback || message.notice != null) {
    return PortyAvatarState.error;
  }
  final surfaceId = message.surfaceId;
  if (surfaceId == null || service == null || message.isStreaming) {
    return PortyAvatarState.idle;
  }
  final definition = service.controller.contextFor(surfaceId).definition.value;
  return PortyAnswerTone.showsLoss(definition)
      ? PortyAvatarState.concerned
      : PortyAvatarState.answered;
}

/// El avatar de Porty al lado de cada respuesta. Quieto en el historial; en
/// el turno en curso piensa con el pulso del chat ([PortyThinkingStyle.pulse])
/// donde va a empezar la respuesta, habla mientras se tipea y sonríe al
/// terminar (o queda apenas triste si es una mala noticia). La expresión
/// final queda.
class _MessageAvatar extends StatefulWidget {
  const _MessageAvatar({required this.state, this.animated = false});

  final PortyAvatarState state;
  final bool animated;

  static const size = 36.0;
  static const gap = 10.0;

  /// La primera línea del texto (15 px × 1,45 ≈ 22 px) queda centrada con
  /// el cuerpo (centro de la caja, a 18 px).
  static const textInset = 7.0;

  @override
  State<_MessageAvatar> createState() => _MessageAvatarState();
}

class _MessageAvatarState extends State<_MessageAvatar> {
  /// Al terminar (sonrisa, reposo o error), sigue animado lo que tarda en
  /// asentarse (crossfade, saltito, sonrisa, "no") y después queda quieto,
  /// como el resto del historial.
  static const _settle = Duration(milliseconds: 800);

  static bool _acting(PortyAvatarState state) =>
      state == PortyAvatarState.thinking || state == PortyAvatarState.answering;

  late bool _animating = widget.animated && _acting(widget.state);
  Timer? _settleTimer;

  @override
  void didUpdateWidget(_MessageAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = widget.animated && _acting(widget.state);
    if (active) {
      _settleTimer?.cancel();
      _animating = true;
    } else if (_animating && widget.animated) {
      _settleTimer ??= Timer(_settle, () {
        _settleTimer = null;
        if (mounted) setState(() => _animating = false);
      });
    } else {
      _settleTimer?.cancel();
      _settleTimer = null;
      _animating = false;
    }
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: PortyAvatar(
      state: widget.state,
      size: _MessageAvatar.size,
      animated: _animating,
      thinkingStyle: PortyThinkingStyle.pulse,
    ),
  );
}

/// El footer de avisos (y la línea de cuota baja) entra último, cuando la
/// respuesta terminó su reveal: fade simple (sin slide ni escala) mientras
/// abre su espacio, así el final de la lista crece en vez de saltar. Si el
/// mensaje ya estaba revelado al montarse (se reconstruyó el historial),
/// aparece directo.
class _AdviceFooterEntrance extends StatefulWidget {
  const _AdviceFooterEntrance({required this.message, required this.child});

  final PortfolioQaMessage message;
  final Widget child;

  @override
  State<_AdviceFooterEntrance> createState() => _AdviceFooterEntranceState();
}

class _AdviceFooterEntranceState extends State<_AdviceFooterEntrance> {
  late final bool _revealedAtMount = widget.message.hasRevealed;

  @override
  Widget build(BuildContext context) {
    return RevealEntrance(
      active: widget.message.hasRevealed,
      skip: _revealedAtMount,
      slideDistance: 0,
      scaleFrom: 1,
      child: widget.child,
    );
  }
}

/// Reporta el alto de [child] después de cada layout en que cambie.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeightChanged, super.child});

  final ValueChanged<double> onHeightChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onHeightChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) => renderObject.onHeightChanged = onHeightChanged;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeightChanged);

  ValueChanged<double> onHeightChanged;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    // No se puede llamar setState durante layout.
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeightChanged(h));
  }
}

/// Las preguntas de la pantalla de abajo, en una fila que se desliza,
/// arriba del campo (chat como hoja). Desaparecen al preguntar algo.
class _SheetQuestions extends StatelessWidget {
  const _SheetQuestions({required this.questions, required this.onSelected});

  final List<String> questions;

  /// `null` las deshabilita (turno en curso, auto-typing).
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    final onSelected = this.onSelected;
    return SizedBox(
      height: AppDimens.touchTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: questions.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppDimens.sp8),
        itemBuilder:
            (_, i) => AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: onSelected == null ? 0.5 : 1,
              child: PortyQuestionPill(
                question: questions[i],
                onTap: () => onSelected?.call(questions[i]),
              ),
            ),
      ),
    );
  }
}

/// Una respuesta de Porty que se puede reportar manteniéndola apretada
/// (Apple 1.2 y la política de IA generativa de Google). El extracto es el
/// texto que se ve en la respuesta.
class _ReportableAnswer extends ConsumerWidget {
  const _ReportableAnswer({required this.surfaceId, required this.child});

  final String? surfaceId;
  final Widget child;

  static String _visibleText(BuildContext context) {
    final parts = <String>[];
    void visit(Element element) {
      final widget = element.widget;
      if (widget is RichText) {
        final text = widget.text.toPlainText().trim();
        if (text.isNotEmpty) parts.add(text);
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return parts.join('\n');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      onLongPressHint: 'assistant_report_hint'.tr(),
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onLongPress: () {
          PortyHapticsService.maybeOf(context)?.selectionTap();
          ReportAnswerSheet.show(
            context,
            ref,
            surfaceId: surfaceId,
            answer: _visibleText(context),
          );
        },
        child: child,
      ),
    );
  }
}


/// La tarjeta de primer uso de "Recordar mis charlas" (S7): solo con el flag
/// `porty_episodes` prendido y mientras el aviso no esté reconocido. Mientras
/// tanto, el chat no manda nada del resumen (ver `EpisodeRecorder`).
class _RememberNoticeSlot extends ConsumerWidget {
  const _RememberNoticeSlot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(portyEpisodesEnabledProvider).valueOrNull ?? false;
    if (!enabled || !ref.watch(rememberNoticePendingProvider)) {
      return const SizedBox.shrink();
    }
    return const Padding(
      padding: EdgeInsets.only(bottom: AppDimens.sp12),
      child: RememberNoticeCard(),
    );
  }
}
