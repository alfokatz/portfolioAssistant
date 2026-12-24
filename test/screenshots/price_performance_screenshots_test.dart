// Screenshots de "Tu rendimiento (por precio)" rediseñada, en claro y
// oscuro, iPhone Pro, fuentes y textos reales. No corre en la suite normal:
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/price_performance_screenshots_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// Viene con el SDK (y con easy_localization); solo para estos screenshots.
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/features/performance/domain/price_performance.dart';
import 'package:portfolio_assistant/features/performance/providers/price_performance_provider.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_screen.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../features/subscription/paywall_test_harness.dart';

final _out = Platform.environment['SCREENSHOTS_OUT'] ?? 'build/screenshots';
final _enabled = Platform.environment['RUN_SCREENSHOTS'] == '1';

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        File(f).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    }
    await loader.load();
  }

  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/Development/flutter';
  await load('MaterialIcons', [
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  const weights = {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700};
  for (final MapEntry(key: name, value: w) in weights.entries) {
    final file = 'assets/fonts/PlusJakartaSans-$name.ttf';
    await load('PlusJakartaSans_${w == 400 ? 'regular' : w}', [file]);
    await load('Plus Jakarta Sans', [file]);
  }
}

final _now = DateTime(2026, 12, 16);
DateTime _ago(int d) => _now.subtract(Duration(days: d));

Position _lot(String t, double q, double p, int ago) => Position(
  id: '$t$ago',
  ticker: t,
  quantity: q,
  purchasePrice: p,
  purchaseDate: _ago(ago),
  purchaseDateKnown: true,
);

Future<PricePerformance> _data() => PricePerformanceBuilder.build(
  PricePerformanceInputs(
    lots: [
      _lot('VOO', 10.89, 500, 1024),
      _lot('GOOG', 2.95, 177, 600),
      _lot('NFLX', 0.9, 915, 400),
      _lot('AMZN', 5.17, 216, 700),
      _lot('META', 1.5, 600, 500),
    ],
    priceUsd: {'VOO': 633, 'GOOG': 262, 'NFLX': 706, 'AMZN': 250, 'META': 690},
    closed: [
      ClosedLot(
        ticker: 'TSLA',
        quantity: 1,
        avgPurchasePrice: 280,
        closePrice: 250,
        closeDate: _ago(200),
      ),
    ],
    now: _now,
    annualAllowed: true,
    sp500Loader:
        () async => [
          for (var i = 1100; i >= 0; i--)
            PriceCandle(date: _ago(i), close: 4800 + (1100 - i) * 1.6),
        ],
  ),
);

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    GoogleFonts.config.allowRuntimeFetching = false;
    final es =
        jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
            as Map<String, dynamic>;
    Localization.load(const Locale('es', 'ES'), translations: Translations(es));
    await initializeDateFormatting('es_ES');
    await _loadFonts();
  });

  for (final brightness in Brightness.values) {
    final id = 'price_performance_pro_${brightness.name}';
    testWidgets(id, (tester) async {
      const dpr = 3.0;
      tester.view.physicalSize = const Size(402, 1500) * dpr;
      tester.view.devicePixelRatio = dpr;
      tester.view.padding = const FakeViewPadding(top: 47 * dpr);
      tester.view.viewPadding = const FakeViewPadding(top: 47 * dpr);
      addTearDown(tester.view.reset);
      final data = (await tester.runAsync(_data))!;
      final c = ProviderContainer();
      final theme = c.read(
        brightness == Brightness.light
            ? themeDataLightProvider
            : themeDataDarkProvider,
      );
      c.dispose();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ProviderScope(
            overrides: [
              ...PaywallHarness().overrides,
              pricePerformanceProvider.overrideWith((ref) async => data),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'ES')],
              locale: const Locale('es', 'ES'),
              home: const PricePerformanceScreen(),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(seconds: 1));
      }
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image =
          (await tester.runAsync(() => render.toImage(pixelRatio: dpr)))!;
      final bytes =
          (await tester.runAsync(
            () => image.toByteData(format: ui.ImageByteFormat.png),
          ))!;
      File('$_out/$id.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes.buffer.asUint8List());
    }, skip: !_enabled);
  }
}
