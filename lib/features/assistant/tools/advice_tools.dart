import 'package:portfolio_assistant/features/display_currency/domain/display_currency.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/invest_candidates_builder.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/buy_plan_builder.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/goal_projection_builder.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/savings_plan_calculator.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/assistant/utils/investor_profile_context.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/goals/data/goals_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_progress.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_shares.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';

/// Candidatos para una simulación educativa de inversión (Gold).
class GetInvestCandidatesTool implements DataTool {
  GetInvestCandidatesTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_invest_candidates';

  @override
  String get name => toolName;

  @override
  String get description =>
      'Real data for an EDUCATIONAL investment simulation, when the user wants '
      'to invest a budget or asks for ideas of what to buy ("tengo \$500 para '
      'invertir", "¿en qué invierto?", "acciones de energía renovable", '
      '"algo defensivo"). YOU choose the candidates: 2-6 US-listed stocks or '
      'ETFs from ANY industry that fit what the user asked (sector, theme, '
      'budget, their investor profile, diversification vs. their current '
      'holdings in PORTFOLIO_BRIEF) — there is no predefined list. Include '
      'any ticker the user named. NOT for money already invested ("¿cuánto '
      'tengo invertido?" is PORTFOLIO_BRIEF). Returns has_budget, budget_usd, '
      'investor_profile (status missing | complete | stale, risk_tolerance, '
      'horizon, objective), sector_concentration of the current portfolio '
      '(Spanish names), concentration_warning, overweight_sector, and per '
      'candidate: ticker, sector, industry, beta, risk_level (from beta: '
      'defensivo | intermedio | crecimiento, null if unknown), '
      'matches_profile, current_price, week_change_pct, fit_score, fetch_ok. '
      'If a candidate comes back with fetch_ok false, drop it or call again '
      'with another one.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'gap': {
        'type': 'string',
        'description':
            'Write it FIRST: what THIS portfolio lacks or has too much of, '
            'from PORTFOLIO_BRIEF (overlaps, overweight sector or region, '
            'missing asset classes), in one sentence. The candidates must '
            'close it. "No portfolio data" if they hold nothing.',
      },
      'theme': {
        'type': 'string',
        'description':
            'What the user wants to invest in, in their words ("energía '
            'renovable", "algo defensivo", "ideas en general"). Write it '
            'after `gap` and before the tickers.',
      },
      'tickers': {
        'type': 'array',
        'description':
            'The 2-6 NEW candidates YOU chose for `theme` from your own '
            'knowledge of listed companies and ETFs (any industry — there is '
            'no predefined list), plus any ticker the user named. Not the '
            'user\'s current holdings unless about_current_holdings is true.',
        'items': {'type': 'string'},
        'maxItems': 6,
      },
      'about_current_holdings': {
        'type': 'boolean',
        'description':
            'true only when the user asks about adding to stocks they '
            'already hold ("¿sumo más AAPL?").',
      },
      'budget_usd': {
        'type': 'number',
        'description':
            'The amount the user said they want to invest, in USD ("tengo '
            '\$500 para invertir" → 500, "con 2 mil dólares" → 2000). Always '
            'pass it when the user stated an amount in this conversation; '
            'omit it only if they never did — never invent it or use their '
            'portfolio value.',
      },
    },
    'required': ['gap', 'theme', 'tickers'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    if (!ctx.allows(PlanFeature.investSimulation)) {
      return ctx.lockedFeature(PlanFeature.investSimulation);
    }
    final theme = ToolArgs.string(args, 'theme');
    final tickers = ToolArgs.tickers(
      args,
      max: InvestCandidatesBuilder.maxCandidates,
    );
    // gpt-4.1-mini tiende a "elegir" las tenencias que ve en
    // PORTFOLIO_BRIEF, o a mandar la lista vacía esperando que la tool
    // proponga (verificado en evals). Las sugerencias las elige el modelo,
    // sin lista precargada: se le pide que vuelva a elegir.
    final onlyHoldings =
        tickers.isNotEmpty && tickers.every(ctx.heldTickers.contains);
    if (tickers.isEmpty ||
        (onlyHoldings && args['about_current_holdings'] != true)) {
      // El reintento se arma de cero: sin repetir el presupuesto acá, el
      // modelo lo pierde en la segunda llamada (visto en evals: 2 de 3).
      final budget = ToolArgs.number(args, 'budget_usd');
      return {
        'status': DataTool.needsRetryStatus,
        'theme': theme,
        if (budget != null) 'budget_usd': budget,
        'message':
            'Choose 2-6 NEW US-listed stocks or ETFs from your own knowledge '
            'that fit this theme — any company or industry, not the user\'s '
            'current holdings — and call get_invest_candidates again with '
            'them${budget != null ? ', keeping the same budget_usd' : ''}.',
      };
    }
    final profile = await ctx.loadInvestorProfile?.call();
    final snapshot = await InvestCandidatesBuilder.build(
      tickers: tickers,
      quoteRepository: ctx.data.quoteRepository,
      profileClient: ctx.data.profileClient,
      budgetUsd: ToolArgs.number(args, 'budget_usd'),
      summary: ctx.summary,
      investorProfile: profile,
      asOf: ctx.now,
    );
    return {'status': 'ok', 'as_of': ctx.asOf, 'theme': theme, ...snapshot};
  }

  /// Aviso de completar/revisar el perfil, según el resultado de la tool.
  static String? profileStatusOf(Map<String, Object?> result) {
    final profile = result['investor_profile'];
    return profile is Map ? profile['status'] as String? : null;
  }
}

