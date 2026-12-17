import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';

/// Qué hoja nativa abre un [NextStepSheet]. Siempre prellenada con valores
/// neutros: nunca un precio de entrada ni una cantidad a comprar sugerida
/// (revisión de compliance §5.4).
enum NextStepSheetKind {
  priceAlert('price_alert'),
  watchAdd('watch_add'),
  goalContribution('goal_contribution'),
  simulate('simulate');

  const NextStepSheetKind(this.wire);
  final String wire;
}

/// Un próximo paso: un chip debajo de una respuesta o en la apertura del
/// chat. Los textos salen de la lista cerrada que aprobó compliance
/// ([NextStepCatalog]); nunca los escribe el modelo.
///
/// - [NextStepAsk]: manda una pregunta al chat (consume una consulta y el
///   chip lo muestra con el ícono de chat).
/// - [NextStepOpen]: navega a una pantalla (gratis).
/// - [NextStepSheet]: abre una hoja nativa prellenada (gratis).
sealed class NextStep {
  const NextStep({
    required this.labelKey,
    this.labelArgs = const {},
    this.requires,
  });

  /// Clave i18n del chip (lista cerrada).
  final String labelKey;
  final Map<String, String> labelArgs;

  /// Si está bloqueado por plan: candado y paywall con
  /// `PaywallSource.chatNextStep`. "Disponible con Premium", sin urgencia.
  final PlanFeature? requires;

  /// `ask` | `open` | `sheet` (para los eventos y el JSON).
  String get kind;

  /// Gasta una consulta del plan.
  bool get consumesQuery => this is NextStepAsk;

  Map<String, Object?> toJson();
}

final class NextStepAsk extends NextStep {
  const NextStepAsk({
    required super.labelKey,
    required this.questionKey,
    super.labelArgs,
    this.args = const {},
    super.requires,
  });

  /// Clave i18n de la pregunta que se manda (lista cerrada).
  final String questionKey;
  final Map<String, String> args;

  @override
  String get kind => 'ask';

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    'question_key': questionKey,
    'args': args,
    'label_key': labelKey,
  };
}

final class NextStepOpen extends NextStep {
  const NextStepOpen({
    required super.labelKey,
    required this.routeName,
    super.labelArgs,
    this.args = const {},
    super.requires,
  });

  /// Uno de [NextStepRoute]. Quien despacha lo traduce a la ruta real.
  final String routeName;
  final Map<String, String> args;

  @override
  String get kind => 'open';

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    'route': routeName,
    'args': args,
    'label_key': labelKey,
  };
}

final class NextStepSheet extends NextStep {
  const NextStepSheet({
    required super.labelKey,
    required this.sheet,
    super.labelArgs,
    this.prefill = const {},
    super.requires,
  });

  final NextStepSheetKind sheet;
  final Map<String, Object?> prefill;

  @override
  String get kind => 'sheet';

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    'sheet': sheet.wire,
    'prefill': prefill,
    'label_key': labelKey,
  };
}

/// Las pantallas a las que puede llevar un [NextStepOpen].
abstract final class NextStepRoute {
  static const portfolio = 'portfolio';
  static const allocation = 'allocation';
  static const goalDetail = 'goal_detail';
  static const alerts = 'alerts';

  /// "Tu rendimiento (por precio)" (B2); con `args {'undated': '1'}` abre
  /// con las posiciones sin fecha a la vista.
  static const performance = 'performance';
}

/// La lista cerrada de chips y preguntas (revisión de compliance §5.4).
/// Un texto nuevo pasa primero por compliance y recién después entra acá.
///
/// Reglas que no se rompen:
/// - Verbos solo de la lista: ver, crear, agregar, registrar, simular y las
///   preguntas de datos. Nada que diga qué hacer con un activo.
/// - Un `{ticker}` solo puede ser de las posiciones, la watchlist, las
///   alertas o las metas del usuario, o uno que escribió él en esta charla
///   ([NextStepTickerPolicy]).
/// - Máximo [maxPerAnswer] chips por respuesta y [maxInOpening] en la
///   apertura.
abstract final class NextStepCatalog {
  static const maxPerAnswer = 2;
  static const maxInOpening = 2;

  static const openLabels = {
    'next_step_open_portfolio',
    'next_step_open_allocation',
    'next_step_open_goal',
    'next_step_open_alerts',
    'next_step_open_performance',
    'next_step_open_undated',
  };

  static const sheetLabels = {
    'next_step_sheet_alert',
    'next_step_sheet_watch',
    'next_step_sheet_goal_contribution',
    'next_step_sheet_simulate',
  };

  /// Pregunta → su rótulo de chip (`<pregunta>_chip`).
  static const askQuestions = {
    'next_step_ask_why_moved',
    'next_step_ask_weight',
    'next_step_ask_goal_status',
    'next_step_ask_week_changed',
    'next_step_ask_add_ticker',
    'next_step_ask_dividends',
  };

  static Set<String> get askLabels => {
    for (final q in askQuestions) '${q}_chip',
  };

  /// Todos los rótulos de chip permitidos.
  static Set<String> get allLabels => {
    ...openLabels,
    ...sheetLabels,
    ...askLabels,
  };

  /// Textos que solo se pueden ofrecer si el usuario escribió el ticker en
  /// la charla (no alcanza con que lo tenga).
  static const needsUserNamedTicker = {
    'next_step_ask_add_ticker',
    'next_step_ask_add_ticker_chip',
    'next_step_sheet_simulate',
  };
}

