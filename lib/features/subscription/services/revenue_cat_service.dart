import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kDebugMode, kIsWeb;
import 'package:portfolio_assistant/config/env/app_env.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/features/subscription/config/subscription_catalog.dart';
import 'package:portfolio_assistant/features/subscription/services/paywall_offer.dart';

sealed class RevenueCatPurchaseResult {
  const RevenueCatPurchaseResult();
}

final class RevenueCatPurchaseSuccess extends RevenueCatPurchaseResult {
  const RevenueCatPurchaseSuccess();
}

final class RevenueCatPurchaseCancelled extends RevenueCatPurchaseResult {
  const RevenueCatPurchaseCancelled();
}

final class RevenueCatPurchaseNotConfigured extends RevenueCatPurchaseResult {
  const RevenueCatPurchaseNotConfigured();
}

final class RevenueCatPurchaseFailed extends RevenueCatPurchaseResult {
  const RevenueCatPurchaseFailed(this.code, [String? message])
    : message = message ?? code;

  /// Código corto para los eventos (`error_code`): `offerings_unavailable`,
  /// `package_not_found`, `invalid_tier`, el `PurchasesErrorCode.name` de
  /// RevenueCat o `unknown`. Nunca el mensaje libre de la tienda.
  final String code;

  /// Detalle para debug (puede traer el texto de la tienda).
  final String message;
}

class RevenueCatService {
  /// Los parámetros son costuras para tests (`configuredForTest` hace de
  /// cuenta que [identify] anduvo); en la app van los de [Purchases].
  RevenueCatService({
    Future<Offerings> Function()? getOfferings,
    Future<void> Function(Map<String, String> attributes)? setAttributes,
    Future<void> Function(Package package, StoreProductChangeInfo? change)?
    purchasePackage,
    Future<CustomerInfo> Function()? getCustomerInfo,
    Future<void> Function()? restorePurchases,
    Future<Set<String>> Function(List<String> productIds)? trialEligibility,
    Future<void> Function(String userId)? configureSdk,
    Future<void> Function(String userId)? logInSdk,
    void Function(CustomerInfoUpdateListener listener)? addListener,
    void Function(CustomerInfoUpdateListener listener)? removeListener,
    bool configuredForTest = false,
  }) : _getOfferings = getOfferings ?? Purchases.getOfferings,
       _setAttributes = setAttributes ?? Purchases.setAttributes,
       _purchasePackage =
           purchasePackage ??
           ((package, change) => Purchases.purchase(
             PurchaseParams.package(package, productChangeInfo: change),
           )),
       _getCustomerInfo = getCustomerInfo ?? Purchases.getCustomerInfo,
       _restorePurchases = restorePurchases ?? Purchases.restorePurchases,
       _trialEligibility = trialEligibility ?? _eligibleFromStore,
       _configureSdk = configureSdk,
       _logInSdk = logInSdk ?? Purchases.logIn,
       _addListener = addListener ?? Purchases.addCustomerInfoUpdateListener,
       _removeListener =
           removeListener ?? Purchases.removeCustomerInfoUpdateListener,
       _configuredForTest = configuredForTest;

  final Future<Offerings> Function() _getOfferings;
  final Future<void> Function(Map<String, String> attributes) _setAttributes;
  final Future<void> Function(Package package, StoreProductChangeInfo? change)
  _purchasePackage;
  final Future<CustomerInfo> Function() _getCustomerInfo;
  final Future<void> Function() _restorePurchases;
  final Future<Set<String>> Function(List<String> productIds) _trialEligibility;
  final Future<void> Function(String userId)? _configureSdk;
  final Future<void> Function(String userId) _logInSdk;
  final void Function(CustomerInfoUpdateListener listener) _addListener;
  final void Function(CustomerInfoUpdateListener listener) _removeListener;
  final bool _configuredForTest;

  static Future<Set<String>> _eligibleFromStore(List<String> ids) async {
    final result = await Purchases.checkTrialOrIntroductoryPriceEligibility(
      ids,
    );
    return {
      for (final MapEntry(:key, :value) in result.entries)
        if (value.status ==
            IntroEligibilityStatus.introEligibilityStatusEligible)
          key,
    };
  }

  bool _configured = false;

  bool get _isReady => _configured || _configuredForTest;

  static bool get isPlatformSupported {
    if (kIsWeb) return false;
    return Platform.isIOS || Platform.isAndroid || Platform.isMacOS;
  }

  String? get _apiKey {
    if (kIsWeb) return null;
    if (Platform.isIOS || Platform.isMacOS) {
      return AppEnv.revenueCatAppleApiKey;
    }
    if (Platform.isAndroid) {
      return AppEnv.revenueCatGoogleApiKey;
    }
    return null;
  }

  bool get isConfigured => _configured;

  Future<void> _lastIdentify = Future<void>.value();

  /// Le dice a RevenueCat quién es el usuario; la primera vez, además, lo
  /// arranca. No se arranca sin sesión: apenas arranca, el SDK toma las
  /// compras hechas fuera de la app (un código de oferta canjeado en el App
  /// Store) y las anota al usuario del momento. Si fuera uno anónimo, el
  /// webhook no sabría de quién es la compra y el plan no se activaría.
  ///
  /// Las llamadas van en fila: dos seguidas no arrancan el SDK dos veces.
  Future<void> identify(String userId) =>
      _lastIdentify = _lastIdentify
          .catchError((_) {})
          .then((_) => _identify(userId));

