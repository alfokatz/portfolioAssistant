// Pantalla Práctica, hoja de comprar/vender y tarjeta del chat: español e
// inglés, claro y oscuro, iPhone SE y texto grande.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_authenticator.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_screen.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_chat_card.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_order_view.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import 'practice_fakes.dart';

const _buy = PracticeBuyRequest(
  id: 'r1',
  origin: PracticeOrigin.chat,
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
    required FakePracticeRepository repo,
    FakeAuthenticator? authenticator,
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
        overrides: practiceOverrides(
          repository: repo,
          authenticator: authenticator,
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
  final confirm = find.byKey(const Key('practice_confirm'));

  group('PracticeOrderView', () {
    testWidgets('shows what will happen and that the money is virtual', (
      tester,
    ) async {
      final repo = FakePracticeRepository();
      await pump(tester, const PracticeOrderView(request: _buy), repo: repo);
      expect(text(r'Comprar $100.00 de Apple (AAPL)'), findsOneWidget);
      expect(text(r'$243.18'), findsOneWidget);
      expect(text('No informado'), findsOneWidget);
      expect(text('Práctica · dinero virtual'), findsOneWidget);
      expect(text('No usa tu plata'), findsOneWidget);
      expect(repo.count('confirm'), 0);

      await tester.tap(confirm);
      await tester.pump();
      expect(text('Orden enviada'), findsOneWidget);
      expect(text('Compraste'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(text(r'Compraste 0.4111 de AAPL a $243.20'), findsOneWidget);
      expect(text('Práctica · dinero virtual'), findsOneWidget);
    });

    testWidgets('no phone lock: a sheet confirms, and cancelling sends '
        'nothing', (tester) async {
      final repo = FakePracticeRepository();
      await pump(
        tester,
        const PracticeOrderView(request: _buy),
        repo: repo,
        authenticator: FakeAuthenticator(PracticeAuthResult.unavailable),
      );
      await tester.tap(confirm);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.count('confirm'), 0);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.count('confirm'), 0);

      await tester.tap(confirm);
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
          FakePracticeRepository()
            ..onConfirm = (() => throw const PracticeException('network'))
            ..onStatus = (() => order(status: PracticeOrderStatus.unresolved));
      await pump(tester, const PracticeOrderView(request: _buy), repo: repo);
      await tester.tap(confirm);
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
          FakePracticeRepository()
            ..onPreview =
                (() => throw const PracticeException('quote_unavailable'));
      await pump(tester, const PracticeOrderView(request: _buy), repo: repo);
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
            const PracticeOrderView(request: _buy),
            repo: FakePracticeRepository(),
            brightness: brightness,
            textScale: 2,
          );
          expect(tester.takeException(), isNull);
          expect(
            text(code == 'es-ES' ? 'Comprar en práctica' : 'Buy in practice'),
            findsOneWidget,
          );
          // Ninguna clave sin traducir.
          expect(text('practice_'), findsNothing);
        });
      }
    }
  });

  group('PracticeChatCard', () {
    testWidgets('a sale lists the purchases and quotes only the one the user '
        'picks', (tester) async {
      final repo = FakePracticeRepository(
        account: PracticePortfolio(
          cashUsd: 1,
          positions: [position('p1'), position('p2', units: 5)],
        ),
      )..onPreview = (() => order(side: PracticeSide.sell, units: 3));
      await pump(
        tester,
        const PracticeChatCard(
          id: 'c1',
          side: PracticeSide.sell,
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
      expect(find.text('Vender en práctica'), findsOneWidget);
    });

    testWidgets('nothing to sell, or no account: says so', (tester) async {
      const card = PracticeChatCard(
        id: 'c1',
        side: PracticeSide.sell,
        ticker: 'AAPL',
      );
      await pump(tester, card, repo: FakePracticeRepository());
      expect(text('No tenés AAPL'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        card,
        repo: FakePracticeRepository(
          connection: PracticeConnectionStatus.notConnected,
        ),
      );
      expect(text('Primero conectá'), findsOneWidget);
    });
  });

  group('PracticeScreen', () {
    Future<void> screen(WidgetTester tester, FakePracticeRepository repo) =>
        pump(tester, const PracticeScreen(), repo: repo, scaffold: false);

    testWidgets('not connected: explains it before asking', (tester) async {
      await screen(
        tester,
        FakePracticeRepository(
          connection: PracticeConnectionStatus.notConnected,
        ),
      );
      expect(text('sin usar tu plata'), findsOneWidget);
      expect(find.text('Conectar cuenta demo'), findsOneWidget);
      expect(find.text('Comprar en práctica'), findsNothing);
    });

    testWidgets('account: cash, purchases and orders; selling opens the sheet '
        'with the whole purchase', (tester) async {
      final repo = FakePracticeRepository(
        account: PracticePortfolio(
          cashUsd: 99500,
          positions: [position('p1', units: 1234.5)],
        ),
        orders: [
          order(status: PracticeOrderStatus.filled),
          order(id: 'o9', status: PracticeOrderStatus.unresolved),
        ],
      )..onPreview = (() => order(side: PracticeSide.sell, units: null));
      await screen(tester, repo);
      expect(text(r'$99,500.00'), findsOneWidget);
      expect(text('Sin confirmar'), findsOneWidget);
      await tester.tap(text('acciones a'));
      await tester.pumpAndSettle();
      expect(find.text('Vender AAPL en práctica'), findsOneWidget);
      await tester.tap(find.text('Ver precio'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.previews.single['positionId'], 'p1');
      expect(repo.previews.single.containsKey('units'), isFalse);
      expect(text('Vender toda esta compra'), findsOneWidget);
    });

    testWidgets('eToro down: the account stays reachable, with no numbers', (
      tester,
    ) async {
      await screen(tester, FakePracticeRepository()..portfolioFails = true);
      expect(text('eToro no está respondiendo'), findsOneWidget);
      expect(text(r'$'), findsNothing);
      expect(find.text('Desconectar cuenta demo'), findsOneWidget);
    });

    testWidgets('disconnecting asks first', (tester) async {
      final repo = FakePracticeRepository();
      await screen(tester, repo);
      await tester.tap(find.text('Desconectar cuenta demo'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      await tester.tap(find.text('Desconectar cuenta demo').last);
      await tester.pumpAndSettle();
      expect(repo.calls, ['disconnect']);
      expect(find.text('Conectar cuenta demo'), findsOneWidget);
    });
  });
}
