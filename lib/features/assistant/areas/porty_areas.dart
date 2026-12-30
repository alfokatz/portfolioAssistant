/// Las áreas de Porty: cada tool y cada widget del chat pertenece a una.
/// Es el mapa para crecer sin que el prompt crezca (ver
/// docs/superpowers/research/2026-10-24-porty-escalable.md):
///
/// - cada área tiene un presupuesto de tokens fijos (sus tools y los
///   widgets que van siempre en el prompt), controlado por
///   `test/features/assistant/areas/porty_areas_test.dart`;
/// - lo que un área solo necesita DESPUÉS de traer sus datos (reglas de
///   respuesta y esquemas de sus widgets) se declara en [PortyAreaSpec.deferred]:
///   con el prompt "lean" no viaja en el prefijo fijo sino con el resultado
///   de la tool (`area_spec`, ver `AreaSpecs`), y solo cuando se usa.
///
/// El "router" es la elección de tools que el modelo ya hace en la primera
/// ronda: no hay una llamada extra para clasificar la pregunta.
enum PortyArea {
  /// Charla, formato y lo que no es de ningún área (texto, avisos).
  conversation,

  /// La cartera propia: posiciones, períodos, cerradas.
  portfolio,

  /// Precio y evolución de cualquier ticker; búsqueda de símbolos.
  market,

  /// Fundamentals, resultados, noticias, ETFs, dividendos, análisis.
  research,

  /// Ideas y simulaciones de inversión.
  invest,

  /// Metas de ahorro, jubilación y plan de compras.
  goals,

  /// Plan de cartera y lista de seguimiento.
  planning,

  /// Registrar operaciones, ajustes y cuentas conectadas.
  actions,

  /// Alertas de precio.
  alerts,

  /// Lo que Porty recuerda del usuario.
  memory,

  /// Los pedidos agendados de Porty (solo con el flag `porty_followups`).
  agenda,

  /// El informe semanal.
  report,

  /// Búsqueda en la web.
  web,
}

/// Lo que viaja con el resultado de [tool] en el prompt lean: las secciones
/// de reglas (por su encabezado exacto en `assistantPromptRules`) y los
/// widgets cuyo esquema solo hace falta con esos datos.
class DeferredSpec {
  const DeferredSpec({
    required this.tool,
    this.ruleSections = const [],
    this.widgets = const [],
    this.dailyBrief = false,
  });

  final String tool;
  final List<String> ruleSections;
  final List<String> widgets;

  /// Existe solo con el interruptor del brief diario prendido: apagado, ni
  /// la tool ni sus reglas ni su card están en el prompt (ver
  /// [PortyAreas.dailyBriefTools]).
  final bool dailyBrief;
}

class PortyAreaSpec {
  const PortyAreaSpec({
    required this.area,
    required this.tools,
    required this.widgets,
    required this.budgetTokens,
    this.deferred = const [],
  });

  final PortyArea area;

  /// Las tools del área (por nombre).
  final Set<String> tools;

  /// Los widgets del área, también los diferidos.
  final Set<String> widgets;

  /// Tokens fijos que el área puede ocupar en el prompt lean: definiciones
  /// de sus tools + esquemas de sus widgets no diferidos. Medido el
  /// 2026-10-24 (o200k estimado) con ~5 % de margen: lo nuevo entra en el
  /// presupuesto de su área o viaja con el resultado de su tool.
  final int budgetTokens;

  /// Qué carga cada tool del área recién al usarse (prompt lean).
  final List<DeferredSpec> deferred;

  Set<String> get deferredWidgets => {for (final d in deferred) ...d.widgets};

  /// Lo diferido que existe con el interruptor [dailyBrief] en ese estado.
  Iterable<DeferredSpec> deferredFor({required bool dailyBrief}) =>
      deferred.where((d) => dailyBrief || !d.dailyBrief);
}