/// Cómo responder con cada resultado de las metas (ver [AnswerGuide]). Qué
/// widget y qué `focus` lleva el plan sigue en el prompt ([W:GOAL]): se
/// decide por la pregunta, no por el resultado.
abstract final class GoalGuides {
  static const incomplete =
      'QaAnswerText ONLY, no data widget: ask for what missing lists, in ONE '
      'short question. Retirement with an age but no date → ask their '
      'current age.';
  static const complete =
      'QaAnswerText: 2-3 sentences that explain the plan like an advisor '
      'would, WITH its numbers (only from this result, rounded for reading: '
      '"1,03 millones", "900 mil", "2.150 por mes"); the why, not only the '
      'what. focus income → ALWAYS compare BOTH ways to collect it: living '
      'off dividends (~dividend_yield, capital untouched) needs '
      'income.dividends.capital_needed; withdrawing 4% a year needs less '
      '(income.withdraw_4pct.capital_needed) but lasts ~years_lasting years; '
      'then which one the plan uses and the monthly savings to get there. '
      'savings/growth → the monthly savings and how much of the result is '
      'interest (total_growth) vs. what they put in (total_contributed). '
      'progress → how far along they are and if their contribution is '
      'enough. on_track null → never say they are "en camino". Name '
      'suggested_instruments with their amounts ("146 por mes en SGOV y 62 '
      'en VGSH"). Never recalculate; it is a simulation, not a guarantee; no '
      'buy/sell orders.';
  static const shortTermPurchase =
      ' short_term_purchase: cash and short bonds, no stocks — say why (they '
      'need the money soon and stocks could be down right then). The '
      'interest is small: say so honestly; the monthly habit gets them '
      'there.';
  static const notSaved =
      ' It is NOT a saved goal: end QaAnswerText ASKING if they want it as a '
      'goal (card button or "sí"); never say it is saved.';
  static const buyPlan =
      'QaAnswerText + QaBuyPlan {buyPlanId: buy_plan_id}. Text: 2-3 '
      'sentences with its numbers — monthly amount, what goes to ETFs vs. '
      'stocks, weighted yield vs. the 3.5% assumption and how the goal '
      'changed (plan_before → plan_after). It is an example to simulate, not '
      'a buy recommendation.';
  static const saved =
      'QaAnswerText, one sentence: it is saved in the Metas tab, where its '
      'progress updates by itself.';

  /// La guía de un plan de `get_goal_projection`: [fromSavedGoal] = rehace
  /// una meta ya guardada (no hay que ofrecer guardarla).
  static String forProjection(
    Map<String, Object?> result, {
    required bool fromSavedGoal,
  }) {
    if (result['has_complete_goal'] != true) return incomplete;
    return '$complete'
        '${result['short_term_purchase'] == true ? shortTermPurchase : ''}'
        '${fromSavedGoal ? '' : notSaved}';
  }
}

/// Meta financiera + plan de ahorro con interés compuesto (Premium).
class GetGoalProjectionTool implements DataTool {
  GetGoalProjectionTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_goal_projection';

  @override
  String get name => toolName;

