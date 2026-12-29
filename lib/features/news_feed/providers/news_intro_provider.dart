import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ¿Ya pasó por la presentación de Noticias? Por usuario, en el teléfono.
/// Donde no se puede recordar (sin sesión o sin preferencias) cuenta como
/// vista: mejor no mostrarla que repetirla en cada visita.
class NewsIntroSeenNotifier extends StateNotifier<bool> {
  NewsIntroSeenNotifier({
    required SharedPreferences? preferences,
    String? userId,
  }) : _prefs = preferences,
       _key = userId == null ? null : 'news_intro_seen_$userId',
       super(true) {
    final key = _key;
    if (key == null || _prefs == null) return;
    try {
      state = _prefs.getBool(key) ?? false;
    } catch (_) {}
  }

  final SharedPreferences? _prefs;
  final String? _key;

  void markSeen() {
    if (state) return;
    state = true;
    final key = _key;
    if (key == null) return;
    try {
      _prefs?.setBool(key, true);
    } catch (_) {}
  }
}

final newsIntroSeenProvider =
    StateNotifierProvider<NewsIntroSeenNotifier, bool>((ref) {
      SharedPreferences? prefs;
      try {
        prefs = ref.watch(sharedPreferencesProvider);
      } catch (_) {
        prefs = null;
      }
      return NewsIntroSeenNotifier(
        preferences: prefs,
        userId: ref.watch(newsUserIdProvider),
      );
    });
