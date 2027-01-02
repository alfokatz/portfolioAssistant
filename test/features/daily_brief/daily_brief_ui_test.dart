// "Hoy en tu cartera" en la Home: lo que queda del brief del día (la pantalla
// se sacó el 2026-12-15). Por plan, claro y oscuro, a 375 de ancho. Sin
// traducciones cargadas, `.tr()` devuelve la clave: se busca por clave.
// Correr: flutter test test/features/daily_brief/daily_brief_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_router.dart';
import 'package:portfolio_assistant/features/assistant/states/assistant_state.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_numbers_loader.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_today_card.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_feed_router.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../subscription/paywall_test_harness.dart';
import 'fakes/daily_brief_fakes.dart';

DailyBriefController _controller(FakeDailyBriefStore store) =>
    DailyBriefController(
      store: store,
      numbers: DailyBriefNumbersLoader(quotes: FakeQuotes()),
      writer: FakeDailyBriefWriter(),
      userId: () => 'u',
      aiAllowed: () => true,
      clock: briefNow,
      language: () => 'es',
      retryDelay: const Duration(milliseconds: 10),
    );

FakeDailyBriefStore _premiumStore() => FakeDailyBriefStore(
  claims: const [BriefClaimGranted(courtesy: false, attempt: 1)],
  bundleBody: bundleFixture('bundle_brief_full'),
);

ThemeData _theme(Brightness b) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(
    b == Brightness.dark ? themeDataDarkProvider : themeDataLightProvider,
  );
}

