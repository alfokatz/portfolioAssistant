import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

enum TradingAuthResult {
  confirmed,

  /// Canceló o no lo reconoció: no se manda nada.
  denied,

  /// El teléfono no tiene Face ID, huella ni código. Con plata real no se
  /// opera así; en la demo se confirma con una hoja.
  unavailable,
}

/// Face ID, huella o código del teléfono antes de mandar una orden. Evita un
/// toque sin querer o un teléfono prestado; las validaciones de verdad las
/// hace el servidor.
abstract class TradingAuthenticator {
  Future<TradingAuthResult> authenticate();
}

class DeviceTradingAuthenticator implements TradingAuthenticator {
  DeviceTradingAuthenticator([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<TradingAuthResult> authenticate() async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'trading_auth_reason'.tr(),
        authMessages: [
          AndroidAuthMessages(
            signInTitle: 'trading_auth_title'.tr(),
            signInHint: '',
            cancelButton: 'cancel'.tr(),
          ),
        ],
      );
      return ok ? TradingAuthResult.confirmed : TradingAuthResult.denied;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode
            .noBiometricHardware => TradingAuthResult.unavailable,
        _ => TradingAuthResult.denied,
      };
    } on MissingPluginException {
      // Web: no hay bloqueo del teléfono.
      return TradingAuthResult.unavailable;
    } catch (_) {
      return TradingAuthResult.denied;
    }
  }
}

final tradingAuthenticatorProvider = Provider<TradingAuthenticator>(
  (ref) => DeviceTradingAuthenticator(),
);
