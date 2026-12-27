// El permiso para mandarle datos a OpenAI: por usuario, versionado y cerrado
// por defecto; la tarjeta de la Home y el interruptor de Ajustes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/ai_consent/providers/ai_consent_provider.dart';
import 'package:portfolio_assistant/features/ai_consent/view/ai_consent_home_card.dart';
import 'package:portfolio_assistant/features/ai_consent/view/ai_consent_tile.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/ai_consent_override.dart';

void main() {
  setUpAll(() => PortyAvatar.ambientMotion = false);

  group('stored answer', () {
    late SharedPreferences prefs;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });
    AiConsentNotifier of(String? user) =>
        AiConsentNotifier(userId: user, preferences: prefs);

    test('is kept between launches and is not shared between users', () async {
      expect(of('a').isGranted, isFalse);
      await of('a').grant();
      expect(of('a').isGranted, isTrue);
      expect(of('b').state, AiConsent.undecided);
      await of('a').decline();
      expect(of('a').state, AiConsent.declined);
    });

    test('the server gets the answer; offline, it goes on the next open; '
        'quick changes end in the last one', () async {
      final sent = <bool>[];
      var online = false;
      AiConsentNotifier open() => AiConsentNotifier(
        userId: 'a',
        preferences: prefs,
        sync: (v) async {
          if (!online) throw StateError('offline');
          sent.add(v);
        },
      );
      open();
      await pumpEventQueue();
      expect(sent, isEmpty, reason: 'nothing decided yet');

      await open().grant();
      await pumpEventQueue();
      expect(sent, isEmpty);

      online = true;
      final n = open();
      await pumpEventQueue();
      expect(sent, [true]);
      open();
      await pumpEventQueue();
      expect(sent, [true], reason: 'already confirmed');

      final off = n.decline();
      final on = n.grant();
      final last = n.decline();
      await Future.wait([off, on, last]);
      await pumpEventQueue();
      expect(sent.last, isFalse);
    });

    test('without a session there is no permission to give', () async {
      final n = of(null);
      await n.grant();
      expect(n.isGranted, isFalse);
      expect(prefs.getKeys(), isEmpty);
    });

    test('an unreadable value is not a permission', () async {
      await prefs.setInt(AiConsentNotifier.keyFor('a'), 1);
      expect(of('a').isGranted, isFalse);
    });
  });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child,
    AiConsent value,
  ) async {
    final container = ProviderContainer(overrides: [aiConsentOverride(value)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: container.read(themeDataLightProvider),
          home: Scaffold(body: child),
        ),
      ),
    );
    return container;
  }

  testWidgets('home card: shows until the user decides', (tester) async {
    final c = await pump(
      tester,
      const AiConsentHomeCard(),
      AiConsent.undecided,
    );
    await tester.tap(find.text('ai_consent_card_title'));
    await tester.pumpAndSettle();
    expect(find.text('ai_consent_body'), findsOneWidget);
    expect(find.text('ai_consent_policy'), findsOneWidget);
    await tester.tap(find.text('ai_consent_skip'));
    await tester.pumpAndSettle();
    expect(c.read(aiConsentProvider), AiConsent.declined);
    expect(find.text('ai_consent_card_title'), findsNothing);
  });

  testWidgets('settings: turning it off is immediate; turning it on explains '
      'first', (tester) async {
    final c = await pump(tester, const AiConsentTile(), AiConsent.granted);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(aiConsentProvider), AiConsent.declined);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(aiConsentProvider), AiConsent.declined);
    await tester.tap(find.text('ai_consent_accept'));
    await tester.pumpAndSettle();
    expect(c.read(aiConsentProvider), AiConsent.granted);
  });
}
