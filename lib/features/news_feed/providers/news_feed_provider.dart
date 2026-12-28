import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/daily_brief/data/daily_brief_repository.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_feed_repository.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_local_cache.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum NewsLoadPhase { loading, loaded, failed, disabled }

/// Estado de un bloque de noticias: mientras recarga conserva lo que ya
/// tenía ([bundle]) para no parpadear.
class NewsScopeState {
  const NewsScopeState({
    this.phase = NewsLoadPhase.loading,
    this.bundle,
    this.searchGaveUp = false,
    this.newUrls = const {},
    this.pending,
  });

  final NewsLoadPhase phase;
  final NewsBundle? bundle;

  /// Se agotaron los reintentos con el servidor todavía buscando.
  final bool searchGaveUp;

  /// Las notas que llegaron después de la última visita (por URL): van
  /// primero y llevan "Nueva".
  final Set<String> newUrls;

  /// Lo nuevo que llegó mientras se leía una nota: espera acá para no mover
  /// lo que se está leyendo.
  final NewsBundle? pending;

  /// Porty sigue buscando noticias (y la app sigue preguntando).
  bool get searching => (bundle?.isSearching ?? false) && !searchGaveUp;

  bool get loaded => phase == NewsLoadPhase.loaded || bundle != null;
  bool get failed => phase == NewsLoadPhase.failed && bundle == null;
  bool get disabled => phase == NewsLoadPhase.disabled;

  NewsScopeState withPhase(NewsLoadPhase phase, {bool? searchGaveUp}) =>
      NewsScopeState(
        phase: phase,
        bundle: bundle,
        searchGaveUp: searchGaveUp ?? this.searchGaveUp,
        newUrls: newUrls,
        pending: pending,
      );
}

/// Carga un bloque de `daily-brief`. El repositorio lanza fallas tipadas y
/// acá se vuelven fases: `disabled` (interruptor o pieza apagada) y `failed`.
class NewsScopeNotifier extends StateNotifier<NewsScopeState> {
  NewsScopeNotifier(this._load, {NewsBundle? saved, Set<String>? newUrls})
    : super(NewsScopeState(bundle: saved, newUrls: newUrls ?? const {})) {
    load();
  }

  final Future<NewsBundle> Function() _load;
  var _epoch = 0;
  var _retries = 0;
  Timer? _retryTimer;

  /// Pide de nuevo el mismo scope (a mano: reintentar, volver a la pantalla).
  Future<void> load() {
    _retries = 0;
    return _fetch();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  /// Si el servidor dice `searching`, vuelve a pedir cada `retry_after_s`,
  /// hasta [NewsSearching.maxRetries] veces. Se corta al llegar resultado, al
  /// fallar o al liberarse el provider (el feed sigue aunque se salga de la
  /// pantalla: así las notas están al volver).
  void _scheduleRetry(NewsBundle bundle) {
    final searching = bundle.searching;
    if (searching == null) return;
    if (_retries >= NewsSearching.maxRetries) {
      state = state.withPhase(NewsLoadPhase.loaded, searchGaveUp: true);
      return;
    }
    _retries++;
    _retryTimer = Timer(searching.retryAfter, () {
      if (mounted) _fetch();
    });
  }

  Future<void> _fetch() async {
    _retryTimer?.cancel();
    final epoch = ++_epoch;
    state = state.withPhase(NewsLoadPhase.loading, searchGaveUp: false);
    try {
      final bundle = await _load();
      if (!mounted || epoch != _epoch) return;
      accept(bundle);
      _scheduleRetry(bundle);
    } on DailyBriefDisabled {
      if (!mounted || epoch != _epoch) return;
      state = const NewsScopeState(phase: NewsLoadPhase.disabled);
    } catch (_) {
      if (!mounted || epoch != _epoch) return;
      // Sin respuesta no hay reintento agendado: ya no está "buscando" (si
      // no, `refreshIfOlder` no volvería a pedir nunca).
      state = state.withPhase(NewsLoadPhase.failed, searchGaveUp: true);
    }
  }

  /// Llegó una respuesta buena.
  @protected
  void accept(NewsBundle bundle) =>
      state = NewsScopeState(phase: NewsLoadPhase.loaded, bundle: bundle);
}

/// El feed: arranca con lo último guardado en el teléfono, busca lo nuevo por
/// atrás y, si alguien está leyendo una nota, no le mueve nada: lo nuevo
/// espera en [NewsScopeState.pending] hasta que lo pide o sale.
class NewsFeedNotifier extends NewsScopeNotifier {
  factory NewsFeedNotifier({
    required Future<Map<String, Object?>> Function(String lang) fetch,
    required NewsLocalCache cache,
    required Set<String> Function() seen,
    required String Function() language,
    DateTime Function()? clock,
  }) {
    final now = clock ?? DateTime.now;
    final lang = language();
    var body = cache.readFeed(lang);
    var bodyLang = lang;
    final saved = body == null ? null : NewsBundle.parse(body);
    return NewsFeedNotifier._(
      () async {
        final asked = language();
        final next = mergeNewsFeed(
          asked == bodyLang ? body : null,
          await fetch(asked),
          now(),
        );
        body = next;
        bodyLang = asked;
        if (isKeepableNewsFeed(next)) {
          cache.writeFeed(asked, {...next}..remove('searching'));
        }
        return NewsBundle.parse(next);
      },
      seen,
      now,
      saved: saved,
      newUrls: saved == null ? null : _unseen(saved, seen()),
    );
  }

  NewsFeedNotifier._(
    super.load,
    this._seen,
    this._now, {
    super.saved,
    super.newUrls,
  });