  @override
  String get description =>
      'The user\'s financial GOAL (target amount + date: retirement, or '
      'something to BUY like a laptop, a car, a trip, a house deposit) '
      'with a pre-computed SAVINGS PLAN: compound growth in today\'s money '
      '(after inflation), a suggested allocation for their risk, required '
      'monthly savings in pessimistic/base/optimistic scenarios, what they '
      'would need without investing, what-if horizons and, for retirement or '
      'an income goal, the two ways to collect it (living off dividends vs. '
      'withdrawing 4% a year) with the capital each needs. Use it when the user states '
      'or asks about a savings goal, a purchase or retirement ("en 20 años '
      'quiero tener 500 mil", "¿cuánto tengo que ahorrar por mes?", "quiero '
      'comprarme una compu de 1200 en un año", "quiero jubilarme cobrando '
      '3000 por mes", "¿cómo va mi meta?"). A NEW goal: pass what the '
      'user stated, never goal_id/base_plan_id, and never invent a date or '
      'amount (missing ones come back in "missing" to ask). To CHANGE a plan '
      'of this chat ("hacelo en 2 años", "ya tengo 500"): base_plan_id + only '
      'what changes. A SAVED goal (saved_goals): goal_id. Never recalculate.';

  /// La fecha de la meta: `months_from_now` se calcula acá (el modelo
  /// sumaba mal: "en 14 meses" en noviembre de 2026 daba enero de 2027);
  /// `target_date` solo para una fecha absoluta.
  static DateTime? targetDateOf(Map<String, Object?> args, DateTime now) {
    final months = ToolArgs.number(args, 'months_from_now')?.round();
    if (months != null && months > 0 && months <= 1200) {
      final firstOfTarget = DateTime(now.year, now.month + months);
      final lastDay =
          DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
      return DateTime(
        firstOfTarget.year,
        firstOfTarget.month,
        now.day > lastDay ? lastDay : now.day,
      );
    }
    return ToolArgs.date(args, 'target_date');
  }

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'target_amount': {
        'type': 'number',
        'description': 'Target amount the user stated, in `currency`.',
      },
      'currency': {
        'type': 'string',
        'description':
            'ISO code of the amounts the user stated (pesos uruguayos → '
            'UYU). Omit for USD. Never convert amounts.',
      },
      'months_from_now': {
        'type': 'integer',
        'description':
            'Relative deadline in months ("en 14 meses" → 14, "in 2 years" '
            '→ 24); the app computes the date.',
      },
      'target_date': {
        'type': 'string',
        'description': 'Only a date the user named: YYYY-MM-DD.',
      },
      'goal_label': {
        'type': 'string',
        'description':
            'Short name for the goal ("Silla Herman Miller", "Casa", '
            '"Jubilación"). Always pass it for a new goal.',
      },
      'goal_id': {
        'type': 'string',
        'description':
            'Only for a goal in saved_goals (its id, "g1"): its amount, date '
            'and name fill what is not stated.',
      },
      'base_plan_id': {
        'type': 'string',
        'description':
            'Only to change a plan already shown in this chat: its plan_id. '
            'Everything not passed is kept from that plan (with the user\'s '
            'own edits in the card).',
      },
      'is_retirement': {
        'type': 'boolean',
        'description': 'true when the goal is retiring (jubilarse/retirarse).',
      },
      'goal_type': {
        'type': 'string',
        'enum': ['retirement', 'purchase', 'other'],
        'description':
            'purchase = buying something concrete (computer, phone, car, '
            'trip, wedding, house deposit): starts from 0 unless '
            'current_savings is stated, and under 3 years the plan uses '
            'cash and short-term bonds, no stocks.',
      },
      'monthly_contribution': {
        'type': 'number',
        'description':
            'Monthly amount the user said they can save, in `currency`.',
      },
      'current_savings': {
        'type': 'number',
        'description':
            'What the user said they already have for this goal, in '
            '`currency` (default: portfolio value; 0 for a purchase).',
      },
      'desired_monthly_income': {
        'type': 'number',
        'description':
            'Retirement only: monthly income wanted, in `currency`, if '
            'stated instead of a target amount.',
      },
      'income_strategy': {
        'type': 'string',
        'enum': ['dividends', 'withdrawal'],
        'description':
            'With desired_monthly_income: how they would collect it. Only '
            'if the user chose one ("rehacelo retirando el 4%"); default '
            'dividends (living off dividends, capital untouched).',
      },
      'risk': {
        'type': 'string',
        'enum': ['conservative', 'moderate', 'aggressive'],
        'description':
            'Only if the user asked for this risk in the conversation '
            '("soy más conservador", "rehacelo agresivo"); otherwise omit '
            'and their investor profile is used.',
      },
    },
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    if (!ctx.allows(PlanFeature.goals)) {
      return ctx.lockedFeature(PlanFeature.goals);
    }
    final prefs = ctx.data.preferences;
    // De qué meta se completa lo que el usuario no dijo: solo de la que el
    // modelo nombra (una guardada, o un plan de esta charla). Antes se
    // completaba con la última meta guardada y una meta nueva ("una silla
    // de 2000") salía con el nombre y la fecha de la MacBook.
    final savedGoal = GoalTools.byRef(ctx, ToolArgs.string(args, 'goal_id'));
    final basePlanId = ToolArgs.string(args, 'base_plan_id');
    final basePlan =
        basePlanId == null ? null : ctx.data.plans.lookup(basePlanId);
    final baseInputs = SavingsPlanInputs.fromJson(
      (basePlan?['plan'] as Map?)?['inputs'],
    );
    final baseGoal = basePlan?['active_goal'];
    final base =
        baseGoal is Map
            ? (
              label: '${baseGoal['label'] ?? ''}',
              targetAmount: (baseGoal['target_amount'] as num).toDouble(),
              targetDate: '${baseGoal['target_date']}',
            )
            : savedGoal == null
            ? null
            : (
              label: savedGoal.label,
              targetAmount: savedGoal.targetAmount,
              targetDate: GoalProjectionBuilder.formatDate(
                savedGoal.targetDate,
              ),
            );
    // Del plan base se mantiene también lo que el usuario había dicho (o
    // editado en la card): lo que ya tiene, el riesgo, el tipo de meta.
    T? fromBase<T>(T? Function(Map<String, Object?> plan) read) =>
        basePlan == null ? null : read(basePlan);
    final monthly =
        ToolArgs.number(args, 'monthly_contribution') ??
        baseInputs?.monthlyContribution ??
        await prefs.getMonthlyContribution();
    double? savedSoFar;
    if (savedGoal != null) {
      savedSoFar = savedGoal.savedWith(
        GoalShares.holdingsFor(savedGoal, ctx.savedGoals, ctx.holdingsByTicker),
      );
    }
    // La moneda del plan: la de la meta guardada; si no, la que dijo el
    // usuario o la del plan que se está cambiando; si no, dólares. La
    // cartera (en dólares) se pasa a esa moneda con el tipo de cambio de hoy.
    final currency =
        savedGoal?.currency.code ??
        _supportedCurrency(ToolArgs.string(args, 'currency')) ??
        baseInputs?.currency ??
        SavingsPlanInputs.usd;
    var portfolioValue = ctx.summary?.totalValue ?? 0;
    if (currency != SavingsPlanInputs.usd) {
      final rate = await ctx.loadFxRate
          ?.call(currency)
          .catchError((Object _) => null);
      if (rate == null || rate <= 0) {
        return {
          'status': 'failed',
          'reason': 'fx_rate_unavailable',
          'message':
              'No exchange rate for $currency right now: the plan cannot be '
              'built in that currency. Tell the user and offer to do it in '
              'USD.',
        };
      }
      portfolioValue *= rate;
    }
    final profile = await ctx.loadInvestorProfile?.call();
    final retirement = args['is_retirement'];
    final statedAmount = _positive(ToolArgs.number(args, 'target_amount'));
    // Un aporte por mes tan grande como la meta entera no es en dólares:
    // "puedo destinar 20.000" (pesos) para una fiesta de 5.000 USD salía
    // como "Llegás" con 14.000 $/mes en SGOV.
    final statedMonthly = _positive(
      ToolArgs.number(args, 'monthly_contribution'),
    );
    final target = statedAmount ?? base?.targetAmount;
    if (statedMonthly != null &&
        target != null &&
        statedMonthly >= target &&
        retirement != true &&
        args['goal_type'] != 'retirement') {
      return {
        'status': 'invalid',
        'reason': 'monthly_contribution_other_currency',
        'message':
            'monthly_contribution ($statedMonthly) is as big as the whole '
            'goal ($target $currency): they are surely in different '
            'currencies. Ask the user which currency each amount is in and '
            'pass both in the same `currency`, or omit it.',
      };
    }
    final result = <String, Object?>{
      'status': 'ok',
      'as_of': ctx.asOf,
      ...GoalProjectionBuilder.build(
        currentPortfolioValue: portfolioValue,
        currency: currency,
        targetAmount: statedAmount,
        targetDate: targetDateOf(args, ctx.now),
        label: ToolArgs.string(args, 'goal_label'),
        // 0 no es un aporte que haya dicho: el modelo a veces lo manda
        // cuando no lo sabe, y el plan quedaba en "0 $/mes".
        monthlyContribution: _positive(monthly),
        currentSavings:
            _nonNegative(ToolArgs.number(args, 'current_savings')) ??
            fromBase(
              (p) =>
                  p['starting_capital_source'] == 'stated'
                      ? baseInputs?.currentAmount
                      : null,
            ) ??
            // Rehacer el plan de una meta guardada parte de lo que ya
            // juntó (lo de afuera + su parte de las inversiones asignadas),
            // no de 0: visto, "¿cómo va mi viaje?" daba "Hoy tenés 0 $"
            // con 4.500 $ juntados.
            savedSoFar,
        desiredMonthlyIncome:
            _positive(ToolArgs.number(args, 'desired_monthly_income')) ??
            (statedAmount == null ? baseInputs?.desiredMonthlyIncome : null),
        isRetirement:
            retirement is bool ? retirement : baseInputs?.isRetirement,
        isPurchase:
            ToolArgs.string(args, 'goal_type') ==
                GoalProjectionBuilder.goalPurchase ||
            (ToolArgs.string(args, 'goal_type') == null &&
                (basePlan?['goal_type'] == GoalProjectionBuilder.goalPurchase ||
                    savedGoal?.type == GoalType.purchase)),
        incomeStrategy:
            IncomeStrategy.fromKey(ToolArgs.string(args, 'income_strategy')) ??
            baseInputs?.incomeStrategy,
        dividendYield: ctx.data.plans.dividendYield,
        statedRisk:
            RiskTolerance.fromStorage(ToolArgs.string(args, 'risk')) ??
            fromBase(
              (p) =>
                  p['risk_source'] == GoalProjectionBuilder.riskStated
                      ? baseInputs?.risk
                      : null,
            ),
        profile: profile,
        savedGoal: base,
        asOf: ctx.now,
      ),
      'investor_profile': InvestorProfileContext.build(profile, ctx.now),
    };
    final planId = result[GoalProjectionBuilder.planIdKey];
    if (planId is String) {
      ctx.data.plans.record(planId, result);
      if (savedGoal == null && basePlan == null) {
        ctx.unconfirmedPlans.add(planId);
      }
    }
    return AnswerGuide.attach(
      result,
      GoalGuides.forProjection(result, fromSavedGoal: savedGoal != null),
    );
  }

  static double? _positive(double? v) => v != null && v > 0 ? v : null;

  /// Solo las monedas que ofrece la app (un código desconocido se ignora:
  /// el plan queda en dólares).
  static String? _supportedCurrency(String? code) {
    final c = code?.trim().toUpperCase();
    return DisplayCurrency.values.any((d) => d.code == c) ? c : null;
  }
  static double? _nonNegative(double? v) => v != null && v >= 0 ? v : null;
}

