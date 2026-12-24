// RevenueCatService con las costuras de Purchases: el atributo
// `paywall_source` va antes de comprar, el package se elige por plan y
// período, y las fallas llevan un código corto (nunca el texto de la tienda).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/subscription/config/subscription_catalog.dart';
import 'package:portfolio_assistant/features/subscription/services/revenue_cat_service.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

Package _pkg(String id, String productId, double price) => Package(
  id,
  PackageType.custom,
  StoreProduct(productId, '', '', price, 'US\$$price', 'USD'),
  const PresentedOfferingContext('default', null, null),
);

final _offerings = Offerings(
  const {},
  current: Offering('default', '', const {}, [
    _pkg('premium_monthly', 'portfolio_premium_monthly', 4.99),
    _pkg('premium_annual', 'portfolio_premium_annual', 49.99),
    _pkg('gold_monthly', 'portfolio_gold_monthly', 9.99),
  ]),
);

CustomerInfo _customer(List<SubscriptionInfo> subscriptions) => CustomerInfo(
  const EntitlementInfos({}, {}),
  const {},
  const [],
  const [],
  const [],
  '',
  '',
  const {},
  '',
  subscriptionsByProductIdentifier: {
    for (final s in subscriptions) s.productIdentifier: s,
  },
);

SubscriptionInfo _sub(
  String id, {
  bool active = true,
  Store store = Store.playStore,
}) => SubscriptionInfo(id, '', false, active, true, store: store);

