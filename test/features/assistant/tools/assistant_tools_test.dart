import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/domain/subscription/ai_usage_limits.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/domain/entities/company_fundamentals.dart';
import 'package:portfolio_assistant/domain/entities/investor_profile.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/data/invest/yahoo_company_profile_client.dart';
import 'package:portfolio_assistant/features/assistant/models/portfolio_qa_message.dart';
import 'package:portfolio_assistant/features/assistant/tools/advice_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_toolset.dart';
import 'package:portfolio_assistant/features/assistant/tools/market_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/portfolio_tools.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

import '../fakes/assistant_fakes.dart';

AssistantToolContext _ctx(
  SubscriptionTier tier, {
  CountingQuoteRepository? quotes,
  FakePreferences? prefs,
  FakeProfileClient? profiles,
  FakeCompanyFundamentalsRepository? fundamentals,
  FakeYahooProxy? yahoo,
  InvestorProfile? investorProfile,
}) => AssistantToolContext(
  tier: tier,
  data: fakeDataSources(
    quotes: quotes,
    preferences: prefs,
    profiles: profiles,
    fundamentals: fundamentals,
    yahoo: yahoo,
  ),
  summary: heldSummary,
  loadInvestorProfile: () async => investorProfile,
  now: DateTime.utc(2026, 9, 29),
);

ToolCallRecord _record(String name, Map<String, Object?> result) =>
    ToolCallRecord(name: name, args: const {}, result: result);

