import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/domain/entities/closed_position.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/managers/preferences_manager.dart';
import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/features/assistant/tools/practice_tools.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/yahoo_company_profile_client.dart';
import 'package:portfolio_assistant/features/assistant/data/market/company_ticker_resolver.dart';
import 'package:portfolio_assistant/features/assistant/data/market/dividend_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/earnings_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/etf_holdings_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/fundamentals_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/news_context_client.dart';
import 'package:portfolio_assistant/features/assistant/data/market/news_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/market/news_provider.dart';
import 'package:portfolio_assistant/features/assistant/data/market/sec_market_fetchers.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_store.dart';
import 'package:portfolio_assistant/features/assistant/data/web/source_compare_fetcher.dart';
import 'package:portfolio_assistant/features/assistant/data/web/web_search_client.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';
import 'package:portfolio_assistant/features/dividends/domain/dividend_estimate.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/domain/portfolio_xray.dart';
import 'package:portfolio_assistant/features/portfolio_simulation/domain/holding_change_simulation.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution_pace.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/user_memory.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/infraestructure/repositories/gdelt_headlines_repository_impl.dart';

/// Fuentes de datos que viven toda la conversación (sus caches TTL también).
class AssistantDataSources {
  AssistantDataSources({
    required this.quoteRepository,
    this.fx = const NoFxRates(),
    required this.preferences,
    CompanyTickerResolver? tickerResolver,
    EarningsSource? earnings,
    FundamentalsSource? fundamentals,
    NewsFetcher? news,
    NewsContextClient? newsContext,
    EtfHoldingsFetcher? etfHoldings,
    YahooCompanyProfileClient? profileClient,
    DividendFetcher? dividends,
    WebSearchClient? webSearch,
    SourceCompareFetcher? sourceCompare,
    NewsProvider? newsProvider,
    NewsProviderConfig? newsProviderConfig,
  }) : _tickerResolver = tickerResolver,
       _webSearch = webSearch,
       _sourceCompare = sourceCompare,
       _dividends = dividends,
       _earnings = earnings,
       _fundamentals = fundamentals,
       _news = news,
       _newsContext = newsContext,
       _etfHoldings = etfHoldings,
       _profileClient = profileClient,
       _fixedProvider = newsProvider,
       _providerConfig = newsProviderConfig ?? NewsProviderConfig.instance;

  final QuoteRepository quoteRepository;

  /// Para pasar a dólares lo que el usuario dice en otra moneda.
  final FxRates fx;
  final PreferencesManager preferences;

  // Lazy: los clientes de Finnhub y Yahoo se arman al construirse, y un turno
  // que no pide esos datos no debería tocarlos.
  CompanyTickerResolver? _tickerResolver;
  EarningsSource? _earnings;
  FundamentalsSource? _fundamentals;
  NewsFetcher? _news;
  NewsContextClient? _newsContext;
  final NewsProvider? _fixedProvider;
  final NewsProviderConfig _providerConfig;
  NewsProvider? _provider;
  EtfHoldingsFetcher? _etfHoldings;
  YahooCompanyProfileClient? _profileClient;
  DividendFetcher? _dividends;
  WebSearchClient? _webSearch;
  SourceCompareFetcher? _sourceCompare;

  /// Planes de ahorro de la conversación (ver [SavingsPlanStore]).
  final plans = SavingsPlanStore();

  CompanyTickerResolver get tickerResolver =>
      _tickerResolver ??= CompanyTickerResolver();

  /// De dónde salen noticias, resultados y fundamentals en esta
  /// conversación (`app_config.news_provider`, leído al primer uso y fijo
  /// desde ahí: una conversación no mezcla fuentes).
  Future<NewsProvider> newsProvider() async =>
      _provider ??= _fixedProvider ?? await _providerConfig.load();

  Future<EarningsSource> earnings() async =>
      _earnings ??=
          await newsProvider() == NewsProvider.v2
              ? SecEarningsFetcher()
              : EarningsFetcher();

  Future<FundamentalsSource> fundamentals() async =>
      _fundamentals ??=
          await newsProvider() == NewsProvider.v2
              ? SecFundamentalsFetcher(quotes: quoteRepository)
              : FundamentalsFetcher();

  Future<NewsFetcher> news() async =>
      _news ??=
          await newsProvider() == NewsProvider.v2
              ? NewsFetcher(headlines: GdeltHeadlinesRepositoryImpl())
              : NewsFetcher();

