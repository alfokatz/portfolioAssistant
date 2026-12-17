// Cubre la vista y la pantalla de "Tu rendimiento (por precio)": rótulos
// obligatorios, cobertura, comparación sin colores de éxito/alerta, candado
// con paywall y que ninguna clave nueva la llame "real" (O1).
// Correr: flutter test test/features/performance/price_performance_view_test.dart
import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/performance/providers/price_performance_provider.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_screen.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_view.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../subscription/paywall_test_harness.dart';

final _now = DateTime(2026, 12, 9);
DateTime _ago(int d) => _now.subtract(Duration(days: d));

Position _lot(String t, double q, double p, int ago, {bool known = true}) =>
    Position(
      id: '$t$ago',
      ticker: t,
      quantity: q,
      purchasePrice: p,
      purchaseDate: _ago(ago),
      purchaseDateKnown: known,
    );

List<PriceCandle> _sp() => [
  for (var i = 900; i >= 0; i--)
    PriceCandle(date: _ago(i), close: 4000 + (900 - i) * 2.0),
];

Future<PricePerformance> _data({
  bool annual = true,
  bool undated = false,
  int ago = 730,
}) => PricePerformanceBuilder.build(
  PricePerformanceInputs(
    lots: [
      _lot('VOO', 10, 100, ago),
      if (undated) _lot('QQQ', 2, 100, 5, known: false),
    ],
    priceUsd: {'VOO': 121, 'QQQ': 100},
    now: _now,
    annualAllowed: annual,
    sp500Loader: () async => _sp(),
  ),
);