/// Guarda en la pestaña Metas la meta con el plan que Porty armó en esta
/// conversación (Premium, como las metas).
class SaveGoalTool implements DataTool {
  SaveGoalTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'save_goal';

  @override
  String get name => toolName;

  @override
  String get description =>
      'Saves a goal WITH its plan in the user\'s "Metas" tab (where they '
      'see its progress, computed automatically from the holdings that count '
      'for it, and the plan). ONLY after the user explicitly accepted '
      'creating the goal ("sí, creala", "guardá esta meta") in reply to '
      'your question — asking how much to save for something is not '
      'asking for a goal. Pass '
      'the plan_id of the plan you built in an EARLIER turn (a '
      'get_goal_projection or '
      'get_monthly_buy_plan result; the buy plan one also saves the monthly '
      'purchase). Never ask for the amount or date again: they come from the '
      'plan. A saved goal with the same name is updated with the new plan. '
      'Returns needs_plan if there is no plan yet.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'plan_id': {
        'type': 'string',
        'description': 'plan_id of the plan to save (default: the latest).',
      },
      'goal_label': {
        'type': 'string',
        'description': 'Optional better name ("MacBook M5 Pro").',
      },
    },
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    if (!ctx.allows(PlanFeature.goals)) {
      return ctx.lockedFeature(PlanFeature.goals);
    }
    final base = ctx.data.plans.lookup(ToolArgs.string(args, 'plan_id'));
    final draft = base == null ? null : GoalDraft.fromToolResult(base);
    if (draft == null) {
      return {
        'status': 'needs_plan',
        'reason': 'Call get_goal_projection first: there is no plan yet.',
      };
    }
    // Un plan nuevo de este mismo turno: el usuario todavía no dijo que lo
    // quiere como meta.
    if (ctx.unconfirmedPlans.contains(base?[GoalProjectionBuilder.planIdKey])) {
      return {
        'status': 'needs_confirmation',
        'reason':
            'The user has not said they want this plan as a goal. Show the '
            'card and ASK if they want to save it as a goal; save only after '
            'they say yes in a later message.',
      };
    }
    final label = ToolArgs.string(args, 'goal_label');
    final toSave =
        label == null
            ? draft
            : GoalDraft(
              label: label.length > 80 ? label.substring(0, 80) : label,
              type: draft.type,
              targetAmount: draft.targetAmount,
              targetDate: draft.targetDate,
              snapshot: draft.snapshot,
              planKey: draft.planKey,
            );
    // La meta "activa" de get_goal_projection (también sin la pestaña).
    await ctx.data.preferences.saveGoal(
      label: toSave.label,
      targetAmount: toSave.targetAmount,
      targetDate: GoalProjectionBuilder.formatDate(toSave.targetDate),
    );
    final save = ctx.saveGoal;
    if (save == null) return {'status': 'ok', 'saved': true};
    try {
      final goal = await save(toSave);
      return AnswerGuide.attach({
        'status': 'ok',
        'saved': true,
        'label': goal.label,
        'where': 'the Metas tab',
      }, GoalGuides.saved);
    } on GoalLimitReached {
      return {
        'status': 'invalid',
        'reason': 'goal_limit',
        'message':
            'The user already has ${UserGoal.maxActive} active goals: they '
            'can archive or delete one in the Metas tab.',
      };
    } catch (_) {
      return {'status': 'failed'};
    }
  }
}