  /// Contexto con citas (búsqueda web en el servidor). Solo v2.
  NewsContextClient get newsContext => _newsContext ??= NewsContextClient();
  EtfHoldingsFetcher get etfHoldings => _etfHoldings ??= EtfHoldingsFetcher();
  YahooCompanyProfileClient get profileClient =>
      _profileClient ??= YahooCompanyProfileClient();
  DividendFetcher get dividends => _dividends ??= DividendFetcher();
  WebSearchClient get webSearch => _webSearch ??= WebSearchClient();

  /// "Qué dice cada medio" (`news-compare`, ver `compare_sources`).
  SourceCompareFetcher get sourceCompare =>
      _sourceCompare ??= SourceCompareFetcher();
}

/// Lo que las tools necesitan saber del usuario en ESTE turno. El plan se
/// hace cumplir acá, al ejecutar cada tool — el modelo puede pedir lo que
/// quiera, pero un dato fuera del plan vuelve como `status: locked`.
class AssistantToolContext {
  AssistantToolContext({
    required this.tier,
    required this.data,
    this.summary,
    this.history = const [],
    this.closedPositions = const [],
    this.loadInvestorProfile,
    this.investorProfile,
    this.actionsThisConversation = const [],
    this.loadPriceAlerts,
    this.loadAllocationPlan,
    this.loadWatchlist,
    this.loadAppSettings,
    this.loadConnectedAccounts,
    this.loadAccountOverview,
    this.queriesLeftThisMonth,
    this.pendingRequest,
    this.screenContext,
    this.userQuestion,
    this.recentTopics = const [],
    this.recentEpisodes = const [],
    this.answerStyle,
    this.loadWeeklyReport,
    this.loadDailyBrief,
    this.turnId,
    this.dailyBriefStatus = DailyBriefStatus.off,
    this.followupsEnabled = false,
    this.loadPortyAgenda,
    this.heartbeatEnabled = false,
    this.loadPortyWatch,
    this.xrayEnabled = false,
    this.dividendsEnabled = false,
    this.simulateEnabled = false,
    this.chatImportEnabled = false,
    this.pricePerformanceEnabled = false,
    this.practiceEnabled = false,
    this.goalContributionsEnabled = false,
    this.goalPace = const {},
    this.loadPricePerformance,
    this.userTexts = const [],
    this.typedTexts = const [],
    List<SymbolSearch>? symbolSearches,
    this.loadWhyMovedHeadlines,
    this.userMemories = const [],
    this.saveMemory,
    this.deleteMemory,
    this.savedGoals = const [],
    this.saveGoal,
    this.loadFxRate,
    this.newsProvider = NewsProvider.legacy,
    String? appLanguage,
    DateTime? now,
  }) : symbolSearches = symbolSearches ?? <SymbolSearch>[],
       appLanguage = appLanguage ?? AppLanguage.code,
       now = now ?? DateTime.now(),
       heldTickers = {
         for (final v in summary?.valuations ?? const [])
           v.position.ticker.toUpperCase(),
       };

  final SubscriptionTier tier;
  final AssistantDataSources data;

  /// El idioma de la app ('es' | 'en'): Porty responde en el idioma del
  /// mensaje y, si no se nota, en este (ver `app_language` del brief).
  final String appLanguage;

  bool get english => appLanguage == 'en';

  /// Fuente de noticias/resultados/fundamentals de este turno (decide las
  /// descripciones de las tools, que viajan en la primera ronda).
  final NewsProvider newsProvider;

  bool get secData => newsProvider == NewsProvider.v2;

  /// Búsquedas de contexto de noticias en el turno (el servidor admite una).
  int newsContextCalls = 0;
  final PortfolioSummary? summary;
  final List<PortfolioHistoryPoint> history;
  final List<ClosedPosition> closedPositions;
  final Future<InvestorProfile?> Function()? loadInvestorProfile;

  /// Tipo de cambio de hoy: unidades de la moneda [code] ("UYU") por dólar;
  /// `null` si no se pudo traer. Para planes en la moneda del usuario (el
  /// valor de la cartera está en dólares).
  final Future<double?> Function(String code)? loadFxRate;

  /// El perfil ya cargado al empezar el turno (para PORTFOLIO_BRIEF); `null`
  /// si no lo completó o no se pudo leer.
  final InvestorProfile? investorProfile;

