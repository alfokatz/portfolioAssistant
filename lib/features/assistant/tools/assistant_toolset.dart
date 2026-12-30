import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/features/assistant/models/portfolio_qa_message.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_data_card.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/agenda_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/advice_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/alert_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/insight_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/manage_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/market_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/memory_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/plan_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/portfolio_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/practice_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/report_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/web_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/answer_sources.dart';
import 'package:portfolio_assistant/features/assistant/utils/investor_profile_context.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

/// Paywall que corta un turno del chat: la hoja ([reason]) y desde dónde se
/// abrió ([source], ver `PaywallSource`). Viaja como el `reason` de
/// `TurnAbortedException`.
class ChatPaywall {
  const ChatPaywall(this.reason, this.source, [this.feature]);

  final PaywallReason reason;
  final String source;

  /// La capacidad que el plan no incluyó: va como `locked_feature` en
  /// `paywall_viewed` (ver `SubscriptionPaywallSheet.show`).
  final PlanFeature? feature;

  @override
  bool operator ==(Object other) =>
      other is ChatPaywall &&
      other.reason == reason &&
      other.source == source &&
      other.feature == feature;

  @override
  int get hashCode => Object.hash(reason, source, feature);

  @override
  String toString() => 'ChatPaywall(${reason.name}, $source, ${feature?.name})';
}

/// Las tools de datos del asistente, en un orden fijo: la lista completa
/// viaja en cada request (el plan se aplica al ejecutar, no ocultando
/// tools), así el prefijo que cachea OpenAI no cambia entre turnos. La única
/// excepción es el interruptor del brief diario (ver
/// `AssistantToolContext.dailyBriefStatus`), que no cambia durante una
/// conversación.
abstract final class AssistantToolset {
  static List<DataTool> build(AssistantToolContext ctx) => [
    GetQuoteTool(ctx),
    SearchSymbolTool(ctx),
    GetFundamentalsTool(ctx),
    GetEarningsTool(ctx),
    GetNewsTool(ctx),
    GetEtfHoldingsTool(ctx),
    GetDividendsTool(ctx),
    GetPortfolioDetailsTool(ctx),
    GetInvestCandidatesTool(ctx),
    GetGoalProjectionTool(ctx),
    SaveGoalTool(ctx),
    GetMonthlyBuyPlanTool(ctx),
    // Al final: proponen operaciones, nunca escriben (ver ActionTools).
    ...ActionTools.build(ctx),
    ...AlertTools.build(ctx),
    ...PlanTools.build(ctx),
    ...ManageTools.build(ctx),
    ...ReportTools.build(ctx),
    ...MemoryTools.build(ctx),
    SearchWebTool(ctx),
    // Brief diario (2026-11-20): al final, el orden es del caché. Solo con el
    // interruptor y la pieza prendidos: apagado, la lista es la de antes del
    // brief (el estado se fija al abrir la conversación, igual que el
    // prompt, así no cambia entre turnos).
    if (ctx.hasDailyBriefTool) GetDailyBriefTool(ctx),
    if (ctx.hasCompareSourcesTool) CompareSourcesTool(ctx),
    // Agenda de Porty (F4a): solo con el flag `porty_followups` prendido al
    // abrir la conversación; apagado, la lista es la de antes.
    if (ctx.followupsEnabled) ...AgendaTools.build(ctx),
    // Tanda 3a: rayos X, simular, importar y dividendos, cada una con su flag
    // (`porty_xray`, `porty_simulate`, `porty_chat_import`,
    // `porty_dividends`) leído al abrir la conversación. Apagados, la lista
    // es la de antes. Tanda 3b: `get_price_performance` (`porty_price_performance`).
    ...InsightTools.build(ctx),
    // Operar en práctica: solo en develop y con `practice_trading` prendido.
    ...PracticeTools.build(ctx),
  ];
}