  final Set<String> Function() _seen;
  final DateTime Function() _now;
  DateTime? _loadedAt;
  var _reading = false;

  static Set<String> _urls(NewsBundle? b) => {
    for (final a in b?.mine ?? const <NewsArticle>[]) a.url,
  };

  static Set<String> _unseen(NewsBundle b, Set<String> seen) =>
      _urls(b).difference(seen);

  /// Alguien está leyendo una nota (no la portada del feed).
  set reading(bool value) {
    if (_reading == value) return;
    _reading = value;
    if (!value) showPending();
  }

  /// Pide de nuevo si lo último bueno tiene más de [age] (o no hay).
  Future<void> refreshIfOlder(Duration age) async {
    if (state.phase == NewsLoadPhase.loading || state.searching) return;
    final at = _loadedAt;
    if (at != null &&
        state.phase == NewsLoadPhase.loaded &&
        _now().difference(at) < age) {
      return;
    }
    await load();
  }

  /// Muestra lo que esperaba.
  void showPending() {
    final next = state.pending;
    if (next != null) _show(next);
  }

  @override
  void accept(NewsBundle bundle) {
    _loadedAt = _now();
    final shown = state.bundle;
    final hold =
        _reading &&
        shown != null &&
        shown.mine.isNotEmpty &&
        !shown.isLocked &&
        !bundle.isLocked;
    if (!hold) return _show(bundle);
    state = NewsScopeState(
      phase: NewsLoadPhase.loaded,
      bundle: shown,
      newUrls: state.newUrls,
      pending: bundle,
    );
  }

  void _show(NewsBundle bundle) {
    final before = _urls(state.bundle);
    final fresh = _unseen(bundle, _seen());
    // Sin nada que no se haya mostrado, las que ya decían "Nueva" lo siguen
    // diciendo: si no, el orden cambiaría en la cara.
    final arrived = fresh.difference(before).isNotEmpty;
    state = NewsScopeState(
      phase: NewsLoadPhase.loaded,
      bundle: bundle,
      searchGaveUp: state.searchGaveUp,
      newUrls: {
        ...fresh,
        if (!arrived) ...state.newUrls.intersection(_urls(bundle)),
      },
    );
  }
}

/// El usuario de la sesión. Un provider aparte: el stream arranca vacío y sin
/// esto el feed se pediría dos veces al abrir.
final newsUserIdProvider = Provider<String?>((ref) {
  final fromStream = ref.watch(
    authSessionProvider.select((s) => s.valueOrNull?.user.id),
  );
  if (fromStream != null) return fromStream;
  try {
    return ref.read(supabaseAuthServiceProvider).currentSession?.user.id;
  } catch (_) {
    return null;
  }
});

String? _userId(Ref ref) => ref.watch(newsUserIdProvider);

/// La hora, para tests.
final newsClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Lo guardado en el teléfono, por usuario.
final newsLocalCacheProvider = Provider<NewsLocalCache>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {
    prefs = null;
  }
  final cache = NewsLocalCache(
    preferences: prefs,
    userId: _userId(ref),
    clock: ref.watch(newsClockProvider),
  );
  // Al cerrar sesión se borran los datos del usuario: un pedido que termina
  // después no los vuelve a escribir.
  ref.onDispose(cache.close);
  return cache;
});

/// El interruptor y las piezas (`daily_brief_status`), una vez por sesión.
final newsStatusProvider = FutureProvider<DailyBriefStatus>((ref) {
  _userId(ref);
  return ref.watch(newsFeedRepositoryProvider).status();
});

/// Lo tuyo, temas y videos. Uno por sesión de usuario, y vive aunque se salga
/// de la pestaña: se precarga antes de entrar (`NewsPreloader`) y se
/// actualiza por atrás.
final newsFeedProvider =
    StateNotifierProvider<NewsFeedNotifier, NewsScopeState>((ref) {
      _userId(ref);
      final repo = ref.watch(newsFeedRepositoryProvider);
      return NewsFeedNotifier(
        fetch: (lang) => repo.loadBody(NewsScope.feed, lang: lang),
        cache: ref.watch(newsLocalCacheProvider),
        seen: () => ref.read(newsSeenUrlsProvider),
        language: () => AppLanguage.code,
        clock: ref.watch(newsClockProvider),
      );
    });

/// La precarga ya arrancó: recién ahí el punto de la pestaña mira el feed
/// (antes lo pediría al construir la barra, compitiendo con la Home).
final newsPreloadedProvider = StateProvider<bool>((_) => false);

/// Hay notas de lo tuyo que el usuario todavía no vio.
final newsHasUnseenProvider = Provider<bool>((ref) {
  if (!ref.watch(newsPreloadedProvider)) return false;
  final state = ref.watch(newsFeedProvider);
  final seen = ref.watch(newsSeenUrlsProvider);
  return [
    ...?state.bundle?.mine,
    ...?state.pending?.mine,
  ].any((a) => !seen.contains(a.url));
});

/// "Mercado hoy".
final marketTodayProvider =
    StateNotifierProvider<NewsScopeNotifier, NewsScopeState>((ref) {
      _userId(ref);
      final repo = ref.watch(newsFeedRepositoryProvider);
      return NewsScopeNotifier(() => repo.load(NewsScope.market));
    });

/// El detalle de un tema (por `topic_id`).
final newsTopicProvider = StateNotifierProvider.autoDispose
    .family<NewsScopeNotifier, NewsScopeState, String>((ref, topicId) {
      final repo = ref.watch(newsFeedRepositoryProvider);
      return NewsScopeNotifier(
        () => repo.load(NewsScope.topic, topicId: topicId),
      );
    });