  Future<void> _identify(String userId) async {
    if (_configured) {
      await _logInSdk(userId);
      return;
    }
    final configureSdk = _configureSdk;
    if (configureSdk != null) {
      await configureSdk(userId);
    } else {
      if (!isPlatformSupported) return;
      final apiKey = _apiKey;
      if (apiKey == null || apiKey.isEmpty) return;
      await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.warn);
      await Purchases.configure(
        PurchasesConfiguration(apiKey)..appUserID = userId,
      );
    }
    _configured = true;
  }

  /// Llama a [onTier] con el plan pago que da la tienda cada vez que
  /// RevenueCat avisa de un cambio (también con lo último que supo, al
  /// empezar). Devuelve cómo dejar de escuchar.
  void Function() listenStoreTier(void Function(SubscriptionTier tier) onTier) {
    void listener(CustomerInfo info) {
      final active = info.entitlements.active;
      if (active.containsKey(SubscriptionCatalog.goldEntitlement)) {
        onTier(SubscriptionTier.gold);
      } else if (active.containsKey(SubscriptionCatalog.premiumEntitlement)) {
        onTier(SubscriptionTier.premium);
      }
    }

    _addListener(listener);
    return () => _removeListener(listener);
  }

  Future<void> logOut() async {
    if (!_configured) return;
    await Purchases.logOut();
  }

  /// Compra [tier] en [period]. Antes de comprar deja el atributo
  /// `paywall_source` en el suscriptor (lo lee el webhook); si eso falla,
  /// se compra igual.
  Future<RevenueCatPurchaseResult> purchase(
    SubscriptionTier tier,
    BillingPeriod period, {
    required String source,
  }) async {
    if (!_isReady) {
      return const RevenueCatPurchaseNotConfigured();
    }
    if (tier == SubscriptionTier.free) {
      return const RevenueCatPurchaseFailed('invalid_tier');
    }

    try {
      final current = (await _getOfferings()).current;
      if (current == null) {
        return const RevenueCatPurchaseFailed('offerings_unavailable');
      }

      final package = PaywallOffer.packageFor(current, tier, period);
      if (package == null) {
        return RevenueCatPurchaseFailed(
          'package_not_found',
          'package_not_found:${SubscriptionCatalog.packageIdFor(tier, period)}',
        );
      }

      final change = await _planChange(package);

      try {
        await _setAttributes({'paywall_source': source});
      } catch (_) {
        // La atribución nunca frena una compra.
      }
      await _purchasePackage(package, change);
      return const RevenueCatPurchaseSuccess();
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return const RevenueCatPurchaseCancelled();
      }
      return RevenueCatPurchaseFailed(code.name, e.message);
    } catch (e) {
      return RevenueCatPurchaseFailed('unknown', e.toString());
    }
  }

  /// En Google Play cada plan es una suscripción aparte: si no se le dice cuál
  /// reemplaza la nueva, quedan las dos cobrando. En App Store lo resuelve el
  /// grupo de suscripciones.
  ///
  /// Se cobra el plan nuevo completo y la tienda acredita lo que quedaba del
  /// anterior: es lo que dice el paywall, sirve entre mensual y anual, y
  /// termina la prueba gratis si estaba en una.
  ///
  /// Si no se puede saber qué tiene activo, tira y no se compra: mejor
  /// reintentar que cobrar dos planes.
  Future<StoreProductChangeInfo?> _planChange(Package package) async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    // Google usa `suscripción:plan base`; se reemplaza la suscripción.
    String subscriptionId(String id) => id.split(':').first;
    final target = subscriptionId(package.storeProduct.identifier);
    final info = await _getCustomerInfo();
    for (final active in info.subscriptionsByProductIdentifier.values) {
      final id = subscriptionId(active.productIdentifier);
      if (active.isActive && active.store == Store.playStore && id != target) {
        return StoreProductChangeInfo(
          id,
          replacementMode: StoreReplacementMode.chargeFullPrice,
        );
      }
    }
    return null;
  }

  /// Precios mensuales y anuales de la tienda ([PaywallOffer.empty] si
  /// RevenueCat no está configurado o falla).
  Future<PaywallOffer> fetchOffer() async {
    if (!_isReady) return PaywallOffer.empty;

    try {
      final current = (await _getOfferings()).current;
      if (current == null) return PaywallOffer.empty;
      return PaywallOffer.fromOffering(
        current,
        trialEligible: await _eligibleTrials(current),
      );
    } catch (_) {
      return PaywallOffer.empty;
    }
  }

  /// Los productos con prueba que este usuario puede usar. Ante la duda
  /// (error o demora), ninguno: se muestra el precio normal y no se promete
  /// una prueba que la tienda puede no dar.
  Future<Set<String>> _eligibleTrials(Offering offering) async {
    final ids = PaywallOffer.trialProductsToCheck(offering);
    if (ids.isEmpty) return const {};
    try {
      return await _trialEligibility(ids).timeout(const Duration(seconds: 3));
    } catch (_) {
      return const {};
    }
  }

  Future<RevenueCatPurchaseResult> restorePurchases() async {
    if (!_isReady) {
      return const RevenueCatPurchaseNotConfigured();
    }

    try {
      await _restorePurchases();
      return const RevenueCatPurchaseSuccess();
    } on PlatformException catch (e) {
      return RevenueCatPurchaseFailed(
        PurchasesErrorHelper.getErrorCode(e).name,
        e.message ?? e.code,
      );
    } catch (e) {
      return RevenueCatPurchaseFailed('unknown', e.toString());
    }
  }
}
