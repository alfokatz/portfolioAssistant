import 'dart:async';

import 'package:portfolio_assistant/features/genui_core/utils/porty_dashes.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:dartz/dartz.dart' show Either;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:portfolio_assistant/presentation/base/theme/theme_mode_provider.dart';
import 'package:portfolio_assistant/features/weekly_report/providers/weekly_report_controller.dart';
import 'package:portfolio_assistant/features/binance/domain/binance_connection.dart';
import 'package:portfolio_assistant/features/etoro/view/etoro_messages.dart';
import 'package:portfolio_assistant/features/etoro/providers/etoro_connection_provider.dart';
import 'package:portfolio_assistant/features/binance/view/binance_screen.dart'
    show binanceErrorMessage;
import 'package:portfolio_assistant/features/binance/providers/binance_provider.dart';
import 'package:portfolio_assistant/features/snaptrade/domain/snaptrade_connection.dart';
import 'package:portfolio_assistant/features/snaptrade/providers/snaptrade_provider.dart';
import 'package:portfolio_assistant/features/snaptrade/view/snaptrade_screen.dart'
    show snaptradeErrorMessage;
import 'package:portfolio_assistant/features/display_currency/domain/display_currency.dart';
import 'package:portfolio_assistant/features/display_currency/providers/display_currency_provider.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/watchlist/data/watchlist_repository.dart';
import 'package:portfolio_assistant/features/watchlist/providers/watchlist_provider.dart';
import 'package:genui/genui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/use_cases/add_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/close_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/delete_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_closed_positions_use_case.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/goal_projection_builder.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/tools/market_tools.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_messages_provider.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/why_moved_provider.dart';
import 'package:portfolio_assistant/features/statement_import/domain/statement_import_result.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';
import 'package:portfolio_assistant/features/assistant/services/app_settings_gateway.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_undo_executor.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/models/portfolio_qa_message.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_deps.dart';
import 'package:portfolio_assistant/features/assistant/areas/area_specs.dart';
import 'package:portfolio_assistant/features/ai_consent/providers/ai_consent_provider.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_openai_service.dart';
import 'package:portfolio_assistant/features/assistant/states/assistant_state.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/agenda_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';
import 'package:portfolio_assistant/features/assistant/tools/portfolio_tools.dart';
import 'package:portfolio_assistant/features/assistant/data/market_taste/market_taste_repository.dart';
import 'package:portfolio_assistant/features/assistant/tools/market_taste_grant.dart';
import 'package:portfolio_assistant/features/assistant/tools/weekly_free_analysis_grant.dart';
import 'package:portfolio_assistant/features/assistant/utils/assistant_answer_review.dart';
import 'package:portfolio_assistant/features/assistant/utils/answer_sources.dart';
import 'package:portfolio_assistant/features/assistant/utils/answer_stream_preview.dart';
import 'package:portfolio_assistant/features/assistant/utils/assistant_message_sync.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/ai_proxy_client.dart';
import 'package:portfolio_assistant/features/genui_core/utils/gen_ui_error_message.dart';
import 'package:portfolio_assistant/features/genui_core/utils/gen_ui_flow_screen_helpers.dart';
import 'package:portfolio_assistant/features/genui_core/utils/gen_ui_request_tracker.dart';
import 'package:portfolio_assistant/features/genui_core/utils/gen_ui_send_guard.dart';
import 'package:portfolio_assistant/features/genui_core/utils/gen_ui_surface_readiness.dart';
import 'package:portfolio_assistant/features/investor_profile/providers/investor_profile_provider.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution_pace.dart';
import 'package:portfolio_assistant/features/goals/providers/goal_contributions_provider.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/user_memory.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/user_memory_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/assistant/services/quota_nudge_memory.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/providers/weekly_free_analysis_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_topics_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_topic.dart';
import 'package:portfolio_assistant/features/assistant/utils/porty_topics_extractor.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_chat_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/assistant/services/episode_recorder.dart';
import 'package:portfolio_assistant/features/assistant/utils/answer_prose.dart';
import 'package:portfolio_assistant/features/assistant/utils/answer_style.dart';
import 'package:portfolio_assistant/features/assistant/utils/recent_episodes.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_watch_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/features/performance/data/price_performance_repository.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/porty_opening/providers/porty_opening_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un solo chat con Porty. Cada mensaje es un turno de tool calling: el
/// modelo decide qué datos pedir (ver `AssistantToolset`), el plan del
/// usuario se aplica al ejecutar cada tool, y la respuesta final es A2UI
/// que genui renderiza. No hay router ni modos.
class AssistantProvider extends StateNotifier<AssistantState> {
  AssistantProvider({required this.ref, required AssistantArgs args})
    : super(
        AssistantState(
          messages: [
            PortfolioQaMessage(
              role: PortfolioQaRole.assistant,
              content: 'assistant_unified_welcome'.tr(),
            ),
          ],
        ),
      ) {
    if (args.initialQuestion case final q?) {
      _initialQuestion = (text: q, screen: args.initialScreen, origin: null);
    }
  }

  final Ref ref;
  final _sendGuard = GenUiSendGuard();
  final _surfaceIds = <String>[];

  AssistantOpenAiService? _service;
  GenUiConversationSubscription? _subscription;
  AssistantDataSources? _data;

  _OutsideQuestion? _initialQuestion;

  /// Pregunta llegada de afuera mientras corría un turno: sale apenas
  /// termina (ver [askFromOutside]).
  _OutsideQuestion? _queuedQuestion;

  EpisodeRecorder? _episodeRecorder;

  /// Arma el resumen de la charla y decide cuándo mandarlo (F1). Nada sale
  /// del teléfono sin el aviso de "Recordar mis charlas" reconocido.
  @visibleForTesting
  EpisodeRecorder get episodes => _episodeRecorder ??= _buildRecorder();

  EpisodeRecorder _buildRecorder() {
    SharedPreferences? prefs;
    try {
      prefs = ref.read(sharedPreferencesProvider);
    } catch (_) {
      // Sin preferencias (tests de otras pantallas): la pendiente, en memoria.
    }
    return EpisodeRecorder(
      send: (request) => ref.read(portyEpisodesRepositoryProvider).send(request),
      permission: _episodePermission,
      userId: () {
        try {
          return ref.read(supabaseAuthServiceProvider).currentUser?.id;
        } catch (_) {
          return null;
        }
      },
      language: () => AppLanguage.code,
      store: EpisodePendingStore(prefs),
      snapshot: _episodeSnapshot,
      actionStatus:
          (id) => switch (state.actionProgress(id).status) {
            ActionProposalStatus.done => 'confirmed',
            ActionProposalStatus.cancelled => 'cancelled',
            _ => 'pending',
          },
    );
  }

  /// El flag, las preferencias y el aviso de primer uso (S2, S7).
  Future<EpisodePermission> _episodePermission() async {
    try {
      // El resumen también lo escribe OpenAI.
      if (!ref.read(aiConsentProvider).isGranted) {
        return EpisodePermission.blocked;
      }
      var settings = ref.read(portyAgentSettingsProvider);
      if (!settings.loaded) {
        await ref.read(portyAgentSettingsProvider.notifier).load();
        settings = ref.read(portyAgentSettingsProvider);
      }
      if (!settings.loaded || settings.loadFailed) {
        return EpisodePermission.blocked;
      }
      if (!settings.settings.rememberConversations) {
        return EpisodePermission.denied;
      }
      if (!settings.settings.rememberNoticeAcknowledged) {
        return EpisodePermission.blocked;
      }
      return await ref.read(portyEpisodesEnabledProvider.future)
          ? EpisodePermission.allowed
          : EpisodePermission.blocked;
    } catch (_) {
      return EpisodePermission.blocked;
    }
  }

  /// La foto de la cartera al cerrar la charla (determinista, de la app).
  EpisodeSnapshot? _episodeSnapshot() {
    final summary = ref.read(homeProvider).summary;
    if (summary == null || summary.valuations.isEmpty) return null;
    final total = summary.totalValue;
    final sorted = [...summary.valuations]
      ..sort((a, b) => b.marketValue.compareTo(a.marketValue));
    return EpisodeSnapshot(
      asOf: DateTime.now(),
      totalValueUsd: total,
      holdings: [
        for (final v in sorted.take(EpisodeSnapshot.maxHoldings))
          EpisodeHolding(
            ticker: v.position.ticker.toUpperCase(),
            price: v.currentPrice,
            weightPct:
                total > 0
                    ? double.parse((v.marketValue / total * 100).toStringAsFixed(1))
                    : 0,
          ),
      ],
    );
  }

  /// El usuario salió del chat o la app pasó a segundo plano: se manda el
  /// episodio si hay turnos sin mandar (y el aviso está reconocido).
  Future<void> flushEpisode(EpisodeFlushReason reason) =>
      episodes.flush(reason);

  /// Los pendientes que ya se le ofrecieron al modelo en esta charla (cada
  /// uno cuenta una aparición, como mucho dos en total: S4, S10).
  final _offeredLoops = <String>{};

  /// `recent_episodes` de este turno. Vacío con "Recordar mis charlas"
  /// apagado, aviso sin reconocer o flag apagado (S3). Nunca tira.
  Future<List<Map<String, Object?>>> _episodesForTurn() async {
    try {
      if (!await ref.read(portyEpisodesEnabledProvider.future)) {
        return const [];
      }
      var settings = ref.read(portyAgentSettingsProvider);
      if (!settings.loaded) {
        await ref.read(portyAgentSettingsProvider.notifier).load();
        settings = ref.read(portyAgentSettingsProvider);
      }
      if (!settings.settings.rememberEffective) return const [];
      final List<PortyEpisode> saved =
          await ref.read(portyEpisodesProvider.notifier).ensureLoaded();
      final now = DateTime.now();
      final brief = RecentEpisodes.build(
        saved,
        now: now,
        currentConversationId: episodes.conversationId,
        loopShown: ref.read(portyOpeningLoopShownProvider),
        alreadyOffered: _offeredLoops,
      );
      for (final loop in brief.offeredLoops) {
        if (_offeredLoops.add(loop.countKey)) {
          unawaited(
            ref
                .read(portyOpeningLoopShownProvider.notifier)
                .markShown(PortyOpening(since: now, loop: loop)),
          );
        }
      }
      return brief.entries;
    } catch (_) {
      return const [];
    }
  }

  /// `answer_style` de este turno (F6): el estilo guardado en
  /// `porty_agent_settings`. Null con el flag `porty_dreaming` apagado o sin
  /// preferencia: el brief no cambia. Nunca tira.
  Future<Map<String, Object?>?> _answerStyleForTurn() async {
    try {
      if (!await ref.read(portyDreamingEnabledProvider.future)) return null;
      var settings = ref.read(portyAgentSettingsProvider);
      if (!settings.loaded) {
        await ref.read(portyAgentSettingsProvider.notifier).load();
        settings = ref.read(portyAgentSettingsProvider);
      }
      if (!settings.loaded || settings.loadFailed) return null;
      return AnswerStyle.brief(settings.settings);
    } catch (_) {
      return null;
    }
  }

  /// B1: los titulares que Porty ya juntó en un aviso `why_moved` de las
  /// últimas 48 h (`null` si no hay aviso de ese ticker: `get_news` busca
  /// como siempre). Con aviso y sin titulares, lista vacía.
  Future<List<Map<String, Object?>>?> _whyMovedForTool(String ticker) async {
    final headlines = ref.read(whyMovedHeadlinesProvider(ticker));
    final hasMessage = ref
        .read(portyMessagesProvider)
        .messages
        .any(
          (m) =>
              m.isWhyMoved &&
              m.whyMovedTicker?.toUpperCase() == ticker.toUpperCase() &&
              DateTime.now().difference(m.createdAt) <= whyMovedFreshness,
        );
    if (!hasMessage) return null;
    return [
      for (final h in headlines)
        {
          'ticker': ticker.toUpperCase(),
          'title': h.title,
          'source': h.source,
          'url': h.url.toString(),
          if (h.publishedAt != null)
            'published_at': h.publishedAt!.toUtc().toIso8601String(),
        },
    ];
  }

  /// Eventos de las tarjetas de la tanda 3a: sin ticker, monto ni nombre de
  /// meta (O12).
  void _logDataCards(List<PortyDataCard> cards, AssistantToolContext ctx) {
    final events = ref.read(productEventsProvider);
    for (final card in cards) {
      switch (card) {
        case XrayCard():
          events.log(ProductEvent.xrayOpened, const {});
        case DividendCard():
          events.log(ProductEvent.dividendsOpened, const {});
        case SimulationCard():
          events.log(ProductEvent.simulateRun, {
            'side': card.side.wire,
            'surface': 'chat',
            'held': ctx.heldTickers.contains(card.ticker.toUpperCase()),
          });
        case PerformanceCard():
          // El evento `price_performance_viewed{surface: chat}` lo manda la
          // vista al mostrarse (sin ticker ni monto).
          break;
        case ImportOfferCard():
          break;
        case PracticeOrderCard():
          // Los eventos de la orden los manda la tarjeta.
          break;
      }
    }
  }

  void logImportStarted() => ref.read(productEventsProvider).log(
    ProductEvent.importFromChat,
    const {'status': 'started', 'capped': false},
  );

  /// O4: terminó la importación que se ofreció en el chat. Solo una línea
  /// local en pantalla: NO entra al `ConversationLog`, ni al episodio, ni a
  /// una muestra, y no lleva texto del archivo ni de las filas. El modelo se
  /// entera en el turno siguiente por el `PORTFOLIO_BRIEF` (las posiciones
  /// nuevas), como con cualquier carga. Sin nada guardado, solo el evento.
  void importFinished({required int saved, bool capped = false, int? max}) {
    if (!mounted) return;
    final result = StatementImportResult(saved: saved, capped: capped, max: max);
    ref.read(productEventsProvider).log(ProductEvent.importFromChat, {
      'status': result.eventStatus,
      'capped': capped,
    });
    final line = result.chatLine;
    if (line == null) return;
    state = state.copyWith(
      messages: [
        ...state.messages,
        PortfolioQaMessage(
          role: PortfolioQaRole.assistant,
          localNote: line.key.tr(namedArgs: line.args),
          hasRevealed: true,
        ),
      ],
    );
  }

  /// Anota el turno que terminó con respuesta final para el episodio.
  void _recordEpisodeTurn(
    String question,
    String surfaceId,
    TurnOutcome? outcome,
  ) {
    try {
      final service = _service;
      final prose =
          service == null
              ? ''
              : AnswerProse.of(
                service.controller.contextFor(surfaceId).definition.value,
              );
      final calls = outcome?.toolCalls ?? const <ToolCallRecord>[];
      episodes.recordTurn(
        user: question,
        porty: prose,
        tools: {for (final c in calls) c.name}.toList(),
        proposals: [
          for (final c in calls)
            if (c.name.startsWith('propose_')) ...[
              if (ActionProposal.fromToolResult(c.result) case final p?) p,
            ],
        ],
      );
    } catch (e) {
      if (kDebugMode) debugPrint('[Assistant/episode] not recorded: $e');
    }
  }