void main() {
  group('changing plans on Google Play', () {
    /// El producto que se reemplaza al comprar Gold, o el resultado si falló.
    Future<(StoreProductChangeInfo?, RevenueCatPurchaseResult, int)> buyGold(
      Future<CustomerInfo> Function() customer,
    ) async {
      StoreProductChangeInfo? change;
      var purchases = 0;
      final result = await RevenueCatService(
        configuredForTest: true,
        getOfferings:
            () async => Offerings(
              const {},
              current: Offering('default', '', const {}, [
                _pkg('gold_monthly', 'portfolio_gold:monthly', 14.99),
              ]),
            ),
        setAttributes: (_) async {},
        getCustomerInfo: customer,
        purchasePackage: (_, c) async {
          purchases++;
          change = c;
        },
      ).purchase(
        SubscriptionTier.gold,
        BillingPeriod.monthly,
        source: 'settings',
      );
      return (change, result, purchases);
    }

    test('Premium → Gold replaces Premium and charges the new plan', () async {
      final (change, result, _) = await buyGold(
        () async => _customer([_sub('portfolio_premium:annual')]),
      );
      expect(result, isA<RevenueCatPurchaseSuccess>());
      expect(change?.oldProductIdentifier, 'portfolio_premium');
      expect(change?.replacementMode, StoreReplacementMode.chargeFullPrice);
    });

    test('nothing active on Google Play: a normal purchase', () async {
      for (final subs in [
        <SubscriptionInfo>[],
        [_sub('portfolio_premium:monthly', active: false)],
        [_sub('portfolio_premium_monthly', store: Store.appStore)],
        [_sub('rc_promo_premium', store: Store.promotional)],
        [_sub('portfolio_gold:annual')],
      ]) {
        final (change, result, _) = await buyGold(() async => _customer(subs));
        expect(result, isA<RevenueCatPurchaseSuccess>());
        expect(change, isNull, reason: '$subs');
      }
    });

    test('unknown active plan: does not buy (could charge twice)', () async {
      final (_, result, purchases) = await buyGold(
        () async => throw StateError('offline'),
      );
      expect(result, isA<RevenueCatPurchaseFailed>());
      expect(purchases, 0);
    });

    test('App Store: the subscription group handles it', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final (change, result, _) = await buyGold(
        () async => fail('not needed on iOS'),
      );
      expect(result, isA<RevenueCatPurchaseSuccess>());
      expect(change, isNull);
    });
  });

  group('RevenueCatService.purchase', () {
    late List<String> calls;

    RevenueCatService service({
      Offerings? offerings,
      Object? purchaseError,
      Object? attributesError,
    }) => RevenueCatService(
      configuredForTest: true,
      getOfferings: () async => offerings ?? _offerings,
      setAttributes: (attributes) async {
        calls.add('attributes:${attributes['paywall_source']}');
        if (attributesError != null) throw attributesError;
      },
      getCustomerInfo: () async => _customer(const []),
      purchasePackage: (package, change) async {
        calls.add('purchase:${package.identifier}');
        if (purchaseError != null) throw purchaseError;
      },
    );

    setUp(() => calls = []);

    test('sets paywall_source before buying the annual package', () async {
      final result = await service().purchase(
        SubscriptionTier.premium,
        BillingPeriod.annual,
        source: 'add_position_limit',
      );
      expect(result, isA<RevenueCatPurchaseSuccess>());
      expect(calls, [
        'attributes:add_position_limit',
        'purchase:premium_annual',
      ]);
    });

    test('buys anyway if the attribute fails', () async {
      final result = await service(
        attributesError: Exception('offline'),
      ).purchase(
        SubscriptionTier.gold,
        BillingPeriod.monthly,
        source: 'settings',
      );
      expect(result, isA<RevenueCatPurchaseSuccess>());
      expect(calls.last, 'purchase:gold_monthly');
    });

    test('missing package: package_not_found and no purchase', () async {
      final result = await service().purchase(
        SubscriptionTier.gold,
        BillingPeriod.annual,
        source: 'settings',
      );
      expect((result as RevenueCatPurchaseFailed).code, 'package_not_found');
      expect(calls, isEmpty);
    });

    test('no current offering: offerings_unavailable', () async {
      final result = await service(offerings: const Offerings({})).purchase(
        SubscriptionTier.gold,
        BillingPeriod.monthly,
        source: 'settings',
      );
      expect(
        (result as RevenueCatPurchaseFailed).code,
        'offerings_unavailable',
      );
    });

    test('free tier: invalid_tier', () async {
      final result = await service().purchase(
        SubscriptionTier.free,
        BillingPeriod.monthly,
        source: 'settings',
      );
      expect((result as RevenueCatPurchaseFailed).code, 'invalid_tier');
    });

    test('store errors keep the RevenueCat code, not the message', () async {
      final result = await service(
        purchaseError: PlatformException(
          code: '${PurchasesErrorCode.networkError.index}',
          message: 'The Internet connection appears to be offline.',
        ),
      ).purchase(
        SubscriptionTier.premium,
        BillingPeriod.monthly,
        source: 'settings',
      );
      final failed = result as RevenueCatPurchaseFailed;
      expect(failed.code, 'networkError');
      expect(failed.message, contains('offline'));
    });

    test('user cancel is cancelled, not failed', () async {
      final result = await service(
        purchaseError: PlatformException(
          code: '${PurchasesErrorCode.purchaseCancelledError.index}',
        ),
      ).purchase(
        SubscriptionTier.premium,
        BillingPeriod.monthly,
        source: 'settings',
      );
      expect(result, isA<RevenueCatPurchaseCancelled>());
    });

    test('anything else: unknown', () async {
      final result = await service(purchaseError: StateError('boom')).purchase(
        SubscriptionTier.premium,
        BillingPeriod.monthly,
        source: 'settings',
      );
      expect((result as RevenueCatPurchaseFailed).code, 'unknown');
    });

    test('not configured: not_configured result and empty offer', () async {
      final unconfigured = RevenueCatService(
        getOfferings: () async => _offerings,
      );
      expect(
        await unconfigured.purchase(
          SubscriptionTier.gold,
          BillingPeriod.monthly,
          source: 'settings',
        ),
        isA<RevenueCatPurchaseNotConfigured>(),
      );
      expect((await unconfigured.fetchOffer()).prices, isEmpty);
    });

    group('free trial', () {
      StoreProduct product(
        String id, {
        double introPrice = 0,
        SubscriptionOption? option,
      }) => StoreProduct(
        id,
        '',
        '',
        9.99,
        'US\$9.99',
        'USD',
        introductoryPrice: IntroductoryPrice(
          introPrice,
          '',
          'P1W',
          1,
          PeriodUnit.week,
          1,
        ),
        defaultOption: option,
      );

      Offerings offerings(StoreProduct premium) => Offerings(
        const {},
        current: Offering('default', '', const {}, [
          Package(
            'premium_monthly',
            PackageType.custom,
            premium,
            const PresentedOfferingContext('default', null, null),
          ),
        ]),
      );

      Future<int?> daysFor(
        StoreProduct product, {
        required Future<Set<String>> Function(List<String>) eligibility,
      }) async {
        final offer =
            await RevenueCatService(
              configuredForTest: true,
              getOfferings: () async => offerings(product),
              trialEligibility: eligibility,
            ).fetchOffer();
        final price = offer.priceOf(
          SubscriptionTier.premium,
          BillingPeriod.monthly,
        );
        expect(price?.price, 9.99);
        return price?.trialDays;
      }

      test('App Store: one week is 7 days if the user is eligible', () async {
        expect(
          await daysFor(product('p'), eligibility: (ids) async => ids.toSet()),
          7,
        );
      });

      test('App Store: already used or check failed, no trial', () async {
        expect(
          await daysFor(product('p'), eligibility: (_) async => const {}),
          isNull,
        );
        expect(
          await daysFor(
            product('p'),
            eligibility: (_) async => throw StateError('offline'),
          ),
          isNull,
        );
      });

      test('a paid intro offer is not a free trial', () async {
        expect(
          await daysFor(
            product('p', introPrice: 1.99),
            eligibility: (_) async => {'p'},
          ),
          isNull,
        );
      });

      test('Google Play: the free phase of the option it buys, without '
          'asking for eligibility', () async {
        SubscriptionOption option({required bool trial}) => SubscriptionOption(
          'o',
          'p:monthly',
          'p',
          const [],
          const [],
          !trial,
          null,
          false,
          null,
          trial
              ? const PricingPhase(
                Period(PeriodUnit.day, 7, 'P7D'),
                RecurrenceMode.nonRecurring,
                1,
                Price('Free', 0, 'USD'),
                OfferPaymentMode.freeTrial,
              )
              : null,
          null,
          null,
          null,
        );
        Future<Set<String>> never(List<String> _) => fail('not on Android');
        expect(
          await daysFor(
            product('p', option: option(trial: true)),
            eligibility: never,
          ),
          7,
        );
        expect(
          await daysFor(
            product('p', option: option(trial: false)),
            eligibility: never,
          ),
          isNull,
        );
      });
    });

    test('fetchOffer reads monthly and annual prices', () async {
      final offer = await service().fetchOffer();
      expect(
        offer.priceOf(SubscriptionTier.premium, BillingPeriod.annual)?.price,
        49.99,
      );
      expect(
        offer.priceOf(SubscriptionTier.gold, BillingPeriod.annual),
        isNull,
      );
    });
  });
}
