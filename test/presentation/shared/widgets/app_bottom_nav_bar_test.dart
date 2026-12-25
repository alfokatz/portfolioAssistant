// La barra de pestañas: con el interruptor `daily_brief` apagado son las
// cuatro de siempre (mismos rótulos, mismo orden); prendido, cinco: Inicio,
// Noticias, Porty (en el centro), Metas y Ajustes, con el punto de "hay algo
// nuevo".
// Correr: flutter test test/presentation/shared/widgets/app_bottom_nav_bar_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_bottom_nav_bar.dart';

ThemeData _theme(Brightness b) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c.read(
    b == Brightness.dark ? themeDataDarkProvider : themeDataLightProvider,
  );
}

Future<List<AppNavDestination>> _pump(
  WidgetTester tester, {
  bool showNews = false,
  bool badge = false,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(600, 667);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final taps = <AppNavDestination>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: _theme(brightness),
      home: Scaffold(
        bottomNavigationBar: AppBottomNavBar(
          current: AppNavDestination.home,
          showNews: showNews,
          newsBadge: badge,
          onSelect: taps.add,
        ),
      ),
    ),
  );
  return taps;
}

void main() {
  testWidgets('switch off: the four tabs of always, no news, no badge', (
    tester,
  ) async {
    await _pump(tester, badge: true);
    // Sin traducciones cargadas, el rótulo es la clave.
    for (final k in [
      'nav_home',
      'nav_assistant',
      'nav_goals',
      'nav_settings',
    ]) {
      expect(find.text(k), findsOneWidget);
    }
    expect(find.text('nav_news'), findsNothing);
    expect(find.text('nav_profile'), findsNothing);
    expect(find.byKey(const Key('nav_news_badge')), findsNothing);
    final xs = [
      for (final k in [
        'nav_home',
        'nav_assistant',
        'nav_goals',
        'nav_settings',
      ])
        tester.getCenter(find.text(k)).dx,
    ];
    expect(xs, [...xs]..sort());
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'switch on: five tabs, Porty in the middle, Settings last (${brightness.name})',
      (tester) async {
        final taps = await _pump(
          tester,
          showNews: true,
          badge: true,
          brightness: brightness,
        );
        final order = [
          'nav_home',
          'nav_news',
          'nav_assistant',
          'nav_goals',
          'nav_settings',
        ];
        for (final k in order) {
          expect(find.text(k), findsOneWidget);
        }
        final xs = [for (final k in order) tester.getCenter(find.text(k)).dx];
        expect(xs, [...xs]..sort());
        // Porty en el centro exacto de la barra.
        expect(
          tester.getCenter(find.text('nav_assistant')).dx,
          moreOrLessEquals(
            tester.getCenter(find.byType(AppBottomNavBar)).dx,
            epsilon: 1,
          ),
        );
        expect(find.text('nav_profile'), findsNothing);
        expect(find.byKey(const Key('nav_news_badge')), findsOneWidget);
        await tester.tap(find.text('nav_news'));
        await tester.tap(find.text('nav_settings'));
        expect(taps, [AppNavDestination.news, AppNavDestination.settings]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  // El enum es el orden de las ramas del shell, que es el orden en que se
  // pasa deslizando: tiene que ser el mismo que el de la barra.
  test('the enum (swipe) order is the bar order: Porty in the middle', () {
    expect(AppNavDestination.values, [
      AppNavDestination.home,
      AppNavDestination.news,
      AppNavDestination.assistant,
      AppNavDestination.goals,
      AppNavDestination.settings,
    ]);
  });

  testWidgets('switch on without news to see: no badge', (tester) async {
    await _pump(tester, showNews: true);
    expect(find.byKey(const Key('nav_news_badge')), findsNothing);
  });
}
