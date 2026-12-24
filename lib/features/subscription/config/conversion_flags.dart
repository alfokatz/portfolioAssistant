import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/assistant/data/porty_rollout_flag.dart';

/// Interruptores de conversión a pago (filas de `app_config`, formato de
/// [PortyRolloutFlag]): se apagan desde el servidor sin publicar la app.
abstract final class ConversionFlags {
  /// El selector Mensual / Anual del paywall. Igual solo aparece si la
  /// tienda devuelve los productos anuales.
  static final paywallAnnual = PortyRolloutFlag('paywall_annual');

  /// El selector abre en Anual en vez de Mensual (sale apagado: la fila de
  /// `app_config` va en 0 %). El precio anual completo sigue siendo el que
  /// se ve y el mensual está a un toque.
  static final paywallAnnualFirst = PortyRolloutFlag('paywall_annual_first');

  /// Salida "traela con una captura" en las pantallas bloqueadas de
  /// Binance y SnapTrade.
  static final brokerScreenshotExit = PortyRolloutFlag(
    'broker_screenshot_exit',
  );

  /// Las filas "que se actualice sola" y "¿te aviso el sábado?" al final
  /// del diagnóstico.
  static final diagnosisBridge = PortyRolloutFlag('diagnosis_bridge');

  /// Mostrar los planes una vez, al cerrar el primer diagnóstico.
  static final plansAfterDiagnosis = PortyRolloutFlag('plans_after_diagnosis');

  /// La línea de cuota baja del chat (la lee el asistente).
  static final quotaNudge = PortyRolloutFlag('quota_nudge');

  /// Avisos del plan siguiente en el widget de Android / iOS (salen
  /// apagados: la fila de `app_config` va en 0 %).
  static final widgetTeasersAndroid = PortyRolloutFlag(
    'widget_teasers_android',
  );
  static final widgetTeasersIos = PortyRolloutFlag('widget_teasers_ios');

  /// Porty agente, F2: la hoja de varias acciones, el recibo con "Deshacer"
  /// y la pantalla "Lo que hizo Porty". Sale apagado (fila en 0 %).
  static final portyActionBatch = PortyRolloutFlag('porty_action_batch');

  /// Porty agente, F5a: "Útil" / "No era eso" debajo de cada respuesta y el
  /// envío de muestras con consentimiento. Sale apagado (fila en 0 %).
  static final portyAnswerFeedback = PortyRolloutFlag('porty_answer_feedback');

  /// Porty agente, F1: los resúmenes de charlas ("Charlas recientes", el
  /// aviso de primer uso y el envío al servidor). Lo decide también
  /// `porty-episode`. Sale apagado (fila en 0 %) hasta publicar la Política
  /// de Privacidad y las etiquetas de las tiendas.
  static final portyEpisodes = PortyRolloutFlag('porty_episodes');

  /// Porty agente, F3: la tarjeta de apertura y los próximos pasos del chat.
  /// Sale apagado (fila en 0 %).
  static final portyOpening = PortyRolloutFlag('porty_opening');

  /// Porty agente, F4a: los pedidos agendados ("avisame cada lunes…"), la
  /// bandeja con los mensajes de Porty y "Avisos de Porty" en Notificaciones.
  /// Lo decide también el servidor (trigger de alta y runner). Sale apagado
  /// (fila en 0 %).
  static final portyFollowups = PortyRolloutFlag('porty_followups');

  /// Porty agente, F4b: el heartbeat ("lo que vigilo" y los avisos que Porty
  /// decide solo). Lo decide también el servidor. Sale apagado (fila en 0 %).
  static final portyHeartbeat = PortyRolloutFlag('porty_heartbeat');

  /// Porty agente, F6: el dreaming semanal ("Ordené tu memoria") y el estilo
  /// de respuesta. Lo decide también el servidor. Sale apagado (fila en 0 %).
  static final portyDreaming = PortyRolloutFlag('porty_dreaming');

  /// Tanda 3a (ola 3). Todos salen apagados (fila en 0 %) y no suben antes
  /// de que la ola 1 esté prendida con 2 semanas de lectura.
  ///
  /// B4: rayos X y costos de los fondos (tool + tarjeta del chat).
  static final portyXray = PortyRolloutFlag('porty_xray');

  /// B5: dividendos estimados (tool, tarjeta y línea ex-dividendo de la
  /// apertura).
  static final portyDividends = PortyRolloutFlag('porty_dividends');