/// Lo que el usuario tiene para una meta guardada FUERA de la app ("tengo
/// 1500 en el banco para la compu"). Sus inversiones asignadas a la meta ya
/// cuentan solas; esto es lo de afuera, como un monto total (no un aporte).
/// Referencias cortas de las metas guardadas en el brief ("g1", "g2"…), en
/// el orden de [AssistantToolContext.savedGoals] (como la memoria).
abstract final class GoalTools {
  static String refOf(int index) => 'g${index + 1}';

  static UserGoal? byRef(AssistantToolContext ctx, String? ref) {
    final match = RegExp(r'^g(\d+)$').firstMatch(ref?.trim() ?? '');
    if (match == null) return null;
    final index = int.parse(match.group(1)!) - 1;
    final goals = ctx.savedGoals;
    return index >= 0 && index < goals.length ? goals[index] : null;
  }

  /// `saved_goals` del brief: lo que el modelo necesita para hablar de la
  /// meta y de cómo va, con los números ya calculados.
  static List<Map<String, Object?>> brief(AssistantToolContext ctx) => [
    for (final (i, g) in ctx.savedGoals.indexed)
      {
        'id': refOf(i),
        'label': g.label,
        'goal_type': g.type.storageValue,
        'target_amount': g.targetAmount.round(),
        // Los montos de la meta están en su moneda (las de antes, dólares).
        if (!g.currency.isUsd) 'currency': g.currency.code,
        if (g.fxMissing) 'holdings_not_counted_no_fx_rate': true,
        'target_date': GoalProgress.formatDate(g.targetDate),
        if (g.snapshot.buyPlan.isNotEmpty)
          'plan_instruments': [for (final e in g.snapshot.buyPlan) e.ticker],
        ...GoalProgress.of(
          g,
          ctx.now,
          holdings: GoalShares.holdingsFor(
            g,
            ctx.savedGoals,
            ctx.holdingsByTicker,
          ),
        ).toBrief(),
        // B6: lo aportado de verdad en 28 días contra lo que pide el plan
        // (mismas cuentas que `goal_pace` v2). Sin notas ni fechas.
        if (ctx.goalContributionsEnabled && ctx.goalPace[g.id] != null) ...{
          'contributed_last_28d': ctx.goalPace[g.id]!.done.round(),
          'needed_28d': ctx.goalPace[g.id]!.needed.round(),
        },
      },
  ];
}

