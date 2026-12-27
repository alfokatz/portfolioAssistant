import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AiConsent {
  /// Todavía no se le preguntó: la Home le ofrece decidir.
  undecided,
  granted,

  /// Dijo "Ahora no" o lo sacó en Ajustes. La Home no insiste; el chat
  /// vuelve a preguntar solo si el usuario manda una pregunta.
  declined;

  bool get isGranted => this == AiConsent.granted;
}

/// El permiso del usuario para mandarle sus datos a OpenAI (App Store
/// Review Guideline 5.1.2(i)). Sin él, la app no llama al modelo con datos
/// suyos: ni el chat, ni el brief del día, ni el informe semanal, ni el
/// resumen de una charla.
///
/// Se guarda por usuario y en el dispositivo: en un teléfono compartido, el
/// permiso de uno no vale para el otro. Falla cerrado: sin sesión, sin
/// preferencias legibles o con otra versión del texto, no hay permiso.
class AiConsentNotifier extends StateNotifier<AiConsent> {
  AiConsentNotifier({required String? userId, SharedPreferences? preferences})
    : _userId = userId,
      _prefs = preferences,
      super(_read(userId, preferences));

  final String? _userId;
  final SharedPreferences? _prefs;

  /// Si cambia lo que se manda o a quién, se sube: vuelve a preguntar.
  static const version = 1;

  static String keyFor(String userId) => 'ai_consent_v${version}_$userId';

  static AiConsent _read(String? userId, SharedPreferences? prefs) {
    if (userId == null || prefs == null) return AiConsent.undecided;
    try {
      return AiConsent.values.asNameMap()[prefs.getString(keyFor(userId))] ??
          AiConsent.undecided;
    } catch (_) {
      return AiConsent.undecided;
    }
  }

  bool get isGranted => mounted && state.isGranted;

  Future<void> grant() => _set(AiConsent.granted);

  Future<void> decline() => _set(AiConsent.declined);

  Future<void> _set(AiConsent value) async {
    final userId = _userId;
    if (userId == null) return;
    state = value;
    try {
      await _prefs?.setString(keyFor(userId), value.name);
    } catch (e) {
      debugPrint('[AiConsent] no se pudo guardar: $e');
    }
  }
}

/// Uno por sesión de usuario: se recrea al cambiar de cuenta.
final aiConsentProvider = StateNotifierProvider<AiConsentNotifier, AiConsent>((
  ref,
) {
  ref.watch(authSessionProvider.select((s) => s.valueOrNull?.user.id));
  return AiConsentNotifier(
    userId: ref.read(supabaseAuthServiceProvider).currentUser?.id,
    preferences: ref.watch(sharedPreferencesProvider),
  );
});