void main() {
  group('get_quote gating is per ticker', () {
    test(
      'free: held tickers are fetched, others locked without a request',
      () async {
        final quotes = CountingQuoteRepository();
        final ctx = _ctx(SubscriptionTier.free, quotes: quotes);

        final result = await GetQuoteTool(ctx).run({
          'tickers': ['aapl', 'AMZN'],
        });

        final tickers = result['tickers'] as Map;
        expect(tickers['AAPL']['fetch_ok'], isTrue);
        expect(tickers['AAPL']['held'], isTrue);
        expect(tickers['AAPL']['weight_pct'], 50.0);
        expect(tickers['AMZN']['status'], 'locked');
        expect(quotes.priceCalls, ['AAPL']);
        expect(result['status'], 'ok');
        expect(ctx.lockedReasons, {PaywallReason.marketDataLocked});
      },
    );

    test('premium: any ticker of any market is fetched', () async {
      final quotes = CountingQuoteRepository();
      final result = await GetQuoteTool(
        _ctx(SubscriptionTier.premium, quotes: quotes),
      ).run({
        'tickers': [r'$MELI', 'brk.b'],
      });
      expect((result['tickers'] as Map).keys, ['MELI', 'BRK.B']);
      expect(quotes.priceCalls, ['MELI', 'BRK.B']);
    });

    test('bad arguments are a result, not an exception', () async {
      final result = await GetQuoteTool(
        _ctx(SubscriptionTier.gold),
      ).run({'tickers': 'AAPL'});
      expect(result['reason'], 'invalid_arguments');
    });
  });

  group('premium data (gold)', () {
    test('fundamentals / earnings / news are locked below gold, all with '
        'the same Gold reason and required_plan', () async {
      final ctx = _ctx(SubscriptionTier.premium);
      final args = {
        'tickers': ['AAPL'],
      };
      for (final tool in [
        GetFundamentalsTool(ctx),
        GetEarningsTool(ctx),
        GetNewsTool(ctx),
      ]) {
        final result = await tool.run(args);
        expect(result['status'], 'locked');
        expect(result['required_plan'], 'gold');
      }
      expect(ctx.lockedReasons, {PaywallReason.goldRequired});
    });

    test('gold fundamentals come back with their status', () async {
      final result = await GetFundamentalsTool(
        _ctx(
          SubscriptionTier.gold,
          fundamentals: FakeCompanyFundamentalsRepository(
            data: const CompanyFundamentals(ticker: 'AAPL', peTTM: 38.6),
          ),
        ),
      ).run({
        'tickers': ['AAPL'],
      });
      expect(result['status'], 'ok');
      expect((result['fundamentals'] as Map)['AAPL']['pe_ttm'], 38.6);
    });
  });

  group('get_etf_holdings', () {
    test('parses top holdings, sectors and cost, percentages already in %',
        () async {
      final yahoo = FakeYahooProxy(results: {'XLF': etfQuoteSummary()});
      final result = await GetEtfHoldingsTool(
        _ctx(SubscriptionTier.premium, yahoo: yahoo),
      ).run({
        'tickers': ['xlf'],
      });

      expect(result['status'], 'ok');
      final xlf = (result['etfs'] as Map)['XLF'] as Map;
      expect(xlf['fund_name'], 'Financial Select Sector SPDR Fund');
      expect(xlf['category'], 'Financial');
      expect(xlf['expense_ratio_pct'], 0.08);
      expect(xlf['total_assets_usd'], 49500000000);
      final holdings = xlf['top_holdings'] as List;
      expect(holdings.first, {
        'symbol': 'BRK-B',
        'name': 'Berkshire Hathaway Inc Class B',
        'weight_pct': 12.05,
      });
      expect(xlf['top_holdings_weight_pct'], 29.8);
      // Sectores en español, sin los de peso 0, de mayor a menor.
      expect(xlf['sectors'], [
        {'sector': 'Finanzas', 'weight_pct': 87.12},
        {'sector': 'Bienes raíces', 'weight_pct': 1.23},
      ]);
      expect(xlf['stock_position_pct'], 99.89);
    });

    test('a stock is reported in not_funds, an unknown ticker is empty and '
        'a Yahoo outage is failed', () async {
      final yahoo = FakeYahooProxy(
        results: {
          'AAPL': {
            'quoteType': {'quoteType': 'EQUITY', 'longName': 'Apple Inc.'},
          },
        },
        failing: {'SPY'},
      );
      final ctx = _ctx(SubscriptionTier.premium, yahoo: yahoo);

      final stock = await GetEtfHoldingsTool(ctx).run({
        'tickers': ['AAPL', 'ZZZZ'],
      });
      expect(stock['status'], 'empty');
      expect(stock['not_funds'], ['AAPL']);

      final down = await GetEtfHoldingsTool(ctx).run({
        'tickers': ['SPY'],
      });
      expect(down['status'], 'failed');
    });

    test('free: held funds are fetched, others locked without a request',
        () async {
      final yahoo = FakeYahooProxy(
        results: {'AAPL': etfQuoteSummary(), 'XLF': etfQuoteSummary()},
      );
      final ctx = _ctx(SubscriptionTier.free, yahoo: yahoo);

      final onlyOthers = await GetEtfHoldingsTool(ctx).run({
        'tickers': ['XLF'],
      });
      expect(onlyOthers['status'], 'locked');
      expect(onlyOthers['required_plan'], 'premium');
      expect(ctx.lockedReasons, {PaywallReason.marketDataLocked});

      // heldSummary tiene AAPL: ese sí se trae, XLF queda en locked_tickers.
      final mixed = await GetEtfHoldingsTool(ctx).run({
        'tickers': ['AAPL', 'XLF'],
      });
      expect((mixed['etfs'] as Map).keys, ['AAPL']);
      expect(mixed['locked_tickers'], ['XLF']);
      expect(yahoo.requested, ['AAPL']);
    });
  });

  group('get_invest_candidates: the model chooses any ticker', () {
    test('real sector, industry and beta-derived risk for tickers outside '
        'any predefined list', () async {
      final profiles = FakeProfileClient({
        'NEE': const YahooCompanyProfile(
          sector: 'Utilities',
          industry: 'Utilities—Renewable',
          beta: 0.6,
        ),
        'ENPH': const YahooCompanyProfile(sector: 'Technology', beta: 1.8),
      });
      final ctx = _ctx(
        SubscriptionTier.gold,
        profiles: profiles,
        investorProfile: InvestorProfile(
          risk: RiskTolerance.conservative,
          horizon: InvestmentHorizon.long,
          objective: InvestmentObjective.growth,
          updatedAt: DateTime.utc(2026, 9, 1),
        ),
      );

      final result = await GetInvestCandidatesTool(ctx).run({
        'tickers': ['NEE', 'ENPH', 'XYZW'],
        'budget_usd': 500,
      });

      final byTicker = {
        for (final c in (result['candidates'] as List).cast<Map>())
          c['ticker']: c,
      };
      expect(byTicker.keys, ['NEE', 'ENPH', 'XYZW']);
      expect(byTicker['NEE']!['sector'], 'Servicios públicos');
      expect(byTicker['NEE']!['industry'], 'Utilities—Renewable');
      expect(byTicker['NEE']!['risk_level'], 'defensivo');
      expect(byTicker['NEE']!['matches_profile'], isTrue);
      expect(byTicker['ENPH']!['risk_level'], 'crecimiento');
      expect(byTicker['ENPH']!['matches_profile'], isFalse);
      // Sin perfil en Yahoo: sin clasificar, nunca adivinado.
      expect(byTicker['XYZW']!['sector'], 'Sin clasificar');
      expect(byTicker['XYZW']!['risk_level'], isNull);
      expect(result['budget_usd'], 500.0);
      expect(profiles.requested, containsAll(['AAPL', 'NVDA', 'NEE']));
    });

    test('asks the model to choose again when it sends no candidates or '
        'just copies the current holdings', () async {
      final tool = GetInvestCandidatesTool(_ctx(SubscriptionTier.gold));
      expect(
        (await tool.run({
          'theme': 'energía renovable',
          'tickers': [],
        }))['status'],
        'needs_retry',
      );
      expect(
        (await tool.run({
          'theme': 'energía renovable',
          'tickers': ['AAPL', 'NVDA'],
        }))['status'],
        'needs_retry',
      );
      expect(
        (await tool.run({
          'theme': 'sumar más AAPL',
          'tickers': ['AAPL'],
          'about_current_holdings': true,
        }))['status'],
        'ok',
      );
    });

    test('requires premium (free is locked with the plan paywall)', () async {
      final free = _ctx(SubscriptionTier.free);
      final result = await GetInvestCandidatesTool(free).run({
        'tickers': ['NEE'],
      });
      expect(result['status'], 'locked');
      expect(result['required_plan'], 'premium');
      expect(free.lockedReasons, {PaywallReason.simulations});
      expect(free.lockedFeatures, {PlanFeature.investSimulation});
    });
  });

  group('goals', () {
    test(
      'a goal is projected from what was stated: a goal saved on the device '
      'does not fill the gaps',
      () async {
        final prefs =
            FakePreferences()
              ..goal = (
                label: 'Casa',
                targetAmount: 100000,
                targetDate: '2036-01-01',
              );
        final tool = GetGoalProjectionTool(
          _ctx(SubscriptionTier.gold, prefs: prefs),
        );

        final partial = await tool.run({'target_amount': 250000});
        expect(partial['has_complete_goal'], isFalse);
        expect(partial['missing'], ['target_date']);

        final stated = await tool.run({
          'target_amount': 250000,
          'target_date': '2036-01-01',
          'goal_label': 'Casa',
        });
        expect((stated['active_goal'] as Map)['target_amount'], 250000.0);
        expect(stated['months_remaining'], isPositive);
        expect(stated['plan_id'], startsWith('plan-'));
        expect(stated['plan'], isA<Map>());
      },
    );

    test('risk: stated beats the profile, the profile beats moderate', () async {
      final profile = InvestorProfile(
        risk: RiskTolerance.aggressive,
        horizon: InvestmentHorizon.long,
        objective: InvestmentObjective.growth,
        updatedAt: DateTime.utc(2026, 9, 1),
      );
      final args = {'target_amount': 500000, 'target_date': '2046-09-29'};
      Future<Map<String, Object?>> run(
        Map<String, Object?> a, {
        InvestorProfile? p,
      }) => GetGoalProjectionTool(
        _ctx(SubscriptionTier.premium, investorProfile: p),
      ).run(a);

      final none = await run(args);
      expect(none['risk_source'], 'default');
      expect((none['plan'] as Map)['risk_used'], 'moderate');

      final fromProfile = await run(args, p: profile);
      expect(fromProfile['risk_source'], 'profile');
      expect((fromProfile['plan'] as Map)['risk_used'], 'aggressive');

      final stated = await run({...args, 'risk': 'conservative'}, p: profile);
      expect(stated['risk_source'], 'stated');
      expect((stated['plan'] as Map)['risk_used'], 'conservative');
    });

    test('an income goal: dividends by default, 4% on request', () async {
      final tool = GetGoalProjectionTool(_ctx(SubscriptionTier.premium));
      final args = {'desired_monthly_income': 3000, 'target_date': '2046-09-29'};

      final dividends = await tool.run(args);
      expect(dividends['has_complete_goal'], isTrue);
      expect((dividends['active_goal'] as Map)['label'], 'Jubilación');
      expect(
        (dividends['active_goal'] as Map)['target_amount'] as double,
        closeTo(3000 * 12 / 0.035, 0.01),
      );
      final income = (dividends['plan'] as Map)['income'] as Map;
      expect(income['strategy_used_for_target'], 'dividends');
      expect((income['dividends'] as Map)['capital_needed'], 1028571);
      expect((income['withdraw_4pct'] as Map)['capital_needed'], 900000);
      expect((income['withdraw_4pct'] as Map)['years_lasting'], isPositive);

      final withdrawal = await tool.run({
        ...args,
        'income_strategy': 'withdrawal',
      });
      expect((withdrawal['active_goal'] as Map)['target_amount'], 900000.0);
      expect(withdrawal['plan_id'], isNot(dividends['plan_id']));
    });

    test('money needed in under 3 years goes to cash and short bonds, no '
        'stocks, even for an aggressive profile', () async {
      final result = await GetGoalProjectionTool(
        _ctx(SubscriptionTier.premium),
      ).run({
        'target_amount': 20000,
        'target_date': '2028-06-01',
        'risk': 'aggressive',
      });
      expect(result['short_term_purchase'], isTrue);
      final plan = result['plan'] as Map;
      expect(plan['short_term_allocation'], isTrue);
      // Y dice en qué invertir cada mes.
      final instruments = plan['suggested_instruments'] as List;
      expect(
        [for (final i in instruments) (i as Map)['ticker']],
        ['SGOV', 'VGSH'],
      );
    });

    test('a short-horizon retirement still goes conservative', () async {
      final result = await GetGoalProjectionTool(
        _ctx(SubscriptionTier.premium),
      ).run({
        'target_amount': 20000,
        'target_date': '2028-06-01',
        'is_retirement': true,
        'risk': 'aggressive',
      });
      expect(result['risk_adjusted_for_short_horizon'], isTrue);
      expect((result['plan'] as Map)['risk_used'], 'conservative');
      // La jubilación parte de la cartera.
      expect(result['starting_capital_source'], 'portfolio_value');
    });

    test('any non-retirement goal starts from 0, never from the portfolio', () async {
      final result = await GetGoalProjectionTool(
        _ctx(SubscriptionTier.premium),
      ).run({
        'target_amount': 50000,
        'target_date': '2036-01-01',
        'goal_label': 'Depto',
      });
      expect(result['starting_capital'], 0);
      expect(result['starting_capital_source'], 'assumed_zero');
      final instruments = (result['plan'] as Map)['suggested_instruments'] as List;
      expect(
        [for (final i in instruments) (i as Map)['ticker']],
        containsAll(['VT', 'BND']),
      );
    });

    test('dividends: stocks and ETFs; Free only for held tickers', () async {
      final yahoo = FakeYahooProxy(
        results: {
          'SCHD': dividendQuoteSummary(name: 'Schwab ETF', yieldFraction: 0.036),
        },
      );
      final premium = await GetDividendsTool(
        _ctx(SubscriptionTier.premium, yahoo: yahoo),
      ).run({
        'tickers': ['SCHD'],
      });
      expect(premium['status'], 'ok');
      expect(
        ((premium['tickers'] as Map)['SCHD'] as Map)['dividend_yield_pct'],
        3.6,
      );

      final free = await GetDividendsTool(
        _ctx(SubscriptionTier.free, yahoo: yahoo),
      ).run({
        'tickers': ['SCHD'],
      });
      expect(free['status'], 'locked');
    });

    test('buy plan: needs a plan, then splits it and keeps the yield', () async {
      final yahoo = FakeYahooProxy(
        results: {
          'SCHD': dividendQuoteSummary(name: 'Schwab ETF', yieldFraction: 0.04),
          'BND': dividendQuoteSummary(name: 'Bond ETF', yieldFraction: 0.04),
          'KO': dividendQuoteSummary(
            name: 'Coca-Cola',
            etf: false,
            yieldFraction: 0.04,
          ),
        },
      );
      final ctx = _ctx(SubscriptionTier.premium, yahoo: yahoo);
      final args = {
        'instruments': [
          {'ticker': 'SCHD', 'asset_class': 'equities'},
          {'ticker': 'KO', 'asset_class': 'equities'},
          {'ticker': 'BND', 'asset_class': 'bonds'},
        ],
      };
      expect(
        (await GetMonthlyBuyPlanTool(ctx).run(args))['status'],
        'needs_plan',
      );

      final plan = await GetGoalProjectionTool(ctx).run({
        'desired_monthly_income': 3000,
        'target_date': '2051-09-29',
      });
      final buy = await GetMonthlyBuyPlanTool(ctx).run(args);
      expect(buy['status'], 'ok');
      expect(buy['yield_source'], 'real');
      expect(buy['buy_plan_id'], startsWith('buy-'));
      expect(
        (buy['plan_after'] as Map)['target_amount'],
        900000, // 3000*12/4%
      );

      // Los planes siguientes ya usan el 4% real, no el 3,5%.
      final again = await GetGoalProjectionTool(ctx).run({
        'desired_monthly_income': 3000,
        'target_date': '2051-09-29',
      });
      expect(
        (again['active_goal'] as Map)['target_amount'],
        closeTo(900000, 1),
      );
      expect(again['plan_id'], isNot(plan['plan_id']));
    });

    test('goals are a Premium feature', () async {
      final result = await GetGoalProjectionTool(
        _ctx(SubscriptionTier.free),
      ).run({'target_amount': 1000, 'target_date': '2030-01-01'});
      expect(result['status'], 'locked');
    });

    test('an incomplete goal lists what is missing', () async {
      final result = await GetGoalProjectionTool(
        _ctx(SubscriptionTier.gold),
      ).run({'target_amount': 1000000});
      expect(result['has_complete_goal'], isFalse);
      expect(result['missing'], ['target_date']);
    });

    test('save_goal saves the plan of the conversation, never asks again '
        'for amount or date', () async {
      final prefs = FakePreferences();
      final ctx = _ctx(SubscriptionTier.gold, prefs: prefs);
      final tool = SaveGoalTool(ctx);
      // Sin plan todavía: hay que armarlo primero.
      expect((await tool.run(const {}))['status'], 'needs_plan');

      final plan = await GetGoalProjectionTool(ctx).run({
        'target_amount': 20000,
        'target_date': '2028-06-01',
        'goal_label': 'Auto',
      });
      // El usuario dice que sí en el turno siguiente (misma conversación).
      final next = AssistantToolContext(
        tier: SubscriptionTier.gold,
        data: ctx.data,
        summary: heldSummary,
        now: DateTime.utc(2026, 9, 29),
      );
      final result = await SaveGoalTool(next).run({'plan_id': plan['plan_id']});
      expect(result['status'], 'ok');
      expect(prefs.goal, (
        label: 'Auto',
        targetAmount: 20000.0,
        targetDate: '2028-06-01',
      ));
    });
  });

  group('a goal only after the user accepts it', () {
    test('a new plan is not saved in the same turn it was calculated', () async {
      final prefs = FakePreferences();
      final yahoo = FakeYahooProxy(
        results: {
          'SGOV': dividendQuoteSummary(name: 'T-Bill ETF', yieldFraction: 0.04),
          'VGSH': dividendQuoteSummary(name: 'Short ETF', yieldFraction: 0.04),
        },
      );
      final ctx = _ctx(SubscriptionTier.gold, prefs: prefs, yahoo: yahoo);
      final plan = await GetGoalProjectionTool(ctx).run({
        'target_amount': 1500,
        'target_date': '2027-06-01',
        'goal_label': 'Computadora',
        'goal_type': 'purchase',
      });
      final result = await SaveGoalTool(ctx).run({'plan_id': plan['plan_id']});
      expect(result['status'], 'needs_confirmation');
      expect(prefs.goal, isNull);

      // Tampoco su compra mensual armada en el mismo turno.
      final buy = await GetMonthlyBuyPlanTool(ctx).run({
        'plan_id': plan['plan_id'],
        'instruments': [
          {'ticker': 'SGOV', 'asset_class': 'cash'},
          {'ticker': 'VGSH', 'asset_class': 'bonds'},
        ],
      });
      expect(buy['status'], 'ok');
      expect(
        (await SaveGoalTool(ctx).run({'plan_id': buy['plan_id']}))['status'],
        'needs_confirmation',
      );
    });

    test('a monthly contribution as big as the whole goal is rejected as '
        'another currency', () async {
      final result = await GetGoalProjectionTool(
        _ctx(SubscriptionTier.gold),
      ).run({
        'target_amount': 5000,
        'target_date': '2027-10-01',
        'goal_label': 'Fiesta 200 personas',
        'goal_type': 'purchase',
        'monthly_contribution': 20000,
      });
      expect(result['status'], 'invalid');
      expect(result['reason'], 'monthly_contribution_other_currency');

      final ok = await GetGoalProjectionTool(_ctx(SubscriptionTier.gold)).run({
        'target_amount': 5000,
        'target_date': '2027-10-01',
        'goal_label': 'Fiesta 200 personas',
        'goal_type': 'purchase',
        'monthly_contribution': 14,
      });
      expect(ok['status'], 'ok');
    });

    test('changing a plan the user already saw can be saved right away', () async {
      final ctx = _ctx(SubscriptionTier.gold);
      final plan = await GetGoalProjectionTool(ctx).run({
        'target_amount': 1500,
        'target_date': '2027-06-01',
        'goal_label': 'Computadora',
        'goal_type': 'purchase',
      });
      // Turno siguiente: "sí, pero en 2 años" → plan cambiado + save_goal.
      final next = AssistantToolContext(
        tier: SubscriptionTier.gold,
        data: ctx.data,
        summary: heldSummary,
        now: DateTime.utc(2026, 9, 29),
      );
      final changed = await GetGoalProjectionTool(next).run({
        'base_plan_id': plan['plan_id'],
        'target_date': '2028-06-01',
      });
      final result = await SaveGoalTool(
        next,
      ).run({'plan_id': changed['plan_id']});
      expect(result['status'], 'ok');
    });
  });

  test('portfolio brief keeps totals and positions, leaves the heavy parts '
      'to get_portfolio_details', () async {
    final ctx = _ctx(SubscriptionTier.free);
    final brief = PortfolioBrief.build(ctx);
    expect(brief['positions'], hasLength(2));
    expect(brief.containsKey('position_periods'), isFalse);
    expect(brief['closed_positions_count'], 0);

    final details = await GetPortfolioDetailsTool(ctx).run({
      'include': ['position_periods'],
      'tickers': ['AAPL'],
    });
    expect((details['position_periods'] as Map).keys, ['AAPL']);
  });

  group('AssistantTurnPolicy', () {
    test('paywall only when everything the model asked for is locked', () {
      final ctx = _ctx(SubscriptionTier.free)
        ..lockedReasons.add(PaywallReason.marketDataLocked);
      expect(
        AssistantTurnPolicy.paywallFor([
          _record('get_quote', {'status': 'locked'}),
        ], ctx),
        const ChatPaywall(
          PaywallReason.marketDataLocked,
          'chat_turn_locked_market_data',
          PlanFeature.marketData,
        ),
      );
      expect(
        AssistantTurnPolicy.paywallFor([
          _record('get_quote', {'status': 'locked'}),
          _record('search_symbol', {'status': 'resolved'}),
        ], ctx),
        isNull,
      );
    });

    test('the turn paywall follows the Premium priority and names the '
        'feature that locked', () {
      final ctx = _ctx(SubscriptionTier.free);
      ctx.lockedFeature(PlanFeature.marketData);
      ctx.lockedFeature(PlanFeature.goals);
      ctx.lockedFeature(PlanFeature.investSimulation);
      final locked = [
        _record('get_invest_candidates', {'status': 'locked'}),
        _record('get_goal_projection', {'status': 'locked'}),
      ];
      expect(
        AssistantTurnPolicy.paywallFor(locked, ctx),
        const ChatPaywall(
          PaywallReason.simulations,
          'chat_turn_locked_invest_simulation',
          PlanFeature.investSimulation,
        ),
      );
      // Noticias de lo que tiene gana a las simulaciones...
      ctx.lockedFeature(PlanFeature.heldNews);
      expect(
        AssistantTurnPolicy.paywallFor(locked, ctx),
        const ChatPaywall(
          PaywallReason.heldNews,
          'chat_turn_locked_held_news',
          PlanFeature.heldNews,
        ),
      );
      // ...y conectar el bróker gana a todo.
      ctx.lockedFeature(PlanFeature.brokerSync);
      expect(
        AssistantTurnPolicy.paywallFor(locked, ctx),
        const ChatPaywall(
          PaywallReason.brokerSync,
          'chat_turn_locked_broker_sync',
          PlanFeature.brokerSync,
        ),
      );
    });

    test('reasonFor covers every feature with its own paywall', () {
      final expected = {
        PlanFeature.marketData: PaywallReason.marketDataLocked,
        PlanFeature.investSimulation: PaywallReason.simulations,
        PlanFeature.goals: PaywallReason.goals,
        PlanFeature.allocationPlan: PaywallReason.allocationPlan,
        PlanFeature.benchmark: PaywallReason.benchmark,
        PlanFeature.unlimitedPositions: PaywallReason.positionLimit,
        PlanFeature.brokerSync: PaywallReason.brokerSync,
        PlanFeature.heldNews: PaywallReason.heldNews,
        PlanFeature.ownPortfolio: PaywallReason.plans,
        PlanFeature.portfolioActions: PaywallReason.plans,
        // No es una tool del chat; si alguna vez llega, va a Planes.
        PlanFeature.portyHeartbeat: PaywallReason.plans,
      };
      for (final feature in PlanFeature.values) {
        expect(
          AssistantToolContext.reasonFor(feature),
          expected[feature] ?? PaywallReason.goldRequired,
          reason: feature.name,
        );
      }
    });

    test('Gold data never cuts the turn', () {
      final ctx = _ctx(SubscriptionTier.free)
        ..lockedFeature(PlanFeature.companyAnalysis);
      expect(
        AssistantTurnPolicy.paywallFor([
          _record('get_fundamentals', {'status': 'locked'}),
        ], ctx),
        isNull,
      );
    });

    test('every turn paywall source passes the PaywallSource format', () {
      for (final feature in PlanFeature.values) {
        final source = PaywallSource.chatTurnLocked(feature);
        expect(PaywallSource.isValid(source), isTrue, reason: source);
        expect(
          PaywallReason.values.map((r) => r.name),
          isNot(contains(source)),
        );
      }
    });

    test('a news turn costs the news weight only when news were searched', () {
      expect(
        AssistantTurnPolicy.quotaWeight(
          TurnOutcome([
            _record('get_news', {'status': 'empty'}),
          ]),
        ),
        AiUsageLimits.newsQueryWeight,
      );
      // Todo fuera del plan: la respuesta solo explica qué incluye Gold.
      expect(
        AssistantTurnPolicy.quotaWeight(
          TurnOutcome([
            _record('get_news', {'status': 'locked'}),
          ]),
        ),
        0,
      );
      expect(AssistantTurnPolicy.quotaWeight(const TurnOutcome([])), 1);
    });

    test('disclaimer for a simulation or a complete goal; nudge once', () {
      final invest = TurnOutcome([
        _record(GetInvestCandidatesTool.toolName, {
          'status': 'ok',
          'investor_profile': {'status': 'stale'},
        }),
      ]);
      final first = AssistantTurnPolicy.noticesFor(
        invest,
        profileNudgeAlreadyShown: false,
      );
      expect(first.showsDisclaimer, isTrue);
      expect(first.profileNudge, InvestorProfileNudge.stale);
      expect(
        AssistantTurnPolicy.noticesFor(
          invest,
          profileNudgeAlreadyShown: true,
        ).profileNudge,
        isNull,
      );
      expect(
        AssistantTurnPolicy.noticesFor(
          TurnOutcome([
            _record(GetGoalProjectionTool.toolName, {
              'status': 'ok',
              'has_complete_goal': false,
            }),
          ]),
          profileNudgeAlreadyShown: false,
        ).showsDisclaimer,
        isFalse,
      );
      final plan = AssistantTurnPolicy.noticesFor(
        TurnOutcome([
          _record(GetGoalProjectionTool.toolName, {
            'status': 'ok',
            'has_complete_goal': true,
            'investor_profile': {'status': 'missing'},
          }),
        ]),
        profileNudgeAlreadyShown: false,
      );
      expect(plan.showsDisclaimer, isTrue);
      expect(plan.profileNudge, InvestorProfileNudge.missing);
    });
  });

  // Las tools de antes del brief diario, en su orden fijo (es parte del
  // prefijo cacheado). Con el interruptor apagado, esta es TODA la lista.
  const baseToolNames = [
    'get_quote',
    'search_symbol',
    'get_fundamentals',
    'get_earnings',
    'get_news',
    'get_etf_holdings',
    'get_dividends',
    'get_portfolio_details',
    'get_invest_candidates',
    'get_goal_projection',
    'save_goal',
    'get_monthly_buy_plan',
    'propose_buy',
    'propose_sell',
    'propose_delete_position',
    'propose_price_alert',
    'list_price_alerts',
    'get_allocation_plan',
    'get_watchlist',
    'propose_watch',
    'propose_alert_change',
    'propose_goal_change',
    'propose_allocation_plan',
    'get_app_settings',
    'propose_settings_change',
    'propose_broker_action',
    'get_weekly_report',
    'remember_about_user',
    'forget_about_user',
    'search_web',
  ];

  List<String> namesWith(DailyBriefStatus status) => [
    for (final DataTool t in AssistantToolset.build(
      AssistantToolContext(
        tier: SubscriptionTier.free,
        data: fakeDataSources(),
        dailyBriefStatus: status,
      ),
    ))
      t.name,
  ];

  test('the toolset order is stable (it is part of the cached prefix)', () {
    // Interruptor del brief apagado (el default): la lista de antes.
    expect(
      [
        for (final DataTool t in AssistantToolset.build(
          _ctx(SubscriptionTier.free),
        ))
          t.name,
      ],
      baseToolNames,
    );
    // Prendido: las dos tools del brief, siempre al final.
    expect(namesWith(const DailyBriefStatus(enabled: true)), [
      ...baseToolNames,
      'get_daily_brief',
      'compare_sources',
    ]);
  });

  test('each daily brief tool needs its own piece (and the switch on)', () {
    expect(
      namesWith(
        const DailyBriefStatus(enabled: true, pieces: {'compare': false}),
      ),
      [...baseToolNames, 'get_daily_brief'],
    );
    expect(
      namesWith(
        const DailyBriefStatus(enabled: true, pieces: {'brief': false}),
      ),
      [...baseToolNames, 'compare_sources'],
    );
    // Apagado manda sobre las piezas (una pieza faltante vale prendida).
    expect(
      namesWith(const DailyBriefStatus(enabled: false, pieces: {'compare': true})),
      baseToolNames,
    );
    expect(namesWith(DailyBriefStatus.unreachable), baseToolNames);
  });

  group('answer_guide de las metas', () {
    String? guideOf(Map<String, Object?> r) => r[AnswerGuide.key] as String?;

    test('incompleta, completa, corto plazo y compra mensual', () async {
      final yahoo = FakeYahooProxy(
        results: {
          'SCHD': dividendQuoteSummary(name: 'Schwab ETF', yieldFraction: 0.04),
          'BND': dividendQuoteSummary(name: 'Bond ETF', yieldFraction: 0.04),
          'KO': dividendQuoteSummary(
            name: 'Coca-Cola',
            etf: false,
            yieldFraction: 0.04,
          ),
        },
      );
      final ctx = _ctx(SubscriptionTier.premium, yahoo: yahoo);
      expect(
        guideOf(
          await GetGoalProjectionTool(ctx).run({'goal_label': 'Meta nueva'}),
        ),
        GoalGuides.incomplete,
      );

      final plan = await GetGoalProjectionTool(ctx).run({
        'desired_monthly_income': 3000,
        'target_date': '2051-09-29',
      });
      expect(guideOf(plan), startsWith(GoalGuides.complete));
      // Un plan nuevo no es una meta guardada: hay que ofrecer guardarla.
      expect(guideOf(plan), endsWith(GoalGuides.notSaved));
      expect(guideOf(plan), isNot(contains(GoalGuides.shortTermPurchase)));

      final shortTerm = await GetGoalProjectionTool(ctx).run({
        'target_amount': 20000,
        'target_date': '2028-06-01',
      });
      expect(guideOf(shortTerm), contains(GoalGuides.shortTermPurchase));

      final buy = await GetMonthlyBuyPlanTool(ctx).run({
        'plan_id': plan['plan_id'],
        'instruments': [
          {'ticker': 'SCHD', 'asset_class': 'equities'},
          {'ticker': 'KO', 'asset_class': 'equities'},
          {'ticker': 'BND', 'asset_class': 'bonds'},
        ],
      });
      expect(buy['status'], 'ok');
      expect(guideOf(buy), GoalGuides.buyPlan);
    });

    test('locked no trae guía', () async {
      expect(
        guideOf(
          await GetGoalProjectionTool(
            _ctx(SubscriptionTier.free),
          ).run({'target_amount': 1000, 'target_date': '2030-01-01'}),
        ),
        isNull,
      );
    });
  });
}
