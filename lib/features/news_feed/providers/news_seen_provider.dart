import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lo último de Noticias que el usuario vio (la marca de su brief), guardado
/// por usuario en el dispositivo: otra cuenta nunca ve el estado de ésta.
///
/// Alimenta el punto de la pestaña Noticias: hay brief de un día que todavía
/// no abrió, o notas de lo tuyo que no vio ([newsSeenUrlsProvider]).
class NewsSeenNotifier extends StateNotifier<String?> {
  NewsSeenNotifier({required SharedPreferences? preferences, String? userId})
    : _prefs = preferences,
      _key = userId == null ? null : 'news_seen_$userId',
      super(null) {
    final key = _key;
    if (key != null) {
      try {
        state = _prefs?.getString(key);
      } catch (_) {}
    }
  }

  final SharedPreferences? _prefs;
  final String? _key;

  /// La marca del brief de un día.
  static String markerFor(String briefDay) => 'brief:$briefDay';

  /// Vio [marker] (abrió Noticias o el brief de ese día).
  void markSeen(String marker) {
    if (state == marker) return;
    state = marker;
    final key = _key;
    if (key == null) return;
    try {
      _prefs?.setString(key, marker);
    } catch (_) {}
  }
}

final newsSeenProvider = StateNotifierProvider<NewsSeenNotifier, String?>((
  ref,
) {
  final uid = ref.watch(
    authSessionProvider.select((s) => s.valueOrNull?.user.id),
  );
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {
    prefs = null;
  }
  return NewsSeenNotifier(preferences: prefs, userId: uid);
});

/// Las notas de lo tuyo que ya vio (por URL), por usuario en el dispositivo.
/// La clave no dice `_seen` a propósito: las URLs delatan qué activos tiene,
/// así que se borran al cerrar sesión (`SessionScope.clearUserData`).
class NewsSeenUrlsNotifier extends StateNotifier<Set<String>> {
  NewsSeenUrlsNotifier({
    required SharedPreferences? preferences,
    String? userId,
  }) : _prefs = preferences,
       _key = userId == null ? null : 'news_read_urls_$userId',
       super(const {}) {
    final key = _key;
    if (key != null) {
      try {
        state = {...?_prefs?.getStringList(key)};
      } catch (_) {}
    }
  }

  final SharedPreferences? _prefs;
  final String? _key;

  /// Las más viejas se olvidan: el feed es de 48 h y trae pocas por activo.
  static const maxUrls = 300;

  void markSeen(Iterable<String> urls) {
    final added = [
      for (final u in urls)
        if (!state.contains(u)) u,
    ];
    if (added.isEmpty) return;
    final all = [...state, ...added];
    state = {...all.length > maxUrls ? all.sublist(all.length - maxUrls) : all};
    final key = _key;
    if (key == null) return;
    try {
      _prefs?.setStringList(key, state.toList());
    } catch (_) {}
  }
}

final newsSeenUrlsProvider =
    StateNotifierProvider<NewsSeenUrlsNotifier, Set<String>>((ref) {
      SharedPreferences? prefs;
      try {
        prefs = ref.watch(sharedPreferencesProvider);
      } catch (_) {
        prefs = null;
      }
      return NewsSeenUrlsNotifier(
        preferences: prefs,
        userId: ref.watch(newsUserIdProvider),
      );
    });

/// La marca de lo más nuevo que hay (el brief de hoy, ya listo), o `null`.
final newsLatestMarkerProvider = Provider<String?>((ref) {
  final brief = ref.watch(
    dailyBriefControllerProvider.select(
      (s) => s.phase == DailyBriefPhase.ready ? s.brief?.day : null,
    ),
  );
  return brief == null ? null : NewsSeenNotifier.markerFor(brief);
});

/// ¿Hay algo nuevo sin ver en Noticias? Solo con la pestaña disponible.
final newsBadgeProvider = Provider<bool>((ref) {
  if (!ref.watch(newsFeedAvailableProvider)) return false;
  if (ref.watch(newsHasUnseenProvider)) return true;
  final latest = ref.watch(newsLatestMarkerProvider);
  if (latest == null) return false;
  return ref.watch(newsSeenProvider) != latest;
});
