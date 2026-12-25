// Ajustes → tarjeta del plan: "Gestionar suscripción" aparece solo con un plan
// pago y abre la tienda donde se compró (o la del teléfono si no se sabe).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/account_deletion/data/subscription_store_probe.dart';
import 'package:portfolio_assistant/features/account_deletion/providers/account_deletion_provider.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/flows/settings/ui/widgets/settings_subscription_card.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show Store;

import '../../../features/subscription/paywall_test_harness.dart';

const _button = 'settings_manage_subscription';

Future<List<Uri>> _pump(
  WidgetTester tester, {
  required SubscriptionTier tier,
  List<Store> stores = const [],
}) async {
  final opened = <Uri>[];
  final themes = ProviderContainer();
  addTearDown(themes.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...PaywallHarness(tier: tier).overrides,
        subscriptionStoreProbeProvider.overrideWithValue(
          SubscriptionStoreProbe(
            isConfigured: () => true,
            serverTier: () => tier,
            activeStores: () async => stores,
          ),
        ),
        storeLinkLauncherProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
      ],
      child: MaterialApp(
        theme: themes.read(themeDataLightProvider),
        home: const Scaffold(
          body: SingleChildScrollView(child: SettingsSubscriptionCard()),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return opened;
}

void main() {
  setUpAll(() => PortyAvatar.ambientMotion = false);

  testWidgets('Free has nothing to manage', (tester) async {
    await _pump(tester, tier: SubscriptionTier.free);
    expect(find.text(_button), findsNothing);
  });

  testWidgets('opens the store where it was bought, not the one of this '
      'phone', (tester) async {
    // El tema de los tests es Android; la compra fue en App Store.
    final opened = await _pump(
      tester,
      tier: SubscriptionTier.premium,
      stores: [Store.appStore],
    );
    await tester.tap(find.text(_button));
    await tester.pump();
    expect(opened.single.host, 'apps.apple.com');
  });

  testWidgets('without a known store it opens the one of this phone', (
    tester,
  ) async {
    final opened = await _pump(tester, tier: SubscriptionTier.gold);
    await tester.tap(find.text(_button));
    await tester.pump();
    expect(opened.single.host, 'play.google.com');
  });
}
