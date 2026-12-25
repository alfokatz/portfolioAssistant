// La agenda de Porty y "Lo que vigilo" en inglés (en-US), por plan (Free,
// Premium, Gold) y con los flags apagados: sin textos sin traducir (claves a
// la vista), con vacío, error sin red y el flag del heartbeat apagado. Fakes a
// mano, tema real, 375 de ancho y letra grande.
// Correr con: flutter test test/features/porty_agent/porty_agent_english_test.dart
import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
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

import 'fakes/porty_agent_fakes.dart';

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(SubscriptionTier tier)
    : super(SubscriptionState(tier: tier, queriesUsed: 0, queriesLimit: 20));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends PortyAgentSettingsRepository {
  _Settings() : super(client: () => null);

  @override
  Future<PortyAgentSettings?> fetch() async => PortyAgentSettings.defaults;
}

/// Una clave de traducción sin resolver se ve como `snake_case_con_guiones`.
final _rawKey = RegExp(r'^[a-z0-9]+(_[a-z0-9]+)+$');

List<String> _untranslated(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    if (t.data != null && _rawKey.hasMatch(t.data!)) t.data!,
];

Future<void> _pump(
  WidgetTester tester,
  FakeAgentRepo repo, {
  SubscriptionTier tier = SubscriptionTier.premium,
  bool followups = true,
  bool heartbeat = true,
  bool dark = false,
  double textScale = 1.0,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        portyAgentRepositoryProvider.overrideWithValue(repo),
        portyAgentSettingsRepositoryProvider.overrideWithValue(_Settings()),
        subscriptionProvider.overrideWith((ref) => _Subscription(tier)),
        portyFollowupsEnabledProvider.overrideWith((ref) async => followups),
        portyHeartbeatEnabledProvider.overrideWith((ref) async => heartbeat),
        deviceTimezoneProvider.overrideWithValue(
          () async => 'America/New_York',
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en', 'US'),
        supportedLocales: const [Locale('en', 'US')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: base.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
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
    Localization.load(
      const Locale('en', 'US'),
      translations: Translations(
        jsonDecode(File('assets/translations/en-US.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
      ignorePluralRules: false,
    );
    await initializeDateFormatting('en');
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  group('PortyAgentScreen in English', () {
    for (final tier in SubscriptionTier.values) {
      for (final dark in [false, true]) {
        testWidgets('${tier.name} with requests and watch items, no raw keys '
            '(${dark ? 'dark' : 'light'}, 375)', (tester) async {
          final repo = FakeAgentRepo([schedule('a')])
            ..watch = [
              watchItem('w1', reasonKey: 'default_concentration'),
              watchItem(
                'w2',
                kind: PortyWatchKind.bigMove,
                params: const {'ticker': 'NVDA', 'threshold': 8},
                reasonKey: 'unknown_reason_key',
              ),
            ];
          await _pump(tester, repo, tier: tier, dark: dark);
          expect(_untranslated(tester), isEmpty);
          expect(tester.takeException(), isNull);
          expect(find.text('Pedido a'), findsOneWidget);
        });
      }
    }

    testWidgets('free: the watch section sells the plan, no controls', (
      tester,
    ) async {
      await _pump(tester, FakeAgentRepo([]), tier: SubscriptionTier.free);
      expect(find.text('What I keep an eye on'), findsOneWidget);
      expect(find.text('See plans'), findsOneWidget);
      expect(_untranslated(tester), isEmpty);
    });

    testWidgets('gold says Monday to Friday', (tester) async {
      await _pump(tester, FakeAgentRepo([]), tier: SubscriptionTier.gold);
      expect(find.textContaining('Monday to Friday'), findsWidgets);
    });

    testWidgets('premium says Mondays', (tester) async {
      await _pump(tester, FakeAgentRepo([]), tier: SubscriptionTier.premium);
      expect(find.textContaining('on Mondays'), findsWidgets);
    });

    testWidgets('heartbeat flag off: no "What I watch" section at all', (
      tester,
    ) async {
      await _pump(tester, FakeAgentRepo([]), heartbeat: false);
      expect(find.text('What I keep an eye on'), findsNothing);
      expect(_untranslated(tester), isEmpty);
    });

    testWidgets('offline: error with retry, in English', (tester) async {
      final repo = FakeAgentRepo([])
        ..failWith = const PortyAgentRequestFailed();
      await _pump(tester, repo);
      expect(find.text('Try again'), findsWidgets);
      expect(_untranslated(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('large text (2x) does not overflow', (tester) async {
      final repo = FakeAgentRepo([schedule('a')])..watch = [watchItem('w1')];
      await _pump(tester, repo, textScale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });
}