void _loadSpanish() {
  Localization.load(
    const Locale('es', 'ES'),
    translations: Translations(
      jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
          as Map<String, dynamic>,
    ),
    ignorePluralRules: false,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  PaywallHarness? h,
  List<Override> extra = const [],
}) async {
  tester.view.physicalSize = const Size(375, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer();
  addTearDown(c.dispose);
  final theme = c.read(
    brightness == Brightness.dark
        ? themeDataDarkProvider
        : themeDataLightProvider,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...(h ?? PaywallHarness()).overrides, ...extra],
      child: MaterialApp(
        theme: theme,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(_loadSpanish);

  for (final b in Brightness.values) {
    testWidgets('comparison card shows required labels (${b.name})', (
      tester,
    ) async {
      final data = await _data(undated: true);
      await _pump(
        tester,
        Padding(
          padding: const EdgeInsets.all(20),
          child: PricePerformanceView(data: data),
        ),
        brightness: b,
      );
      expect(find.text('Tu rendimiento (por precio)'), findsOneWidget);
      expect(
        find.textContaining('Rendimientos pasados no garantizan'),
        findsOneWidget,
      );
      expect(find.textContaining('Diferencia:'), findsOneWidget);
      expect(
        find.textContaining('S&P 500 (índice de precios, sin dividendos)'),
        findsOneWidget,
      );
      expect(find.textContaining('Comparación ilustrativa'), findsOneWidget);
      // Cobertura visible en la tarjeta cuando es menor al 100 %.
      expect(find.textContaining('Calculado sobre el'), findsOneWidget);
      expect(
        find.textContaining('Posiciones sin fecha de compra: 1'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('under a year shows rr_no_annual and no paywall', (tester) async {
    final data = await _data(annual: false, ago: 150);
    await _pump(tester, PricePerformanceView(data: data));
    expect(find.textContaining('menos de un año de historia'), findsOneWidget);
    expect(
      find.text('Ver tu rendimiento anual y la comparación con el S&P 500'),
      findsNothing,
    );
  });

  testWidgets('locked opens the paywall with source price_performance', (
    tester,
  ) async {
    final h = PaywallHarness();
    final data = await _data(annual: false);
    await _pump(tester, PricePerformanceView(data: data), h: h);
    await tester.tap(
      find.text('Ver tu rendimiento anual y la comparación con el S&P 500'),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final viewed = h.events.of(ProductEvent.paywallViewed);
    expect(viewed, isNotEmpty);
    expect(viewed.first['source'], 'price_performance');
  });

  testWidgets('logs price_performance_viewed without tickers or amounts', (
    tester,
  ) async {
    final h = PaywallHarness();
    final data = await _data();
    await _pump(
      tester,
      PricePerformanceView(data: data, surface: PricePerformanceSurface.chat),
      h: h,
    );
    expect(h.events.of(ProductEvent.pricePerformanceViewed), [
      {'surface': 'chat', 'annual': 'ok'},
    ]);
  });

  testWidgets('screen lists positions and the undated section', (tester) async {
    final data = await _data(undated: true);
    await _pump(
      tester,
      const SizedBox(height: 1800, child: PricePerformanceScreen()),
      extra: [pricePerformanceProvider.overrideWith((ref) async => data)],
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Sin fecha de compra'), findsOneWidget);
    expect(find.text('Por posición'), findsOneWidget);
    expect(find.text('QQQ'), findsOneWidget);
    expect(find.text('VOO'), findsOneWidget);
    // Porty: la frase armada con los números y la píldora para preguntarle.
    expect(find.text('La que más sumó fue VOO.'), findsOneWidget);
    expect(find.text('Preguntale'), findsOneWidget);
    expect(find.textContaining('Yahoo'), findsNothing);
  });

  for (final b in Brightness.values) {
    testWidgets('screen: the required labels stay, comparison without '
        'success colors (${b.name})', (tester) async {
      final h = PaywallHarness();
      final data = await _data(undated: true);
      await _pump(
        tester,
        const SizedBox(height: 1800, child: PricePerformanceScreen()),
        brightness: b,
        h: h,
        extra: [pricePerformanceProvider.overrideWith((ref) async => data)],
      );
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
      expect(
        find.textContaining('Rendimientos pasados no garantizan'),
        findsOneWidget,
      );
      expect(find.textContaining('Diferencia:'), findsOneWidget);
      expect(
        find.text('S&P 500 (índice de precios, sin dividendos)'),
        findsOneWidget,
      );
      expect(
        find.text('Con la misma plata en las mismas fechas'),
        findsOneWidget,
      );
      expect(find.textContaining('Comparación ilustrativa'), findsOneWidget);
      expect(find.textContaining('Calculado sobre el'), findsOneWidget);
      final diff = tester.widget<Text>(find.textContaining('Diferencia:'));
      final colors =
          Theme.of(
            tester.element(find.textContaining('Diferencia:')),
          ).extension<CustomColors>()!;
      expect(diff.style?.color, colors.textPrimary);
      expect(h.events.of(ProductEvent.pricePerformanceViewed), [
        {'surface': 'screen', 'annual': 'ok'},
      ]);
    });
  }

  group('new translation keys', () {
    test('es and en have the same keys and none says real/de verdad', () {
      Map<String, dynamic> load(String f) =>
          jsonDecode(File('assets/translations/$f.json').readAsStringSync())
              as Map<String, dynamic>;
      final es = load('es-ES');
      final en = load('en-US');
      final keys = es.keys.where(
        (k) =>
            k.startsWith('rr_') ||
            k.startsWith('goal_contrib_') ||
            k == 'goal_pace_inbox' ||
            k == 'push_goal_pace' ||
            k == 'next_step_open_performance' ||
            k == 'next_step_open_undated',
      );
      expect(keys.length, greaterThan(40));
      final banned = RegExp(
        r'\b(real|de verdad|le ganaste|atrasad\w*|due(ñ|n)o|really|beat|really made)\b',
        caseSensitive: false,
      );
      for (final k in keys) {
        expect(en.containsKey(k), isTrue, reason: 'falta $k en en-US');
        expect(banned.hasMatch(es[k] as String), isFalse, reason: 'es $k');
        expect(banned.hasMatch(en[k] as String), isFalse, reason: 'en $k');
        expect(
          RegExp(
            r'\{(\w+)\}',
          ).allMatches(es[k] as String).map((m) => m[1]).toSet(),
          RegExp(
            r'\{(\w+)\}',
          ).allMatches(en[k] as String).map((m) => m[1]).toSet(),
          reason: 'placeholders de $k',
        );
        expect((es[k] as String).contains('—'), isFalse);
        expect((en[k] as String).contains('—'), isFalse);
      }
    });
  });
}