/// Qué tickers puede llevar un chip. Los que salieron de noticias, de
/// comparaciones que no pidió el usuario o de lo que el modelo "descubrió"
/// no entran.
class NextStepTickerPolicy {
  NextStepTickerPolicy({
    Iterable<String> held = const [],
    Iterable<String> watched = const [],
    Iterable<String> alerted = const [],
    Iterable<String> inGoals = const [],
    Iterable<String> userNamed = const [],
  }) : _owned = {
         for (final t in [...held, ...watched, ...alerted, ...inGoals])
           t.trim().toUpperCase(),
       },
       _named = {for (final t in userNamed) t.trim().toUpperCase()};

  final Set<String> _owned;
  final Set<String> _named;

  /// ¿Puede ir [ticker] en un chip con rótulo [labelKey]?
  bool allows(String ticker, {required String labelKey}) {
    final t = ticker.trim().toUpperCase();
    if (t.isEmpty) return false;
    if (NextStepCatalog.needsUserNamedTicker.contains(labelKey)) {
      return _named.contains(t);
    }
    return _owned.contains(t) || _named.contains(t);
  }
}

/// Los chips de la lista cerrada, ya armados. No validan el ticker: eso es
/// de quien los usa, con [NextStepTickerPolicy].
abstract final class NextSteps {
  static NextStep openPortfolio() => const NextStepOpen(
    labelKey: 'next_step_open_portfolio',
    routeName: NextStepRoute.portfolio,
  );

  static NextStep openAllocation() => const NextStepOpen(
    labelKey: 'next_step_open_allocation',
    routeName: NextStepRoute.allocation,
  );

  static NextStep openAlerts() => const NextStepOpen(
    labelKey: 'next_step_open_alerts',
    routeName: NextStepRoute.alerts,
  );

  static NextStep openPerformance() => const NextStepOpen(
    labelKey: 'next_step_open_performance',
    routeName: NextStepRoute.performance,
  );

  /// La pantalla de rendimiento con "Sin fecha de compra" a la vista.
  static NextStep openUndated() => const NextStepOpen(
    labelKey: 'next_step_open_undated',
    routeName: NextStepRoute.performance,
    args: {'undated': '1'},
  );

  static NextStep openGoal({required String goalId, required String goal}) =>
      NextStepOpen(
        labelKey: 'next_step_open_goal',
        labelArgs: {'goal': goal},
        routeName: NextStepRoute.goalDetail,
        args: {'goal_id': goalId},
      );

  /// Alerta con el valor por defecto de la hoja ("valor por defecto,
  /// editalo"); solo se prellena el precio o el porcentaje que dijo el
  /// usuario.
  static NextStep createAlert(String ticker, {Map<String, Object?>? prefill}) =>
      NextStepSheet(
        labelKey: 'next_step_sheet_alert',
        labelArgs: {'ticker': ticker},
        sheet: NextStepSheetKind.priceAlert,
        prefill: {'ticker': ticker, ...?prefill},
      );

  static NextStep addToWatchlist(String ticker) => NextStepSheet(
    labelKey: 'next_step_sheet_watch',
    labelArgs: {'ticker': ticker},
    sheet: NextStepSheetKind.watchAdd,
    prefill: {'ticker': ticker},
  );

  /// El aporte prellenado es solo el "aporte necesario" calculado de su
  /// propia meta.
  static NextStep logContribution({
    required String goalId,
    required String goal,
    double? neededAmount,
  }) => NextStepSheet(
    labelKey: 'next_step_sheet_goal_contribution',
    labelArgs: {'goal': goal},
    sheet: NextStepSheetKind.goalContribution,
    prefill: {
      'goal_id': goalId,
      if (neededAmount != null) 'amount': neededAmount,
    },
  );

  /// Solo si el usuario nombró [ticker] en la charla.
  static NextStep simulate(String ticker) => NextStepSheet(
    labelKey: 'next_step_sheet_simulate',
    labelArgs: {'ticker': ticker},
    sheet: NextStepSheetKind.simulate,
    prefill: {'ticker': ticker},
  );

  static NextStep askWhyMoved(String ticker) => NextStepAsk(
    labelKey: 'next_step_ask_why_moved_chip',
    questionKey: 'next_step_ask_why_moved',
    labelArgs: {'ticker': ticker},
    args: {'ticker': ticker},
  );

  static NextStep askWeight(String ticker) => NextStepAsk(
    labelKey: 'next_step_ask_weight_chip',
    questionKey: 'next_step_ask_weight',
    labelArgs: {'ticker': ticker},
    args: {'ticker': ticker},
  );

  static NextStep askGoalStatus(String goal) => NextStepAsk(
    labelKey: 'next_step_ask_goal_status_chip',
    questionKey: 'next_step_ask_goal_status',
    labelArgs: {'goal': goal},
    args: {'goal': goal},
  );

  static NextStep askWeekChanged() => const NextStepAsk(
    labelKey: 'next_step_ask_week_changed_chip',
    questionKey: 'next_step_ask_week_changed',
  );

  /// Pregunta de la línea ex-dividendo de la apertura (B5).
  static NextStep askDividends() => const NextStepAsk(
    labelKey: 'next_step_ask_dividends_chip',
    questionKey: 'next_step_ask_dividends',
  );

  /// Solo si el usuario nombró [ticker] en la charla.
  static NextStep askAddTicker(String ticker) => NextStepAsk(
    labelKey: 'next_step_ask_add_ticker_chip',
    questionKey: 'next_step_ask_add_ticker',
    labelArgs: {'ticker': ticker},
    args: {'ticker': ticker},
  );
}
