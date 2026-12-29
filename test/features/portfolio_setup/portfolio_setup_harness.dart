// La guía para traer la cartera con rutas de mentira: cada camino es una
// pantalla con "volver" y "cargar" (que suma una posición a la Home).
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/broker_connect/nav/connect_broker_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/nav/portfolio_diagnosis_router.dart';
import 'package:portfolio_assistant/features/portfolio_setup/nav/portfolio_setup_router.dart';
import 'package:portfolio_assistant/features/portfolio_setup/view/portfolio_setup_home.dart';
import 'package:portfolio_assistant/features/statement_import/nav/statement_import_router.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/nav/home_router.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';
import 'package:portfolio_assistant/presentation/flows/position/nav/position_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../subscription/paywall_test_harness.dart';

PositionValuation setupValuation(String ticker, {double quantity = 2}) =>
    PositionValuation(
      position: Position(
        id: ticker,
        ticker: ticker,
        quantity: quantity,
        purchasePrice: 100,
        purchaseDate: DateTime(2026, 1, 5),
      ),
      currentPrice: 120,
      marketValue: quantity * 120,
      pnlAbsolute: quantity * 20,
      pnlPercent: 20,
    );

PortfolioSummary setupSummary(List<String> tickers) {
  final valuations = [for (final t in tickers) setupValuation(t)];
  return PortfolioSummary(
    totalValue: 240.0 * tickers.length,
    totalCostBasis: 200.0 * tickers.length,
    totalPnlAbsolute: 40.0 * tickers.length,
    totalPnlPercent: tickers.isEmpty ? 0 : 20,
    valuations: valuations,
    lots: valuations,
  );
}

/// La Home con el estado que se le ponga: nunca pide nada.
class SetupHome extends StateNotifier<HomeState> implements HomeProvider {
  SetupHome(List<String> tickers)
    : super(HomeState(summary: setupSummary(tickers), loading: false));

  void hold(List<String> tickers) =>
      state = state.copyWith(summary: setupSummary(tickers));

  void set(HomeState next) => state = next;

  @override
  Future<void> init() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class SetupHarness {
  SetupHarness({
    List<String> tickers = const [],
    SubscriptionTier? tier,
    this.homePage,
  }) : home = SetupHome(tickers),
       paywall = PaywallHarness(tier: tier ?? SubscriptionTier.free);

  final SetupHome home;

  /// Lo que se ve en `/` (las capturas ponen la Home real).
  final Widget? homePage;
  final PaywallHarness paywall;

  /// Los caminos que se abrieron, con sus parámetros.
  final opened = <String>[];

  late final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: HomeRouter.homeRouteName,
        builder:
            (_, _) =>
                homePage ??
                const Scaffold(
                  body: SafeArea(
                    child: SingleChildScrollView(child: PortfolioSetupHome()),
                  ),
                ),
      ),
      PortfolioSetupRouter.getRoute(),
      for (final (name, path) in [
        (ConnectBrokerRouter.routeName, ConnectBrokerRouter.path),
        (StatementImportRouter.routeName, StatementImportRouter.path),
        (PositionRouter.addRouteName, PositionRouter.addPath),
        (PortfolioDiagnosisRouter.routeName, '/diagnosis'),
      ])
        GoRoute(
          path: path,
          name: name,
          builder: (context, state) {
            opened.add(state.uri.toString());
            return Scaffold(
              body: Column(
                children: [
                  Text('camino:$name'),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('volver'),
                  ),
                  TextButton(
                    onPressed: () {
                      final held = [
                        for (final v in home.state.summary!.valuations)
                          v.position.ticker,
                      ];
                      home.hold([...held, held.isEmpty ? 'AAPL' : 'VOO']);
                      context.pop();
                    },
                    child: const Text('cargar'),
                  ),
                ],
              ),
            );
          },
        ),
    ],
  );

  Widget app(
    SharedPreferences prefs,
    ThemeData theme, {
    TransitionBuilder? builder,
    Locale? locale,
    List<LocalizationsDelegate<Object?>>? delegates,
    List<Override> overrides = const [],
  }) => ProviderScope(
    overrides: [
      ...paywall.overrides,
      sharedPreferencesProvider.overrideWithValue(prefs),
      homeProvider.overrideWith((ref) => home),
      ...overrides,
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme,
      builder: builder,
      locale: locale,
      localizationsDelegates: delegates,
      supportedLocales: [locale ?? const Locale('en', 'US')],
      routerConfig: router,
    ),
  );
}
