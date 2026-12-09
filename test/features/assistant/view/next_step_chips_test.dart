// Chips de próximos pasos (F3): la lista cerrada, la política de tickers, el
// despacho ask / open / sheet y los eventos. Correr:
// flutter test test/features/assistant/view/next_step_chips_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/allocation/nav/allocation_router.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/next_step_chips.dart';
import 'package:portfolio_assistant/features/goals/nav/goals_router.dart';
import 'package:portfolio_assistant/features/notifications/nav/notifications_router.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/watchlist/nav/watchlist_router.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

import 'package:portfolio_assistant/presentation/flows/home/nav/home_router.dart';

class _Events extends ProductEvents {
  _Events() : super(client: () => null, prefs: () => null);
  final logged = <(ProductEvent, Map<String, Object?>)>[];

  @override
  void log(ProductEvent event, [Map<String, Object?> props = const {}]) =>
      logged.add((event, props));
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(SubscriptionTier tier)
    : super(SubscriptionState(tier: tier, queriesUsed: 0, queriesLimit: 20));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _policy = NextStepTickerPolicy(
  held: const ['MELI'],
  watched: const ['NVDA'],
);

Future<void> _pump(
  WidgetTester tester, {
  required List<NextStep> steps,
  required _Events events,
  List<String>? asked,
  List<String>? visited,
  bool askEnabled = true,
  NextStepTickerPolicy? policy,
  ThemeData? theme,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  Widget stub(String name) => Scaffold(body: Text('route:$name'));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder:
            (_, _) => Scaffold(
              body: NextStepChips(
                steps: steps,
                surface: NextStepSurface.opening,
                policy: policy ?? _policy,
                askEnabled: askEnabled,
                onAsk: (q) => asked?.add(q),
              ),
            ),
      ),
      for (final name in [
        AllocationRouter.routeName,
        NotificationsRouter.alertsRouteName,
        WatchlistRouter.routeName,
        HomeRouter.homeRouteName,
      ])
        GoRoute(name: name, path: '/$name', builder: (_, _) => stub(name)),
      GoRoute(
        name: GoalsRouter.detailRouteName,
        path: '/goal/:id',
        builder: (_, state) => stub('goal:${state.pathParameters['id']}'),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        productEventsProvider.overrideWithValue(events),
        subscriptionProvider.overrideWith(
          (ref) => _Subscription(SubscriptionTier.free),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: theme ?? base.read(themeDataLightProvider),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('NextStepChips.visible', () {
    test('keeps only the closed list, at most 2', () {
      final out = NextStepChips.visible([
        NextSteps.openPortfolio(),
        NextSteps.openAlerts(),
        NextSteps.openAllocation(),
      ], _policy);
      expect(out, hasLength(NextStepCatalog.maxPerAnswer));

      const custom = NextStepOpen(
        labelKey: 'Comprá MELI ahora',
        routeName: NextStepRoute.portfolio,
      );
      expect(NextStepChips.visible([custom], _policy), isEmpty);
    });

    test('a ticker must be owned or named by the user', () {
      // MELI está en la cartera, TSLA no.
      expect(
        NextStepChips.visible([
          NextSteps.askWhyMoved('MELI'),
          NextSteps.askWhyMoved('TSLA'),
        ], _policy).map(NextStepChips.tickerOf),
        ['MELI'],
      );
      // "Cómo quedaría si sumo X" y "Simular" piden que lo haya escrito el
      // usuario: tenerlo no alcanza.
      expect(NextStepChips.visible([NextSteps.askAddTicker('MELI')], _policy), isEmpty);
      final named = NextStepTickerPolicy(userNamed: const ['TSLA']);
      expect(
        NextStepChips.visible([NextSteps.askAddTicker('TSLA')], named),
        hasLength(1),
      );
    });

    test('simulate opens the sheet only for a ticker the user named', () {
      final named = NextStepTickerPolicy(userNamed: const ['TSLA']);
      expect(
        NextStepChips.visible([NextSteps.simulate('TSLA')], named),
        hasLength(1),
      );
      final held = NextStepTickerPolicy(held: const ['TSLA']);
      expect(NextStepChips.visible([NextSteps.simulate('TSLA')], held), isEmpty);
    });
  });

  group('NextStepChips dispatch', () {
    testWidgets('ask sends the closed question and logs shown and tapped', (
      tester,
    ) async {
      final events = _Events();
      final asked = <String>[];
      await _pump(
        tester,
        steps: [NextSteps.askWhyMoved('MELI')],
        events: events,
        asked: asked,
      );
      expect(find.text('¿Por qué se movió MELI?'), findsOneWidget);
      expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsOneWidget);
      expect(events.logged.single.$1, ProductEvent.assistantNextStepShown);
      expect(events.logged.single.$2, {'kind': 'ask', 'surface': 'opening'});

      await tester.tap(find.text('¿Por qué se movió MELI?'));
      await tester.pump();
      expect(asked, ['¿Por qué se movió MELI?']);
      expect(events.logged.last.$1, ProductEvent.assistantNextStepTapped);
    });

    testWidgets('ask is disabled while a turn runs', (tester) async {
      final asked = <String>[];
      await _pump(
        tester,
        steps: [NextSteps.askWeekChanged()],
        events: _Events(),
        asked: asked,
        askEnabled: false,
      );
      await tester.tap(find.text('¿Qué cambió en tu cartera esta semana?'));
      await tester.pump();
      expect(asked, isEmpty);
    });

    for (final (step, label, route) in [
      (NextSteps.openAlerts(), 'Ver tus alertas', 'route:PriceAlerts'),
      (NextSteps.openAllocation(), 'Ver tu distribución', 'route:Allocation'),
      (NextSteps.openPortfolio(), 'Ver tu cartera', 'route:Home'),
      (
        NextSteps.openGoal(goalId: 'g1', goal: 'Casa'),
        'Ver tu meta Casa',
        'route:goal:g1',
      ),
      (
        NextSteps.addToWatchlist('NVDA'),
        'Agregar NVDA a tu seguimiento',
        'route:Watchlist',
      ),
    ]) {
      testWidgets('opens $route', (tester) async {
        await _pump(tester, steps: [step], events: _Events());
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(route), findsOneWidget);
      });
    }

    testWidgets('a chip locked by plan says so calmly and shows a lock', (
      tester,
    ) async {
      const locked = NextStepOpen(
        labelKey: 'next_step_open_allocation',
        routeName: NextStepRoute.allocation,
        requires: PlanFeature.investSimulation,
      );
      await _pump(tester, steps: [locked], events: _Events());
      expect(find.text('Disponible con Premium'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    });

    testWidgets('light: the label is ink (AA) and the accent stays on the icon',
        (tester) async {
      await _pump(
        tester,
        steps: [NextSteps.askWhyMoved('MELI')],
        events: _Events(),
      );
      final label = tester.widget<Text>(find.text('¿Por qué se movió MELI?'));
      final colors =
          tester.element(find.byType(NextStepChips)).customColors;
      expect(label.style?.color, colors.textPrimary);
      final icon = tester.widget<Icon>(
        find.byIcon(Icons.chat_bubble_outline_rounded),
      );
      expect(icon.color, colors.onChip);
    });

    testWidgets('dark theme at 375 wide renders without overflow', (
      tester,
    ) async {
      final base = ProviderContainer();
      addTearDown(base.dispose);
      await _pump(
        tester,
        steps: [
          NextSteps.askWhyMoved('MELI'),
          NextSteps.openGoal(goalId: 'g', goal: 'Meta con un nombre largo largo'),
        ],
        events: _Events(),
        theme: base.read(themeDataDarkProvider),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
