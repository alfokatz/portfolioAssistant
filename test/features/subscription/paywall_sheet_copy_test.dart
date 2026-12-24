// Paywall con los textos reales en español: títulos por motivo, línea de
// renovación con precio y período, ahorro del anual y el bloque de
// términos. Además, un guardián sobre los dos JSON: ningún título ni
// subtítulo del paywall habla de "modos" ni de "Pro".
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show ProviderScope;
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/subscription_catalog.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/services/paywall_offer.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';

import 'paywall_test_harness.dart';

Map<String, dynamic> _json(String locale) =>
    jsonDecode(File('assets/translations/$locale.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  setUpAll(() {
    PortyAvatar.ambientMotion = false;
    Localization.load(
      const Locale('es', 'ES'),
      translations: Translations(_json('es-ES')),
      ignorePluralRules: false,
    );
  });

  group('SubscriptionPaywallSheet copy (es-ES)', () {
    testWidgets('plans: "Elegí tu plan", monthly renewal lines and the '
        'Google Play terms', (tester) async {
      final h = PaywallHarness(offer: monthlyOffer);
      await h.pump(tester, reason: PaywallReason.plans, source: 'settings');
      await h.open(tester);

      expect(find.text('Elegí tu plan'), findsOneWidget);
      expect(find.text('US\$4.99/mes'), findsOneWidget);
      expect(
        find.text('Se renueva cada mes a US\$9.99. Cancelás cuando quieras.'),
        findsOneWidget,
      );
      expect(
        find.text('Se renueva cada mes a US\$4.99. Cancelás cuando quieras.'),
        findsOneWidget,
      );
      expect(find.text('Uso justo: 500 consultas por mes'), findsOneWidget);
      expect(
        find.textContaining('El cobro se hace en tu cuenta de Google Play'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Borrar la app o tu cuenta de Porty no cancela'),
        findsOneWidget,
      );
      expect(find.text('Términos'), findsOneWidget);
      expect(find.text('Privacidad'), findsOneWidget);
    });

    testWidgets('annual: price per year, savings vs monthly and yearly '
        'renewal', (tester) async {
      final h = PaywallHarness(offer: fullOffer, annualEnabled: true);
      await h.pump(tester, reason: PaywallReason.positionLimit);
      await h.open(tester);

      await tester.tap(find.text('Anual'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('US\$49.99/año'), findsOneWidget);
      // floor((1 - 49,99 / 59,88) × 100) = 16
      expect(find.text('Ahorrás 16 % frente al mensual'), findsNWidgets(2));
      expect(
        find.text('Se renueva cada año a US\$99.99. Cancelás cuando quieras.'),
        findsOneWidget,
      );
    });

    testWidgets('free trial: full price, first charge date, trial terms, '
        'button and trial_days in the events', (tester) async {
      final h = PaywallHarness(
        offer: trialOffer,
        annualEnabled: true,
        clock: () => DateTime(2026, 12, 28, 23, 30),
      );
      await h.pump(tester, reason: PaywallReason.goals);
      await h.open(tester);

      // Mensual: el precio completo, y el cobro cae en enero.
      expect(find.text('US\$9.99/mes'), findsOneWidget);
      expect(find.text('Primeros 7 días gratis'), findsNWidgets(2));
      expect(
        find.text('En la prueba, hasta 100 consultas. Después, 500 por mes'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          RegExp(
            r'7 días gratis\. El .*4.* se cobran US\$9\.99 y se renueva '
            r'cada mes\. Para que no se cobre, cancelá',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'el cobro se hace en tu cuenta de Google Play '
          'cuando termina la prueba',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('al confirmar la compra'), findsNothing);

      await tester.tap(find.text('Anual'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('US\$89.99/año'), findsOneWidget);
      // floor(1 - 89,99 / 119,88) y floor(1 - 119,99 / 179,88).
      expect(find.text('Ahorrás 24 % frente al mensual'), findsOneWidget);
      expect(find.text('Ahorrás 33 % frente al mensual'), findsOneWidget);

      await tester.tap(find.text('Probar Premium 7 días gratis'));
      await tester.pump();
      await tester.pump();
      expect(h.revenueCat.purchases, ['premium:annual:add_position_limit']);
      expect(
        h.events.of(ProductEvent.paywallPlanTapped).single['trial_days'],
        7,
      );
      expect(h.events.of(ProductEvent.purchaseResult).single['trial_days'], 7);
    });

    testWidgets('trial only on one plan: the other keeps the normal copy', (
      tester,
    ) async {
      final h = PaywallHarness(
        offer: PaywallOffer({
          SubscriptionTier.premium: {
            BillingPeriod.monthly: usd(9.99, trialDays: 7),
          },
          SubscriptionTier.gold: {BillingPeriod.monthly: usd(14.99)},
        }),
      );
      await h.pump(tester, reason: PaywallReason.goals);
      await h.open(tester);
      expect(find.text('Probar Premium 7 días gratis'), findsOneWidget);
      expect(find.text('Actualizar a Gold'), findsOneWidget);
      expect(
        find.text('Se renueva cada mes a US\$14.99. Cancelás cuando quieras.'),
        findsOneWidget,
      );
    });

    testWidgets('position limit says the Free limit', (tester) async {
      final h = PaywallHarness();
      await h.pump(tester, reason: PaywallReason.positionLimit);
      await h.open(tester);
      final limit = SubscriptionPolicy.positionLimit(SubscriptionTier.free);
      expect(find.text('Traé toda tu cartera'), findsOneWidget);
      expect(
        find.textContaining('Free llega a $limit posiciones'),
        findsOneWidget,
      );
    });

    testWidgets('watchlist limit fills {limit} and {premium} from the matrix', (
      tester,
    ) async {
      final h = PaywallHarness();
      await h.pump(tester, reason: PaywallReason.watchlistLimit);
      await h.open(tester);
      expect(find.text('Seguí todas las que te interesan'), findsOneWidget);
      expect(
        find.textContaining('Free sigue hasta 3. Con Premium seguís hasta 30'),
        findsOneWidget,
      );
    });

    testWidgets('benchmark and held news titles, and both plan promises', (
      tester,
    ) async {
      final h = PaywallHarness();
      await h.pump(tester, reason: PaywallReason.benchmark);
      await h.open(tester);
      expect(find.text('¿Le ganás al mercado?'), findsOneWidget);
      expect(
        find.text('Tu plata ordenada y al día, y por qué se movió lo tuyo.'),
        findsOneWidget,
      );
      expect(
        find.text('Porty te explica cualquier empresa y qué está pasando.'),
        findsOneWidget,
      );
    });

    for (final (tier, line) in [
      (SubscriptionTier.free, 'Con Premium tenés 500 por mes.'),
      (SubscriptionTier.premium, 'Con Gold tenés 1000 por mes.'),
    ]) {
      testWidgets('quota exhausted from ${tier.name} names the next plan', (
        tester,
      ) async {
        final h = PaywallHarness(tier: tier, used: 20, limit: 20);
        await h.pump(tester, reason: PaywallReason.quotaExceeded);
        await h.open(tester);
        expect(find.text('Seguí con Porty este mes'), findsOneWidget);
        expect(find.textContaining(line), findsOneWidget);
      });
    }

    testWidgets('quota exhausted during the Premium trial: the full quota '
        'comes with the plan, not next month', (tester) async {
      final h = PaywallHarness(
        tier: SubscriptionTier.premium,
        used: 100,
        limit: 100,
        isTrial: true,
      );
      await h.pump(tester, reason: PaywallReason.quotaExceeded);
      await h.open(tester);
      expect(
        find.text(
          'La prueba gratis incluye hasta 100 consultas. Cuando empiece '
          'Premium tenés 500 por mes.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Tus consultas vuelven'), findsNothing);
    });

    for (final (trial, message) in [
      (true, 'Cuando empiece Gold tenés 1000 por mes.'),
      (false, 'Tus consultas vuelven el'),
    ]) {
      testWidgets('Gold without queries (trial: $trial): says why instead of '
          'nothing', (tester) async {
        final h = PaywallHarness(
          tier: SubscriptionTier.gold,
          used: 100,
          limit: 100,
          isTrial: trial,
        );
        await h.pump(tester, reason: PaywallReason.quotaExceeded);
        final container = ProviderScope.containerOf(
          tester.element(find.text('open')),
        );
        // La suscripción ya cargada, como en la app.
        container.read(subscriptionProvider);
        await tester.pump();
        final alerts = <String>[];
        container.listen(alertProvider, (_, next) => alerts.add('${next?.message}'));
        await h.open(tester);
        expect(find.byType(SubscriptionPaywallSheet), findsNothing);
        expect(alerts.first, contains(message));
      });
    }

    test('2026-11-05 plan copy: es and en have the same keys, none of the '
        'removed ones', () {
      final es = _json('es-ES');
      final en = _json('en-US');
      expect(es.keys.toSet(), en.keys.toSet());
      for (final key in [
        'settings_plan_free_desc',
        'settings_plan_premium_desc',
        'settings_plan_gold_desc',
        'settings_upgrade_pro',
        'paywall_premium_desc',
        'paywall_premium_feature_explore',
        'paywall_premium_feature_benchmark',
        'paywall_premium_feature_alerts',
        'paywall_gold_desc',
        'paywall_gold_feature_invest',
        'paywall_gold_feature_plan',
        'paywall_gold_feature_news',
        'paywall_title_news',
        'paywall_subtitle_news',
      ]) {
        expect(es.containsKey(key), isFalse, reason: key);
      }
      for (final key in [
        'paywall_premium_promise',
        'paywall_gold_promise',
        'plan_feature_held_news',
        'import_first_full_note',
        'watchlist_locked_body',
      ]) {
        expect(es[key], isA<String>(), reason: key);
        expect(en[key], isA<String>(), reason: key);
      }
      // Los placeholders de los avisos con números.
      for (final json in [es, en]) {
        expect(json['import_first_full_note'], contains('{limit}'));
        expect(json['paywall_subtitle_watchlist_limit'], contains('{limit}'));
        expect(json['paywall_subtitle_watchlist_limit'], contains('{premium}'));
      }
    });

    testWidgets(
      'iOS terms name the App Store',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final h = PaywallHarness();
        await h.pump(
          tester,
          reason: PaywallReason.goals,
          source: 'test_source',
        );
        await h.open(tester);
        expect(
          find.textContaining('El cobro se hace en tu cuenta de App Store'),
          findsOneWidget,
        );
      },
    );

    test('every reason has a title and subtitle in both languages', () {
      for (final locale in ['es-ES', 'en-US']) {
        final json = _json(locale);
        for (final reason in PaywallReason.values) {
          for (final key in [
            SubscriptionPaywallSheet.titleKeyFor(reason),
            SubscriptionPaywallSheet.subtitleKeyFor(reason),
          ]) {
            expect(json[key], isA<String>(), reason: '$locale $key');
          }
        }
      }
    });

    test('no paywall title or subtitle talks about "modes" or "Pro"', () {
      final modes = RegExp(r'\b(modos?|modes?)\b', caseSensitive: false);
      final pro = RegExp(r'\bPro\b');
      for (final locale in ['es-ES', 'en-US']) {
        final json = _json(locale);
        final keys = json.keys.where(
          (k) =>
              k.startsWith('paywall_title_') ||
              k.startsWith('paywall_subtitle_') ||
              k == 'settings_upgrade_coming_soon',
        );
        expect(keys, isNotEmpty);
        for (final key in keys) {
          final text = json[key] as String;
          expect(modes.hasMatch(text), isFalse, reason: '$locale $key: $text');
          expect(pro.hasMatch(text), isFalse, reason: '$locale $key: $text');
        }
      }
    });
  });

  test('tr() is wired to the loaded Spanish file', () {
    expect('paywall_title_plans'.tr(), 'Elegí tu plan');
  });
}