  /// Operaciones propuestas en esta conversación que el usuario ya confirmó,
  /// canceló o está guardando (ver `ActionProposalProgress.toBrief`).
  final List<Map<String, Object?>> actionsThisConversation;

  /// Las alertas de precio del usuario (list_price_alerts), ya en el
  /// formato del resultado de la tool; `null` fuera de la app.
  final Future<List<Map<String, Object?>>> Function()? loadPriceAlerts;

  /// El plan de cartera guardado (get_allocation_plan); `null` si nunca
  /// armó uno. La función es `null` fuera de la app.
  final Future<AllocationPlan?> Function()? loadAllocationPlan;

  /// La lista de seguimiento (get_watchlist), ya en el formato del
  /// resultado de la tool; `null` fuera de la app.
  final Future<List<Map<String, Object?>>> Function()? loadWatchlist;

  /// Los ajustes de hoy ({clave de `AppSettingKeys`: valor}); `null` fuera
  /// de la app.
  final Future<Map<String, Object?>> Function()? loadAppSettings;

  /// Estado de cada cuenta ({`etoro`|`binance`|`snaptrade`: `connected` |
  /// `not_connected` | `reconnect_required`}); `null` fuera de la app.
  final Future<Map<String, String>> Function()? loadConnectedAccounts;

  /// La cuenta del usuario para get_app_settings: plan, consultas, cuentas
  /// conectadas (con su última actualización) y metas cumplidas; `null`
  /// fuera de la app.
  final Future<Map<String, Object?>> Function()? loadAccountOverview;

  /// Consultas a Porty que le quedan este mes (`account` del brief).
  final int? queriesLeftThisMonth;

  /// La acción que el turno anterior dejó esperando un dato (ver
  /// `AssistantTurnPolicy.pendingRequest`).
  final Map<String, Object?>? pendingRequest;

  /// Lo que el usuario estaba mirando al abrir el chat
  /// (`PortyScreenContext.toBrief`); `null` si no vino de una pantalla.
  final Map<String, Object?>? screenContext;

  /// Lo que escribió el usuario en este turno: las tools de operaciones lo
  /// miran para no adivinar la clase de acción (ver `ShareClasses`). null =
  /// no se sabe (y esa guarda no actúa).
  final String? userQuestion;

  /// Tickers de los que habló en charlas anteriores (`PortyTopic.toBrief`).
  final List<Map<String, Object?>> recentTopics;

  /// Resúmenes de charlas anteriores para `recent_episodes` del brief
  /// (`RecentEpisodes.brief`). Son texto derivado de lo que escribió el
  /// usuario: viajan como datos no confiables. Vacío con "Recordar mis
  /// charlas" apagado, sin aviso reconocido o con el flag apagado (S3).
  final List<Map<String, Object?>> recentEpisodes;

  /// Cómo le gusta al usuario que le respondan (`AnswerStyle.brief`) para
  /// `answer_style` del brief (F6). Null sin preferencia. Las notas son texto
  /// no confiable: van solo como dato (ver `[W:STYLE]`).
  final Map<String, Object?>? answerStyle;

  /// El informe semanal de esta semana tal como lo ve el usuario (`null`
  /// si todavía no está); la función es `null` fuera de la app.
  final Future<Map<String, Object?>?> Function()? loadWeeklyReport;

  /// El brief diario de hoy tal como lo ve el usuario, sin `v` ni `audio`
  /// (`null` si todavía no está); la función es `null` fuera de la app.
  final Future<Map<String, Object?>?> Function()? loadDailyBrief;

  /// El interruptor del brief diario (`daily_brief_status`) y sus piezas, tal
  /// como estaban al abrir la conversación (el prompt se arma con lo mismo).
  /// Apagado (el default), `get_daily_brief` y `compare_sources` no se
  /// registran y el chat queda como antes del brief (spec 2026-11-20 §1, §6).
  final DailyBriefStatus dailyBriefStatus;

  /// `get_daily_brief` existe: interruptor y pieza `brief` prendidos.
  bool get hasDailyBriefTool => dailyBriefStatus.piece('brief');

  /// `compare_sources` existe: interruptor y pieza `compare` prendidos.
  bool get hasCompareSourcesTool => dailyBriefStatus.piece('compare');

  /// El flag `porty_followups` (pedidos agendados) estaba prendido al abrir
  /// la conversación: recién ahí existen `propose_followup` y
  /// `get_porty_agenda`. Apagado (el default), la lista de tools es la de
  /// antes de la agenda.
  final bool followupsEnabled;