  /// La pantalla desde donde se abrió el chat por última vez (ver
  /// [PortyScreenContext]) y cuántos turnos pasaron desde entonces.
  PortyScreenContext? _screen;
  int _screenTurns = 0;

  /// La pregunta de afuera que está por salir cambia [_screen] (también a
  /// `null`: una pregunta de la Home no es sobre la pantalla anterior).
  bool _screenPending = false;
  PortyScreenContext? _pendingScreen;

  /// Lo que el servidor dijo de las consultas de mercado gratis, leído una
  /// vez por chat y solo si el plan las tiene (Premium y Gold no llaman a la
  /// RPC). Una respuesta fallida no se guarda: se reintenta en el próximo
  /// turno.
  MarketTasteStatus? _tasteStatus;

  /// Respuestas cuyo aviso de Premium ya se registró como mostrado.
  final _teaserLogged = <String>{};

  /// Sin Supabase (tests, sin sesión), la consulta gratis simplemente no se
  /// ofrece.
  MarketTasteRepository? _tasteRepository() {
    try {
      return ref.read(marketTasteRepositoryProvider);
    } catch (_) {
      return null;
    }
  }

  /// Si este turno puede pedir la consulta de mercado gratis: el plan la
  /// tiene (por capacidad, no por tier) y el servidor la tiene prendida.
  Future<bool> _marketTasteAvailable() async {
    if (PlanMatrix.of(
          ref.read(subscriptionProvider).tier,
        ).marketDataTastesPerMonth <=
        0) {
      return false;
    }
    final repo = _tasteRepository();
    if (repo == null) return false;
    final status = _tasteStatus ??= await repo.status();
    return status?.enabled == true;
  }

  // El aviso de completar/revisar el perfil de inversor sale una sola vez
  // por conversación — ver `AssistantTurnPolicy.noticesFor`.
  bool _profileNudgeShown = false;

  /// Línea de cuota baja (3c): tras un turno que cobró y con la cuota ya
  /// refrescada, marca la respuesta de [surfaceId] para que la pantalla
  /// agregue "te quedan N consultas" con link a los planes. Una vez por mes
  /// UTC y por usuario ([QuotaNudgeMemory]). Nunca falla: sin sesión, sin
  /// red o sin el interruptor, no hay línea. El número sale de la
  /// suscripción, no del modelo.
  Future<void> _maybeNudgeLowQuota(String surfaceId) async {
    try {
      final sub = ref.read(subscriptionProvider);
      final threshold = PlanMatrix.of(sub.tier).quotaNudgeAtRemaining;
      final remaining = sub.queriesRemaining;
      if (threshold == null || remaining <= 0 || remaining > threshold) return;
      if (PlanMatrix.nextTier(sub.tier) == null) return;
      final userId = ref.read(supabaseAuthServiceProvider).currentUser?.id;
      if (userId == null) return;
      final memory = ref.read(quotaNudgeMemoryProvider);
      final now = ref.read(quotaNudgeClockProvider)();
      if (memory.wasShown(userId, now)) return;
      if (!await ref.read(quotaNudgeEnabledProvider.future)) return;
      // Después de esperar: otro turno pudo haberla mostrado, o el chat
      // cerrarse.
      if (!mounted || memory.wasShown(userId, now)) return;
      final i = state.messages.lastIndexWhere(
        (m) =>
            m.surfaceId == surfaceId &&
            m.role == PortfolioQaRole.assistant &&
            m.isGenUiSurface &&
            !m.isStreaming,
      );
      if (i < 0) return;
      final write = memory.markShown(userId, now);
      final updated = [...state.messages];
      updated[i] = updated[i].copyWith(quotaNudgeRemaining: remaining);
      state = state.copyWith(messages: updated);
      await write;
    } catch (e) {
      if (kDebugMode) debugPrint('[Assistant/quotaNudge] skipped: $e');
    }
  }

  /// Sugerencias iniciales según el plan: cada una se responde con lo que el
  /// plan incluye (ninguna lleva a un paywall gastando una consulta) y
  /// parten de la cartera del usuario antes que de un ticker cualquiera.
  /// Cubren lo que promete el saludo: cartera, conceptos, mercado y metas.
  @visibleForTesting
  static List<String> starterChipKeysFor(SubscriptionTier tier) =>
      switch (tier) {
        SubscriptionTier.free => const [
          'portfolio_qa_chip_today',
          'assistant_chip_diversified',
          'assistant_chip_best_position',
          'portfolio_qa_chip_risk',
        ],
        SubscriptionTier.premium => const [
          'portfolio_qa_chip_today',
          'assistant_chip_diversified',
          'assistant_explore_chip_compare',
          'assistant_chip_goal',
        ],
        SubscriptionTier.gold => const [
          'portfolio_qa_chip_today',
          'assistant_chip_why_moved',
          'assistant_chip_diversified',
          'assistant_chip_goal',
        ],
      };

  /// Sugerencias iniciales del plan actual (ver [starterChipKeysFor]).
  List<String> get chipKeys =>
      starterChipKeysFor(ref.read(subscriptionProvider).tier);

  /// El ticker de la última charla (últimos 14 días) para ofrecer retomarla
  /// en el chat vacío. Solo si el plan lo cubre: lo que tiene, siempre; lo
  /// que no tiene, con datos de mercado (ninguna sugerencia lleva a un
  /// paywall).
  PortyTopic? resumeTopic(List<PortyTopic> topics, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final tier = ref.read(subscriptionProvider).tier;
    final held =
        ref
            .read(homeProvider)
            .summary
            ?.valuations
            .map((v) => v.position.ticker.toUpperCase()) ??
        const <String>[];
    for (final t in topics) {
      if (today.difference(t.lastAskedAt) > const Duration(days: 14)) break;
      if (held.contains(t.ticker) ||
          PlanMatrix.allows(tier, PlanFeature.marketData)) {
        return t;
      }
    }
    return null;
  }

  /// La conversación de Porty (sus surfaces). `null` hasta `bootstrap`.
  AssistantOpenAiService? get service => _service;

  // Fuera de [AssistantState] a propósito: cambia varias veces por turno y
  // solo le importa al header, no tiene por qué reconstruir el chat.
  final _activity = ValueNotifier<TurnActivity>(TurnActivity.idle);

  /// En qué anda el turno en curso (ver `PortyHeader`); `idle` entre turnos.
  ValueListenable<TurnActivity> get activity => _activity;

  void _setActivity(TurnActivity value) {
    if (mounted) _activity.value = value;
  }

  // Igual que [_activity]: cambia con cada pedazo de la respuesta y solo le
  // importa a la fila del turno en curso.
  final _preview = ValueNotifier<AnswerPreview?>(null);

  /// Con streaming: el texto de Porty del turno en curso mientras se
  /// escribe (solo el texto; las cards llegan con la respuesta completa).
  ValueListenable<AnswerPreview?> get preview => _preview;

  /// El texto que la vista previa llegó a revelar de cada respuesta: la
  /// respuesta final sigue tipeando desde ahí (ver `QaStreamedTextScope`).
  final _streamedTexts = <String, String>{};

  String? streamedTextFor(String surfaceId) => _streamedTexts[surfaceId];

  /// Lo que la vista previa del turno en curso ya mostró (lo avisa su
  /// `StreamingTypewriter` a medida que tipea).
  String? _revealedPreview;

  void previewRevealed(String surfaceId, String visible) {
    if (_preview.value?.surfaceId == surfaceId) _revealedPreview = visible;
  }

  /// Cada cuánto se recalcula la vista previa (llegan ~100 pedazos por
  /// segundo; la pantalla no necesita más que esto).
  static const _previewInterval = Duration(milliseconds: 60);

  /// `onContent` del turno de [surfaceId]: el texto de la respuesta a medias.
  ContentDeltaCallback _previewSink(String surfaceId) {
    final clock = Stopwatch()..start();
    var last = Duration.zero - _previewInterval;
    _revealedPreview = null;
    return (raw) {
      if (!mounted || clock.elapsed - last < _previewInterval) return;
      // Solo lo que ningún control va a borrar (ver
      // `AssistantAnswerReview.previewSafePrefix`).
      final text = AssistantAnswerReview.previewSafePrefix(
        PortyDashes.clean(AnswerStreamPreview.textOf(raw)),
      );
      if (text.isEmpty) return;
      last = clock.elapsed;
      _preview.value = AnswerPreview(surfaceId, text);
    };
  }

  /// Fin del turno de [surfaceId]: lo que se llegó a ver queda anotado y
  /// la vista previa se apaga.
  void _closePreview(String surfaceId) {
    final shown = _preview.value;
    if (shown != null && shown.surfaceId == surfaceId) {
      // Lo REVELADO, no todo lo que llegó: la vista previa tipea a ritmo
      // de lectura y suele ir atrás del modelo; la respuesta final sigue
      // desde ahí en vez de mostrar el resto de golpe.
      _streamedTexts[surfaceId] = _revealedPreview ?? '';
    }
    _revealedPreview = null;
    if (mounted) _preview.value = null;
  }

  @override
  void dispose() {
    _activity.dispose();
    _preview.dispose();
    super.dispose();
  }

  void disposeResources() {
    _subscription?.cancel();
    _service?.dispose();
    _subscription = null;
    _service = null;
  }

  Future<void> bootstrap() async {
    if (state.bootstrapped) return;

    state = state.copyWith(bootstrapped: true);
    if (_initialQuestion != null) _setActivity(TurnActivity.thinking);

    // Mientras prepara la conversación (puede tener que traer la cartera),
    // Porty piensa en el header: no hay un loader aparte en el chat.
    final summary = ref.read(homeProvider).summary;
    if (summary == null) {
      _setActivity(TurnActivity.thinking);
      try {
        await ref
            .read(homeProvider.notifier)
            .refresh()
            .timeout(const Duration(seconds: 12));
      } catch (_) {
        // Sin cartera (sin red, o tarda demasiado) el chat igual arranca: si
        // no, una pregunta tocada en el widget o en la Home no sale nunca.
      } finally {
        if (_initialQuestion == null) _setActivity(TurnActivity.idle);
      }
    }

    // Todos en paralelo: cada interruptor es una lectura de red, y en fila
    // una pregunta tocada en el widget esperaba segundos sin que se viera nada.
    final leanF = _leanPromptForConversation();
    final briefStatusF = _dailyBriefStatusForConversation();
    final followupsF = _followupsForConversation();
    final heartbeatF = _heartbeatForConversation();
    final xrayF = _flagForConversation(portyXrayEnabledProvider);
    final dividendsF = _flagForConversation(portyDividendsEnabledProvider);
    final simulateF = _flagForConversation(portySimulateEnabledProvider);
    final practiceF = _flagForConversation(practiceTradingEnabledProvider);
    final chatImportF = _flagForConversation(portyChatImportEnabledProvider);
    final pricePerformanceF = _flagForConversation(
      portyPricePerformanceEnabledProvider,
    );
    final contributionsF = _flagForConversation(
      portyGoalContributionsEnabledProvider,
    );
    final whyMovedF = _flagForConversation(portyWhyMovedEnabledProvider);
    _leanPrompt = await leanF;
    _dailyBriefStatus = await briefStatusF;
    _followupsOn = await followupsF;
    _heartbeatOn = await heartbeatF;
    _xrayOn = await xrayF;
    _dividendsOn = await dividendsF;
    _simulateOn = await simulateF;
    _chatImportOn = await chatImportF;
    _practiceOn = await practiceF;
    _pricePerformanceOn = await pricePerformanceF;
    _goalContributionsOn = await contributionsF;
    _whyMovedOn = await whyMovedF;
    // La transcripción que quedó sin mandar de una sesión anterior (F1).
    unawaited(episodes.retryPending());
    _ensureService();
    state = state.copyWith(isServiceReady: true);
    // Arranca la función del proxy mientras el usuario lee o escribe.
    if (ref.read(assistantDepsProvider).warmUpOnOpen) {
      unawaited(_service!.warmUp());
    }
    // La app pudo quedar abierta de domingo a lunes: semana nueva, cortesía
    // nueva. Sin Supabase (tests), no hace nada.
    try {
      unawaited(
        ref
            .read(weeklyFreeAnalysisProvider.notifier)
            .refreshIfNewWeek(
              eligible: PlanMatrix.hasWeeklyFreeAnalysis(
                ref.read(subscriptionProvider).tier,
              ),
            ),
      );
    } catch (_) {}

    // El estado de las consultas de mercado gratis, a mano antes del primer
    // turno (solo si ya se sabe el plan).
    if (!ref.read(subscriptionProvider).isLoading) {
      unawaited(_marketTasteAvailable());
    }

    final question = _initialQuestion;
    _initialQuestion = null;
    if (question != null && question.text.trim().isNotEmpty) {
      await _submitFromOutside(question);
    }
  }

  /// Pregunta tocada fuera del chat (chips de Home, de una posición, del
  /// informe) con la pantalla de Porty ya montada. Si la conversación
  /// todavía se está preparando, la toma `bootstrap`; si hay un turno en
  /// curso, sale cuando termina (la última tocada gana).
  ///
  /// [screen] es lo que el usuario estaba mirando (ver
  /// [PortyScreenContext]); `null` si la pregunta no es de una pantalla.
  /// [origin] (el widget) hace que, al cerrar el turno, se registre cómo
  /// terminó (`widget_question_result`).
  void askFromOutside(
    String question, {
    PortyScreenContext? screen,
    AssistantQuestionOrigin? origin,
  }) {
    final trimmed = question.trim();
    if (trimmed.isEmpty) return;
    final outside = (text: trimmed, screen: screen, origin: origin);
    if (!state.isServiceReady) {
      _initialQuestion = outside;
      // Que se vea que la pregunta llegó mientras el chat se prepara.
      if (state.bootstrapped) _setActivity(TurnActivity.thinking);
    } else if (state.isWaiting) {
      _queuedQuestion = outside;
    } else {
      unawaited(_submitFromOutside(outside));
    }
  }

  Future<void> _submitFromOutside(_OutsideQuestion question) {
    _screenPending = true;
    _pendingScreen = question.screen;
    return submitMessage(question.text, origin: question.origin, suggested: true);
  }

  /// La próxima pregunta que se escriba es de [screen] (el chat abierto como
  /// hoja sobre esa pantalla; ver `PortyChatSheet`).
  void useScreenForNextQuestion(PortyScreenContext? screen) {
    _screenPending = true;
    _pendingScreen = screen;
  }

