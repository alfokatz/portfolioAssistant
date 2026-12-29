import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/binance/domain/binance_connection.dart';
import 'package:portfolio_assistant/features/binance/providers/binance_provider.dart';
import 'package:portfolio_assistant/features/etoro/domain/etoro_connection.dart';
import 'package:portfolio_assistant/features/etoro/providers/etoro_connection_provider.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/nav/portfolio_diagnosis_router.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/portfolio_setup/providers/portfolio_setup_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/snaptrade/providers/snaptrade_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'portfolio_setup_harness.dart';

class _Etoro extends StateNotifier<EtoroState>
    implements EtoroConnectionNotifier {
  _Etoro(super.state);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Binance extends StateNotifier<BinanceState> implements BinanceNotifier {
  _Binance(super.state);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Snaptrade extends StateNotifier<SnaptradeState>
    implements SnaptradeNotifier {
  _Snaptrade(super.state);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ThemeData _theme() {
  final container = ProviderContainer();
  final theme = container.read(themeDataLightProvider);
  container.dispose();
  return theme;
}

Future<SharedPreferences> _pump(
  WidgetTester tester,
  SetupHarness h, {
  Map<String, Object> saved = const {},
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(375, 667);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    h.app(
      prefs,
      _theme(),
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
    ),
  );
  await tester.pumpAndSettle();
  return prefs;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => PortyAvatar.ambientMotion = false);
  tearDown(() => PortyAvatar.ambientMotion = true);

  testWidgets('la Home sin cartera pregunta cómo traerla, con las cuatro '
      'formas', (tester) async {
    await _pump(tester, SetupHarness());
    expect(find.text('portfolio_setup_home_title'), findsOneWidget);
    for (final way in PortfolioWay.values) {
      expect(find.text(way.titleKey), findsOneWidget);
    }
  });

  for (final (way, path) in [
    (PortfolioWay.broker, '/connect-broker'),
    (PortfolioWay.file, '/import'),
    (PortfolioWay.write, '/import?write=1'),
    (PortfolioWay.manual, '/position/add'),
  ]) {
    testWidgets('${way.name}: cuenta los pasos y abre su camino', (
      tester,
    ) async {
      final h = SetupHarness();
      await _pump(tester, h);
      await _tap(tester, way.titleKey);
      expect(find.text(way.introKey), findsOneWidget);
      for (var step = 1; step <= PortfolioWay.stepCount; step++) {
        expect(
          find.text(way.stepTitleKey(step), skipOffstage: false),
          findsOneWidget,
        );
      }
      await _tap(tester, way.ctaKey);
      expect(h.opened, [path]);
    });
  }

  testWidgets('si vuelve sin nada cargado, ofrece probar de nuevo o una forma '
      'más simple', (tester) async {
    final h = SetupHarness();
    await _pump(tester, h);
    await _tap(tester, PortfolioWay.broker.titleKey);
    await _tap(tester, PortfolioWay.broker.ctaKey);
    await _tap(tester, 'volver');

    expect(find.text('portfolio_setup_stuck'), findsOneWidget);
    expect(find.text('portfolio_setup_broker_stuck'), findsOneWidget);
    expect(find.text('portfolio_setup_retry'), findsOneWidget);

    // La salida lleva a la guía de la captura, desde el primer paso.
    await _tap(tester, 'portfolio_setup_file_switch');
    expect(find.text('portfolio_setup_file_intro'), findsOneWidget);
    await _tap(tester, 'portfolio_setup_file_cta');
    expect(h.opened, ['/connect-broker', '/import']);
  });

  testWidgets('si salió de la guía sin terminar, la Home ofrece seguir', (
    tester,
  ) async {
    final h = SetupHarness();
    final prefs = await _pump(tester, h);
    await _tap(tester, PortfolioWay.file.titleKey);
    await _tap(tester, 'portfolio_setup_other_way');

    expect(find.text('portfolio_setup_home_resume'), findsOneWidget);
    expect(find.text('portfolio_setup_resume_file'), findsOneWidget);
    // Las otras tres siguen a mano; la elegida no se repite.
    expect(find.text(PortfolioWay.file.titleKey), findsNothing);
    expect(find.text(PortfolioWay.manual.titleKey), findsOneWidget);
    // Y sobrevive a cerrar la app.
    expect(prefs.getKeys(), hasLength(1));
    expect(prefs.getString(prefs.getKeys().single), 'file');
  });

  testWidgets('a mano: después de cada una pregunta si falta otra, y al '
      'terminar abre el diagnóstico', (tester) async {
    final h = SetupHarness();
    final prefs = await _pump(tester, h);
    await _tap(tester, PortfolioWay.manual.titleKey);
    await _tap(tester, PortfolioWay.manual.ctaKey);
    await _tap(tester, 'cargar');
    expect(find.text('portfolio_setup_loaded_one'), findsOneWidget);
    expect(find.text('AAPL'), findsOneWidget);
    // Con la cartera empezada ya no hay nada pendiente en la Home.
    expect(prefs.getKeys(), isEmpty);

    await _tap(tester, 'portfolio_setup_add_another');
    await _tap(tester, 'cargar');
    expect(find.text('portfolio_setup_loaded_many'), findsOneWidget);
    expect(find.text('VOO'), findsOneWidget);

    await _tap(tester, 'portfolio_setup_finish');
    expect(
      find.text('camino:${PortfolioDiagnosisRouter.routeName}'),
      findsOneWidget,
    );
    expect(
      [
        for (final p in h.paywall.events.of(ProductEvent.portfolioSetup))
          p['step'],
      ],
      ['opened', 'started', 'loaded', 'started', 'loaded', 'finished'],
    );
  });

  testWidgets('en el tope de Free no ofrece agregar otra', (tester) async {
    final h = SetupHarness();
    await _pump(tester, h);
    await _tap(tester, PortfolioWay.manual.titleKey);
    h.home.hold([for (var i = 0; i < 10; i++) 'T$i']);
    await tester.pumpAndSettle();
    expect(find.text('portfolio_setup_add_another'), findsNothing);
    expect(find.text('portfolio_setup_finish'), findsOneWidget);
  });

  testWidgets('el aviso de qué bróker entra en el plan es solo para Free', (
    tester,
  ) async {
    await _pump(tester, SetupHarness());
    await _tap(tester, PortfolioWay.broker.titleKey);
    expect(
      find.text('portfolio_setup_broker_free_note', skipOffstage: false),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, SetupHarness(tier: SubscriptionTier.premium));
    await _tap(tester, PortfolioWay.broker.titleKey);
    expect(
      find.text('portfolio_setup_broker_free_note', skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('entra en un SE con texto grande sin desbordar', (tester) async {
    await _pump(tester, SetupHarness(), textScale: 1.3);
    expect(tester.takeException(), isNull);
    await _tap(tester, PortfolioWay.broker.titleKey);
    expect(tester.takeException(), isNull);
  });

  group('cuándo la Home es la guía', () {
    bool needed({
      HomeState? home,
      EtoroState etoro = const EtoroState(),
      BinanceState binance = const BinanceState(),
    }) {
      final setup = SetupHome(const []);
      if (home != null) setup.set(home);
      final c = ProviderContainer(
        overrides: [
          homeProvider.overrideWith((ref) => setup),
          etoroConnectionProvider.overrideWith((ref) => _Etoro(etoro)),
          binanceProvider.overrideWith((ref) => _Binance(binance)),
          snaptradeProvider.overrideWith(
            (ref) => _Snaptrade(const SnaptradeState()),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c.read(portfolioSetupNeededProvider);
    }

    final empty = setupSummary(const []);

    test('sin nada, sí', () => expect(needed(), isTrue));
    test(
      'con posiciones, no',
      () => expect(
        needed(home: HomeState(summary: setupSummary(['AAPL']))),
        isFalse,
      ),
    );
    test(
      'sin cargar todavía, no',
      () => expect(needed(home: HomeState()), isFalse),
    );
    test(
      'si la carga falló, no: no se sabe si está vacía',
      () => expect(
        needed(home: HomeState(summary: empty, quoteError: 'x')),
        isFalse,
      ),
    );
    test(
      'si vendió todo, no: sigue viendo su historia',
      () => expect(
        needed(home: HomeState(summary: empty, closedPositionsCount: 2)),
        isFalse,
      ),
    );
    test('con un bróker conectado, no', () {
      expect(
        needed(
          etoro: const EtoroState(
            connection: EtoroConnection(
              status: EtoroConnectionStatus.connected,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        needed(
          binance: const BinanceState(
            connection: BinanceConnection(status: BinanceStatus.connected),
          ),
        ),
        isFalse,
      );
    });
  });
}