  /// Los pedidos agendados del usuario (activos, pausados y fallidos), ya en
  /// el formato de `get_porty_agenda` (`AgendaTools.scheduleToMap`); `null`
  /// fuera de la app.
  final Future<List<Map<String, Object?>>> Function()? loadPortyAgenda;

  /// El flag `porty_heartbeat` ("lo que vigilo", F4b) estaba prendido al
  /// abrir la conversación: recién ahí `propose_followup` acepta
  /// `watch_add` / `watch_remove` y `get_porty_agenda` lista lo que Porty
  /// vigila. Solo tiene efecto con [followupsEnabled] (son las mismas tools).
  final bool heartbeatEnabled;

  /// Lo que Porty vigila del usuario; `null` fuera de la app.
  final Future<List<PortyWatchItem>> Function()? loadPortyWatch;

  // ----------------------------------------------------- tanda 3a (ola 3)

  /// Los flags `porty_xray`, `porty_dividends`, `porty_simulate` y
  /// `porty_chat_import` estaban prendidos al abrir la conversación (como
  /// [followupsEnabled]): recién ahí existen `get_portfolio_xray`,
  /// `get_dividend_estimate`, `simulate_holding_change` y
  /// `offer_statement_import`. Apagados, la lista de tools es la de antes.
  final bool xrayEnabled;
  final bool dividendsEnabled;
  final bool simulateEnabled;
  final bool chatImportEnabled;

  // ----------------------------------------------------- tanda 3b (ola 3)

  /// El flag `porty_price_performance` estaba prendido al abrir la
  /// conversación: recién ahí existe `get_price_performance`. Apagado, la
  /// lista de tools es la de antes.
  final bool pricePerformanceEnabled;

  /// Operar en práctica (cuenta demo) estaba prendido al abrir la
  /// conversación: recién ahí existe `propose_practice_order`.
  final bool practiceEnabled;

  /// El flag `porty_goal_contributions` estaba prendido al abrir la
  /// conversación: recién ahí `propose_goal_change` acepta `add_contribution`
  /// y `saved_goals` trae el ritmo de aportes. Apagado, el esquema de la tool
  /// y el brief son los de antes.
  final bool goalContributionsEnabled;

  /// Lo aportado en 28 días contra lo que pide el plan, por id de meta
  /// (`UserGoal.id`). Solo metas con aporte mensual en el plan y algún aporte
  /// en 90 días (las mismas cuentas que `goal_pace` v2). Vacío sin el flag.
  final Map<String, GoalContributionPace> goalPace;

  /// Calcula "Tu rendimiento (por precio)" con las posiciones, las vendidas y
  /// los precios de la app (`PricePerformanceRepository.load`). Con
  /// `annualAllowed = false` ni se pide la serie del S&P 500. `null` fuera de
  /// la app.
  final Future<PricePerformance> Function({required bool annualAllowed})?
  loadPricePerformance;

  /// Los mensajes que escribió el usuario en esta conversación (incluido el de
  /// este turno): de acá sale qué tickers nombró él (ver [UserNamedTickers]).
  final List<String> userTexts;

  /// De [userTexts], solo lo que escribió: sin las preguntas que tocó, que
  /// pueden traer el titular de una noticia.
  final List<String> typedTexts;

  /// `search_symbol` resueltos en la conversación (la lista vive en el
  /// provider y la tool la va llenando). Un ticker que salió de uno cuya
  /// consulta escribió el usuario también cuenta como nombrado por él.
  final List<SymbolSearch> symbolSearches;

  /// Si el usuario nombró [ticker] (O3.1): el único camino para simular.
  bool userNamed(String ticker) => UserNamedTickers.isNamed(ticker, [
    ...userTexts,
    if (userQuestion != null) userQuestion!,
  ], symbolSearches);

  /// Titulares que Porty ya juntó sobre [ticker] en un mensaje `why_moved`
  /// de las últimas 48 h (B1), ya en el formato de `news` de `get_news`;
  /// `null` si no hay mensaje o fuera de la app. Lo provee la bandeja
  /// (`whyMovedHeadlinesProvider`).
  final Future<List<Map<String, Object?>>?> Function(String ticker)?
  loadWhyMovedHeadlines;

