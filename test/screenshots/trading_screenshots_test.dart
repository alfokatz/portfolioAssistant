// Capturas de comprar y vender (pantalla, órdenes y venta en el chat), en
// claro y oscuro, español e inglés. No corre en la suite normal:
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/trading_screenshots_test.dart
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
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/view/trading_screen.dart';
import 'package:portfolio_assistant/features/trading/view/trading_trade_sheet.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_chat_card.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_order_view.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

import '../features/trading/trading_fakes.dart';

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

const _buy = TradingBuyRequest(
  id: 'r1',
  origin: TradingOrigin.chat,
  ticker: 'AAPL',
  amountUsd: 100,
);

FakeTradingRepository _repo({
  TradingConnectionStatus connection = TradingConnectionStatus.connected,
  TradingOrder? preview,
}) => FakeTradingRepository(
  connection: connection,
  account: TradingPortfolio(
    cashUsd: 99412.5,
    positions: [
      position('p1'),
      position('p2', units: 0.4112),
      const TradingPosition(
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
      status: TradingOrderStatus.filled,
      filledPrice: 243.2,
      filledUnits: 0.4112,
    ),
    order(id: 'o2', status: TradingOrderStatus.rejected, ticker: 'TSLA'),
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

/// Igual que `PortyDataCardView`, que es donde va en el chat.
Widget _chat(Widget child) => Builder(
  builder:
      (context) => _card(
        Container(
          padding: const EdgeInsets.all(AppDimens.cardPadding),
          decoration: BoxDecoration(
            color: context.customColors.surfaceCard,
            borderRadius: BorderRadius.circular(AppDimens.radiusLg),
            border: Border.all(color: context.customColors.border),
          ),
          child: child,
        ),
      ),
);

final _scenes = <String, (FakeTradingRepository, Widget)>{
  'conectar': (
    _repo(connection: TradingConnectionStatus.notConnected),
    const TradingScreen(),
  ),
  'reconectar': (
    _repo(connection: TradingConnectionStatus.reconnectRequired),
    const TradingScreen(),
  ),
  'cuenta': (_repo(), const TradingScreen()),
  'comprar': (_repo(), _card(const TradingTradeSheet(demo: false))),
  'orden_deslizando': (_repo(), _chat(const TradingOrderView(request: _buy))),
  'orden_venta': (
    _repo(preview: order(side: TradingSide.sell, units: 2)),
    _chat(const TradingOrderView(request: _buy)),
  ),
  'orden_demo': (
    _repo(preview: order(demo: true)),
    _chat(const TradingOrderView(request: _buy)),
  ),
  'chat_conectar': (
    _repo(connection: TradingConnectionStatus.notConnected)
      ..onPreview =
          (() => throw const TradingException('trading_not_connected')),
    _chat(const TradingOrderView(request: _buy)),
  ),
  'orden': (_repo(), _chat(const TradingOrderView(request: _buy))),
  for (final s in [
    TradingOrderStatus.filled,
    TradingOrderStatus.unknown,
    TradingOrderStatus.expired,
  ])
    'orden_${s.name}': (
      _repo(preview: order(status: s, filledPrice: 243.2, filledUnits: 0.4112)),
      _chat(const TradingOrderView(request: _buy)),
    ),
  'chat_venta': (
    _repo(),
    _chat(
      const TradingChatCard(
        id: 'c1',
        side: TradingSide.sell,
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
        final id = 'operar_${name}_${code.substring(0, 2)}_${brightness.name}';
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
              overrides: tradingOverrides(repository: repo),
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
          // A mitad de camino, para ver el control en movimiento.
          if (name == 'orden_deslizando') {
            await tester.pump(const Duration(milliseconds: 600));
            final control = find.byKey(const Key('trading_confirm'));
            final gesture = await tester.startGesture(
              tester.getCenter(control),
            );
            await gesture.moveBy(const Offset(30, 0));
            await gesture.moveBy(const Offset(90, 0));
          }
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
