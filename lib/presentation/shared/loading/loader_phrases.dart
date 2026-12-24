import 'package:easy_localization/easy_localization.dart';

/// Frases que Porty va diciendo debajo de sí mismo en un `PortyLoader`,
/// según lo que se está cargando. Cada pantalla de carga usa las suyas: así
/// el usuario sabe qué está pasando ("Buscando noticias…") en vez de un
/// "Un momento…" genérico.
///
/// Las frases van en orden (la primera es la que se anuncia al lector de
/// pantalla) y rotan en loop. Describen lo que la app hace de verdad en esa
/// espera: nada de "analizando el mercado" si solo se lee de la base.
enum LoaderPhrases {
  /// Cualquier espera sin contexto propio (`ContentStateWidget`).
  generic(['loader_generic_1', 'loader_generic_2', 'loader_generic_3']),

  /// Feed de Noticias.
  news(['loader_news_1', 'loader_news_2', 'loader_news_3', 'loader_news_4']),

  /// "El mercado hoy" (pantalla y tarjeta del feed).
  marketToday(['loader_market_1', 'loader_market_2', 'loader_market_3']),

  /// Noticias de un tema.
  newsTopic([
    'loader_news_topic_1',
    'loader_news_topic_2',
    'loader_news_topic_3',
  ]),

  /// Preferencias de noticias (temas y fuentes).
  newsPreferences(['loader_news_prefs_1', 'loader_news_prefs_2']),

  /// Informe semanal que Porty todavía está escribiendo.
  weeklyReportWriting([
    'loader_weekly_writing_1',
    'loader_weekly_writing_2',
    'loader_weekly_writing_3',
    'loader_weekly_writing_4',
  ]),

  /// Informe semanal ya escrito que se está abriendo.
  weeklyReportOpening(['loader_weekly_opening_1', 'loader_weekly_opening_2']),

  /// Mi plan de cartera.
  allocation([
    'loader_allocation_1',
    'loader_allocation_2',
    'loader_allocation_3',
  ]),

  /// Rendimiento por precio.
  performance([
    'loader_performance_1',
    'loader_performance_2',
    'loader_performance_3',
  ]),

  /// Lista de seguimiento.
  watchlist(['loader_watchlist_1', 'loader_watchlist_2']),

  /// Conexión con Binance.
  binance(['loader_binance_1', 'loader_binance_2']),

  /// Conexión con un broker por SnapTrade.
  broker(['loader_broker_1', 'loader_broker_2']),

  /// Perfil de inversor.
  investorProfile(['loader_investor_profile_1', 'loader_investor_profile_2']),

  /// "Lo que sé de vos".
  portyMemory(['loader_memory_1', 'loader_memory_2']),

  /// Actividad de Porty.
  portyActivity(['loader_activity_1', 'loader_activity_2']),

  /// Lo que Porty tiene agendado (avisos y chequeos).
  portyAgent(['loader_agent_1', 'loader_agent_2']),

  /// Un mensaje de Porty.
  portyMessage(['loader_message_1', 'loader_message_2']),

  /// Respuestas que el usuario mandó.
  sentSamples(['loader_samples_1', 'loader_samples_2']);

  const LoaderPhrases(this.keys);

  /// Claves de traducción, en el orden en que se muestran.
  final List<String> keys;

  /// Las frases traducidas, listas para `PortyLoader(messages: …)`.
  List<String> lines() => [for (final k in keys) k.tr()];
}
