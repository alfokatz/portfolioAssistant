import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Los pasos del camino al "aha" (ver
/// docs/superpowers/plans/2026-10-26-aha-moment.md y la vista
/// `product_funnel`).
enum ProductEvent {
  onboardingStarted('onboarding_started', once: true),
  onboardingFinished('onboarding_finished', once: true),

  /// Primera vez que la cartera tiene posiciones. Props: `method`, `count`.
  portfolioLoaded('portfolio_loaded', once: true),

  /// Vio el primer diagnóstico. Props: `findings` (los tipos mostrados).
  diagnosisSeen('diagnosis_seen', once: true),

  /// Tocó la pregunta del diagnóstico. Props: `kind`.
  diagnosisQuestion('diagnosis_question'),
  firstChatAnswer('first_chat_answer', once: true),

  /// Reportó una respuesta de Porty (manteniéndola apretada). Props:
  /// `reason` (`wrong` | `advice` | `offensive` | `other`), `surface_id` y
  /// `excerpt` (el comienzo de la respuesta, para revisarla).
  aiAnswerReported('ai_answer_reported'),

  /// Se abrió el paywall. Props: `reason`, `source`, `tier`,
  /// `visible_tiers`, `queries_used`, `queries_limit`.
  paywallViewed('paywall_viewed'),

  /// Tocó el botón de un plan, antes de comprar. Props: `tier`, `period`,
  /// `source`, `default_period` si se vio el selector (con cuál abrió) y
  /// `trial_days` si la tienda ofrecía prueba gratis.
  paywallPlanTapped('paywall_plan_tapped'),

  /// Volvió de comprar o de restaurar. Props: `action` (`purchase` |
  /// `restore`), `tier` y `period` (solo en compras), `source`, `result`
  /// (`success` | `cancelled` | `failed` | `not_configured`) y
  /// `error_code` (solo en `failed`). Con `trial_days`, `success` es una
  /// prueba empezada y no un pago: lo cobrado está en `subscription_events`.
  purchaseResult('purchase_result'),

  /// La hoja se cerró sin compra ni restauración exitosa. Props: `source`,
  /// `seconds_open`, `tapped_plan` y, si se vio el selector,
  /// `default_period`.
  paywallDismissed('paywall_dismissed'),

  /// Tocó la salida alternativa de una pantalla bloqueada. Props: `surface`
  /// (`broker_locked_binance` | `broker_locked_snaptrade`), `action`.
  nudgeTapped('nudge_tapped'),

  /// Terminó un intento de conectar un bróker. Props: `broker` (`etoro` |
  /// `binance` | `snaptrade`), `result` (`ok` | `plan_required` | `limit` |
  /// `cancelled` | `error`).
  brokerConnectResult('broker_connect_result'),

  /// Se cerró el pedido de permiso de notificaciones (si se mostró). Props:
  /// `source` (`PushPromptReason.name`), `result` (`granted` | `denied` |
  /// `dismissed`).
  pushOptIn('push_opt_in'),

  /// Un turno del chat se respondió con una consulta de mercado gratis.
  /// Props: `remaining`.
  marketTasteUsed('market_taste_used'),

  /// Se mostró el aviso de Premium tras agotar las consultas de mercado.
  marketTeaserShown('market_teaser_shown'),

  /// Se abrió la app. Props: `source` (`icon` | `widget` | `widget_question`
  /// | `push` | `other`).
  appOpened('app_opened'),

  /// Tocó el widget de la pantalla de inicio. Props: `platform`, `size`,
  /// `target` (`chat` | `question` | `home` | `news` | `earnings` | ...),
  /// `question_id` (el `wire` de la plantilla), `question_source`
  /// (`novelty` | `goal` | `plan` | `biggest` | `profile`), `item_kind`,
  /// `item_prio`, `data_age_min`, `positions_hidden`. Nunca ticker, texto
  /// de la pregunta ni id de ítem.
  widgetOpened('widget_opened'),

  /// Cambió qué widgets hay instalados. Props: `platform`, `sizes` (lista;
  /// vacía = lo sacó).
  widgetPresence('widget_presence'),

  /// Ya no se usa (el ajuste ahora es "Ocultar posiciones"): queda en el
  /// enum por compatibilidad.
  widgetAmountsToggled('widget_amounts_toggled'),

  /// Activó o desactivó "Ocultar posiciones en el widget". Props: `hidden`.
  widgetPositionsToggled('widget_positions_toggled'),

  /// El usuario avanzó la novedad del widget mediano (sin abrir la app; se
  /// registra al abrir). Props: `platform`, `size` (`medium`), `taps` (la
  /// diferencia desde lo último registrado).
  widgetFeedAdvanced('widget_feed_advanced'),

  /// Terminó el turno de una pregunta que vino del widget. Props:
  /// `question_id`, `result` (`answered` | `quota` | `paywall` | `failed`).
  widgetQuestionResult('widget_question_result'),

  /// Aproximación de impresiones de las novedades del widget (lo que dibujó
  /// el nativo, leído al abrir). Props: `size`, `news_count`,
  /// `earnings_count`, `teaser` (`none` | `news` | `earnings`), `tier`,
  /// `positions_hidden`, `platform`, y de la v2: `line_kind` (chico),
  /// `shown_kind`, `shown_prio` (mediano), `insight_count`, `mover_count`,
  /// `biggest_count`, `live_count`. Nunca ticker, titular ni id de ítem.
  widgetItemsRendered('widget_items_rendered'),

  /// Acción en la hoja de novedades del widget. Props: `action`
  /// (`read_source` | `ask_porty` | `open_paywall`), `type` (`news` |
  /// `earnings`), `from_widget`. Nunca ticker ni titular.
  widgetItemAction('widget_item_action'),

  /// Se mostró la hoja "Tené a Porty en tu pantalla de inicio". Props:
  /// `source` (`auto` | `settings`).
  widgetPromptShown('widget_prompt_shown'),

  /// Tocó "Agregar" en esa hoja. Props: `platform`, `method` (`pin`: pide
  /// al sistema que lo agregue | `steps`: se le mostraron los pasos).
  widgetPromptAddTapped('widget_prompt_add_tapped'),

  /// Cerró la hoja con "Ahora no" o deslizándola, sin tocar "Agregar".
  /// Props: `source`.
  widgetPromptDismissed('widget_prompt_dismissed'),

  /// Cuánto tardó cada tramo de un turno del chat (ver `TurnTiming` y
  /// docs/superpowers/research/2026-10-15-porty-latencia.md, §4). Props:
  /// `result`, `stream`, `total_ms`, `pre_ms`, `throttle_ms`,
  /// `first_text_ms`, `ready_ms`, `rounds` (`kind`, `start_ms`, `ms`,
  /// `server`: tramos del proxy), `tools` (`name`, `ms`, `status`),
  /// `extra_round`, `retries`, `final_chars`, `region`. Nunca texto,
  /// tickers ni argumentos.
  chatTurnTiming('chat_turn_timing'),

  /// Porty mostró una o más propuestas de acción en una respuesta. Props:
  /// `n_actions` (cuántas pendientes). Nunca tickers ni montos.
  assistantProposalShown('assistant_proposal_shown'),

  /// Cómo terminó una respuesta con propuestas. Props: `n`, `approved`,
  /// `failed`, `cancelled` (conteos; nunca tickers ni montos).
  assistantProposalResult('assistant_proposal_result'),

  /// El usuario deshizo una acción de Porty. Props: `kind`, `op`, `source`
  /// (`receipt` | `activity`). Nunca tickers ni montos.
  assistantActionUndone('assistant_action_undone'),

  /// Calificó una respuesta. Props: `turn_id` (une con `ai_turn_usage`),
  /// `rating` (`useful` | `not_it`), `reason` (`too_long` |
  /// `didnt_understand` | `wrong_data` | `not_what_i_asked`; solo con
  /// `not_it` y si lo eligió). Nunca el texto de la respuesta.
  assistantFeedback('assistant_feedback'),

  /// Repreguntó dentro de los 60 s de una respuesta: señal de que no
  /// alcanzó. Props: `turn_id` (el turno repreguntado).
  assistantRephrased('assistant_rephrased'),

  /// Se abrió el chat. Props: `source` (`tab` | `sheet` | `push` | `other`),
  /// `had_opener` (había tarjeta de apertura).
  chatOpened('chat_opened'),

  /// Se mostró un próximo paso (chip). Props: `kind` (`ask` | `open` |
  /// `sheet`), `surface` (`opening` | `answer` | `inbox`). Nunca tickers.
  assistantNextStepShown('assistant_next_step_shown'),

  /// Tocó un próximo paso. Props: `kind`, `surface`.
  assistantNextStepTapped('assistant_next_step_tapped'),

  // Brief diario y noticias (spec 2026-11-20-brief-diario-tech.md §3.11).
  // Ningún evento lleva tickers ni titulares.

  /// Se abrió el brief. Props: `source` (`push` | `home` | `feed`), `variant`
  /// (`full` | `numbers`), `courtesy`, `tier`.
  dailyBriefOpened('daily_brief_opened'),

  /// Terminó de generarse en este dispositivo. Props: `variant`, `rounds`,
  /// `removed_items`, `held_with_news_pct` (0-100), `ms`, `error?`.
  dailyBriefGenerated('daily_brief_generated'),

  /// Tocó algo del brief. Props: `kind` (`why` | `headline` | `watch` |
  /// `macro` | `earnings` | `source` | `video` | `teaser` | `see_all`).
  dailyBriefItemTapped('daily_brief_item_tapped'),

  /// "Preguntale a Porty" desde el brief. Props: `from` (`footer` | `item`).
  dailyBriefAskPorty('daily_brief_ask_porty'),

  /// "¿Te sirvió?". Props: `useful` (bool), `reason?` (`wrong` |
  /// `irrelevant` | `too_long`).
  dailyBriefFeedback('daily_brief_feedback'),

  /// Props: `tab` (`mine` | `topics` | `market`), `source` (`brief` | `home`
  /// | `push`).
  newsFeedOpened('news_feed_opened'),

  /// Props: `kind` (`held` | `watch` | `topic` | `market`), `preferred`.
  newsItemOpened('news_item_opened'),

  /// Props: `from` (`brief` | `feed` | `topic` | `market`).
  newsHowAffectsTapped('news_how_affects_tapped'),

  /// Props: `from` (`feed` | `topic`), `subject_kind` (`ticker` | `topic`),
  /// `locked`.
  newsCompareTapped('news_compare_tapped'),

  /// Props: `result` (`ok` | `insufficient` | `locked` | `limit` | `failed`),
  /// `cache` (`hit` | `miss`). Lo registra la tool del chat.
  newsCompareResult('news_compare_result'),

  /// Props: `source`.
  marketTodayOpened('market_today_opened'),

  /// Props: `kind` (`topic` | `market`).
  newsVideoOpened('news_video_opened'),

  /// El reproductor embebido falló y se ofrece "Ver en YouTube". Props:
  /// `reason` (`player:<error>(<código>)`, `load:<código>:<tipo>` o
  /// `server_not_embeddable`), `where` (`feed` | `sheet`), `platform`,
  /// `video_id`, `channel`.
  newsVideoFailed('news_video_failed'),

  /// Props: `topic_id`, `followed`, `was_default`.
  newsTopicChanged('news_topic_changed'),

  /// Props: `domain`, `preference` (`prefer` | `mute` | `none`).
  newsSourceChanged('news_source_changed'),

  /// Tanda 3a. Sin ticker, monto ni nombre de meta en ninguna prop.
  /// Se abrió la tarjeta de rayos X del chat.
  xrayOpened('xray_opened'),

  /// Se abrió la tarjeta de dividendos estimados del chat.
  dividendsOpened('dividends_opened'),

  /// Props: `side` (`add` | `sell`), `surface` (`chat` | `sheet`), `held`
  /// (bool: el activo ya estaba en la cartera).
  simulateRun('simulate_run'),

  /// Props: `status` (`started` | `saved` | `cancelled`), `capped` (bool).
  importFromChat('import_from_chat'),

  /// Props: `surface` (`inbox` | `push`).
  whyMovedOpened('why_moved_opened'),

  /// Tanda 3b. Props: `surface` (`chat` | `screen` | `home`), `annual`
  /// (`ok` | `locked` | `not_shown`). Sin ticker ni monto.
  pricePerformanceViewed('price_performance_viewed'),

  /// Props: `source` (`app` | `porty` | `sync`), `kind` (`outside` |
  /// `invested`). Sin monto ni nombre de meta.
  goalContribLogged('goal_contrib_logged'),

  /// Props: `answer` (`logged` | `not_contribution`).
  goalContribAskAnswered('goal_contrib_ask_answered'),

  /// Guía para traer la cartera. Props: `way` (`broker` | `file` | `write` |
  /// `manual`), `step` (`opened` | `started` | `stuck` | `loaded` |
  /// `finished`).
  portfolioSetup('portfolio_setup'),

  /// Terminó la presentación de Noticias. Props: `exit` (`topics` | `skip`),
  /// `changed` (cuántos temas tocó).
  newsIntroDone('news_intro_done'),

  /// Operar en práctica (cuenta demo, solo develop). Sin ticker ni montos.
  /// Vio la tarjeta con el precio. Props: `side` (`buy` | `sell`), `origin`
  /// (`screen` | `chat`).
  practiceOrderPreviewed('practice_order_previewed'),

  /// La confirmó. Props: las de arriba y `seconds_to_confirm`.
  practiceOrderConfirmed('practice_order_confirmed'),

  /// Terminó. Props: `side`, `status` (`filled` | `rejected` |
  /// `unresolved`), `reject_reason`.
  practiceOrderResolved('practice_order_resolved');

  const ProductEvent(this.wire, {this.once = false});

  final String wire;

  /// Se registra una sola vez por teléfono (lo que mide es "la primera").
  final bool once;
}

/// Cómo llegó la cartera (prop `method` de [ProductEvent.portfolioLoaded]).
abstract final class PortfolioLoadMethod {
  static const manual = 'manual';
  static const file = 'file';
  static const screenshot = 'screenshot';
  static const etoro = 'etoro';
  static const binance = 'binance';
  static const snaptrade = 'snaptrade';
  static const chat = 'chat';

  /// Escribió lo que tiene y Porty lo leyó.
  static const note = 'note';
}

/// Registra eventos de producto en `product_events`. Nunca rompe ni demora
/// un flujo: sin sesión, sin red o con cualquier error, no pasa nada.
class ProductEvents {
  ProductEvents({
    required SupabaseClient? Function() client,
    required SharedPreferences? Function() prefs,
  }) : _client = client,
       _prefs = prefs;

  final SupabaseClient? Function() _client;
  final SharedPreferences? Function() _prefs;

  static const _onceKey = 'product_events_once';
  final _sentThisRun = <String>{};

  void log(ProductEvent event, [Map<String, Object?> props = const {}]) {
    unawaited(_log(event, props));
  }

  Future<void> _log(ProductEvent event, Map<String, Object?> props) async {
    try {
      final client = _client();
      final user = client?.auth.currentUser;
      if (client == null || user == null) return;
      // Por usuario: otro login en el mismo teléfono es otro embudo.
      final onceId = '${user.id}:${event.wire}';
      final prefs = _prefs();
      if (event.once) {
        final sent = prefs?.getStringList(_onceKey) ?? const [];
        if (_sentThisRun.contains(onceId) || sent.contains(onceId)) return;
        _sentThisRun.add(onceId);
      }
      await client.from('product_events').insert({
        'name': event.wire,
        'props': props,
      });
      if (event.once && prefs != null) {
        final sent = prefs.getStringList(_onceKey) ?? const [];
        await prefs.setStringList(_onceKey, [...sent, onceId]);
      }
    } catch (_) {
      // Medir nunca le cuesta nada al usuario.
    }
  }
}

final productEventsProvider = Provider<ProductEvents>(
  (ref) => ProductEvents(
    // Sin Supabase o sin preferencias (tests de otras pantallas): no mide.
    client: () {
      try {
        return ref.read(supabaseClientProvider);
      } catch (_) {
        return null;
      }
    },
    prefs: () {
      try {
        return ref.read(sharedPreferencesProvider);
      } catch (_) {
        return null;
      }
    },
  ),
);

/// Por dónde llegó la cartera en este momento (lo anota cada flujo de carga
/// al terminar). Lo lee la Home cuando la cartera pasa de vacía a tener
/// posiciones: es el `method` de [ProductEvent.portfolioLoaded].
final portfolioLoadMethodProvider = StateProvider<String?>((ref) => null);
