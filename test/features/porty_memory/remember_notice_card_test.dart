// F1 (S7): la tarjeta de primer uso de "Recordar mis charlas" y el provider
// que dice si hay que mostrarla. Cubre el texto, los dos botones, el link a
// la política, el fallo al guardar y claro/oscuro a 375 de ancho.
// Correr con: flutter test test/features/porty_memory/remember_notice_card_test.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/legal/legal_links.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/view/remember_notice_card.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_data.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_type.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';
import '../../helpers/supabase_http_fake.dart';

final _now = DateTime.utc(2026, 12, 9, 15);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required SupabaseHttpFake http,
  Map<String, Object?>? row,
  ThemeData? theme,
  List<Uri>? opened,
  bool launchOk = true,
}) async {
  http.respond ??= (req) {
    if (req.method == 'GET') return SupabaseHttpFake.ok(row);
    return null;
  };
  await tester.binding.setSurfaceSize(const Size(375, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        portyAgentSettingsRepositoryProvider.overrideWithValue(
          PortyAgentSettingsRepository(
            client: () => http.client,
            userId: () => 'u1',
            clock: () => _now,
          ),
        ),
        rememberNoticeLinkLauncherProvider.overrideWithValue((uri) async {
          opened?.add(uri);
          return launchOk;
        }),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme ?? base.read(themeDataLightProvider),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final pending = ref.watch(rememberNoticePendingProvider);
              return SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child:
                    pending ? const RememberNoticeCard() : const Text('gone'),
              );
            },
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold)),
  );
  await tester.runAsync(
    () => container.read(portyAgentSettingsProvider.notifier).load(),
  );
  await tester.pump();
  return container;
}

/// El cliente de Supabase abre streams y timers: se crea (y se cierra) fuera
/// del reloj falso del test.
Future<SupabaseHttpFake> _fake(
  WidgetTester tester, [
  http.Response? Function(SentRequest request)? respond,
]) async {
  final fake = (await tester.runAsync(() async => SupabaseHttpFake(respond)))!;
  addTearDown(() => fake.dispose());
  return fake;
}

