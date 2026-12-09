// "Lo que vigilo" dentro de la pantalla de Porty: Free ve el valor y el
// paywall, Premium/Gold prenden el heartbeat, la lista (vacía, con error, con
// ítems, quitar) y el flag apagado. Repositorios falsos a mano, tema real
// claro y oscuro, 375 de ancho y textos en español.
// Correr con: flutter test test/features/porty_agent/porty_watch_section_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/view/porty_agent_screen.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';
import 'fakes/porty_agent_fakes.dart';

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(SubscriptionTier tier)
    : super(SubscriptionState(tier: tier, queriesUsed: 0, queriesLimit: 20));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsRepo extends PortyAgentSettingsRepository {
  _FakeSettingsRepo() : super(client: () => null);

  final saved = <bool>[];

  @override
  Future<PortyAgentSettings?> fetch() async => PortyAgentSettings.defaults;

  @override
  Future<void> setHeartbeatEnabled(bool value) async => saved.add(value);
}

Future<void> _pump(
  WidgetTester tester,
  FakeAgentRepo repo, {
  _FakeSettingsRepo? settings,
  bool dark = false,
  bool flag = true,
  SubscriptionTier tier = SubscriptionTier.premium,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        portyAgentRepositoryProvider.overrideWithValue(repo),
        portyAgentSettingsRepositoryProvider.overrideWithValue(
          settings ?? _FakeSettingsRepo(),
        ),
        subscriptionProvider.overrideWith((ref) => _Subscription(tier)),
        portyFollowupsEnabledProvider.overrideWith((ref) async => true),
        portyHeartbeatEnabledProvider.overrideWith((ref) async => flag),
        deviceTimezoneProvider.overrideWithValue(
          () async => 'America/Argentina/Buenos_Aires',
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('es', 'ES'),
        supportedLocales: const [Locale('es', 'ES')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: base.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        home: const PortyAgentScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  setUpAll(() async {
    loadSpanishTranslations();
    await initializeDateFormatting('es');
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  testWidgets('flag off: no section at all', (tester) async {
    await _pump(tester, FakeAgentRepo([schedule('a')]), flag: false);
    expect(find.text('Lo que vigilo'), findsNothing);
  });

  testWidgets('free plan: shows the value and the way to the plans', (
    tester,
  ) async {
    await _pump(tester, FakeAgentRepo([]), tier: SubscriptionTier.free);
    expect(find.text('Lo que vigilo'), findsOneWidget);
    expect(
      find.textContaining('Con Premium reviso tu cartera'),
      findsOneWidget,
    );
    expect(find.text('Ver planes'), findsOneWidget);
    expect(find.text('Que revise por mí'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('premium: items with their reason, empty agenda above '
        '(${dark ? 'dark' : 'light'}, 375)', (tester) async {
      final repo = FakeAgentRepo([])
        ..watch = [
          watchItem('a', reasonKey: 'default_concentration'),
          watchItem(
            'b',
            kind: PortyWatchKind.bigMove,
            params: const {'ticker': 'NVDA', 'threshold': 8},
            enabled: false,
            reasonKey: 'clave_que_no_conozco',
          ),
        ];
      await _pump(tester, repo, dark: dark);
      expect(find.text('Todavía no me pediste nada'), findsOneWidget);
      expect(find.text('Lo que vigilo'), findsOneWidget);
      expect(find.textContaining('los lunes'), findsOneWidget);
      expect(
        find.text('Que una posición pese más del 40% de tu cartera'),
        findsOneWidget,
      );
      expect(
        find.text('Conviene saber si una sola posición pesa demasiado.'),
        findsOneWidget,
      );
      expect(find.text('Que NVDA se mueva 8% o más en el día'), findsOneWidget);
      expect(find.text('Vigilando: 2 de 20'), findsOneWidget);
      // Apagado: avisa que no revisa nada.
      expect(find.textContaining('Está apagada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('gold says weekdays', (tester) async {
    await _pump(tester, FakeAgentRepo([]), tier: SubscriptionTier.gold);
    expect(find.textContaining('de lunes a viernes'), findsOneWidget);
  });

  testWidgets('the heartbeat switch saves the choice', (tester) async {
    final settings = _FakeSettingsRepo();
    await _pump(tester, FakeAgentRepo([]), settings: settings);
    expect(find.textContaining('Cuando prendas la revisión'), findsOneWidget);
    await tester.ensureVisible(find.byType(Switch).last);
    await tester.tap(find.byType(Switch).last);
    await tester.pump();
    expect(settings.saved, [true]);
  });

  testWidgets('an item switch and removing it with confirmation', (
    tester,
  ) async {
    final repo = FakeAgentRepo([])..watch = [watchItem('a')];
    await _pump(tester, repo);
    await tester.ensureVisible(find.byType(Switch).last);
    await tester.tap(find.byType(Switch).last);
    await tester.pump();
    expect(repo.calls, ['watch_enabled:a:false']);

    await tester.tap(find.textContaining('pese más del 40%'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dejar de vigilar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Dejar de vigilar esto?'), findsOneWidget);
    await tester.tap(find.text('Dejar de vigilar'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'watch_remove:a');
    expect(find.textContaining('pese más del 40%'), findsNothing);
  });

  testWidgets('a load error offers to retry', (tester) async {
    final repo =
        FakeAgentRepo([])
          ..failWith = const PortyAgentRequestFailed()
          ..watch = [watchItem('a')];
    await _pump(tester, repo);
    expect(find.text('No pude traer lo que vigilo'), findsOneWidget);
    repo.failWith = null;
    await tester.ensureVisible(find.text('Reintentar').last);
    await tester.tap(find.text('Reintentar').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.textContaining('pese más del 40%'), findsOneWidget);
  });
}