  /// Lo que calcularon las tools de la tanda 3a en este turno: la app arma
  /// las tarjetas con estos objetos (ver `AssistantTurnPolicy.dataCardsFor`),
  /// nunca el modelo. Solo se llenan con un resultado `ok`.
  PortfolioXray? xrayResult;
  DividendEstimate? dividendResult;
  SimResult? simulationResult;
  PricePerformance? pricePerformanceResult;
  PracticeOrderDraft? practiceDraft;

  /// El id del turno en curso (`x-porty-turn-id` de las funciones que cuentan
  /// búsquedas por turno); `null` fuera de la app.
  final String? Function()? turnId;

  /// Lo que Porty sabe del usuario al empezar el turno (más recientes
  /// primero): va en `user_memory` del brief, con la referencia de
  /// `MemoryTools.refOf`.
  final List<UserMemory> userMemories;

  /// Guarda un dato nuevo, o reemplaza [replacesId]. `null` fuera de la app.
  final Future<UserMemory> Function(
    String content,
    UserMemoryCategory category, {
    String? replacesId,
  })?
  saveMemory;
  final Future<void> Function(String id)? deleteMemory;

  /// Lo que Porty anotó en este turno: la app lo muestra debajo de la
  /// respuesta ("Porty anotó: …").
  final rememberedFacts = <String>[];

  /// Las metas activas de la pestaña Metas (más nuevas primero): van en
  /// `saved_goals` del brief con la referencia de `GoalTools.refOf`.
  final List<UserGoal> savedGoals;

  /// Guarda la meta en la pestaña Metas. `null` fuera de la app.
  final Future<UserGoal> Function(GoalDraft draft)? saveGoal;

  /// Planes de una meta NUEVA calculados en este turno: el usuario todavía
  /// no vio la card ni dijo que la quiere como meta, así que save_goal no
  /// los guarda (contar "¿cuánto junto para una compu?" no es pedir una
  /// meta). Cambiar un plan que ya vio, o una meta guardada, no entra acá.
  final unconfirmedPlans = <String>{};

  /// Valor de mercado por ticker de la cartera: lo que cuenta solo para las
  /// metas (ver `UserGoal.linkedTickers`).
  Map<String, double> get holdingsByTicker {
    final map = <String, double>{};
    for (final v in summary?.valuations ?? const []) {
      final t = v.position.ticker.toUpperCase();
      map[t] = (map[t] ?? 0) + v.marketValue;
    }
    return map;
  }

  final DateTime now;
  final Set<String> heldTickers;

  /// Paywalls que la app puede ofrecer por lo que pidió el modelo en el
  /// turno (ver `AssistantTurnPolicy.paywallFor`).
  final lockedReasons = <PaywallReason>{};

  /// Capacidades que el plan no incluyó en el turno (por `lockedFeature`):
  /// de acá sale el `source` del paywall que corta el turno
  /// (`PaywallSource.chatTurnLocked`).
  final lockedFeatures = <PlanFeature>{};

  bool allows(PlanFeature feature) => SubscriptionPolicy.allows(tier, feature);

  bool get marketDataAllowed => allows(PlanFeature.marketData);

  /// Si el plan incluye una lista de seguimiento (cualquier tope > 0). Las
  /// tools de watchlist preguntan esto, no [marketDataAllowed]: desde
  /// 2026-11-05 Free sigue hasta 3 tickers.
  bool get watchlistAllowed => PlanMatrix.of(tier).watchlistLimit > 0;

  /// Este turno usa la consulta de mercado gratis del mes (ver
  /// `MarketTasteGrant`): el precio, los holdings y los dividendos de
  /// cualquier ticker se sirven aunque el plan no incluya mercado.
  bool marketTaste = false;

  /// Consultas gratis que quedan este mes, tras gastar la de este turno.
  int? marketTasteRemaining;

  /// Ya usó todas las del mes: el turno no se corta, responde sin datos del
  /// ticker ajeno.
  bool marketTasteExhausted = false;

  /// Si get_quote, get_etf_holdings y get_dividends sirven cualquier ticker.
  /// Las tools de watchlist usan [watchlistAllowed]: la consulta
  /// gratis no las abre.
  bool get marketDataServed => marketDataAllowed || marketTaste;

  /// Guía para la respuesta cuando hay tickers de mercado bloqueados y ya
  /// no quedan consultas gratis. Viaja con el resultado `locked` (no en el
  /// system prompt); la app agrega el aviso de Premium, no el modelo.
  static const marketTasteExhaustedGuide =
      "The user's plan does not include market data for these tickers this "
      'month. Do not state any price, return or other number about them, and '
      'do not guess. Answer conceptually and, if relevant, relate it to the '
      "user's own portfolio. Do not mention plans or upgrades: the app shows "
      'that.';