/// La compra mensual de un plan: qué comprar cada mes y cuánto a cada uno,
/// con el rendimiento real de cada instrumento (Premium, como las metas).
class GetMonthlyBuyPlanTool implements DataTool {
  GetMonthlyBuyPlanTool(this.ctx);

  final AssistantToolContext ctx;

  static const toolName = 'get_monthly_buy_plan';

  @override
  String get name => toolName;

  @override
  String get description =>
      'Turns a savings plan from get_goal_projection into a MONTHLY BUY PLAN: '
      'you pick 2-6 instruments, each for an asset class of the plan\'s '
      'suggested_allocation; the app splits the monthly savings among them '
      '(ETFs as the base, at most 15% per individual stock), fetches their '
      'real dividend yields and recomputes the plan with the weighted yield. '
      'For a plan that lives off dividends, equities = 2 dividend-focused '
      'ETFs + 1-2 dividend stocks (it returns needs_retry otherwise). '
      'Use it ONLY for a savings/retirement plan, when the user asks what '
      'to buy each month or which stocks/ETFs to use for it ("armá mi '
      'compra mensual", "¿en qué invierto cada mes?"). NOT for registering '
      'an operation the user already did ("compré 10 AAPL" → propose_buy). '
      'Never compute the amounts yourself.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'plan_id': {
        'type': 'string',
        'description': 'plan_id of the plan (default: the latest one).',
      },
      'instruments': {
        'type': 'array',
        'minItems': 2,
        'maxItems': 6,
        'items': {
          'type': 'object',
          'properties': {
            'ticker': {'type': 'string'},
            'asset_class': {
              'type': 'string',
              'enum': ['equities', 'bonds', 'cash'],
            },
          },
          'required': ['ticker', 'asset_class'],
          'additionalProperties': false,
        },
      },
    },
    'required': ['instruments'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    if (!ctx.allows(PlanFeature.goals)) {
      return ctx.lockedFeature(PlanFeature.goals);
    }
    final base = ctx.data.plans.lookup(ToolArgs.string(args, 'plan_id'));
    if (base == null) {
      return {
        'status': 'needs_plan',
        'reason': 'Call get_goal_projection first: there is no plan yet.',
      };
    }
    final picks = <BuyPlanPick>[];
    final raw = args['instruments'];
    for (final item in raw is List ? raw : const []) {
      if (item is! Map) continue;
      final tickers = ToolArgs.tickers({
        'tickers': [item['ticker']],
      });
      final cls = PlanAssetClass.values.where(
        (c) => c.key == item['asset_class'],
      );
      if (tickers.isEmpty || cls.isEmpty) continue;
      picks.add(BuyPlanPick(tickers.first, cls.first));
      if (picks.length == 6) break;
    }
    if (picks.length < 2) return ToolArgs.invalid();

    final fetched = await ctx.data.dividends.fetch([
      for (final p in picks) p.ticker,
    ]);
    final result = BuyPlanBuilder.build(
      base: base,
      picks: picks,
      info: (fetched['tickers'] as Map?)?.cast<String, Object?>() ?? const {},
    );
    if (result['status'] != 'ok') return result;

    // Los planes siguientes usan el rendimiento real de esta compra.
    final yieldPct = result['weighted_dividend_yield_pct'];
    if (yieldPct is num) ctx.data.plans.dividendYield = yieldPct / 100;
    final planId = result[GoalProjectionBuilder.planIdKey];
    final stored = {...result, 'investor_profile': base['investor_profile']};
    if (planId is String) {
      ctx.data.plans.record(planId, stored);
      if (ctx.unconfirmedPlans.contains(
        base[GoalProjectionBuilder.planIdKey],
      )) {
        ctx.unconfirmedPlans.add(planId);
      }
    }
    return AnswerGuide.attach({
      ...stored,
      'as_of': ctx.asOf,
    }, GoalGuides.buyPlan);
  }
}
