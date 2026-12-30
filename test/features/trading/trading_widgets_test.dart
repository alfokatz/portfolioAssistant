// Pantalla, hoja de comprar/vender y tarjeta del chat: español e
// inglés, claro y oscuro, iPhone SE y texto grande.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/etoro/view/widgets/etoro_brand.dart';
import 'package:portfolio_assistant/features/trading/data/trading_authenticator.dart';
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/view/trading_screen.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_chat_card.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_order_view.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import 'trading_fakes.dart';

const _buy = TradingBuyRequest(
  id: 'r1',
  origin: TradingOrigin.chat,
  ticker: 'AAPL',
  amountUsd: 100,
);

void main() {
  setUp(() {
    PortyAvatar.ambientMotion = false;
    loadTranslations('es-ES');
  });

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    required FakeTradingRepository repo,
    FakeAuthenticator? authenticator,
    FakeLauncher? launcher,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool scaffold = true,
  }) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final themes = ProviderContainer();
    addTearDown(themes.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: tradingOverrides(
          repository: repo,
          authenticator: authenticator,
          launcher: launcher,
        ),
        child: MaterialApp(
          theme: themes.read(
            brightness == Brightness.light
                ? themeDataLightProvider
                : themeDataDarkProvider,
          ),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child:
                scaffold
                    ? Scaffold(body: SingleChildScrollView(child: child))
                    : child,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder text(String s) => find.textContaining(s, findRichText: true);
  final confirm = find.byKey(const Key('trading_confirm'));

  /// Desliza el control: [part] = cuánto del ancho.
  Future<void> slide(WidgetTester tester, {double part = 1}) => tester.drag(
    confirm,
    Offset(tester.getSize(confirm).width * part, 0),
    touchSlopX: 0,
  );

  group('TradingOrderView', () {
    testWidgets('tapping, or letting go halfway, asks for nothing; sliding to '
        'the end asks for Face ID first', (tester) async {
      final repo = FakeTradingRepository();
      final auth = FakeAuthenticator(TradingAuthResult.denied);
      await pump(
        tester,
        const TradingOrderView(request: _buy),
        repo: repo,
        authenticator: auth,
      );
      expect(find.text('Deslizá para comprar'), findsOneWidget);
      await tester.tap(confirm);
      await slide(tester, part: 0.5);
      await tester.pumpAndSettle();
      expect(auth.asked, 0);

      // Llega al final pero cancela Face ID: vuelve y se puede repetir.
      await slide(tester);
      await tester.pumpAndSettle();
      expect(auth.asked, 1);
      expect(repo.count('confirm'), 0);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
      await slide(tester);
      await tester.pumpAndSettle();
      expect(auth.asked, 2);
      expect(repo.count('confirm'), 0);
    });

    testWidgets('sliding does not move the app to another tab', (tester) async {
      final pages = PageController(initialPage: 1);
      addTearDown(pages.dispose);
      final auth = FakeAuthenticator(TradingAuthResult.denied);
      await pump(
        tester,
        PageView(
          controller: pages,
          children: const [
            SizedBox(),
            Scaffold(
              body: SingleChildScrollView(
                child: TradingOrderView(request: _buy),
              ),
            ),
            SizedBox(),
          ],
        ),
        repo: FakeTradingRepository(),
        authenticator: auth,
        scaffold: false,
      );
      await slide(tester);
      await tester.pumpAndSettle();
      expect(auth.asked, 1);
      expect(pages.page, 1);
    });

    testWidgets('a screen reader confirms with a normal button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final repo = FakeTradingRepository();
      await pump(tester, const TradingOrderView(request: _buy), repo: repo);
      tester.semantics.tap(find.semantics.byLabel('Comprar'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(repo.count('confirm'), 1);
      handle.dispose();
    });

    testWidgets('shows what will happen and that the money is real', (
      tester,
    ) async {
      final repo = FakeTradingRepository();
      await pump(tester, const TradingOrderView(request: _buy), repo: repo);
      expect(text('Vas a comprar'), findsOneWidget);
      expect(text(r'$100.00'), findsOneWidget);
      expect(text('AAPL · en eToro'), findsOneWidget);
      expect(find.byType(EtoroAppIcon), findsOneWidget);
      expect(text('de tu cuenta de eToro'), findsOneWidget);
      expect(text(r'$243.18'), findsOneWidget);
      expect(text('No informado'), findsOneWidget);
      expect(text('Cuenta real'), findsOneWidget);
      expect(text('podés perder dinero'), findsOneWidget);
      expect(repo.count('confirm'), 0);

      await slide(tester);
      await tester.pump();
      expect(text('Orden enviada'), findsOneWidget);
      expect(text('Compraste'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(text(r'Compraste 0.4111 de AAPL a $243.20'), findsOneWidget);
      expect(text('Cuenta real'), findsOneWidget);
    });

    testWidgets('demo: says it is virtual, also in the result', (tester) async {
      final repo =
          FakeTradingRepository(demo: true)
            ..onPreview = (() => order(demo: true))
            ..onConfirm =
                (() => order(demo: true, status: TradingOrderStatus.filled));
      await pump(tester, const TradingOrderView(request: _buy), repo: repo);
      expect(text('Dinero virtual'), findsOneWidget);
      expect(text('No usa tu plata'), findsOneWidget);
      expect(text('Cuenta real'), findsNothing);
      await slide(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(text('con dinero virtual'), findsOneWidget);
    });

    testWidgets('real money without a phone lock: not even a sheet', (
      tester,
    ) async {
      final repo = FakeTradingRepository();
      await pump(
        tester,
        const TradingOrderView(request: _buy),
        repo: repo,
        authenticator: FakeAuthenticator(TradingAuthResult.unavailable),
      );
      await slide(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(text('primero activá un código'), findsOneWidget);
      expect(repo.count('confirm'), 0);
    });

    testWidgets('not connected: connects right here and then quotes', (
      tester,
    ) async {
      final repo = FakeTradingRepository(
          connection: TradingConnectionStatus.notConnected,
        )
        ..onPreview =
            (() => throw const TradingException('trading_not_connected'));
      await pump(
        tester,
        const TradingOrderView(request: _buy),
        repo: repo,
        launcher: FakeLauncher(
          Uri.parse('porty-etoro://callback?status=pending&handle=h1'),
        ),
      );
      repo.onPreview = order;
      await tester.tap(find.text('Conectar eToro'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.calls, contains('complete:h1'));
      expect(confirm, findsOneWidget);
      expect(repo.count('confirm'), 0);
    });

    testWidgets('demo, no phone lock: a sheet confirms, and cancelling sends '
        'nothing', (tester) async {
      final repo = FakeTradingRepository(demo: true)
        ..onPreview = (() => order(demo: true));
      await pump(
        tester,
        const TradingOrderView(request: _buy),
        repo: repo,
        authenticator: FakeAuthenticator(TradingAuthResult.unavailable),
      );
      await slide(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.count('confirm'), 0);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.count('confirm'), 0);

      await slide(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Comprar en práctica').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(repo.count('confirm'), 1);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('no answer: says it does not know, offers to check and not '
        'to resend', (tester) async {
      final repo =
          FakeTradingRepository()
            ..onConfirm = (() => throw const TradingException('network'))
            ..onStatus = (() => order(status: TradingOrderStatus.unresolved));
      await pump(tester, const TradingOrderView(request: _buy), repo: repo);
      await slide(tester);
      await tester.pump();
      expect(text('No la mando de nuevo'), findsOneWidget);
      expect(confirm, findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(text('Revisala en eToro antes de repetirla'), findsOneWidget);
      expect(find.text('Consultar de nuevo'), findsOneWidget);
    });

    testWidgets('a quote that failed can be asked again', (tester) async {
      final repo =
          FakeTradingRepository()
            ..onPreview =
                (() => throw const TradingException('quote_unavailable'));
      await pump(tester, const TradingOrderView(request: _buy), repo: repo);
      expect(text('No pude conseguir el precio'), findsOneWidget);
      repo.onPreview = order;
      await tester.tap(find.text('Ver precio actual'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(confirm, findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      for (final code in ['es-ES', 'en-US']) {
        testWidgets('large text fits on a small phone ($code, '
            '${brightness.name})', (tester) async {
          loadTranslations(code);
          await pump(
            tester,
            const TradingOrderView(request: _buy),
            repo: FakeTradingRepository(),
            brightness: brightness,
            textScale: 2,
          );
          expect(tester.takeException(), isNull);
          expect(
            text(code == 'es-ES' ? 'Cuenta real' : 'Real account'),
            findsOneWidget,
          );
          // Ninguna clave sin traducir.
          expect(text('trading_'), findsNothing);
        });
      }
    }
  });

  group('TradingChatCard', () {
    testWidgets('a sale lists the purchases and quotes only the one the user '
        'picks', (tester) async {
      final repo = FakeTradingRepository(
        account: TradingPortfolio(
          cashUsd: 1,
          positions: [position('p1'), position('p2', units: 5)],
        ),
      )..onPreview = (() => order(side: TradingSide.sell, units: 3));
      await pump(
        tester,
        const TradingChatCard(
          id: 'c1',
          side: TradingSide.sell,
          ticker: 'AAPL',
          units: 3,
        ),
        repo: repo,
      );
      expect(text('¿Cuál de estas compras de AAPL vendés?'), findsOneWidget);
      expect(repo.previews, isEmpty);
      // Pidió 3 y una de las compras tiene 2.
      expect(text('se vende entera'), findsOneWidget);
      await tester.tap(text('5 acciones'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.previews.single['positionId'], 'p2');
      expect(repo.previews.single['units'], 3);
      expect(find.text('Deslizá para vender'), findsOneWidget);
    });

    testWidgets('nothing to sell, or no account: says so', (tester) async {
      const card = TradingChatCard(
        id: 'c1',
        side: TradingSide.sell,
        ticker: 'AAPL',
      );
      await pump(tester, card, repo: FakeTradingRepository());
      expect(text('No tenés AAPL'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        card,
        repo: FakeTradingRepository(
          connection: TradingConnectionStatus.notConnected,
        ),
      );
      expect(text('primero conectá'), findsOneWidget);
    });
  });

  testWidgets('asked to practice: with the real account there is no order to '
      'confirm; with the demo there is', (tester) async {
    const card = TradingChatCard(
      id: 'c1',
      side: TradingSide.buy,
      ticker: 'AAPL',
      amountUsd: 100,
      practice: true,
    );
    for (final fails in [false, true]) {
      final real = FakeTradingRepository()..accountFails = fails;
      await pump(tester, card, repo: real);
      expect(text('esta cuenta es la real'), findsOneWidget);
      expect(real.previews, isEmpty);
      await tester.pumpWidget(const SizedBox());
    }
    await pump(tester, card, repo: FakeTradingRepository(demo: true));
    await tester.pump(const Duration(milliseconds: 500));
    expect(confirm, findsOneWidget);
  });

  group('TradingScreen', () {
    Future<void> screen(WidgetTester tester, FakeTradingRepository repo) =>
        pump(tester, const TradingScreen(), repo: repo, scaffold: false);

    testWidgets('not connected: explains it before asking', (tester) async {
      await screen(
        tester,
        FakeTradingRepository(connection: TradingConnectionStatus.notConnected),
      );
      expect(text('comprá o vendé desde acá'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Conectar eToro'), 100);
      expect(find.text('Conectar eToro'), findsOneWidget);
      expect(find.text('Comprar'), findsNothing);
    });

    testWidgets('account: cash, purchases and orders; selling opens the sheet '
        'with the whole purchase', (tester) async {
      final repo = FakeTradingRepository(
        account: TradingPortfolio(
          cashUsd: 99500,
          positions: [position('p1', units: 1234.5)],
        ),
        orders: [
          order(status: TradingOrderStatus.filled),
          order(id: 'o9', status: TradingOrderStatus.unresolved),
          order(
            id: 'o8',
            ticker: 'NVDA',
            demo: true,
            status: TradingOrderStatus.filled,
          ),
        ],
      )..onPreview = (() => order(side: TradingSide.sell, units: null));
      await screen(tester, repo);
      expect(text(r'$99,500.00'), findsOneWidget);
      expect(text('Sin confirmar'), findsOneWidget);
      // Las de la demo no se mezclan con la cuenta real.
      expect(text('NVDA'), findsNothing);
      await tester.tap(text('acciones a'));
      await tester.pumpAndSettle();
      expect(find.text('Vender AAPL'), findsOneWidget);
      await tester.tap(find.text('Ver precio'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.previews.single['positionId'], 'p1');
      expect(repo.previews.single.containsKey('units'), isFalse);
      expect(text('Vas a vender toda esta compra'), findsOneWidget);
    });

    testWidgets('eToro down: the account stays reachable, with no numbers', (
      tester,
    ) async {
      await screen(tester, FakeTradingRepository()..portfolioFails = true);
      expect(text('eToro no está respondiendo'), findsOneWidget);
      expect(text(r'$'), findsNothing);
      expect(find.text('Desconectar eToro'), findsOneWidget);
    });

    testWidgets('disconnecting asks first', (tester) async {
      final repo = FakeTradingRepository();
      await screen(tester, repo);
      await tester.tap(find.text('Desconectar eToro'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      await tester.tap(find.text('Desconectar eToro').last);
      await tester.pumpAndSettle();
      expect(repo.calls, ['disconnect']);
      await tester.scrollUntilVisible(find.text('Conectar eToro'), 100);
      expect(find.text('Conectar eToro'), findsOneWidget);
    });
  });
}