/// Avisos que la app agrega debajo de una respuesta (no los escribe el
/// modelo, así no dependen de que se acuerde).
class AdviceNotice {
  const AdviceNotice({
    this.showsDisclaimer = false,
    this.profileNudge,
    this.rememberedFacts = const [],
    this.sources = const [],
  });

  final bool showsDisclaimer;
  final InvestorProfileNudge? profileNudge;

  /// Lo que Porty anotó en su memoria en este turno.
  final List<String> rememberedFacts;

  /// Fuentes con link del turno (ver [AnswerSources]).
  final List<MessageSource> sources;
}

/// Decisiones de la app sobre un turno, a partir de las tools que corrieron.
abstract final class AssistantTurnPolicy {
  /// La acción que quedó a medias en [outcome]: la última `propose_*` que
  /// volvió `needs_input` (sin una propuesta `ok` después). Viaja en el
  /// brief del turno siguiente (`pending_request`): la respuesta del
  /// usuario ("Amazon") la completa, sea cual sea la acción. `null` si no
  /// quedó nada pendiente.
  static Map<String, Object?>? pendingRequest(TurnOutcome outcome) {
    Map<String, Object?>? pending;
    for (final call in outcome.toolCalls) {
      if (!ActionTools.proposalTools.contains(call.name) &&
          call.name != PracticeTools.proposeOrder) {
        continue;
      }
      if (call.status == 'needs_input') {
        pending = {
          'tool': call.name,
          'args': call.args,
          'missing': call.result['missing'],
        };
      } else if (call.status == 'ok') {
        pending = null;
      }
    }
    return pending;
  }

  /// Las tarjetas de la tanda 3a que la app agrega debajo de la respuesta
  /// (fuera del catálogo): una por tool, solo si su ÚLTIMA llamada del turno
  /// volvió `ok`. Los números salen de lo que calcularon las tools
  /// (`ctx.xrayResult`, etc.), nunca del modelo.
  static List<PortyDataCard> dataCardsFor(
    TurnOutcome outcome,
    AssistantToolContext ctx,
  ) {
    String? last(String tool) =>
        outcome.toolCalls.where((c) => c.name == tool).lastOrNull?.status;
    final xray = ctx.xrayResult;
    final dividends = ctx.dividendResult;
    final sim = ctx.simulationResult;
    final performance = ctx.pricePerformanceResult;
    final practice = ctx.practiceDraft;
    return [
      if (xray != null && last(InsightTools.xray) == 'ok') XrayCard(xray),
      if (sim != null && last(InsightTools.simulate) == 'ok')
        SimulationCard(sim),
      if (last(InsightTools.importOffer) == 'ok') const ImportOfferCard(),
      if (dividends != null && last(InsightTools.dividends) == 'ok')
        DividendCard(dividends),
      if (performance != null && last(InsightTools.pricePerformance) == 'ok')
        PerformanceCard(performance),
      // Con una simulación en el turno no se ofrece operar (O3).
      if (practice != null &&
          last(PracticeTools.proposeOrder) == 'ok' &&
          !InsightTools.hasSimulation(outcome.toolCalls))
        PracticeOrderCard(practice),
    ];
  }

