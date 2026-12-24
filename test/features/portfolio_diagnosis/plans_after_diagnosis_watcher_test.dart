// Los planes una sola vez después del primer diagnóstico: solo en la Home,
// sin nada encima, para Free, con el interruptor prendido y con precios.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/view/plans_after_diagnosis_watcher.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/services/paywall_offer.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../subscription/paywall_test_harness.dart';

void main() {
  setUpAll(() => PortyAvatar.ambientMotion = false);

  late PaywallHarness h;
  late ProviderContainer container;
  late NavigatorState navigator;
  late StateSetter setHome;
  late bool isHome;
  late WidgetRef ref;
  late BuildContext homeContext;

  Future<void> pump(
    WidgetTester tester, {
    SubscriptionTier tier = SubscriptionTier.free,
    PaywallOffer? offer,
    bool flag = true,
    bool home = true,
  }) async {
    tester.view.physicalSize = const Size(375, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    isHome = home;
    h = PaywallHarness(tier: tier, offer: offer ?? trialOffer);
    final themes = ProviderContainer();
    addTearDown(themes.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...h.overrides,
          plansAfterDiagnosisEnabledProvider.overrideWith((ref) async => flag),
        ],
        child: MaterialApp(
          theme: themes.read(themeDataLightProvider),
          home: StatefulBuilder(
            builder: (context, setState) {
              setHome = setState;
              return PlansAfterDiagnosisWatcher(
                isHome: isHome,
                child: Consumer(
                  builder: (context, r, _) {
                    ref = r;
                    homeContext = context;
                    container = ProviderScope.containerOf(context);
                    navigator = Navigator.of(context);
                    return const Scaffold(body: Text('home'));
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  void arm() =>
      container.read(plansAfterDiagnosisProvider.notifier).state = true;

  final sheet = find.byType(SubscriptionPaywallSheet);

  /// La pantalla del diagnóstico encima de la Home.
  void openDiagnosis() =>
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));

  testWidgets('waits for the diagnosis to close, shows once', (tester) async {
    await pump(tester);
    openDiagnosis();
    await settle(tester);
    arm();
    await settle(tester);
    expect(sheet, findsNothing);

    navigator.pop();
    await settle(tester);
    expect(sheet, findsOneWidget);
    final viewed = h.events.of(ProductEvent.paywallViewed).single;
    expect(viewed['source'], 'after_diagnosis');
    expect(viewed['visible_tiers'], ['premium', 'gold']);

    navigator.pop();
    await settle(tester);
    expect(sheet, findsNothing);
    openDiagnosis();
    await settle(tester);
    navigator.pop();
    await settle(tester);
    expect(sheet, findsNothing);
  });

  testWidgets('not armed: nothing', (tester) async {
    await pump(tester);
    await settle(tester);
    expect(sheet, findsNothing);
  });

  testWidgets('in another tab it waits for the Home', (tester) async {
    await pump(tester, home: false);
    arm();
    await settle(tester);
    expect(sheet, findsNothing);
    setHome(() => isHome = true);
    await settle(tester);
    expect(sheet, findsOneWidget);
  });

  for (final (name, tier, offer, flag) in [
    ('Premium user', SubscriptionTier.premium, null, true),
    ('flag off', SubscriptionTier.free, null, false),
    ('store without prices', SubscriptionTier.free, PaywallOffer.empty, true),
  ]) {
    testWidgets('$name: never', (tester) async {
      await pump(tester, tier: tier, offer: offer, flag: flag);
      arm();
      await settle(tester);
      expect(sheet, findsNothing);
      expect(container.read(plansAfterDiagnosisProvider), isFalse);
    });
  }

  testWidgets('another paywall opened first: does not repeat', (tester) async {
    await pump(tester);
    openDiagnosis();
    await settle(tester);
    arm();
    SubscriptionPaywallSheet.show(
      homeContext,
      ref,
      reason: PaywallReason.brokerSync,
      source: 'diagnosis_sync',
    );
    await settle(tester);
    expect(sheet, findsOneWidget);
    navigator.pop();
    await settle(tester);
    navigator.pop();
    await settle(tester);
    expect(sheet, findsNothing);
    expect(h.events.of(ProductEvent.paywallViewed), hasLength(1));
  });
}