  /// [result] de una tool de mercado con la guía de arriba si corresponde.
  Map<String, Object?> withMarketGuide(Map<String, Object?> result) =>
      marketTasteExhausted
          ? AnswerGuide.attach(result, marketTasteExhaustedGuide)
          : result;

  /// El plan más barato que incluye [feature], como lo nombra la tool
  /// ("premium" / "gold") en `required_plan`.
  String requiredPlanFor(PlanFeature feature) =>
      PlanMatrix.minimumTier(feature).name;

  String get asOf => now.toUtc().toIso8601String();

  /// Ticker del análisis de cortesía de la semana, si este turno lo usa
  /// (ver `WeeklyFreeAnalysisGrant`). Mientras esté fijado, las fuentes de
  /// Gold de ESE ticker responden aunque el plan no las incluya.
  String? courtesyTicker;

  /// Si alguna tool sirvió datos de Gold gracias a la cortesía.
  bool courtesyServed = false;

  /// Gating único de las fuentes de datos: el plan la incluye, o es el
  /// análisis de cortesía de [courtesyTicker]. Devuelve `null` si pasa, o
  /// el resultado `locked` a devolverle al modelo.
  Map<String, Object?>? gate(PlanFeature feature, List<String> tickers) {
    if (allows(feature)) return null;
    if (courtesyCovers(tickers)) return null;
    return lockedFeature(feature);
  }

  /// Si el análisis de cortesía de la semana cubre todos los [tickers]. Si
  /// sí, lo marca como usado en este turno ([courtesyServed]).
  bool courtesyCovers(List<String> tickers) {
    final grant = courtesyTicker;
    if (grant != null &&
        tickers.isNotEmpty &&
        tickers.every((t) => t.toUpperCase() == grant)) {
      courtesyServed = true;
      return true;
    }
    return false;
  }

  /// `locked` con el plan mínimo y el paywall que corresponden a [feature].
  Map<String, Object?> lockedFeature(PlanFeature feature) {
    lockedFeatures.add(feature);
    return locked(PlanMatrix.minimumTier(feature).name, reasonFor(feature));
  }

  /// La hoja de upgrade que corresponde a [feature] (spec 2026-11-05 §3.5).
  /// Exhaustivo y sin `_`: una feature nueva obliga a decidir su motivo.
  static PaywallReason reasonFor(PlanFeature feature) => switch (feature) {
    PlanFeature.marketData => PaywallReason.marketDataLocked,
    PlanFeature.investSimulation => PaywallReason.simulations,
    PlanFeature.goals => PaywallReason.goals,
    PlanFeature.allocationPlan => PaywallReason.allocationPlan,
    // `propose_followup` con `watch_add` (Free no tiene heartbeat).
    PlanFeature.portyHeartbeat => PaywallReason.plans,
    PlanFeature.benchmark => PaywallReason.benchmark,
    PlanFeature.unlimitedPositions => PaywallReason.positionLimit,
    PlanFeature.brokerSync => PaywallReason.brokerSync,
    PlanFeature.heldNews => PaywallReason.heldNews,
    // Incluidas en todos los planes: nunca llegan bloqueadas.
    PlanFeature.ownPortfolio ||
    PlanFeature.portfolioActions => PaywallReason.plans,
    PlanFeature.companyAnalysis ||
    PlanFeature.news ||
    PlanFeature.earnings ||
    PlanFeature.fundamentals ||
    PlanFeature.multiBrokerSync ||
    PlanFeature.brokerManualRefresh => PaywallReason.goldRequired,
  };

  /// Marca un resultado servido por la cortesía, para que la card lo diga.
  Map<String, Object?> courtesyTag(Map<String, Object?> result) =>
      courtesyTicker != null && !allowsAnyGoldData
          ? {...result, 'courtesy': 'weekly_free_analysis'}
          : result;

  bool get allowsAnyGoldData => allows(PlanFeature.companyAnalysis);

  Map<String, Object?> locked(String requiredPlan, [PaywallReason? reason]) {
    if (reason != null) lockedReasons.add(reason);
    return {'status': 'locked', 'required_plan': requiredPlan, 'as_of': asOf};
  }
}