  /// El `screen_context` de este turno: la pantalla de la pregunta de
  /// afuera que sale ahora o, en los turnos siguientes, la misma con
  /// `turns_ago` sumando, hasta [PortyScreenContext.maxTurns].
  Map<String, Object?>? _screenForTurn() {
    if (_screenPending) {
      _screen = _pendingScreen;
      _screenTurns = 0;
      _screenPending = false;
      _pendingScreen = null;
    } else if (_screen != null) {
      _screenTurns++;
    }
    final screen = _screen;
    if (screen == null) return null;
    if (_screenTurns >= PortyScreenContext.maxTurns) {
      _screen = null;
      return null;
    }
    return screen.toBrief(turnsAgo: _screenTurns);
  }

  /// Si esta conversación usa el prompt lean (`PromptVariant.lean`). Se
  /// decide una vez, al abrir el chat: cambiar de prompt a mitad de una
  /// conversación rompería la caché y dejaría `area_spec` sin su regla.
  bool _leanPrompt = false;

  Future<bool> _leanPromptForConversation() async {
    final enabled = ref.read(assistantDepsProvider).leanPromptEnabled;
    if (enabled == null) return false;
    try {
      return await enabled();
    } catch (_) {
      return false;
    }
  }

  /// El interruptor del brief diario (y sus piezas) de esta conversación. Se
  /// decide una vez, al abrir el chat, como [_leanPrompt]: el prompt y la lista
  /// de tools tienen que ser los mismos en todos los turnos. Apagado (lo
  /// normal, y siempre ante cualquier falla), el chat es el de antes del brief.
  DailyBriefStatus _dailyBriefStatus = DailyBriefStatus.off;

  Future<DailyBriefStatus> _dailyBriefStatusForConversation() async {
    final status = ref.read(assistantDepsProvider).dailyBriefStatus;
    if (status == null) return DailyBriefStatus.off;
    try {
      return await status();
    } catch (_) {
      return DailyBriefStatus.off;
    }
  }

  /// El flag `porty_followups` (pedidos agendados) de esta conversación. Se
  /// decide una vez al abrir el chat, como el brief: la lista de tools no
  /// cambia entre turnos. Apagado, o ante cualquier falla, el chat es el de
  /// antes de la agenda (sin `propose_followup` ni `get_porty_agenda`).
  bool _followupsOn = false;

  /// El flag `porty_heartbeat` ("lo que vigilo") de esta conversación: con
  /// [_followupsOn] prendido, `propose_followup` suma `watch_add` /
  /// `watch_remove`. Mismo criterio: se decide al abrir el chat.
  bool _heartbeatOn = false;

  /// Flags de la tanda 3a (`porty_xray`, `porty_dividends`,
  /// `porty_simulate`, `porty_chat_import`): se deciden al abrir el chat y
  /// no cambian entre turnos. Apagados (o ante una falla), no hay tools.
  bool _xrayOn = false;
  bool _dividendsOn = false;
  bool _simulateOn = false;
  bool _chatImportOn = false;

  /// Operar en práctica (`practice_trading`, solo develop): mismo criterio.
  bool _practiceOn = false;

  /// Flag de la tanda 3b (`porty_price_performance`): mismo criterio.
  bool _pricePerformanceOn = false;
  bool _goalContributionsOn = false;
  bool _whyMovedOn = false;

  /// `search_symbol` resueltos en la conversación (ver `UserNamedTickers`).
  final _symbolSearches = <SymbolSearch>[];

  /// Lo que el usuario ESCRIBIÓ (sin las preguntas que tocó: esas las arma la
  /// app o el modelo y pueden traer un titular ajeno). Ver `PracticeTools`.
  final _typedTexts = <String>[];