void main() {
  Object? assistantExtra;

  Future<PaywallHarness> pumpHome(
    WidgetTester tester,
    DailyBriefController controller, {
    bool feedAvailable = false,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(375, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    assistantExtra = null;
    final h = PaywallHarness();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (_, _) => Scaffold(
                body: Column(
                  children: [
                    DailyBriefTodayCard(history: history(), lots: lots),
                  ],
                ),
              ),
        ),
        GoRoute(
          name: NewsFeedRouter.routeName,
          path: NewsFeedRouter.path,
          builder: (_, state) => Text('news:${(state.extra as Map)['source']}'),
        ),
        GoRoute(
          name: AssistantRouter.routeName,
          path: AssistantRouter.path,
          builder: (_, state) {
            assistantExtra = state.extra;
            return const Text('assistant');
          },
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...h.overrides,
          dailyBriefControllerProvider.overrideWith((ref) => controller),
          newsFeedAvailableProvider.overrideWithValue(feedAvailable),
        ],
        child: MaterialApp.router(
          theme: _theme(brightness),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return h;
  }

  /// La Home muestra una franja; el detalle (filas, noticias) está en una
  /// hoja que se abre al tocarla.
  Future<void> openDetail(WidgetTester tester) async {
    await tester.tap(find.text('today_card_eyebrow'));
    // Porty anima siempre: se avanza lo que dura abrir la hoja.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('switch off: nothing is drawn', (tester) async {
    final store = FakeDailyBriefStore(statusResult: DailyBriefStatus.off);
    await pumpHome(tester, _controller(store), feedAvailable: true);
    expect(find.text('today_card_eyebrow'), findsNothing);
    expect(store.claimCalls, 0);
  });

  for (final brightness in Brightness.values) {
    testWidgets('premium: how it closed and the movers with their why '
        '(${brightness.name})', (tester) async {
      await pumpHome(
        tester,
        _controller(_premiumStore()),
        feedAvailable: true,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      // La franja: Porty, "Hoy en tu cartera" y la frase; sin filas.
      expect(find.byType(PortyAvatar), findsOneWidget);
      expect(find.text('today_card_eyebrow'), findsOneWidget);
      expect(
        find.textContaining(
          RegExp('today_card_(up|down|flat)'),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('today_card_cta'), findsNothing);
      await openDetail(tester);
      expect(tester.takeException(), isNull);
      // Una fila por posición que se movió, con su ticker.
      expect(find.text('NVDA'), findsOneWidget);
      expect(find.text('AAPL'), findsOneWidget);
      // NVDA tiene línea de por qué (con su nota); AAPL no: dice cuánto
      // sumó o restó.
      expect(
        find.text('Subió 4,1 % el día que presentó resultados.'),
        findsOneWidget,
      );
      expect(find.text('today_card_mover_ask'), findsOneWidget);
      expect(
        find.textContaining(RegExp('today_card_mover_(added|subtracted)')),
        findsOneWidget,
      );
      expect(find.text('today_card_cta'), findsOneWidget);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('the strip is the dark block; the detail sheet uses the normal '
        'sheet surface and ink (${brightness.name})', (tester) async {
      await pumpHome(
        tester,
        _controller(_premiumStore()),
        feedAvailable: true,
        brightness: brightness,
      );
      final colors =
          tester.element(find.byType(DailyBriefTodayCard)).customColors;
      Color? surfaceOf(Finder text) =>
          tester
              .widgetList<Material>(
                find.ancestor(of: text, matching: find.byType(Material)),
              )
              .firstWhere((m) => m.type != MaterialType.transparency)
              .color;
      expect(surfaceOf(find.text('today_card_eyebrow')), colors.inverse);
      await openDetail(tester);
      final ticker = find.text('NVDA');
      expect(surfaceOf(ticker), colors.surfaceCard);
      expect(tester.widget<Text>(ticker).style?.color, colors.textPrimary);
      expect(
        tester.widget<Text>(find.text('today_card_mover_ask')).style?.color,
        colors.textPrimary,
      );
    });
  }

  testWidgets('tapping a mover with a note asks Porty how it affects me', (
    tester,
  ) async {
    final h = await pumpHome(tester, _controller(_premiumStore()));
    await openDetail(tester);
    await tester.tap(find.text('Subió 4,1 % el día que presentó resultados.'));
    await tester.pumpAndSettle();
    expect(find.text('assistant'), findsOneWidget);
    final request = assistantExtra! as AssistantQuestionRequest;
    expect(request.screen?.screen, PortyScreen.newsItem);
    expect(request.screen?.news?.ticker, 'NVDA');
    expect(
      h.events.of(ProductEvent.newsHowAffectsTapped).single['from'],
      'home_card',
    );
  });

  testWidgets('"see all news" goes to the News tab', (tester) async {
    await pumpHome(tester, _controller(_premiumStore()), feedAvailable: true);
    await openDetail(tester);
    await tester.tap(find.text('today_card_cta'));
    await tester.pumpAndSettle();
    expect(find.text('news:home_card'), findsOneWidget);
  });

  testWidgets('without the News tab there is no button', (tester) async {
    await pumpHome(tester, _controller(_premiumStore()));
    await openDetail(tester);
    expect(find.text('today_card_cta'), findsNothing);
  });

  testWidgets('free plan without notes: each mover says what it added', (
    tester,
  ) async {
    await pumpHome(tester, _controller(FakeDailyBriefStore()));
    expect(find.text('today_card_eyebrow'), findsOneWidget);
    await openDetail(tester);
    expect(find.text('today_card_mover_ask'), findsNothing);
    expect(
      find.textContaining(RegExp('today_card_mover_(added|subtracted)')),
      findsNWidgets(2),
    );
  });

  test('TodayMover orders by contribution and attaches the why line', () async {
    final controller = _controller(_premiumStore());
    await controller.ensureFor(history(), lots);
    final movers = TodayMover.of(controller.state.brief!);
    expect(movers, isNotEmpty);
    for (var i = 1; i < movers.length; i++) {
      expect(
        movers[i - 1].mover.contributionAbs.abs(),
        greaterThanOrEqualTo(movers[i].mover.contributionAbs.abs()),
      );
    }
    final nvda = movers.firstWhere((m) => m.mover.ticker == 'NVDA');
    expect(nvda.line, isNotNull);
    expect(nvda.source, isNotNull);
  });

  // Bug 2027-01-02 (video): un sábado la tarjeta aparecía y desaparecía sin
  // parar. Al cambiar la fase, la Home se redibuja con una lista de compras
  // nueva y eso volvía a preguntar: 321 pedidos en dos minutos.
  for (final (name, claim) in <(String, DailyBriefClaim)>[
    ('a day without market', const BriefClaimNotBusinessDay()),
    ('no portfolio on the server', const BriefClaimNoPortfolio()),
    ('no answer', const BriefClaimUnavailable()),
  ]) {
    testWidgets('$name: the card does not blink when the Home rebuilds', (
      tester,
    ) async {
      final store = FakeDailyBriefStore(claims: [claim]);
      final controller = _controller(store);
      var changes = 0;
      var last = controller.state.phase;
      controller.addListener((s) {
        if (s.phase != last) changes++;
        last = s.phase;
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dailyBriefControllerProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            theme: _theme(Brightness.light),
            home: Consumer(
              builder: (context, ref, _) {
                // Lo mismo que `HomeScreen`.
                ref.watch(
                  dailyBriefControllerProvider.select(
                    (s) => s.phase != DailyBriefPhase.hidden,
                  ),
                );
                return DailyBriefTodayCard(
                  history: history(),
                  lots: [for (final l in lots) l],
                );
              },
            ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.claimCalls, 1);
      expect(changes, lessThanOrEqualTo(2));
      expect(last, DailyBriefPhase.hidden);
    });
  }
}