abstract final class PortyAreas {
  static const all = <PortyAreaSpec>[
    PortyAreaSpec(
      area: PortyArea.conversation,
      tools: {},
      widgets: {
        'Column',
        'Text',
        'QaAnswerText',
        'QaTipBanner',
        'QaInfoList',
        'QaGoldTeaser',
      },
      budgetTokens: 850,
    ),
    PortyAreaSpec(
      area: PortyArea.portfolio,
      tools: {
        'get_portfolio_details',
        'get_portfolio_xray',
        'get_dividend_estimate',
        'get_price_performance',
      },
      widgets: {
        'QaPositionsSnapshot',
        'QaPeriodChange',
        'QaConcentrationBar',
        'QaPnLBreakdown',
        'QaTopMovers',
        'QaClosedPositionList',
        'QaPositionList',
        'QaComparisonRow',
      },
      // Tanda 3b (2026-12-09): 1650 → 1760 por get_price_performance (su
      // definición, medida ~146 tokens). Solo existe con
      // `porty_price_performance` prendido: sin el flag el área sigue en
      // ~1600. Es el esquema de la tool (incluye la regla de nombre "por
      // precio", O1): no puede diferirse. La regla de respuesta viaja en el
      // `answer_guide`.
      budgetTokens: 1760,
    ),
    PortyAreaSpec(
      area: PortyArea.market,
      tools: {'get_quote', 'search_symbol'},
      widgets: {
        'QaPriceChart',
        'QaCompareChart',
        'QaTickerSnapshot',
        'QaTickerMove',
        'QaMetricStrip',
      },
      budgetTokens: 1400,
    ),
    PortyAreaSpec(
      area: PortyArea.research,
      tools: {
        'get_fundamentals',
        'get_earnings',
        'get_news',
        'get_etf_holdings',
        'get_dividends',
        'compare_sources',
      },
      widgets: {
        'QaEarningsCalendar',
        'QaFundamentals',
        'QaCompanyAnalysis',
        'QaEtfHoldings',
        'QaNewsSummary',
        'QaSourceComparison',
      },
      // 2026-11-20: 1060 → 1150 por compare_sources (su definición, ~90
      // tokens medidos; la card y su regla viajan diferidas).
      budgetTokens: 1150,
      deferred: [
        DeferredSpec(
          tool: 'get_earnings',
          ruleSections: ['EARNINGS ([W:EARNINGS]) — get_earnings'],
          widgets: ['QaEarningsCalendar'],
        ),
        // El análisis de empresa siempre pide fundamentals: su card viaja
        // con ellos.
        DeferredSpec(
          tool: 'get_fundamentals',
          ruleSections: ['FUNDAMENTALS ([W:FUNDAMENTALS]) — get_fundamentals'],
          widgets: ['QaFundamentals', 'QaCompanyAnalysis'],
        ),
        DeferredSpec(
          tool: 'get_etf_holdings',
          ruleSections: ['ETF HOLDINGS ([W:ETF_HOLDINGS]) — get_etf_holdings'],
          widgets: ['QaEtfHoldings'],
        ),
        DeferredSpec(
          tool: 'get_news',
          ruleSections: ['NEWS ([W:NEWS]) — get_news'],
          widgets: ['QaNewsSummary'],
        ),
        // "Qué dice cada medio": la card y su regla solo hacen falta con
        // los datos de la comparación.
        DeferredSpec(
          tool: 'compare_sources',
          ruleSections: ['SOURCES ([W:SOURCES]) — compare_sources'],
          widgets: ['QaSourceComparison'],
          dailyBrief: true,
        ),
      ],
    ),
    PortyAreaSpec(
      area: PortyArea.invest,
      tools: {'get_invest_candidates', 'simulate_holding_change'},
      // QaInvestConfirm se queda en el prompt: el usuario confirma en un
      // turno posterior, sin volver a llamar a la tool.
      widgets: {'QaInvestOption', 'QaBudgetSplit', 'QaInvestConfirm'},
      // Tanda 3a (2026-12-09): 820 → 1050 por simulate_holding_change (su
      // definición, medida 217 tokens). Solo existe con `porty_simulate`
      // prendido: sin el flag el área sigue en 820. Es el esquema de la tool,
      // no puede diferirse; sus reglas viajan en el `answer_guide`.
      budgetTokens: 1050,
      deferred: [
        DeferredSpec(
          tool: 'get_invest_candidates',
          widgets: ['QaInvestOption', 'QaBudgetSplit'],
        ),
      ],
    ),
    PortyAreaSpec(
      area: PortyArea.goals,
      tools: {
        'get_goal_projection',
        'save_goal',
        'get_monthly_buy_plan',
        'propose_goal_change',
      },
      // QaGoalStatus se queda: sale del brief, sin tool.
      widgets: {'QaSavingsPlan', 'QaBuyPlan', 'QaGoalStatus'},
      // Tanda 3b (2026-12-09): 1700 → 1720 por `add_contribution` en
      // propose_goal_change (~73 tokens: el valor del enum, 4 parámetros y la
      // frase que lo distingue de set_outside_savings). Solo existe con
      // `porty_goal_contributions` prendido: sin el flag el área sigue en
      // ~1640. Es el esquema de la tool, no puede diferirse.
      budgetTokens: 1720,
      deferred: [
        DeferredSpec(tool: 'get_goal_projection', widgets: ['QaSavingsPlan']),
        DeferredSpec(tool: 'get_monthly_buy_plan', widgets: ['QaBuyPlan']),
      ],
    ),
    PortyAreaSpec(
      area: PortyArea.planning,
      tools: {
        'get_allocation_plan',
        'propose_allocation_plan',
        'get_watchlist',
        'propose_watch',
      },
      widgets: {'QaAllocationPlan', 'QaWatchlist'},
      budgetTokens: 700,
    ),
    PortyAreaSpec(
      area: PortyArea.actions,
      tools: {
        'propose_buy',
        'propose_sell',
        'propose_delete_position',
        'get_app_settings',
        'propose_settings_change',
        'propose_broker_action',
        'offer_statement_import',
        'propose_practice_order',
      },
      widgets: {'QaActionProposal'},
      // Tanda 3a: 1400 → 1470 por offer_statement_import (solo con
      // `porty_chat_import`; medido 1452 con todo prendido).
      // Operar en práctica (2026-12-30): 1470 → 1710 por
      // propose_practice_order. Solo existe en develop y con
      // `practice_trading` prendido: sin él el área sigue en 1470. Es el
      // esquema de la tool, no puede diferirse; sus reglas de respuesta
      // viajan en el `answer_guide`.
      budgetTokens: 1710,
    ),
    PortyAreaSpec(
      area: PortyArea.alerts,
      tools: {
        'propose_price_alert',
        'list_price_alerts',
        'propose_alert_change',
      },
      widgets: {},
      budgetTokens: 470,
    ),
    PortyAreaSpec(
      area: PortyArea.memory,
      tools: {'remember_about_user', 'forget_about_user'},
      widgets: {},
      budgetTokens: 540,
    ),
    // F4a (2026-12-09): solo existen con el flag `porty_followups` prendido
    // (`AssistantToolContext.followupsEnabled`). La regla de respuesta viaja
    // con el resultado de `propose_followup` en el prompt lean.
    PortyAreaSpec(
      area: PortyArea.agenda,
      tools: {'propose_followup', 'get_porty_agenda'},
      widgets: {},
      // F4b (2026-12-09): 480 → 610 por watch_add / watch_remove en
      // propose_followup (op, check_kind, ticker, threshold, watch_id y su
      // descripción; medido 602). Solo existen con `porty_heartbeat`
      // prendido: sin el flag el área sigue en 457. No pueden diferirse: son
      // el esquema de la tool.
      budgetTokens: 610,
      deferred: [
        DeferredSpec(
          tool: 'propose_followup',
          ruleSections: [
            'FOLLOW-UPS ([W:FOLLOWUP]) — propose_followup / get_porty_agenda',
          ],
        ),
      ],
    ),
    PortyAreaSpec(
      area: PortyArea.report,
      tools: {'get_weekly_report', 'get_daily_brief'},
      widgets: {'QaWeeklyReport'},
      // 2026-11-20: 150 → 180 por get_daily_brief (solo su definición: la
      // respuesta es QaAnswerText y su guía viaja en el resultado).
      budgetTokens: 180,
    ),
    PortyAreaSpec(
      area: PortyArea.web,
      tools: {'search_web'},
      widgets: {},
      budgetTokens: 280,
    ),
  ];