/// Deja correr los pedidos HTTP falsos (fuera del reloj falso) y pinta.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(loadSpanishTranslations);

  group('rememberNoticePendingProvider', () {
    Future<bool> pendingWith(
      Map<String, Object?>? row, {
      bool failLoad = false,
      bool load = true,
    }) async {
      final http = SupabaseHttpFake((req) {
        if (failLoad) return SupabaseHttpFake.error('XX000', status: 500);
        return SupabaseHttpFake.ok(row);
      });
      addTearDown(http.dispose);
      final container = ProviderContainer(
        overrides: [
          portyAgentSettingsRepositoryProvider.overrideWithValue(
            PortyAgentSettingsRepository(
              client: () => http.client,
              userId: () => 'u1',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      if (load) {
        await container.read(portyAgentSettingsProvider.notifier).load();
      }
      return container.read(rememberNoticePendingProvider);
    }

    test('false while the settings have not loaded (no flicker)', () async {
      expect(await pendingWith(null, load: false), isFalse);
    });

    test('true with no row yet: defaults, notice not acknowledged', () async {
      expect(await pendingWith(null), isTrue);
    });

    test('false once the current notice version is acknowledged', () async {
      expect(
        await pendingWith({
          'remember_notice_version':
              PortyAgentSettings.currentRememberNoticeVersion,
          'remember_notice_at': '2026-12-01T10:00:00Z',
        }),
        isFalse,
      );
    });

    test('true again when the acknowledged version is old', () async {
      expect(
        await pendingWith({
          'remember_notice_version': 0,
          'remember_notice_at': '2026-12-01T10:00:00Z',
        }),
        isTrue,
      );
    });

    test('false when the user turned remembering off', () async {
      expect(await pendingWith({'remember_conversations': false}), isFalse);
    });

    test('false when the settings failed to load', () async {
      expect(await pendingWith(null, failLoad: true), isFalse);
    });
  });

  group('RememberNoticeCard', () {
    testWidgets('shows the approved texts and both buttons', (tester) async {
      final http = await _fake(tester);
      await _pump(tester, http: http);
      expect(find.text('Porty puede recordar tus charlas'), findsOneWidget);
      expect(
        find.textContaining('No guardamos la charla completa'),
        findsOneWidget,
      );
      expect(find.textContaining('180 días'), findsOneWidget);
      expect(find.text('Leer la Política de Privacidad'), findsOneWidget);
      expect(find.text('Entendido'), findsOneWidget);
      expect(find.text('Apagar'), findsOneWidget);
      // Solo los dos botones la cierran: no hay ícono de cierre ni swipe.
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
    });

    testWidgets('Entendido acknowledges the notice and the card goes away', (
      tester,
    ) async {
      final http = await _fake(tester);
      final container = await _pump(tester, http: http);
      await tester.tap(find.text('Entendido'));
      await _settle(tester);

      final write = http.requests.lastWhere((r) => r.method == 'POST');
      expect(write.path, 'porty_agent_settings');
      final json = write.json as Map;
      expect(
        json['remember_notice_version'],
        PortyAgentSettings.currentRememberNoticeVersion,
      );
      expect(json['remember_notice_at'], isNotNull);
      expect(json.containsKey('remember_conversations'), isFalse);
      expect(container.read(rememberNoticePendingProvider), isFalse);
      expect(find.text('gone'), findsOneWidget);
      expect(
        container.read(portyAgentSettingsProvider).settings.rememberEffective,
        isTrue,
      );
    });

    testWidgets('Apagar turns remembering off and sends no acknowledgement', (
      tester,
    ) async {
      final http = await _fake(tester);
      final container = await _pump(tester, http: http);
      await tester.tap(find.text('Apagar'));
      await _settle(tester);

      final write = http.requests.lastWhere((r) => r.method == 'POST');
      expect(write.json, containsPair('remember_conversations', false));
      expect((write.json as Map).containsKey('remember_notice_at'), isFalse);
      expect(
        container.read(portyAgentSettingsProvider).settings.rememberEffective,
        isFalse,
      );
      expect(find.text('gone'), findsOneWidget);
    });

    testWidgets('a failed save shows a toast and keeps the notice pending', (
      tester,
    ) async {
      final http = await _fake(tester, (req) {
        if (req.method == 'GET') return SupabaseHttpFake.ok(null);
        return SupabaseHttpFake.error('XX000', status: 500);
      });
      final container = await _pump(tester, http: http);
      // El toast se borra solo a los 350 ms: se guarda el que se mostró.
      AlertData? alert;
      container.listen(alertProvider, (_, next) => alert ??= next);
      await tester.tap(find.text('Entendido'));
      await _settle(tester);

      expect(alert?.alertType, AlertType.error);
      expect(alert?.message, 'No pudimos guardar tu elección. Probá de nuevo.');
      expect(container.read(rememberNoticePendingProvider), isTrue);
      expect(find.text('Entendido'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('the policy link opens the privacy page', (tester) async {
      final http = await _fake(tester);
      final opened = <Uri>[];
      await _pump(tester, http: http, opened: opened);
      await tester.tap(find.text('Leer la Política de Privacidad'));
      await tester.pump();
      expect(opened, [Uri.parse(LegalLinks.privacy)]);
    });

    for (final dark in [false, true]) {
      testWidgets('renders at 375 wide in ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final http = await _fake(tester);
        final base = ProviderContainer();
        addTearDown(base.dispose);
        await _pump(
          tester,
          http: http,
          theme: base.read(
            dark ? themeDataDarkProvider : themeDataLightProvider,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('remember_notice_card')),
          findsOneWidget,
        );
      });
    }
  });
}