  /// B3: "¿y si sumo/vendo X?" (tool, hoja y chip de simular).
  static final portyChatSimulate = PortyRolloutFlag('porty_simulate');

  /// B3: importar el resumen desde el chat.
  static final portyChatImport = PortyRolloutFlag('porty_chat_import');

  /// B1: "lo que se publicó sobre lo que se te movió". Lo decide también el
  /// servidor (heartbeat).
  static final portyWhyMoved = PortyRolloutFlag('porty_why_moved');

  /// Tanda 3b. B2: "Tu rendimiento (por precio)" (tool, tarjeta, pantalla y
  /// entrada en la Home). Sale apagado (fila en 0 %).
  static final portyPricePerformance = PortyRolloutFlag(
    'porty_price_performance',
  );

  /// Tanda 3b. B6: aportes a la meta (hoja, sección en la meta, pregunta de
  /// la apertura). Lo decide también el servidor (`goal_pace` v2). Sale
  /// apagado (fila en 0 %).
  static final portyGoalContributions = PortyRolloutFlag(
    'porty_goal_contributions',
  );
}

/// false sin sesión, sin red o sin la fila (falla cerrado).
final paywallAnnualEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    final userId = ref.read(supabaseAuthServiceProvider).currentUser?.id;
    return await ConversionFlags.paywallAnnual.enabledFor(userId);
  } catch (_) {
    // Sin Supabase inicializado (tests de otras pantallas): apagado.
    return false;
  }
});

Future<bool> _flagEnabled(Ref ref, PortyRolloutFlag flag) async {
  try {
    final userId = ref.read(supabaseAuthServiceProvider).currentUser?.id;
    return await flag.enabledFor(userId);
  } catch (_) {
    return false;
  }
}

/// Si el selector del paywall abre en Anual. false sin sesión, sin red o sin
/// la fila (falla cerrado).
final paywallAnnualFirstProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.paywallAnnualFirst),
);

/// false sin sesión, sin red o sin la fila (falla cerrado).
final brokerScreenshotExitEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.brokerScreenshotExit),
);

final diagnosisBridgeEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.diagnosisBridge),
);

/// false sin sesión, sin red o sin la fila (falla cerrado).
final plansAfterDiagnosisEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.plansAfterDiagnosis),
);

/// Lo lee el asistente para decidir la línea de cuota.
final quotaNudgeEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.quotaNudge),
);

/// Avisos del widget de Android. false sin sesión, sin red o sin la fila.
final widgetTeasersAndroidEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.widgetTeasersAndroid),
);

/// Avisos del widget de iOS. false sin sesión, sin red o sin la fila.
final widgetTeasersIosEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.widgetTeasersIos),
);

/// La hoja de varias acciones, el recibo y "Lo que hizo Porty" (F2).
final portyActionBatchEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyActionBatch),
);

/// El feedback por respuesta y las muestras con consentimiento (F5a).
final portyAnswerFeedbackEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyAnswerFeedback),
);

/// Resúmenes de charlas (F1). false sin sesión, sin red o sin la fila.
final portyEpisodesEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyEpisodes),
);

/// La apertura proactiva del chat (F3).
final portyOpeningEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyOpening),
);

/// Los pedidos agendados y la bandeja de mensajes de Porty (F4a).
final portyFollowupsEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyFollowups),
);

/// "Lo que vigilo" y el heartbeat (F4b).
final portyHeartbeatEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyHeartbeat),
);

/// El dreaming semanal y el estilo de respuesta (F6).
final portyDreamingEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyDreaming),
);

/// B4: rayos X y costos de los fondos.
final portyXrayEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyXray),
);

/// B5: dividendos estimados.
final portyDividendsEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyDividends),
);

/// B3: simular "¿y si sumo/vendo X?".
final portySimulateEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyChatSimulate),
);

/// B3: importar el resumen desde el chat.
final portyChatImportEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyChatImport),
);

/// B1: lo que se publicó sobre lo que se movió.
final portyWhyMovedEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyWhyMoved),
);

/// B2: pantalla, tarjeta y entrada de "Tu rendimiento (por precio)".
final portyPricePerformanceEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyPricePerformance),
);

/// B6: aportes a la meta.
final portyGoalContributionsEnabledProvider = FutureProvider<bool>(
  (ref) => _flagEnabled(ref, ConversionFlags.portyGoalContributions),
);