  Future<bool> _flagForConversation(
    FutureProvider<bool> provider,
  ) async {
    try {
      return await ref.read(provider.future);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _heartbeatForConversation() async {
    try {
      return await ref.read(portyHeartbeatEnabledProvider.future);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _followupsForConversation() async {
    try {
      return await ref.read(portyFollowupsEnabledProvider.future);
    } catch (_) {
      return false;
    }
  }

  void _ensureService() {
    if (_service != null) return;
    final deps = ref.read(assistantDepsProvider);
    final createBrief =
        _dailyBriefStatus.enabled ? deps.createDailyBriefService : null;
    final variant = _leanPrompt ? PromptVariant.lean : PromptVariant.classic;
    final service =
        createBrief?.call(variant) ??
        (_leanPrompt ? deps.createLeanService : null)?.call() ??
        deps.createService();
    _service = service;
    _subscription =
        GenUiConversationSubscription()
          ..listen(service.conversation, _onConversationEvent);
  }

  /// Sin Supabase (tests, sin sesión), la cortesía simplemente no se ofrece.
  bool _weeklyFreeAvailable() =>
      ref.read(weeklyFreeAnalysisAvailableProvider) == true;

  /// Después de comprar Gold desde una card: trae las fuentes de Gold del
  /// ticker SIN pasar por el modelo (no cuesta una consulta) y las suma a
  /// la evidencia de esa surface, así las secciones bloqueadas se completan
  /// en el lugar. Mientras cargan, la card muestra skeletons.
  Future<void> unlockGoldData(String surfaceId, String ticker) async {
    final service = _service;
    if (service == null) return;
    final tier = ref.read(subscriptionProvider).tier;
    if (!PlanMatrix.allows(tier, PlanFeature.companyAnalysis)) return;
    service.setEvidenceLoading(surfaceId, loading: true);
    try {
      final data = _data ??= ref.read(assistantDepsProvider).createData();
      final ctx = AssistantToolContext(
        tier: tier,
        data: data,
        newsProvider: await data.newsProvider(),
        summary: ref.read(homeProvider).summary,
      );
      final args = <String, Object?>{
        'tickers': [ticker.toUpperCase()],
      };
      final records = await Future.wait([
        for (final tool in <DataTool>[
          GetFundamentalsTool(ctx),
          GetEarningsTool(ctx),
          GetNewsTool(ctx),
        ])
          tool
              .run(args)
              .then(
                (result) =>
                    ToolCallRecord(name: tool.name, args: args, result: result),
              ),
      ]);
      service.appendEvidence(surfaceId, records);
    } catch (_) {
      service.setEvidenceLoading(surfaceId, loading: false);
    }
  }

  ({String text, AssistantQuestionOrigin? origin, bool suggested})?
  _awaitingConsent;

  /// La respuesta a la hoja del permiso de OpenAI: con permiso, sale la
  /// pregunta que esperaba. Sin él no se manda y devuelve lo que el usuario
  /// había escrito, para que no lo pierda (`null` si tocó una sugerencia).
  String? resolveAiConsent() {
    final pending = _awaitingConsent;
    _awaitingConsent = null;
    state = state.copyWith(clearAwaitingAiConsent: true);
    if (pending == null) return null;
    if (ref.read(aiConsentProvider).isGranted) {
      unawaited(
        submitMessage(
          pending.text,
          origin: pending.origin,
          suggested: pending.suggested,
        ),
      );
      return null;
    }
    _screenPending = false;
    _pendingScreen = null;
    return pending.suggested ? null : pending.text;
  }

  /// [origin]: de dónde vino la pregunta (ver [AssistantQuestionOrigin]); si
  /// lo hay, el turno registra cómo terminó.
  ///
  /// [suggested]: la pregunta la tocó el usuario (chip, sugerencia): no
  /// cuenta como repregunta.
  Future<void> submitMessage(
    String text, {
    AssistantQuestionOrigin? origin,
    bool suggested = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    // Sin el permiso de OpenAI no sale nada del teléfono: la pregunta queda
    // esperando y la pantalla lo pide. Todas las entradas pasan por acá.
    if (!ref.read(aiConsentProvider).isGranted) {
      _awaitingConsent = (text: trimmed, origin: origin, suggested: suggested);
      state = state.copyWith(awaitingAiConsent: trimmed);
      if (!state.isWaiting) _setActivity(TurnActivity.idle);
      return;
    }
    // El lock se toma de forma sincrónica, antes de cualquier `await`, para
    // que dos envíos concurrentes nunca pasen ambos el chequeo. `isWaiting`
    // se prende en el mismo instante para que la UI refleje exactamente la
    // ventana en la que el guard está tomado.
    if (!_sendGuard.tryAcquire()) return;
    if (!suggested) _typedTexts.add(trimmed);
    // Con el lock ya tomado: la pantalla pendiente es de esta pregunta.
    final screenContext = _screenForTurn();
    // Repreguntar enseguida de una respuesta es la señal de que no alcanzó.
    final rephrased = suggested || origin != null ? null : _takeRephrasedTurn();
    if (rephrased != null) unawaited(_logRephrase(rephrased));
    state = state.copyWith(clearError: true, isWaiting: true);
    _setActivity(TurnActivity.thinking);
    // Cómo terminó el turno para `widget_question_result`: cualquier salida
    // que no sea una de las tres de abajo es una falla.
    var result = _WidgetQuestionResult.failed;
    // Desde que el usuario mandó la pregunta (evento `chat_turn_timing`).
    final timing = TurnTiming();
    var timingResult = 'failed';

    try {
      _ensureService();
      final service = _service!;
      final subscription = ref.read(subscriptionProvider.notifier);
      // La cuota ya no se chequea ni se descuenta acá: la aplica el proxy
      // `ai-chat` (una consulta por turno, al responder) y, si no hay,
      // rechaza el turno con un error tipado (ver `ProxyLimitException`).
      // El refresh sigue: el plan con el que se habilitan las tools tiene
      // que ser el actual (p. ej. recién cambiado por el webhook).
      final data = _data ??= ref.read(assistantDepsProvider).createData();
      // Todo lo que el turno necesita antes de la primera ronda se pide a la
      // vez: son lecturas independientes, y en serie sumaban 0,5-1,5 s por
      // consulta (ver docs/superpowers/research/2026-10-15-porty-latencia.md).
      final newsProviderF = data.newsProvider();
      final closedF = _fetchClosedPositions();
      final profileF = _profileForTurn();
      final memoriesF = _memoriesForTurn();
      final goalsF = _goalsForTurn();
      final paceF = _goalPaceForTurn(goalsF);
      final topicsF = _topicsForTurn();
      final episodesF = _episodesForTurn();
      final styleF = _answerStyleForTurn();
      final streamingF = _streamingForTurn();
      await Future.wait<Object?>([
        subscription.refresh(),
        streamingF,
        newsProviderF,
        closedF,
        profileF,
        memoriesF,
        goalsF,
        topicsF,
        episodesF,
      ]);
      // Con el plan ya refrescado: Premium y Gold no llaman a la RPC.
      final tasteAvailable = await _marketTasteAvailable();

      final ctx = AssistantToolContext(
        tier: ref.read(subscriptionProvider).tier,
        data: data,
        newsProvider: await newsProviderF,
        summary: ref.read(homeProvider).summary,
        history: ref.read(homeProvider).history,
        closedPositions: await closedF,
        loadInvestorProfile:
            () => ref.read(investorProfileProvider.notifier).refresh(),
        investorProfile: await profileF,
        loadFxRate: (code) async {
          final currency = DisplayCurrency.fromCode(code);
          if (currency.isUsd) return 1;
          return ref.read(fxRateProvider(currency).future);
        },
        actionsThisConversation: [
          for (final MapEntry(key: id, value: progress)
              in state.actionProposals.entries)
            progress.toBrief(id),
        ],
        loadPriceAlerts: _priceAlertsForTool,
        loadAllocationPlan: () async {
          await ref.read(allocationProvider.notifier).load();
          return ref.read(allocationProvider).saved;
        },
        loadWatchlist: _watchlistForTool,
        loadAppSettings: _settingsForTool,
        loadConnectedAccounts: _accountsForTool,
        loadAccountOverview: _accountOverviewForTool,
        pendingRequest: _pendingRequest,
        screenContext: screenContext,
        userQuestion: trimmed,
        queriesLeftThisMonth: () {
          final sub = ref.read(subscriptionProvider);
          final left = sub.queriesLimit - sub.queriesUsed;
          return left < 0 ? 0 : left;
        }(),
        loadWeeklyReport: _weeklyReportForTool,
        loadDailyBrief: ref.read(dailyBriefChatLoaderProvider),
        // Lo que decide las tools es lo que trae el prompt del servicio:
        // nunca una tool del brief sin sus reglas (ni al revés).
        dailyBriefStatus:
            service.dailyBrief ? _dailyBriefStatus : DailyBriefStatus.off,
        followupsEnabled: _followupsOn,
        xrayEnabled: _xrayOn,
        dividendsEnabled: _dividendsOn,
        simulateEnabled: _simulateOn,
        chatImportEnabled: _chatImportOn,
        practiceEnabled: _practiceOn,
        pricePerformanceEnabled: _pricePerformanceOn,
        goalContributionsEnabled: _goalContributionsOn,
        goalPace: await paceF,
        loadPricePerformance:
            _pricePerformanceOn ? _pricePerformanceForTool : null,
        userTexts: [
          for (final m in state.messages)
            if (m.role == PortfolioQaRole.user) m.content,
          trimmed,
        ],
        typedTexts: List.of(_typedTexts),
        symbolSearches: _symbolSearches,
        loadWhyMovedHeadlines: _whyMovedOn ? _whyMovedForTool : null,
        loadPortyAgenda: _followupsOn ? _agendaForTool : null,
        heartbeatEnabled: _followupsOn && _heartbeatOn,
        loadPortyWatch: _followupsOn && _heartbeatOn ? _watchForTool : null,
        turnId: () => service.log.currentTurn?.id,
        userMemories: await memoriesF,
        saveMemory: _saveMemory,
        deleteMemory: (id) => ref.read(userMemoryProvider.notifier).remove(id),
        savedGoals: await goalsF,
        saveGoal: (draft) => ref.read(goalsProvider.notifier).save(draft),
        recentTopics: [
          for (final t in await topicsF) t.toBrief(DateTime.now()),
        ],
        recentEpisodes: await episodesF,
        answerStyle: await styleF,
      );

      // Análisis Gold de cortesía de la semana: se gasta solo si el modelo
      // pide un análisis completo (ver WeeklyFreeAnalysisGrant).
      final courtesy = WeeklyFreeAnalysisGrant(
        ctx: ctx,
        available: _weeklyFreeAvailable(),
        consume:
            (ticker) =>
                ref.read(weeklyFreeAnalysisProvider.notifier).consume(ticker),
      );

      // Consulta de mercado gratis del mes (Free): se gasta en el servidor,
      // por turno, la primera vez que el modelo pide datos de un ticker ajeno.
      final taste = MarketTasteGrant(
        ctx: ctx,
        available: tasteAvailable,
        turnId: () => service.log.currentTurn?.id,
        consume:
            (turnId, tickers) =>
                _tasteRepository()?.consume(turnId, tickers) ??
                Future.value(MarketTasteConsume.unavailable),
      );

      final surfaceId = GenUiSurfaceIds.assistantTurn(state.turnCounter);
      state = state.copyWith(
        messages: [
          ...state.messages,
          PortfolioQaMessage(role: PortfolioQaRole.user, content: trimmed),
          PortfolioQaMessage(
            role: PortfolioQaRole.assistant,
            surfaceId: surfaceId,
            isStreaming: true,
          ),
        ],
        lastMessage: trimmed,
        turnCounter: state.turnCounter + 1,
      );

      TurnOutcome? outcome;
      try {
        await GenUiRequestTracker.sendAndWait(
          conversation: service.conversation,
          targetSurfaceId: surfaceId,
          send: () async {
            service.streaming = await streamingF;
            outcome = await service.ask(
              question: trimmed,
              portfolioBrief: PortfolioBrief.build(ctx),
              surfaceId: surfaceId,
              tools: AssistantToolset.build(ctx),
              abortCheck:
                  (firstRound) =>
                      AssistantTurnPolicy.paywallFor(firstRound, ctx),
              onActivity: _setActivity,
              beforeRound: (calls) async {
                await courtesy.beforeRound(calls);
                await taste.beforeRound(calls);
              },
              onContent: service.streaming ? _previewSink(surfaceId) : null,
              timing: timing,
            );
          },
        );
        _pendingRequest = AssistantTurnPolicy.pendingRequest(
          outcome ?? const TurnOutcome([]),
        );
        // De qué tickers habló (sin el modelo): Porty lo retoma en otra
        // charla y la bandeja avisa si se movió fuerte desde entonces.
        unawaited(
          ref
              .read(portyTopicsProvider.notifier)
              .record(
                PortyTopicsExtractor.extract(
                  question: trimmed,
                  calls: outcome?.toolCalls ?? const [],
                  heldTickers: ctx.heldTickers,
                  screenTicker: screenContext?['ticker'] as String?,
                ),
              ),
        );
        final notices = AssistantTurnPolicy.noticesFor(
          outcome ?? const TurnOutcome([]),
          profileNudgeAlreadyShown: _profileNudgeShown,
          rememberedFacts: ctx.rememberedFacts,
        );
        if (notices.profileNudge != null) _profileNudgeShown = true;
        final dataCards = AssistantTurnPolicy.dataCardsFor(
          outcome ?? const TurnOutcome([]),
          ctx,
        );
        _logDataCards(dataCards, ctx);
        _closePreview(surfaceId);
        state = state.copyWith(
          messages: AssistantMessageSync.applyTurnReady(
            state.messages,
            surfaceId,
            showsAdviceDisclaimer: notices.showsDisclaimer,
            dataCards: dataCards,
            profileNudge: notices.profileNudge,
            rememberedFacts: notices.rememberedFacts,
            // Lo que ya muestra la card de noticias no se repite abajo.
            sources: AnswerSources.notShownIn(
              notices.sources,
              service.controller.registry.getSurface(surfaceId),
            ),
          ),
        );
        final turnId = service.log.currentTurn?.id;
        if (turnId != null) {
          _markTurnId(surfaceId, turnId);
          _lastAnswerTurnId = turnId;
          _lastAnswerAt = clock();
        }
        if (await _actionBatchOn()) {
          final batch = ActionBatch.build(
            surfaceId: surfaceId,
            userText: trimmed,
            calls: outcome?.toolCalls ?? const [],
            turnId: turnId,
          );
          if (batch != null) registerBatch(batch);
        }
        timing.ready();
        timingResult = 'answered';
        _recordEpisodeTurn(trimmed, surfaceId, outcome);
        _markMarketTaste(surfaceId, ctx);
        // El contador del header refleja lo que cobró el servidor; con la
        // cuota ya refrescada se decide la línea de cuota baja.
        unawaited(
          subscription.refresh().then((_) => _maybeNudgeLowQuota(surfaceId)),
        );
        result = _WidgetQuestionResult.answered;
        ref.read(productEventsProvider).log(ProductEvent.firstChatAnswer, {
          if (screenContext?['screen'] case final String screen)
            'screen': screen,
        });
      } on ProxyLimitException catch (e) {
        // `prompt_not_allowed` en desarrollo = cambió el prompt y falta
        // regenerar la allowlist y desplegar `ai-chat` (ver runbook).
        if (kDebugMode) debugPrint('[Assistant/turn] rejected by proxy: $e');
        state = _applyServerLimit(state, e, surfaceId);
        timingResult = e.isQuota ? 'quota' : 'limit';
        if (e.isQuota) {
          result = _WidgetQuestionResult.quota;
          unawaited(subscription.refresh());
        }
      } on TurnAbortedException catch (e) {
        // Todo lo que pidió el modelo está fuera del plan: igual que antes
        // de las tools, el turno no deja mensajes ni consume cuota — se
        // ofrece el upgrade.
        // El único que corta turnos es `AssistantTurnPolicy.paywallFor`.
        final paywall = e.reason as ChatPaywall;
        result = _WidgetQuestionResult.paywall;
        timingResult = 'paywall';
        state = state.copyWith(
          messages: _removeTurn(state.messages, surfaceId),
          paywallReason: paywall.reason,
          paywallSource: paywall.source,
          paywallFeature: paywall.feature,
          clearPaywallReason: false,
        );
      } on TimeoutException catch (e) {
        if (kDebugMode) debugPrint('[Assistant/turn] timed out: $e');
        timingResult = 'timeout';
        // Falla de generación (el modelo no llegó a tiempo), no de
        // conexión: respuesta de texto simple, sin banner de error.
        state = state.copyWith(
          messages: AssistantMessageSync.applyFallback(
            state.messages,
            surfaceId,
          ),
        );
      } catch (e) {
        if (kDebugMode) debugPrint('[Assistant/turn] failed: $e');
        timingResult = isConnectionFailure(e) ? 'offline' : 'fallback';
        if (isConnectionFailure(e)) {
          state = state.copyWith(
            error: genUiErrorMessage(e),
            messages: _removeStreamingPlaceholder(state.messages),
          );
        } else {
          // JSON inválido, "interfaz sin componente raíz", etc.: nunca deja
          // al usuario sin respuesta, cae a texto.
          state = state.copyWith(
            messages: AssistantMessageSync.applyFallback(
              state.messages,
              surfaceId,
            ),
          );
        }
      }
    } finally {
      // Fallback, aviso o error: la vista previa (si hubo) no queda colgada.
      if (mounted) _preview.value = null;
      // Se libera siempre, sin importar por qué rama se salió, así el guard
      // y `isWaiting` nunca quedan trabados en `true`.
      _sendGuard.release();
      _setActivity(TurnActivity.idle);
      state = state.copyWith(isWaiting: false);
      // Solo los turnos que llegaron a pedirle algo al modelo.
      if (timing.rounds.isNotEmpty && mounted) {
        ref
            .read(productEventsProvider)
            .log(
              ProductEvent.chatTurnTiming,
              timing.toProps(result: timingResult),
            );
      }
      if (origin is WidgetQuestionOrigin && mounted) {
        ref.read(productEventsProvider).log(ProductEvent.widgetQuestionResult, {
          'question_id': origin.questionId,
          'result': result.name,
        });
      }
      final queued = _queuedQuestion;
      _queuedQuestion = null;
      if (queued != null && mounted) {
        unawaited(Future.microtask(() => _submitFromOutside(queued)));
      }
    }
  }

  void _markTurnId(String surfaceId, String turnId) {
    final i = state.messages.lastIndexWhere(
      (m) => m.surfaceId == surfaceId && m.role == PortfolioQaRole.assistant,
    );
    if (i < 0) return;
    final messages = [...state.messages];
    messages[i] = messages[i].copyWith(turnId: turnId);
    state = state.copyWith(messages: messages);
  }

  /// Las líneas de la consulta de mercado gratis de la respuesta de
  /// [surfaceId]: "te quedan N" si el turno gastó una, o el aviso de Premium
  /// si se respondió sin datos del ticker ajeno porque ya no quedan. Las fija
  /// la app con lo que dijo el servidor, nunca el modelo.
  void _markMarketTaste(String surfaceId, AssistantToolContext ctx) {
    final remaining = ctx.marketTaste ? ctx.marketTasteRemaining : null;
    final teaser =
        ctx.marketTasteExhausted &&
        ctx.lockedReasons.contains(PaywallReason.marketDataLocked);
    if (ctx.marketTaste) {
      ref.read(productEventsProvider).log(ProductEvent.marketTasteUsed, {
        if (remaining != null) 'remaining': remaining,
      });
    }
    if (remaining == null && !teaser) return;
    final i = state.messages.lastIndexWhere(
      (m) => m.surfaceId == surfaceId && m.role == PortfolioQaRole.assistant,
    );
    if (i < 0) return;
    final updated = [...state.messages];
    updated[i] = updated[i].copyWith(
      marketTasteRemaining: remaining,
      marketTeaser: teaser,
    );
    state = state.copyWith(messages: updated);
  }

  /// Rechazo del servidor antes de responder: la cuota del mes abre el
  /// paywall (como antes); el tope diario es un aviso discreto en la fila
  /// de la respuesta, no una venta; el resto, el banner de error.
  AssistantState _applyServerLimit(
    AssistantState current,
    ProxyLimitException e,
    String surfaceId,
  ) {
    if (e.isQuota) {
      return current.copyWith(
        messages: _removeTurn(current.messages, surfaceId),
        paywallReason: PaywallReason.quotaExceeded,
        paywallSource: PaywallSource.quotaZero,
        clearPaywallReason: false,
      );
    }
    if (e.isDailyLimit) {
      return current.copyWith(
        messages: [
          for (final m in current.messages)
            m.surfaceId == surfaceId
                ? m.copyWith(
                  isStreaming: false,
                  notice: AssistantNotice.dailyLimit,
                )
                : m,
        ],
      );
    }
    return current.copyWith(
      error: genUiErrorMessage(e),
      messages: _removeStreamingPlaceholder(current.messages),
    );
  }

  // ------------------------------------------------------------ acciones

  /// Lo que el usuario editó en la card del plan [planId], si lo editó.
  Map<String, Object?>? editedPlan(String planId) =>
      _data?.plans.editOf(planId);

  /// El usuario editó (o deshizo, con `null`) el plan [planId] en su card:
  /// queda en la conversación para que Porty parta de ahí ("hacelo en 2
  /// años", la compra mensual, guardarla).
  void editPlan(String planId, Map<String, Object?>? edited) {
    final plans = _data?.plans;
    if (plans == null) return;
    final editedId = edited?[GoalProjectionBuilder.planIdKey];
    if (edited == null || editedId is! String) {
      plans.clearEdit(planId);
    } else {
      plans.recordEdit(planId, editedId, edited);
    }
  }

  /// Guarda una operación que el usuario confirmó en una card
  /// `QaActionProposal`. No pasa por el modelo (no consume cuota): el
  /// modelo solo propuso (ver `ActionTools`).
  ///
  /// Una sola vez por propuesta: el estado pasa a `saving` de forma
  /// sincrónica, antes de cualquier `await`, así un doble toque no guarda
  /// dos veces. Si falla, queda `failed` y se puede reintentar.
  Future<void> executeAction(ActionDraft draft) async {
    final id = draft.proposalId;
    if (!state.actionProgress(id).canConfirm) return;
    _setAction(
      id,
      ActionProposalProgress(ActionProposalStatus.saving, draft: draft),
    );

    final outcome = await _performAction(draft);
    if (!mounted) return;
    _applyOutcome(draft, outcome, deferPaywall: false);
    if (outcome is! ActionDone) {
      _maybeLogProposalResult(id);
      return;
    }
    ref
        .read(alertProvider.notifier)
        .showSuccess(
          message:
              draft.manageOp?.done(draft.manageTarget) ??
              switch (draft.kind) {
                ActionKind.buy => 'assistant_action_saved_buy',
                ActionKind.sell => 'assistant_action_saved_sell',
                ActionKind.delete => 'assistant_action_saved_delete',
                ActionKind.alert => 'assistant_action_saved_alert',
                ActionKind.watch ||
                ActionKind.manage => 'assistant_action_saved_watch',
              }.tr(namedArgs: {'ticker': draft.ticker}),
        );
    _maybeLogProposalResult(id);
    if (draft.kind == ActionKind.alert ||
        draft.kind == ActionKind.watch ||
        draft.kind == ActionKind.manage) {
      return;
    }
    await _refreshHomeAfter([draft]);
  }

  /// La hoja de varias acciones: ejecuta [drafts] (lo que el usuario dejó
  /// marcado, con sus ediciones) de la hoja [batchId], de a una y en el
  /// orden en que Porty las propuso.
  ///
  /// - Una falla no deshace lo que salió bien: cada línea queda con su
  ///   estado y el recibo ofrece deshacer lo hecho.
  /// - Si una necesita otro plan, queda pendiente y el paywall se abre
  ///   **una sola vez, al terminar** la hoja (no en el medio).
  /// - La Home se refresca una vez, al final.
  /// - Doble toque: las marcadas pasan a `saving` de forma sincrónica y la
  ///   hoja queda `running` hasta el final.
  Future<void> executeBatch(String batchId, List<ActionDraft> drafts) async {
    final batch = _batchById(batchId);
    if (batch == null || batch.running || batch.sheetRan) return;
    // En el orden de la propuesta, no el de las casillas; solo las que
    // siguen pendientes.
    final ordered = <ActionDraft>[
      for (final item in batch.items)
        for (final d in drafts)
          if (d.proposalId == item.proposal.id &&
              state.actionProgress(d.proposalId).canConfirm)
            d,
    ];
    if (ordered.isEmpty) return;

    _setBatch(batch.copyWith(running: true));
    for (final d in ordered) {
      _setAction(
        d.proposalId,
        ActionProposalProgress(ActionProposalStatus.saving, draft: d),
      );
    }

    _deferPaywall = true;
    _deferredPaywall = null;
    _batchNewTickers = {};
    final done = <ActionDraft>[];
    try {
      // El plan con el que se propuso pudo cambiar: se mira una vez.
      try {
        await ref.read(subscriptionProvider.notifier).refresh();
      } catch (_) {}
      for (final d in ordered) {
        if (!mounted) return;
        // Una excepción en una línea (el gate, un notifier) no puede dejar la
        // hoja `running` ni sin recibo: esa línea falla y sigue la próxima.
        ActionOutcome outcome;
        try {
          outcome = await _performAction(
            d,
            refreshPlan: false,
            batchId: batchId,
          );
        } catch (e) {
          if (kDebugMode) debugPrint('[Assistant/batch] failed: $e');
          outcome = ActionFailed(_actionFailedMessage);
        }
        if (!mounted) return;
        _applyOutcome(d, outcome, deferPaywall: true);
        if (outcome is ActionDone) {
          done.add(d);
          // Home todavía no ve esta compra: se cuenta acá para el tope.
          if (d.kind == ActionKind.buy) {
            _batchNewTickers?.add(d.ticker.toUpperCase());
          }
        }
      }
    } finally {
      _deferPaywall = false;
      _batchNewTickers = null;
    }
    if (!mounted) return;
    _setBatch((_batchById(batchId) ?? batch).copyWith(running: false, sheetRan: true));
    final paywall = _deferredPaywall;
    _deferredPaywall = null;
    if (paywall != null) {
      state = state.copyWith(
        paywallReason: paywall.reason,
        paywallSource: paywall.source,
        paywallFeature: paywall.feature,
        clearPaywallReason: false,
      );
    }
    _maybeLogProposalResult(ordered.first.proposalId, force: true);
    await _refreshHomeAfter(done);
  }

  /// Registra el grupo de propuestas de una respuesta (con el flag
  /// `porty_action_batch`): la barra, la hoja y el recibo salen de acá.
  /// Cada línea sabe si la pidió el usuario, si es una idea de Porty o si
  /// le falta un dato (ver [ActionRequestCheck]).
  void registerBatch(ActionBatch batch) {
    if (!mounted) return;
    state = state.copyWith(
      actionBatches: {...state.actionBatches, batch.surfaceId: batch},
    );
    ref.read(productEventsProvider).log(ProductEvent.assistantProposalShown, {
      'n_actions': batch.items.length,
    });
  }

  ActionBatch? _batchById(String id) {
    for (final b in state.actionBatches.values) {
      if (b.id == id) return b;
    }
    return null;
  }

  void _setBatch(ActionBatch batch) {
    if (!mounted) return;
    state = state.copyWith(
      actionBatches: {...state.actionBatches, batch.surfaceId: batch},
    );
  }

  // Tickers comprados en la hoja que corre (la Home se refresca recién al
  // final): suman al tope de posiciones de Free. `null` fuera de una hoja.
  Set<String>? _batchNewTickers;

  // Paywall pedido en el medio de una hoja: se guarda y se abre una vez al
  // terminar.
  bool _deferPaywall = false;
  ({PaywallReason reason, String source, PlanFeature? feature})?
  _deferredPaywall;

  /// Abre el paywall de [reason] (o, dentro de una hoja, lo deja para el
  /// final: el primero que se pidió).
  void _requestPaywall(
    PaywallReason reason,
    String source, {
    PlanFeature? feature,
  }) {
    if (_deferPaywall) {
      _deferredPaywall ??= (reason: reason, source: source, feature: feature);
      return;
    }
    state = state.copyWith(
      paywallReason: reason,
      paywallSource: source,
      paywallFeature: feature,
      clearPaywallReason: false,
    );
  }

  /// Deja [draft] en el estado que corresponde a [outcome] y anota el
  /// resultado en el grupo de la respuesta (recibo).
  void _applyOutcome(
    ActionDraft draft,
    ActionOutcome outcome, {
    required bool deferPaywall,
  }) {
    final id = draft.proposalId;
    switch (outcome) {
      case ActionNeedsPlan():
        _setAction(id, ActionProposalProgress.pending);
        final wasDeferring = _deferPaywall;
        _deferPaywall = deferPaywall;
        _requestPaywall(outcome.reason, outcome.source, feature: outcome.feature);
        _deferPaywall = wasDeferring;
      case ActionFailed():
        _setAction(
          id,
          ActionProposalProgress(
            ActionProposalStatus.failed,
            errorMessage: outcome.message,
            draft: draft,
          ),
        );
      case ActionDone():
        _setAction(
          id,
          ActionProposalProgress(
            ActionProposalStatus.done,
            draft: draft,
            closedPosition: outcome.closedPosition,
          ),
        );
    }
    final batch = state.batchWithProposal(id);
    if (batch != null) {
      _setBatch(batch.copyWith(outcomes: {...batch.outcomes, id: outcome}));
    }
  }

  /// Ejecuta [draft] y dice cómo terminó, sin tocar el estado de la card
  /// ni abrir el paywall (lo hacen quienes llaman): así la hoja puede
  /// seguir con la siguiente.
  Future<ActionOutcome> _performAction(
    ActionDraft draft, {
    bool refreshPlan = true,
    String? batchId,
  }) async {
    // El plan con el que se propuso pudo cambiar (venció, o lo bajó el
    // webhook): se vuelve a mirar antes de escribir.
    if (refreshPlan) {
      try {
        await ref.read(subscriptionProvider.notifier).refresh();
      } catch (_) {}
    }
    if (!mounted) return const ActionFailed('');
    final tier = ref.read(subscriptionProvider).tier;
    ActionNeedsPlan? needsPlan;
    try {
      needsPlan = await _planGate(draft, tier);
    } catch (e) {
      // El gate lee otros notifiers (p. ej. SnapTrade): si falla, la acción
      // falla con recibo en vez de quedar colgada.
      if (kDebugMode) debugPrint('[Assistant/action] gate failed: $e');
      return ActionFailed(_actionFailedMessage);
    }
    if (needsPlan != null) return needsPlan;
    if (!mounted) return const ActionFailed('');

    final recording = await _actionBatchOn();
    final sink = _UndoSink();
    String? error;
    ClosedPosition? closed;
    try {
      error = _invalidDraft(draft);
      if (error == null) {
        final result = await _runAction(draft, sink: recording ? sink : null);
        error = result.error;
        closed = result.closed;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[Assistant/action] failed: $e');
      error = _actionFailedMessage;
    }
    if (!mounted) return const ActionFailed('');
    if (error != null) return ActionFailed(error);
    final record =
        recording
            ? await _recordAction(draft, sink.undo, batchId: batchId)
            : null;
    return ActionDone(record: record, closedPosition: closed);
  }

  /// El plan no incluye [draft]: `null` si puede seguir.
  Future<ActionNeedsPlan?> _planGate(
    ActionDraft draft,
    SubscriptionTier tier,
  ) async {
    // Seguir un ticker: cada plan tiene su tope (Free 3). Se mira antes de
    // escribir para abrir el paywall en vez de un error. Las demás
    // operaciones de la lista (dejar de seguir, avisos) no suman.
    if (draft.kind == ActionKind.watch && await _watchlistFull(draft.ticker)) {
      return const ActionNeedsPlan(
        reason: PaywallReason.watchlistLimit,
        source: PaywallSource.chatActionWatchlist,
        feature: PlanFeature.marketData,
      );
    }
    // Las cuentas conectadas son de Premium.
    if (draft.manageOp?.link == ManageLink.broker &&
        !PlanMatrix.allows(tier, PlanFeature.brokerSync)) {
      return const ActionNeedsPlan(
        reason: PaywallReason.brokerSync,
        source: PaywallSource.chatActionBroker,
        feature: PlanFeature.brokerSync,
      );
    }
    // Sumar otro bróker por SnapTrade es de Gold (Premium importa uno).
    if (draft.manageOp == ManageOp.brokerConnect &&
        !PlanMatrix.allows(tier, PlanFeature.multiBrokerSync)) {
      final snaptrade = ref.read(snaptradeProvider.notifier);
      if (!ref.read(snaptradeProvider).loaded) await snaptrade.load();
      if (ref.read(snaptradeProvider).connection.isConnected) {
        return const ActionNeedsPlan(
          reason: PaywallReason.goldRequired,
          source: PaywallSource.chatActionMultiBroker,
          feature: PlanFeature.multiBrokerSync,
        );
      }
    }
    // El plan de cartera es de Premium.
    if (draft.manageOp?.link == ManageLink.allocation &&
        !PlanMatrix.allows(tier, PlanFeature.allocationPlan)) {
      return const ActionNeedsPlan(
        reason: PaywallReason.allocationPlan,
        source: PaywallSource.chatActionAllocation,
        feature: PlanFeature.allocationPlan,
      );
    }
    // Los avisos agendados: la plantilla es de un plan y cada plan tiene su
    // tope de pedidos activos (se mira otra vez acá: pudo cambiar desde que
    // Porty lo propuso, o ser el tercero de una hoja).
    final scheduleGate = await _scheduleGate(draft, tier);
    if (scheduleGate != null) return scheduleGate;
    // Lo que Porty vigila corre con el heartbeat, que Free no tiene.
    if (draft.manageOp == ManageOp.watchAdd &&
        !PlanMatrix.allows(tier, PlanFeature.portyHeartbeat)) {
      return const ActionNeedsPlan(
        reason: PaywallReason.plans,
        source: PaywallSource.heartbeat,
        feature: PlanFeature.portyHeartbeat,
      );
    }
    // Registrar operaciones es de todos los planes; lo que Free no puede es
    // pasar el tope de posiciones con un ticker nuevo (se vuelve a mirar
    // acá: pudo cambiar desde que Porty lo propuso).
    if (draft.kind == ActionKind.buy && _exceedsPositionLimit(draft, tier)) {
      return const ActionNeedsPlan(
        reason: PaywallReason.positionLimit,
        source: PaywallSource.chatActionPositionLimit,
        feature: PlanFeature.unlimitedPositions,
      );
    }
    return null;
  }

  /// El plan no incluye el aviso de [draft] (la plantilla pide otro plan) o
  /// ya tiene el tope de pedidos activos: `null` si puede seguir. Solo mira
  /// crear y reactivar (pausar y cancelar no suman).
  Future<ActionNeedsPlan?> _scheduleGate(
    ActionDraft draft,
    SubscriptionTier tier,
  ) async {
    final op = draft.manageOp;
    if (op != ManageOp.scheduleCreate && op != ManageOp.scheduleResume) {
      return null;
    }
    final agent = ref.read(portyAgentProvider.notifier);
    if (op == ManageOp.scheduleCreate) {
      final template = PortyScheduleTemplate.parse(
        draft.manageTarget.params['template'],
      );
      final feature = template == null ? null : AgendaTools.featureFor(template);
      if (feature != null && !PlanMatrix.allows(tier, feature)) {
        return ActionNeedsPlan(
          reason: AssistantToolContext.reasonFor(feature),
          source: PaywallSource.chatTurnLocked(feature),
          feature: feature,
        );
      }
    }
    if (!ref.read(portyAgentProvider).loaded) await agent.load();
    if (!agent.hasRoom) {
      return const ActionNeedsPlan(
        reason: PaywallReason.plans,
        source: PaywallSource.followupLimit,
        feature: null,
      );
    }
    return null;
  }

  /// La Home y el PORTFOLIO_BRIEF del próximo turno ya con la operación.
  /// Si era la primera posición, la Home la registra como cargada desde el
  /// chat. Una sola vez por tanda de acciones.
  Future<void> _refreshHomeAfter(List<ActionDraft> done) async {
    final touchesPortfolio = done.any(
      (d) =>
          d.kind == ActionKind.buy ||
          d.kind == ActionKind.sell ||
          d.kind == ActionKind.delete,
    );
    if (!touchesPortfolio) return;
    if (done.any((d) => d.kind == ActionKind.buy)) {
      ref.read(portfolioLoadMethodProvider.notifier).state =
          PortfolioLoadMethod.chat;
    }
    try {
      await ref.read(homeProvider.notifier).refresh(silent: true);
    } catch (_) {}
  }

  /// Anota la acción hecha en "Lo que hizo Porty", con su inverso. Si no se
  /// puede anotar (sin red, sin sesión), la acción igual quedó hecha: se
  /// devuelve `null` y el recibo no ofrece "Deshacer".
  Future<PortyActionRecord?> _recordAction(
    ActionDraft draft,
    ActionUndo? undo, {
    String? batchId,
  }) async {
    try {
      final label = ActionLabel.forDraft(draft);
      final turn = state.batchWithProposal(draft.proposalId)?.turnId;
      final id = draft.targetId;
      return await ref
          .read(portyActivityProvider.notifier)
          .record(
            PortyActionDraft(
              proposalId: draft.proposalId,
              kind: portyKindOf(draft.kind),
              op: draft.manageOp?.wire,
              labelKey: label.key,
              labelArgs: label.args,
              targetRef: {
                if (draft.ticker.isNotEmpty) 'ticker': draft.ticker,
                if (id != null) 'target_id': id,
              },
              undo: undo?.toColumn(),
              turnId: turn != null && turn.length >= 8 && turn.length <= 64
                  ? turn
                  : null,
              batchId: batchId,
            ),
          );
    } catch (_) {
      return null;
    }
  }

  bool? _batchFlag;

  /// Si la hoja, el registro y el deshacer están prendidos
  /// (`app_config.porty_action_batch`). Se lee una vez por conversación.
  Future<bool> _actionBatchOn() async {
    final cached = _batchFlag;
    if (cached != null) return cached;
    var on = false;
    try {
      on = await ref.read(portyActionBatchEnabledProvider.future);
    } catch (_) {}
    _batchFlag = on;
    return on;
  }

  bool? _feedbackFlag;

  /// Si el feedback por respuesta está prendido
  /// (`app_config.porty_answer_feedback`). Se lee una vez por conversación.
  Future<bool> _answerFeedbackOn() async {
    final cached = _feedbackFlag;
    if (cached != null) return cached;
    var on = false;
    try {
      on = await ref.read(portyAnswerFeedbackEnabledProvider.future);
    } catch (_) {}
    _feedbackFlag = on;
    return on;
  }

  // ------------------------------------------- feedback por respuesta (F5a)

  /// Reloj del feedback (la repregunta cuenta 60 s); los tests lo mueven.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  DateTime? _lastAnswerAt;
  String? _lastAnswerTurnId;

  /// El turno de la última respuesta si el usuario repregunta ahora dentro
  /// de [answerRephraseWindow] (una sola vez por turno).
  String? _takeRephrasedTurn() {
    final at = _lastAnswerAt;
    final turn = _lastAnswerTurnId;
    if (at == null || turn == null) return null;
    _lastAnswerTurnId = null;
    return clock().difference(at) < answerRephraseWindow ? turn : null;
  }

  Future<void> _logRephrase(String turnId) async {
    if (!await _answerFeedbackOn() || !mounted) return;
    ref.read(productEventsProvider).log(ProductEvent.assistantRephrased, {
      'turn_id': turnId,
    });
  }

  /// "Útil" / "No era eso" (y, después, el motivo) de la respuesta del turno
  /// [turnId]. Queda en el estado y se mide como `assistant_feedback`; con
  /// un motivo después de "No era eso" se anota de nuevo (vale el último de
  /// cada `turn_id`). Nunca viaja el texto de la respuesta.
  void rateAnswer(
    String turnId,
    AnswerFeedbackRating rating, {
    AnswerFeedbackReason? reason,
  }) {
    if (!mounted) return;
    final previous = state.feedback[turnId];
    final choice =
        previous != null && previous.rating == rating
            ? previous.copyWith(reason: reason)
            : AnswerFeedbackChoice(rating, reason: reason);
    state = state.copyWith(feedback: {...state.feedback, turnId: choice});
    ref
        .read(productEventsProvider)
        .log(
          ProductEvent.assistantFeedback,
          answerFeedbackProps(turnId: turnId, rating: rating, reason: reason),
        );
  }

  /// La respuesta se mandó al equipo o ([sent] en false) se deshizo.
  void markSampleSent(String turnId, {bool sent = true}) {
    final choice = state.feedback[turnId];
    if (!mounted || choice == null) return;
    state = state.copyWith(
      feedback: {...state.feedback, turnId: choice.copyWith(sampleSent: sent)},
    );
  }

  final _resultLogged = <String>{};

  /// `assistant_proposal_result` de la respuesta de [proposalId], una vez:
  /// cuando todas sus propuestas se resolvieron (hecha o descartada) o, con
  /// [force], al terminar la hoja. Solo conteos, nunca tickers ni montos.
  void _maybeLogProposalResult(String proposalId, {bool force = false}) {
    final batch = state.batchWithProposal(proposalId);
    if (batch == null || _resultLogged.contains(batch.surfaceId)) return;
    final progressOf = state.actionProgress;
    final resolved = batch.items.every(
      (i) => switch (progressOf(i.proposal.id).status) {
        ActionProposalStatus.done || ActionProposalStatus.cancelled => true,
        _ => false,
      },
    );
    if (!force && !resolved) return;
    _resultLogged.add(batch.surfaceId);
    final counts = outcomeCounts(batch, progressOf);
    ref.read(productEventsProvider).log(ProductEvent.assistantProposalResult, {
      'n': batch.items.length,
      'approved': counts.approved,
      'failed': counts.failed,
      'cancelled': counts.cancelled,
    });
  }

  /// El usuario descartó la propuesta: no se guarda nada. [draft] es lo que
  /// había en la card, para mostrarla resuelta.
  void cancelAction(ActionDraft draft) {
    final id = draft.proposalId;
    if (!state.actionProgress(id).canConfirm) return;
    _setAction(
      id,
      ActionProposalProgress(ActionProposalStatus.cancelled, draft: draft),
    );
  }

  // Fuera de [AssistantState] a propósito, como [_activity]: cambia con cada
  // tecla y no tiene por qué reconstruir el chat. Vive lo que la
  // conversación.
  final _actionForms = <String, ActionForm>{};

  /// Lo que el usuario lleva editado en la card [proposalId], para que
  /// vuelva igual si se desmonta al scrollear (ver `QaActionScope.formOf`).
  ActionForm? actionFormOf(String proposalId) => _actionForms[proposalId];

  void saveActionForm(String proposalId, ActionForm form) {
    _actionForms[proposalId] = form;
  }

  /// Cierre de [ticker] en [date], para la card cuando el usuario cambia la
  /// fecha (misma regla que las tools: ver `ActionPrices.closeOn`).
  Future<double?> actionPriceOn(String ticker, DateTime date) async {
    try {
      final data = _data ??= ref.read(assistantDepsProvider).createData();
      return (await ActionPrices.closeOn(
        data.quoteRepository,
        ticker,
        date,
      )).close;
    } catch (_) {
      return null;
    }
  }

  static String get _actionFailedMessage => 'qa_act_save_failed'.tr();

  void _setAction(String id, ActionProposalProgress progress) {
    state = state.copyWith(
      actionProposals: {...state.actionProposals, id: progress},
    );
  }

  /// La card ya valida, pero esto es lo último antes de escribir.
  String? _invalidDraft(ActionDraft draft) {
    if (draft.kind == ActionKind.watch) return null;
    if (draft.kind == ActionKind.manage) {
      return draft.manageOp == null ? _actionFailedMessage : null;
    }
    if (draft.kind == ActionKind.alert) {
      final target = draft.alertTarget;
      return target == null || target <= 0 || draft.alertCondition == null
          ? 'qa_pv_alert_target'.tr()
          : null;
    }
    if (draft.kind == ActionKind.delete) {
      return draft.lotIds.isEmpty ? 'qa_pv_pick_lot'.tr() : null;
    }
    final shares = draft.shares;
    final price = draft.price;
    final date = draft.date;
    if (shares == null || shares <= 0 || price == null || price <= 0) {
      return 'qa_pv_check_amount'.tr();
    }
    if (date == null || date.isAfter(DateTime.now())) {
      return 'qa_pv_check_date'.tr();
    }
    return null;
  }

  /// Ejecuta [draft] con los use cases de siempre (los mismos que las
  /// pantallas de alta, cierre y detalle). `error`: el mensaje para el
  /// usuario si falló; `closed`: en una venta, la posición cerrada que
  /// quedó registrada. [sink] (con el flag de la hoja) recibe el inverso.
  Future<({String? error, ClosedPosition? closed})> _runAction(
    ActionDraft draft, {
    _UndoSink? sink,
  }) async {
    String? message(Either<HttpError, Object?> result) => result.fold(
      (e) =>
          e.message?.trim().isNotEmpty == true
              ? e.message
              : _actionFailedMessage,
      (_) => null,
    );

    switch (draft.kind) {
      case ActionKind.buy:
        final result = await ref
            .read(addPositionUseCaseProvider)
            .call(
              params: AddPositionParams(
                ticker: draft.ticker,
                quantity: draft.shares!,
                purchasePrice: draft.price!,
                purchaseDate: draft.date!,
              ),
            );
        result.fold((_) {}, (p) {
          // El id del lote solo se conoce después de escribir.
          sink?.undo = ActionUndo(
            op: UndoOp.deletePosition,
            args: {'position_id': p.id},
            expect: {
              'ticker': p.ticker,
              'quantity': p.quantity,
              'purchase_price': p.purchasePrice,
            },
          );
        });
        return (error: message(result), closed: null);
      case ActionKind.sell:
        // Con el ticker (no un id de lote) el repositorio vende FIFO entre
        // todas las compras, como estimó la card. Sin inverso en v1.
        final result = await ref
            .read(closePositionUseCaseProvider)
            .call(
              params: ClosePositionParams(
                positionId: draft.ticker,
                quantity: draft.shares!,
                closePrice: draft.price!,
                closeDate: draft.date!,
              ),
            );
        return (
          error: message(result),
          closed: result.fold((_) => null, (closed) => closed),
        );
      case ActionKind.delete:
        final delete = ref.read(deletePositionUseCaseProvider);
        for (final lotId in draft.lotIds) {
          final error = message(await delete.call(params: lotId));
          if (error != null) return (error: error, closed: null);
        }
        return (error: null, closed: null);
      case ActionKind.alert:
        return (error: await _createAlert(draft, sink), closed: null);
      case ActionKind.watch:
        final error = await _follow(draft);
        if (error == null) {
          sink?.undo = ActionUndo(
            op: UndoOp.unwatch,
            args: {'ticker': draft.ticker},
            expect: {'present': true, 'notify': draft.watchNotify},
          );
        }
        return (error: error, closed: null);
      case ActionKind.manage:
        return (error: await _manage(draft, sink), closed: null);
    }
  }

  /// Ejecuta una operación de gestión ([ManageOp]) con los mismos
  /// notifiers que las pantallas. Devuelve el error para el usuario.
  Future<String?> _manage(ActionDraft draft, _UndoSink? sink) async {
    final op = draft.manageOp!;
    try {
      switch (op) {
        case ManageOp.unwatch ||
            ManageOp.watchNotifyOn ||
            ManageOp.watchNotifyOff:
          final notifier = ref.read(watchlistProvider.notifier);
          if (!ref.read(watchlistProvider).loaded) await notifier.load();
          final item =
              ref
                  .read(watchlistProvider)
                  .items
                  .where((i) => i.symbol == draft.ticker)
                  .firstOrNull;
          if (item == null) {
            return 'qa_pv_not_following'.tr(
              namedArgs: {'ticker': draft.ticker},
            );
          }
          if (op == ManageOp.unwatch) {
            sink?.undo = ActionUndo(
              op: UndoOp.watch,
              args: {'ticker': item.symbol, 'notify': item.notify},
              expect: const {'present': false},
            );
            await notifier.remove(item);
          } else {
            final on = op == ManageOp.watchNotifyOn;
            sink?.undo = ActionUndo(
              op: UndoOp.setWatchNotify,
              args: {'ticker': item.symbol, 'notify': item.notify},
              expect: {'present': true, 'notify': on},
            );
            await notifier.setNotify(item, on);
          }
        case ManageOp.alertPause ||
            ManageOp.alertResume ||
            ManageOp.alertDelete:
          final notifier = ref.read(priceAlertsProvider.notifier);
          await notifier.load();
          final alert =
              ref
                  .read(priceAlertsProvider)
                  .alerts
                  .where((a) => a.id == draft.targetId)
                  .firstOrNull;
          if (alert == null) return 'qa_pv_alert_gone'.tr();
          if (op == ManageOp.alertDelete) {
            if (alert.status != PriceAlertStatus.triggered) {
              sink?.undo = ActionUndo(
                op: UndoOp.restoreAlert,
                args: {
                  'alert': {
                    'symbol': alert.symbol,
                    'condition': alert.condition.storage,
                    'target': alert.target,
                    'reference_price': alert.referencePrice,
                    'repeat_daily': alert.repeatDaily,
                    'active': alert.status == PriceAlertStatus.active,
                  },
                },
              );
            }
            await notifier.delete(alert);
          } else {
            final resume = op == ManageOp.alertResume;
            // Una disparada no vuelve a "disparada": sin inverso.
            if (alert.status != PriceAlertStatus.triggered) {
              sink?.undo = ActionUndo(
                op: UndoOp.setAlertStatus,
                args: {
                  'alert_id': alert.id,
                  'active': alert.status == PriceAlertStatus.active,
                },
                expect: {'exists': true, 'active': resume},
              );
            }
            await notifier.setActive(alert, active: resume);
          }
        case ManageOp.goalDelete ||
            ManageOp.goalAchieved ||
            ManageOp.goalHoldings ||
            ManageOp.goalOutsideSavings ||
            ManageOp.goalContribution:
          final goals = ref.read(goalsProvider.notifier);
          await goals.ensureLoaded();
          final id = draft.targetId;
          if (id == null || ref.read(goalsProvider).byId(id) == null) {
            return 'qa_pv_goal_gone'.tr();
          }
          final goal = ref.read(goalsProvider).byId(id)!;
          final target = draft.manageTarget;
          switch (op) {
            case ManageOp.goalDelete:
              await goals.delete(id);
            case ManageOp.goalAchieved:
              sink?.undo = ActionUndo(
                op: UndoOp.restoreGoal,
                args: {
                  'goal_id': id,
                  'fields': {'status': goal.status.storageValue},
                },
                expect: const {'exists': true, 'status': 'achieved'},
              );
              await goals.setStatus(id, GoalStatus.achieved);
            case ManageOp.goalHoldings:
              final next = ([...target.tickers.toSet()]..sort());
              sink?.undo = ActionUndo(
                op: UndoOp.restoreGoal,
                args: {
                  'goal_id': id,
                  'fields': {'linked_tickers': ([...goal.linkedTickers]..sort())},
                },
                expect: {'exists': true, 'linked_tickers': next},
              );
              await goals.setLinkedTickers(id, target.tickers.toSet());
            case ManageOp.goalContribution:
              return await _addContribution(id, target, sink);
            default:
              final next = target.amount ?? 0;
              sink?.undo = ActionUndo(
                op: UndoOp.restoreGoal,
                args: {
                  'goal_id': id,
                  'fields': {'external_savings': goal.externalSavings},
                },
                expect: {'exists': true, 'external_savings': next},
              );
              await goals.setExternalSavings(id, next);
          }
        case ManageOp.allocationSave:
          return await _saveAllocation(draft.manageTarget, sink);
        case ManageOp.settingsChange:
          final changes = draft.manageTarget.changes;
          Map<String, Object?>? previous;
          if (sink != null && !changes.containsKey(AppSettingKeys.language)) {
            // Los valores de antes, de las mismas claves.
            final before = await AppSettingsGateway.read(ref);
            previous = {
              for (final k in changes.keys)
                if (before.containsKey(k)) k: before[k],
            };
          }
          final error = await AppSettingsGateway.apply(ref, changes);
          if (error == null && sink != null && previous?.isNotEmpty == true) {
            // Los valores nuevos tal como quedaron (normalizados): si al
            // deshacer ya son otros, el usuario los cambió y no se pisan.
            final after = await AppSettingsGateway.read(ref);
            sink.undo = ActionUndo(
              op: UndoOp.restoreSettings,
              args: {'changes': previous},
              expect: {
                for (final k in previous!.keys)
                  if (after.containsKey(k)) k: after[k],
              },
            );
          }
          return error;
        case ManageOp.memoryClear:
          await ref.read(userMemoryProvider.notifier).clear();
          await ref.read(portyTopicsProvider.notifier).clear();
        case ManageOp.brokerSync ||
            ManageOp.brokerConnect ||
            ManageOp.brokerDisconnect:
          return await _brokerAction(draft.manageTarget, op);
        case ManageOp.scheduleCreate ||
            ManageOp.schedulePause ||
            ManageOp.scheduleResume ||
            ManageOp.scheduleCancel:
          return await _manageSchedule(draft, op, sink);
        case ManageOp.watchAdd || ManageOp.watchRemove:
          return await _manageWatch(draft, op, sink);
      }
      return null;
    } on GoalContributionFailure catch (e) {
      return switch (e.type) {
        GoalContributionFailureType.insufficientSavings =>
          'goal_contrib_err_savings'.tr(),
        GoalContributionFailureType.futureDate =>
          'goal_contrib_err_future'.tr(),
        GoalContributionFailureType.goalNotFound => 'qa_pv_goal_gone'.tr(),
        _ => 'goal_contrib_err_generic'.tr(),
      };
    } on GoalsFailure {
      return 'qa_pv_connect_failed'.tr();
    } on WatchlistFailure {
      return 'qa_pv_connect_failed'.tr();
    } on PriceAlertLimitReached catch (e) {
      final limit =
          e.limit ??
          PlanMatrix.of(ref.read(subscriptionProvider).tier).priceAlertLimit;
      return 'qa_pv_alert_limit'.tr(namedArgs: {'limit': '$limit'});
    } on PortyAgentFailure catch (e) {
      return switch (e) {
        PortyAgentLimitReached() => 'qa_pv_schedule_limit'.tr(
          namedArgs: {
            'limit':
                '${PlanMatrix.of(ref.read(subscriptionProvider).tier).agentScheduleLimit}',
          },
        ),
        PortyAgentDisabled() => 'qa_pv_schedule_disabled'.tr(),
        PortyHeartbeatDisabled() => 'qa_pv_watch_disabled'.tr(),
        PortyHeartbeatLocked() => 'qa_pv_watch_locked'.tr(),
        PortyWatchLimitReached(:final limit) => 'qa_pv_watch_limit'.tr(
          namedArgs: {'limit': '$limit'},
        ),
        PortyWatchAlreadyExists() => 'qa_pv_watch_exists'.tr(),
        PortyWatchInvalid() => 'qa_pv_watch_invalid'.tr(),
        _ => 'qa_pv_connect_failed'.tr(),
      };
    }
  }

  /// Anota el aporte que el usuario confirmó en la card, con el mismo camino
  /// que la hoja de la meta (`goalContributionActionsProvider.add`: RPC, saldo
  /// de afuera, evento sin montos). Nunca llega acá sin la confirmación. Deja
  /// su inverso en [sink]: borrar ese aporte (la RPC resta el saldo si era de
  /// afuera).
  Future<String?> _addContribution(
    String goalId,
    ManageTarget target,
    _UndoSink? sink,
  ) async {
    final amount = target.amount;
    if (amount == null ||
        amount == 0 ||
        !await _flagForConversation(portyGoalContributionsEnabledProvider)) {
      return 'goal_contrib_err_generic'.tr();
    }
    final invested = target.params['kind'] == 'invested';
    final added = await ref
        .read(goalContributionActionsProvider)
        .add(
          goalId: goalId,
          amount: amount,
          on: DateTime.tryParse('${target.params['date'] ?? ''}'),
          kind:
              invested
                  ? GoalContributionKind.invested
                  : GoalContributionKind.outside,
          note: target.params['note'] as String?,
          source: GoalContributionSource.porty,
        );
    sink?.undo = ActionUndo(
      op: UndoOp.deleteGoalContribution,
      args: {'contribution_id': added.id, 'goal_id': goalId},
      expect: const {'exists': true},
    );
    return null;
  }

  /// Agenda, pausa, reactiva o cancela un aviso de Porty con el mismo
  /// notifier que la pantalla "Lo que Porty agenda". Devuelve el error para
  /// el usuario. Lo que se puede deshacer deja su inverso en [sink]: un aviso
  /// agendado se borra, uno pausado o reactivado vuelve a como estaba;
  /// cancelar no tiene inverso.
  Future<String?> _manageSchedule(
    ActionDraft draft,
    ManageOp op,
    _UndoSink? sink,
  ) async {
    final agent = ref.read(portyAgentProvider.notifier);
    if (op == ManageOp.scheduleCreate) {
      final schedule = AgendaTools.draftOf(draft.params);
      if (schedule == null || schedule.problem != null) {
        return 'qa_pv_schedule_invalid'.tr();
      }
      final saved = await agent.create(schedule);
      sink?.undo = ActionUndo(
        op: UndoOp.deleteSchedule,
        args: {'schedule_id': saved.id},
        expect: const {'exists': true, 'status': 'active'},
      );
      return null;
    }
    final id = draft.targetId;
    if (id == null) return 'qa_pv_schedule_gone'.tr();
    if (!ref.read(portyAgentProvider).loaded) await agent.load();
    final found =
        ref.read(portyAgentProvider).schedules.where((s) => s.id == id).firstOrNull;
    if (found == null) return 'qa_pv_schedule_gone'.tr();
    switch (op) {
      case ManageOp.schedulePause:
        await agent.pause(id);
        if (found.isActive) {
          sink?.undo = ActionUndo(
            op: UndoOp.setScheduleStatus,
            args: {'schedule_id': id, 'active': true},
            expect: const {'exists': true, 'status': 'paused'},
          );
        }
      case ManageOp.scheduleResume:
        await agent.resume(id);
        if (found.isPaused) {
          sink?.undo = ActionUndo(
            op: UndoOp.setScheduleStatus,
            args: {'schedule_id': id, 'active': false},
            expect: const {'exists': true, 'status': 'active'},
          );
        }
      default:
        await agent.cancel(id);
    }
    return null;
  }

  /// Suma o saca algo de "lo que Porty vigila" con el mismo notifier que la
  /// pantalla. Devuelve el error para el usuario. Sumar deja su inverso (se
  /// saca); sacar deja el suyo (se vuelve a sumar con los mismos campos).
  Future<String?> _manageWatch(
    ActionDraft draft,
    ManageOp op,
    _UndoSink? sink,
  ) async {
    final notifier = ref.read(portyWatchProvider.notifier);
    if (op == ManageOp.watchAdd) {
      final watch = AgendaTools.watchDraftOf(draft.params);
      if (watch == null) return 'qa_pv_watch_invalid'.tr();
      final saved = await notifier.add(watch);
      sink?.undo = ActionUndo(
        op: UndoOp.deleteWatch,
        args: {'watch_id': saved.id},
        expect: const {'exists': true},
      );
      return null;
    }
    final id = draft.targetId;
    if (id == null) return 'qa_pv_watch_gone'.tr();
    if (!ref.read(portyWatchProvider).loaded) await notifier.load();
    final found =
        ref.read(portyWatchProvider).items.where((i) => i.id == id).firstOrNull;
    if (found == null) return 'qa_pv_watch_gone'.tr();
    await notifier.remove(id);
    sink?.undo = ActionUndo(
      op: UndoOp.restoreWatch,
      args: {
        'kind': found.kind.wire,
        'params': found.params,
        'source':
            found.source == PortyWatchSource.user
                ? PortyWatchSource.user.wire
                : PortyWatchSource.porty.wire,
        'reason_key': found.reasonKey,
        'reason_args': found.reasonArgs,
        'cooldown_days': found.cooldownDays,
        'enabled': found.enabled,
      },
      expect: {'present': false},
    );
    return null;
  }

  /// Si [draft] es la compra de un ticker nuevo y la cartera ya está en el
  /// tope de posiciones del plan (Free: 10). Más compras de lo que ya tiene
  /// siguen valiendo.
  bool _exceedsPositionLimit(ActionDraft draft, SubscriptionTier tier) {
    final limit = PlanMatrix.of(tier).positionLimit;
    if (limit == null) return false;
    final held = {
      for (final v in ref.read(homeProvider).summary?.valuations ?? const [])
        v.position.ticker.toUpperCase(),
      ...?_batchNewTickers,
    };
    return !held.contains(draft.ticker.toUpperCase()) && held.length >= limit;
  }

  /// Si seguir [ticker] pasaría el tope de la lista de seguimiento del plan.
  /// Si ya lo sigue, no suma (el alta lo avisa).
  Future<bool> _watchlistFull(String ticker) async {
    final watchlist = ref.read(watchlistProvider.notifier);
    try {
      if (!ref.read(watchlistProvider).loaded) await watchlist.load();
    } catch (_) {
      return false;
    }
    final list = ref.read(watchlistProvider);
    final limit =
        PlanMatrix.of(ref.read(subscriptionProvider).tier).watchlistLimit;
    return !list.contains(ticker) && list.items.length >= limit;
  }

  /// Suma [draft] a la lista de seguimiento (lo mismo que la pantalla) y,
  /// si el usuario apagó el interruptor, le saca los avisos.
  Future<String?> _follow(ActionDraft draft) async {
    final watchlist = ref.read(watchlistProvider.notifier);
    try {
      if (!ref.read(watchlistProvider).loaded) await watchlist.load();
      if (ref.read(watchlistProvider).contains(draft.ticker)) {
        return 'qa_pv_already_following'.tr(
          namedArgs: {'ticker': draft.ticker},
        );
      }
      final item = await watchlist.add(draft.ticker);
      if (!draft.watchNotify) await watchlist.setNotify(item, false);
      return null;
    } on WatchlistUnknownSymbol {
      return 'qa_pv_no_quote'.tr(namedArgs: {'ticker': draft.ticker});
    } on WatchlistDuplicate {
      return 'qa_pv_already_following'.tr(namedArgs: {'ticker': draft.ticker});
    } on WatchlistLimitReached {
      final limit =
          PlanMatrix.of(ref.read(subscriptionProvider).tier).watchlistLimit;
      return 'qa_pv_ticker_limit'.tr(namedArgs: {'limit': '$limit'});
    } on WatchlistFailure {
      return 'qa_pv_connect_failed'.tr();
    }
  }

  /// Actualiza o desconecta eToro o Binance, o conecta, actualiza o
  /// desconecta los otros brókers (SnapTrade): lo mismo que sus pantallas.
  Future<String?> _brokerAction(ManageTarget target, ManageOp op) async {
    final keep = target.params['keep'] != false;
    if (target.params['broker'] == 'snaptrade') {
      return _snaptradeAction(op, keep: keep);
    }
    if (target.params['broker'] == 'binance') {
      final binance = ref.read(binanceProvider.notifier);
      if (!ref.read(binanceProvider).loaded) await binance.load();
      if (!ref.read(binanceProvider).connection.isConnected) {
        return 'qa_pv_binance_not_connected'.tr();
      }
      if (op == ManageOp.brokerSync) {
        await binance.sync();
      } else {
        await binance.disconnect(keepAsManual: keep);
      }
      final error = ref.read(binanceProvider).errorType;
      return error == null ? null : binanceErrorMessage(error);
    }
    final etoro = ref.read(etoroConnectionProvider.notifier);
    if (!ref.read(etoroConnectionProvider).loaded) await etoro.load();
    final etoroState = ref.read(etoroConnectionProvider).connection;
    if (op == ManageOp.brokerSync
        ? !etoroState.isConnected
        : !etoroState.hasImportedData) {
      return 'qa_pv_etoro_not_connected'.tr();
    }
    final ok =
        op == ManageOp.brokerSync
            ? await etoro.sync(userInitiated: true)
            : await etoro.disconnect(keepAsManual: keep);
    if (ok) return null;
    final error = ref.read(etoroConnectionProvider).lastActionError;
    return error == null
        ? 'qa_pv_etoro_busy'.tr()
        : EtoroMessages.syncError(error);
  }

  /// Guarda el plan de cartera de [target] sobre el que ya tiene (lo que
  /// no viene en `params` queda como estaba).
  Future<String?> _saveAllocation(ManageTarget target, _UndoSink? sink) async {
    final notifier = ref.read(allocationProvider.notifier);
    await notifier.load();
    final saved = ref.read(allocationProvider).saved;
    final p = target.params;
    final threshold = (p['threshold'] as num?)?.toDouble();
    final plan = saved.copyWith(
      targets: target.targets.isEmpty ? null : target.targets,
      driftThreshold: threshold?.clamp(1, 50).toDouble(),
      notify: p['notify'] is bool ? p['notify'] as bool : null,
      frequency:
          p['frequency'] == null
              ? null
              : AllocationAlertFrequency.parse(p['frequency']),
      // 0 apaga el recordatorio; un monto solo, sin día, cambia el monto.
      contributionDay: switch (p['contribution_day']) {
        final num d when d == 0 => () => null,
        final num d => () => d.round(),
        _ => null,
      },
      contributionAmount: switch (p['contribution_amount']) {
        final num a => () => a.toDouble(),
        _ when p['contribution_day'] == 0 => () => null,
        _ => null,
      },
    );
    if (plan.isEmpty) return 'qa_pv_no_plan'.tr();
    if (!plan.sumsTo100) return 'qa_pv_plan_100'.tr();
    if (await notifier.save(plan)) {
      sink?.undo = ActionUndo(
        op: UndoOp.restoreAllocation,
        args: {'plan': saved.isEmpty ? null : saved.toRow()},
        expect: {'plan': PortyUndoExecutor.planKey(plan)},
      );
      return null;
    }
    if (ref.read(allocationProvider).error == AllocationError.locked) {
      _requestPaywall(
        PaywallReason.allocationPlan,
        PaywallSource.chatPlanSave,
        feature: PlanFeature.allocationPlan,
      );
      return 'qa_pv_plan_premium'.tr();
    }
    return 'qa_pv_plan_save_failed'.tr();
  }

  /// Crea la alerta de [draft] (la misma que la hoja de la app). Al tope
  /// del plan, ofrece el paywall (si hay un plan con más).
  Future<String?> _createAlert(ActionDraft draft, _UndoSink? sink) async {
    try {
      final created = await ref
          .read(priceAlertsProvider.notifier)
          .create(
            PriceAlertDraft(
              symbol: draft.ticker,
              condition: PriceAlertCondition.parse(draft.alertCondition),
              target: draft.alertTarget!,
              referencePrice: draft.price,
              repeatDaily: draft.alertRepeatDaily,
              source: 'porty',
            ),
          );
      sink?.undo = ActionUndo(
        op: UndoOp.deleteAlert,
        args: {'alert_id': created.id},
        expect: const {'exists': true},
      );
      return null;
    } on PriceAlertLimitReached catch (e) {
      final tier = ref.read(subscriptionProvider).tier;
      if (tier != SubscriptionTier.gold) {
        _requestPaywall(PaywallReason.priceAlerts, PaywallSource.chatAlertLimit);
      }
      final limit = e.limit ?? PlanMatrix.of(tier).priceAlertLimit;
      return 'qa_pv_alert_limit'.tr(namedArgs: {'limit': '$limit'});
    } on PriceAlertInvalid {
      return 'qa_pv_alert_ticker_target'.tr();
    }
  }

  /// Para list_price_alerts: lo mínimo que necesita el modelo.
  Future<List<Map<String, Object?>>> _watchlistForTool() async {
    final notifier = ref.read(watchlistProvider.notifier);
    if (!ref.read(watchlistProvider).loaded) await notifier.load();
    // Las cotizaciones tardan (precio + historial por ticker): se esperan
    // un rato y, si no llegan todas, la lista sale igual sin ese precio.
    // Antes esperaba todo y con varios tickers pasaba el tope de 8 s de la
    // tool ("no tengo acceso a tu lista").
    try {
      await notifier.refreshQuotes().timeout(_watchlistQuotesWait);
    } on TimeoutException {
      // Lo que llegó, llegó.
    } catch (_) {}
    final state = ref.read(watchlistProvider);
    double? round2(double? v) =>
        v == null ? null : (v * 100).roundToDouble() / 100;
    return [
      for (final item in state.items)
        {
          'ticker': item.symbol,
          'price': state.quotes[item.symbol]?.price,
          'day_change_pct': round2(state.quotes[item.symbol]?.dayChangePct),
          'since_added_pct': round2(
            state.quotes[item.symbol]?.sinceAddedPct(item.addedPrice),
          ),
          'alerts_on': item.notify,
        },
    ];
  }

  static const _watchlistQuotesWait = Duration(seconds: 5);

  /// La acción que el último turno dejó esperando un dato (ver
  /// [AssistantTurnPolicy.pendingRequest]); vive lo que la conversación.
  Map<String, Object?>? _pendingRequest;

  /// Los otros brókers (SnapTrade) desde el chat. Conectar abre el mismo
  /// portal de solo lectura que la pantalla.
  Future<String?> _snaptradeAction(ManageOp op, {required bool keep}) async {
    final snaptrade = ref.read(snaptradeProvider.notifier);
    if (!ref.read(snaptradeProvider).loaded) await snaptrade.load();
    final connection = ref.read(snaptradeProvider).connection;
    if (op != ManageOp.brokerConnect && !connection.isConnected) {
      return 'qa_pv_no_other_brokers'.tr();
    }
    final bool ok;
    switch (op) {
      case ManageOp.brokerConnect:
        ok = await snaptrade.connect(darkMode: _darkMode());
      case ManageOp.brokerDisconnect:
        ok = await snaptrade.disconnect(keepAsManual: keep);
      default:
        await snaptrade.sync();
        ok = true;
    }
    final error = ref.read(snaptradeProvider).errorType;
    if (error != null) return snaptradeErrorMessage(error);
    // Cerró el portal sin conectar nada.
    return ok ? null : 'qa_pv_no_broker'.tr();
  }

  /// El portal se abre en el tema que ve el usuario.
  bool _darkMode() {
    final system =
        PlatformDispatcher.instance.platformBrightness == Brightness.dark;
    try {
      return switch (ref.read(themeModeProvider)) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system => system,
      };
    } catch (_) {
      return system; // preferencias sin cargar
    }
  }

  /// Para get_app_settings: la cuenta además de los ajustes.
  Future<Map<String, Object?>> _accountOverviewForTool() async {
    final accounts = await _accountsForTool();
    final sub = ref.read(subscriptionProvider);
    final e = ref.read(etoroConnectionProvider).connection;
    final b = ref.read(binanceProvider).connection;
    final s = ref.read(snaptradeProvider).connection;
    String? day(DateTime? d) => d?.toUtc().toIso8601String();
    List<Map<String, Object?>> achieved = const [];
    try {
      await ref.read(goalsProvider.notifier).ensureLoaded();
      achieved = [
        for (final g in ref.read(goalsProvider).goals)
          if (g.status == GoalStatus.achieved)
            {'label': g.label, 'target_amount': g.targetAmount.round()},
      ];
    } catch (_) {}
    return {
      'plan': sub.tier.name,
      'queries_used_this_month': sub.queriesUsed,
      'queries_limit_this_month': sub.queriesLimit,
      'connected_accounts': {
        'etoro': {
          'status': accounts['etoro'],
          if (e.lastSyncAt != null) 'last_sync': day(e.lastSyncAt),
          if (e.lastResult != null) 'imported': e.lastResult!.imported,
        },
        'binance': {
          'status': accounts['binance'],
          if (b.lastSyncAt != null) 'last_sync': day(b.lastSyncAt),
          if (b.lastResult != null) 'imported': b.lastResult!.imported,
        },
        'snaptrade': {
          'status': accounts['snaptrade'],
          if (s.imported.isNotEmpty)
            'brokers': [for (final x in s.imported) x.name],
          if (s.lastSyncAt != null) 'last_sync': day(s.lastSyncAt),
          if (s.lastResult != null) 'imported': s.lastResult!.imported,
        },
      },
      if (achieved.isNotEmpty) 'achieved_goals': achieved,
    };
  }

  /// Para get_weekly_report: el informe de esta semana (sin la serie
  /// diaria, que es para el gráfico). `null` si todavía no está.
  Future<Map<String, Object?>?> _weeklyReportForTool() async {
    final report = ref
        .read(weeklyReportControllerProvider)
        .report
        ?.forLanguage(AppLanguage.code);
    if (report == null) return null;
    return {...report.toJson()}
      ..remove('v')
      ..remove('daily')
      ..remove('alt');
  }

  /// Para propose_broker_action: cómo está cada cuenta conectada.
  Future<Map<String, String>> _accountsForTool() async {
    final etoro = ref.read(etoroConnectionProvider.notifier);
    final binance = ref.read(binanceProvider.notifier);
    final snaptrade = ref.read(snaptradeProvider.notifier);
    await Future.wait([
      if (!ref.read(etoroConnectionProvider).loaded) etoro.load(),
      if (!ref.read(binanceProvider).loaded) binance.load(),
      if (!ref.read(snaptradeProvider).loaded) snaptrade.load(),
    ]);
    final e = ref.read(etoroConnectionProvider).connection;
    final b = ref.read(binanceProvider).connection;
    final s = ref.read(snaptradeProvider).connection;
    return {
      'etoro':
          e.needsReconnect
              ? 'reconnect_required'
              : e.isConnected
              ? 'connected'
              : 'not_connected',
      'binance': switch (b.status) {
        BinanceStatus.connected => 'connected',
        BinanceStatus.reconnectRequired => 'reconnect_required',
        BinanceStatus.notConnected => 'not_connected',
      },
      'snaptrade': switch (s.status) {
        SnaptradeStatus.connected when s.imported.any((x) => x.disabled) =>
          'reconnect_required',
        SnaptradeStatus.connected => 'connected',
        SnaptradeStatus.reconnectRequired => 'reconnect_required',
        SnaptradeStatus.notConnected ||
        SnaptradeStatus.pending => 'not_connected',
      },
    };
  }

  /// Para get_app_settings y propose_settings_change: lo que hay hoy.
  Future<Map<String, Object?>> _settingsForTool() =>
      AppSettingsGateway.read(ref);

  Future<List<Map<String, Object?>>> _priceAlertsForTool() async {
    final notifier = ref.read(priceAlertsProvider.notifier);
    await notifier.load();
    return [
      for (final a in ref.read(priceAlertsProvider).alerts)
        {
          'id': a.id,
          'symbol': a.symbol,
          'condition': a.condition.storage,
          'target': a.target,
          if (a.referencePrice != null) 'reference_price': a.referencePrice,
          'repeat': a.repeatDaily ? 'daily' : 'once',
          'status': a.status.name,
          if (a.lastPrice != null) 'last_price': a.lastPrice,
          if (a.triggeredAt != null)
            'triggered_at': a.triggeredAt!.toUtc().toIso8601String(),
        },
    ];
  }

  /// Los pedidos agendados del usuario, en el formato de `get_porty_agenda`.
  Future<List<Map<String, Object?>>> _agendaForTool() async {
    final notifier = ref.read(portyAgentProvider.notifier);
    await notifier.load();
    final agent = ref.read(portyAgentProvider);
    if (agent.loadFailed) throw const PortyAgentRequestFailed();
    return [for (final s in agent.schedules) AgendaTools.scheduleToMap(s)];
  }

  /// Lo que Porty vigila del usuario, para `get_porty_agenda` y
  /// `propose_followup` (`watch_add` / `watch_remove`).
  Future<List<PortyWatchItem>> _watchForTool() async {
    final notifier = ref.read(portyWatchProvider.notifier);
    await notifier.load();
    final watch = ref.read(portyWatchProvider);
    if (watch.loadFailed) throw const PortyAgentRequestFailed();
    return watch.items;
  }

  /// "Tu rendimiento (por precio)" para `get_price_performance`: el mismo
  /// repositorio que la pantalla, así la tarjeta y la pantalla dan lo mismo.
  /// Sin permiso para la tasa anual, la serie del S&P 500 ni se pide.
  Future<PricePerformance> _pricePerformanceForTool({
    required bool annualAllowed,
  }) => ref
      .read(pricePerformanceRepositoryProvider)
      .load(annualAllowed: annualAllowed);

  void clearPaywall() {
    state = state.copyWith(clearPaywallReason: true);
  }

  void clearErrorAndRetry() {
    final last = state.lastMessage;
    state = state.copyWith(clearError: true);
    if (last.isNotEmpty) {
      unawaited(submitMessage(last));
    }
  }

  void _onConversationEvent(ConversationEvent event) {
    var messages = <PortfolioQaMessage>[...state.messages];
    String? error = state.error;
    var isWaiting = state.isWaiting;

    if (event case ConversationComponentsUpdated(
      :final surfaceId,
      :final definition,
    )) {
      messages = AssistantMessageSync.applySurfaceReady(
        messages,
        surfaceId,
        hasRootComponent: GenUiSurfaceReadiness.hasRootComponent(definition),
      );
    }

    GenUiFlowScreenHelpers.handleConversationEvent(
      event: event,
      surfaceIds: _surfaceIds,
      setError: (value) => error = value,
      setWaiting: (value) => isWaiting = value,
      onStateChanged: () {},
    );

    state = state.copyWith(
      messages: messages,
      error: error,
      clearError: error == null,
      isWaiting: isWaiting,
    );
  }

  /// Marca la surface de [surfaceId] como ya revelada — ver
  /// `PortfolioQaMessage.hasRevealed`. Se llama una sola vez, desde
  /// `PortfolioQaAssistantSurface.onFullyRevealed`, cuando el reveal
  /// secuencial de esa surface termina por primera vez.
  void markRevealed(String surfaceId) {
    final messages = state.messages;
    for (var i = messages.length - 1; i >= 0; i--) {
      final message = messages[i];
      if (message.surfaceId == surfaceId && !message.hasRevealed) {
        final updated = [...messages];
        updated[i] = message.copyWith(hasRevealed: true);
        state = state.copyWith(messages: updated);
        // El aviso de Premium entra con el reveal: recién ahí se vio.
        if (message.marketTeaser && _teaserLogged.add(surfaceId)) {
          ref.read(productEventsProvider).log(ProductEvent.marketTeaserShown);
        }
        return;
      }
    }
  }

  /// Igual que [markRevealed], para el typewriter de una burbuja de usuario
  /// (que no tiene `surfaceId`). El índice identifica al mismo mensaje de
  /// forma estable: los mensajes solo se agregan al final, y lo único que
  /// se quita es el último turno (placeholder, o el turno entero ante un
  /// paywall) — siempre después de todos los ya revelados.
  void markUserMessageRevealed(int index) {
    final messages = state.messages;
    if (index < 0 || index >= messages.length) return;
    final message = messages[index];
    if (message.hasRevealed) return;
    final updated = [...messages];
    updated[index] = message.copyWith(hasRevealed: true);
    state = state.copyWith(messages: updated);
  }

  /// Marca la cascada de entrada del saludo + chips de sugerencia como ya
  /// mostrada — ver `AssistantState.introRevealed`.
  void markIntroRevealed() {
    if (state.introRevealed) return;
    state = state.copyWith(introRevealed: true);
  }

  List<PortfolioQaMessage> _removeStreamingPlaceholder(
    List<PortfolioQaMessage> messages,
  ) {
    if (messages.isEmpty || !messages.last.isStreaming) return messages;
    return messages.sublist(0, messages.length - 1);
  }

  /// Quita el placeholder de [surfaceId] y el mensaje de usuario anterior.
  List<PortfolioQaMessage> _removeTurn(
    List<PortfolioQaMessage> messages,
    String surfaceId,
  ) {
    final index = messages.lastIndexWhere((m) => m.surfaceId == surfaceId);
    if (index < 1) return messages;
    return [...messages.sublist(0, index - 1), ...messages.sublist(index + 1)];
  }

  /// El perfil de inversor para PORTFOLIO_BRIEF: el que ya está en memoria
  /// (Ajustes lo carga); si todavía no se leyó, una sola lectura. Nunca
  /// frena el turno: si falla, el turno sigue sin perfil.
  Future<InvestorProfile?> _profileForTurn() async {
    final current = ref.read(investorProfileProvider);
    if (current.hasLoaded) return current.profile;
    try {
      return await ref.read(investorProfileProvider.notifier).refresh();
    } catch (_) {
      return null;
    }
  }

  /// Si este turno va con streaming (interruptor del servidor). Nunca
  /// frena el turno: si falla, sin streaming.
  Future<bool> _streamingForTurn() async {
    final enabled = ref.read(assistantDepsProvider).streamingEnabled;
    if (enabled == null) return false;
    try {
      return await enabled();
    } catch (_) {
      return false;
    }
  }

  /// La memoria de Porty para PORTFOLIO_BRIEF: una sola lectura por
  /// conversación (las tools la mantienen al día). Nunca frena el turno.
  Future<List<UserMemory>> _memoriesForTurn() async {
    try {
      return await ref.read(userMemoryProvider.notifier).ensureLoaded();
    } catch (_) {
      return const [];
    }
  }

  /// Los tickers de charlas anteriores (últimos 30 días) para el brief.
  /// Nunca frena el turno.
  Future<List<PortyTopic>> _topicsForTurn() async {
    try {
      await ref.read(portyTopicsProvider.notifier).ensureLoaded();
      return ref
          .read(portyTopicsProvider)
          .recent(DateTime.now())
          .take(PortyTopic.maxInBrief)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Las metas activas para PORTFOLIO_BRIEF (una lectura por conversación;
  /// la pestaña y las tools las mantienen al día). Nunca frena el turno.
  Future<List<UserGoal>> _goalsForTurn() async {
    try {
      await ref.read(goalsProvider.notifier).ensureLoaded();
      return ref.read(goalsProvider).active;
    } catch (_) {
      return const [];
    }
  }

  /// Lo aportado en 28 días de cada meta contra lo que pide su plan (B6),
  /// para `saved_goals`. Solo con el flag de aportes; cualquier falla deja el
  /// brief como estaba (sin esos dos campos).
  Future<Map<String, GoalContributionPace>> _goalPaceForTurn(
    Future<List<UserGoal>> goalsF,
  ) async {
    if (!_goalContributionsOn) return const {};
    try {
      final goals = await goalsF;
      final repo = ref.read(goalContributionsRepositoryProvider);
      final now = DateTime.now();
      final out = <String, GoalContributionPace>{};
      for (final g in goals) {
        final monthly = g.snapshot.inputs.monthlyContribution;
        if (monthly == null || monthly <= 0) continue;
        final pace = GoalContributionPace.of(
          await repo.list(g.id, limit: 100),
          monthlyNeeded: monthly,
          now: now,
        );
        if (pace != null) out[g.id] = pace;
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  Future<UserMemory> _saveMemory(
    String content,
    UserMemoryCategory category, {
    String? replacesId,
  }) {
    final notifier = ref.read(userMemoryProvider.notifier);
    return replacesId == null
        ? notifier.add(
          content,
          category: category,
          source: UserMemorySource.porty,
        )
        : notifier.replace(replacesId, content, category: category);
  }

  Future<List<ClosedPosition>> _fetchClosedPositions() async {
    final closedResult =
        await ref.read(getClosedPositionsUseCaseProvider).call();
    return closedResult.fold((_) => <ClosedPosition>[], (list) => list);
  }
}

final assistantProvider = StateNotifierProvider.autoDispose
    .family<AssistantProvider, AssistantState, AssistantArgs>((ref, args) {
      // La de la sesión vive mientras la app: cerrar la hoja del chat (o no
      // haber abierto nunca la pestaña) no borra la conversación.
      if (identical(args, AssistantArgs.session)) ref.keepAlive();
      final provider = AssistantProvider(ref: ref, args: args);
      ref.onDispose(provider.disposeResources);
      return provider;
    });

/// El texto de Porty de la respuesta [surfaceId] mientras se escribe.
@immutable
class AnswerPreview {
  const AnswerPreview(this.surfaceId, this.text);

  final String surfaceId;
  final String text;
}

/// Una pregunta tocada fuera del chat, la pantalla desde donde llegó y, si
/// hace falta medirla, su origen.
typedef _OutsideQuestion =
    ({
      String text,
      PortyScreenContext? screen,
      AssistantQuestionOrigin? origin,
    });

/// Cómo cerró el turno de una pregunta del widget (`result` del evento).
enum _WidgetQuestionResult { answered, quota, paywall, failed }

/// Donde las acciones dejan su inverso mientras se ejecutan (capturado
/// antes de escribir; el id de lo creado, justo después).
class _UndoSink {
  ActionUndo? undo;
}
