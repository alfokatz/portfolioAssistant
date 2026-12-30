// Capturas de operar en práctica (pantalla, órdenes y venta en el chat), en
// claro y oscuro, español e inglés. No corre en la suite normal:
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/practice_trading_screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_screen.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_trade_sheet.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_chat_card.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_order_view.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../features/practice_trading/practice_fakes.dart';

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

const _buy = PracticeBuyRequest(
  id: 'r1',
  origin: PracticeOrigin.chat,
  ticker: 'AAPL',
  amountUsd: 100,
);

FakePracticeRepository _repo({
  PracticeConnectionStatus connection = PracticeConnectionStatus.connected,
  PracticeOrder? preview,
}) => FakePracticeRepository(
  connection: connection,
  account: PracticePortfolio(
    cashUsd: 99412.5,
    positions: [
      position('p1'),
      position('p2', units: 0.4112),
      const PracticePosition(
        positionId: 'p3',
        ticker: 'VOO',
        name: 'Vanguard S&P 500 ETF',
        units: 0.35,
        openPrice: 540,
      ),
    ],
  ),
  orders: [
    order(
      status: PracticeOrderStatus.filled,
      filledPrice: 243.2,
      filledUnits: 0.4112,
    ),
    order(id: 'o2', status: PracticeOrderStatus.rejected, ticker: 'TSLA'),
  ],
)..onPreview = (() => preview ?? order());

Widget _card(Widget child) => Scaffold(
  body: SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: child,
    ),
  ),
);

final _scenes = <String, (FakePracticeRepository, Widget)>{
  'conectar': (
    _repo(connection: PracticeConnectionStatus.notConnected),
    const PracticeScreen(),
  ),
  'reconectar': (
    _repo(connection: PracticeConnectionStatus.reconnectRequired),
    const PracticeScreen(),
  ),
  'cuenta': (_repo(), const PracticeScreen()),
  'comprar': (_repo(), _card(const PracticeTradeSheet())),
  'orden': (_repo(), _card(const PracticeOrderView(request: _buy))),
  for (final s in [
    PracticeOrderStatus.filled,
    PracticeOrderStatus.unknown,
    PracticeOrderStatus.expired,
  ])
    'orden_${s.name}': (
      _repo(preview: order(status: s, filledPrice: 243.2, filledUnits: 0.4112)),
      _card(PracticeOrderView(request: _buy, onDone: () {})),
    ),
  'chat_venta': (
    _repo(),
    _card(
      const PracticeChatCard(
        id: 'c1',
        side: PracticeSide.sell,
        ticker: 'AAPL',
        units: 1,
      ),
    ),
  ),
};

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    await initializeDateFormatting();
    await _loadFonts();
  });

  for (final code in ['es-ES', 'en-US']) {
    for (final brightness in Brightness.values) {
      for (final MapEntry(key: name, value: (repo, child)) in _scenes.entries) {
        final id =
            'practica_${name}_${code.substring(0, 2)}_${brightness.name}';
        testWidgets(id, (tester) async {
          loadTranslations(code);
          tester.view.physicalSize = const Size(375 * 2, 720 * 2);
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          final themes = ProviderContainer();
          addTearDown(themes.dispose);
          final key = GlobalKey();
          await tester.pumpWidget(
            ProviderScope(
              overrides: practiceOverrides(repository: repo),
              child: RepaintBoundary(
                key: key,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  locale: Locale(code.substring(0, 2), code.substring(3)),
                  supportedLocales: const [
                    Locale('es', 'ES'),
                    Locale('en', 'US'),
                  ],
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  theme: themes.read(
                    brightness == Brightness.light
                        ? themeDataLightProvider
                        : themeDataDarkProvider,
                  ),
                  home: child,
                ),
              ),
            ),
          );
          for (var i = 0; i < 3; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)),
            );
            await tester.pump(const Duration(milliseconds: 600));
          }
          final render =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await render.toImage(pixelRatio: 2);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File('$_out/$id.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
          await tester.pumpWidget(const SizedBox());
        }, skip: !_enabled);
      }
    }
  }
}