  static PortyAreaSpec? ofTool(String tool) {
    for (final spec in all) {
      if (spec.tools.contains(tool)) return spec;
    }
    return null;
  }

  static DeferredSpec? deferredFor(String tool) {
    for (final spec in all) {
      for (final d in spec.deferred) {
        if (d.tool == tool) return d;
      }
    }
    return null;
  }

  /// Las tools que solo existen con el interruptor `daily_brief` prendido
  /// (cada una, además, con su pieza: `compare_sources` con `compare`,
  /// `get_daily_brief` con `brief`). Apagado, la lista de tools es la de
  /// antes del brief.
  static const dailyBriefTools = {'get_daily_brief', 'compare_sources'};

  /// Los widgets que solo existen con el interruptor prendido.
  static const dailyBriefWidgets = {'QaSourceComparison'};

  /// Todos los widgets que el prompt lean saca del esquema fijo (con el
  /// brief diario prendido).
  static Set<String> get deferredWidgets => deferredWidgetsFor(dailyBrief: true);

  /// Todas las secciones de reglas que el prompt lean saca del prefijo (con
  /// el brief diario prendido).
  static List<String> get deferredRuleSections =>
      deferredRuleSectionsFor(dailyBrief: true);

  static Set<String> deferredWidgetsFor({required bool dailyBrief}) => {
    for (final spec in all)
      for (final d in spec.deferredFor(dailyBrief: dailyBrief)) ...d.widgets,
  };

  static List<String> deferredRuleSectionsFor({required bool dailyBrief}) => [
    for (final spec in all)
      for (final d in spec.deferredFor(dailyBrief: dailyBrief))
        ...d.ruleSections,
  ];
}