  /// Paywall a mostrar en vez de responder: solo si todo lo que pidió el
  /// modelo en la primera ronda está fuera del plan y alguna de esas cosas
  /// tiene una hoja de upgrade. Si parte sí se pudo traer, el turno sigue y
  /// el modelo explica qué no incluye el plan.
  ///
  /// Los datos de Gold NO cortan el turno: la respuesta sigue y la app le
  /// agrega un bloque "Gold" tocable (`QaGoldTeaser`) que abre el paywall
  /// desde ahí — mostrar lo bloqueado en vez de interrumpir con una hoja.
  /// Lo de Premium (mercado ajeno, simulaciones, metas) sí corta, como antes.
  ///
  /// Si hay varias, gana la primera de [_turnPaywallPriority]. El `source`
  /// nombra la capacidad que la disparó (`chat_turn_locked_<feature>`).
  static ChatPaywall? paywallFor(
    List<ToolCallRecord> firstRound,
    AssistantToolContext ctx,
  ) {
    if (firstRound.isEmpty) return null;
    if (!firstRound.every((c) => c.status == 'locked')) return null;
    for (final reason in _turnPaywallPriority) {
      if (!ctx.lockedReasons.contains(reason)) continue;
      // Sin consultas de mercado gratis, el turno sigue: responde sin datos
      // del ticker ajeno y la app agrega el aviso de Premium. Las demás
      // razones siguen cortando.
      if (reason == PaywallReason.marketDataLocked &&
          ctx.marketTasteExhausted) {
        continue;
      }
      final feature =
          ctx.lockedFeatures
              .where((f) => AssistantToolContext.reasonFor(f) == reason)
              .firstOrNull ??
          // get_quote / get_dividends marcan el mercado ajeno sin pasar
          // por `lockedFeature`.
          PlanFeature.marketData;
      return ChatPaywall(
        reason,
        PaywallSource.chatTurnLocked(feature),
        feature,
      );
    }
    return null;
  }

  /// Los paywalls de Premium que cortan el turno, en orden de prioridad
  /// (spec 2026-11-05 §3.5). Gold no corta: lo muestra `QaGoldTeaser`.
  static const _turnPaywallPriority = [
    PaywallReason.brokerSync,
    PaywallReason.heldNews,
    PaywallReason.simulations,
    PaywallReason.goals,
    PaywallReason.allocationPlan,
    PaywallReason.marketDataLocked,
  ];

  /// Peso del turno en la cuota (hoy sin uso en la app: la cuota la cobra el
  /// servidor por turno respondido, también tras agotar las consultas de
  /// mercado gratis — no descontar acá): `newsQueryWeight` si se buscaron noticias
  /// (hoy 1, igual que el resto — ver `AiUsageLimits`), si no 1.
  static int quotaWeight(TurnOutcome outcome) {
    // Todo lo que se pidió estaba fuera del plan: la respuesta solo explica
    // qué incluye Gold. No se cobra una consulta por algo que no se mostró.
    if (outcome.toolCalls.isNotEmpty &&
        outcome.toolCalls.every((c) => c.status == 'locked')) {
      return 0;
    }
    final searchedNews = outcome.toolCalls.any(
      (c) => c.name == 'get_news' && (c.status == 'ok' || c.status == 'empty'),
    );
    return SubscriptionPolicy.queryWeight(isNewsQuery: searchedNews);
  }

  /// Disclaimer cuando hubo una sugerencia (simulación de inversión, o una
  /// meta completa con su plan); aviso de perfil una vez por conversación,
  /// junto a una simulación o a un plan (ambos se arman con el perfil).
  static AdviceNotice noticesFor(
    TurnOutcome outcome, {
    required bool profileNudgeAlreadyShown,
    List<String> rememberedFacts = const [],
  }) {
    ToolCallRecord? advice;
    var completeGoal = false;
    var invest = false;
    for (final call in outcome.toolCalls) {
      if (call.status != 'ok') continue;
      if (call.name == GetInvestCandidatesTool.toolName) {
        invest = true;
        advice = call;
      }
      if ((call.name == GetGoalProjectionTool.toolName ||
              call.name == GetMonthlyBuyPlanTool.toolName) &&
          call.result['has_complete_goal'] == true) {
        completeGoal = true;
        advice ??= call;
      }
    }

    InvestorProfileNudge? nudge;
    if (advice != null && !profileNudgeAlreadyShown) {
      nudge = switch (GetInvestCandidatesTool.profileStatusOf(advice.result)) {
        InvestorProfileContext.statusMissing => InvestorProfileNudge.missing,
        InvestorProfileContext.statusStale => InvestorProfileNudge.stale,
        _ => null,
      };
    }
    return AdviceNotice(
      showsDisclaimer: invest || completeGoal,
      profileNudge: nudge,
      rememberedFacts: List.unmodifiable(rememberedFacts),
      sources: AnswerSources.of(outcome.toolCalls),
    );
  }
}
