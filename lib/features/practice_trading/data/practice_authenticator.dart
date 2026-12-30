import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

enum PracticeAuthResult {
  confirmed,

  /// Canceló o no lo reconoció: no se manda nada.
  denied,

  /// El teléfono no tiene Face ID, huella ni código: se confirma con una
  /// hoja (aceptable solo porque el dinero es virtual).
  unavailable,
}

/// Face ID, huella o código del teléfono antes de mandar una orden. Evita un
/// toque sin querer o un teléfono prestado; las validaciones de verdad las
/// hace el servidor.
abstract class PracticeAuthenticator {
  Future<PracticeAuthResult> authenticate();
}

class DevicePracticeAuthenticator implements PracticeAuthenticator {
  DevicePracticeAuthenticator([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<PracticeAuthResult> authenticate() async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'practice_auth_reason'.tr(),
        authMessages: [
          AndroidAuthMessages(
            signInTitle: 'practice_auth_title'.tr(),
            signInHint: '',
            cancelButton: 'cancel'.tr(),
          ),
        ],
      );
      return ok ? PracticeAuthResult.confirmed : PracticeAuthResult.denied;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode
            .noBiometricHardware => PracticeAuthResult.unavailable,
        _ => PracticeAuthResult.denied,
      };
    } on MissingPluginException {
      // Web: no hay bloqueo del teléfono.
      return PracticeAuthResult.unavailable;
    } catch (_) {
      return PracticeAuthResult.denied;
    }
  }
}

final practiceAuthenticatorProvider = Provider<PracticeAuthenticator>(
  (ref) => DevicePracticeAuthenticator(),
);
