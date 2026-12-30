import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_day_move.dart';
import 'package:portfolio_assistant/features/home_widget/data/home_widget_store.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_background_refresh.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_chart_loader.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_counts_client.dart';
import 'package:portfolio_assistant/features/assistant/services/company_brand_loader.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_brand_cache.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_feed_cache.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_news_notes.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_feed_news_repository.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_items_cache.dart';
import 'package:portfolio_assistant/features/home_widget/data/widget_items_repository.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_insight_copy.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_feed_order.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_items_selector.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_portfolio_facts.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_questions.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_snapshot.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_snapshot_builder.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_texts.dart';
import 'package:portfolio_assistant/features/home_widget/providers/widget_settings_provider.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/investor_profile/providers/investor_profile_provider.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_feed_repository.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insight.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/assistant/data/market/earnings_fetcher.dart'
    show EarningsSource;
import 'package:portfolio_assistant/features/assistant/data/market/news_provider.dart';
import 'package:portfolio_assistant/features/assistant/data/market/sec_market_fetchers.dart';
import 'package:portfolio_assistant/infraestructure/repositories/gdelt_headlines_repository_impl.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session;

/// Lo último bueno que se sabe de la cartera, listo para (re)escribir el
/// snapshot sin red (cambio de idioma o del ajuste de montos).
sealed class _Known {
  const _Known();
}

class _KnownEmpty extends _Known {
  const _KnownEmpty();
}

class _KnownReady extends _Known {
  const _KnownReady({
    required this.totalValue,
    required this.move,
    required this.dataAsOf,
    this.holdings = const [],
    this.facts = const [],
    this.chart,
  });

  final double totalValue;
  final PortfolioDayMove move;
  final DateTime dataAsOf;

  /// Las posiciones por ticker (para elegir las novedades).
  final List<WidgetHolding> holdings;

  /// Valor y variación del último día por ticker (mover y biggest).
  final List<WidgetPositionFact> facts;

  /// La forma del día (o de los últimos días); `null` si no hay datos.
  final WidgetChart? chart;
}

/// Lo que solo tiene la app abierta (avisos de la Home, meta, desvío del
/// plan, perfil): alimenta el feed y se guarda en `widget_feed_cache_v1`
/// para el refresco de fondo.
class WidgetFeedExtras {
  const WidgetFeedExtras({
    this.insights = const [],
    this.goalLabel,
    this.driftTicker,
    this.profileRisk,
  });

  final List<WidgetInsightInput> insights;
  final String? goalLabel;

  /// `null` = sin desvío; `''` = desvío sin ticker.
  final String? driftTicker;
  final String? profileRisk;
}

/// Mantiene al día el snapshot que lee el widget de la pantalla de inicio
/// (ver docs/specs/home-widget-tech.md §3.3). Escribe con un debounce de
/// 500 ms y nunca rompe ni demora nada de la app: cualquier error se traga.
class HomeWidgetSyncController {
  HomeWidgetSyncController({
    required this.store,
    required this.prefs,
    required this.events,
    required this.scheduler,
    required this.loadTexts,
    required this.loadCandles,
    this.loadIntraday,
    required this.currentUserId,
    required this.amountsHidden,
    required String initialLang,
    this.items,
    this.newsV2Enabled,
    this.currentTier,
    this.teasersEnabled,
    this.feedExtras,
    this.brandLoader,
    DateTime Function()? now,
    this.debounce = const Duration(milliseconds: 500),
  }) : _lang = AppLanguage.normalize(initialLang),
       _now = now ?? DateTime.now;

  final HomeWidgetStore store;
  final SharedPreferences prefs;
  final ProductEvents events;
  final WidgetBackgroundScheduler scheduler;
  final Future<WidgetTexts> Function(String lang) loadTexts;
  final Future<List<PriceCandle>> Function(String ticker) loadCandles;

  /// Velas intradía (5 min) para el gráfico del día; `null` = sin intradía.
  final Future<List<PriceCandle>> Function(String ticker)? loadIntraday;
  final String? Function() currentUserId;
  final bool Function() amountsHidden;

  /// Novedades (opcional: sin esto el widget es el de la v1).
  final WidgetItemsRepository? items;

  /// `news_provider == v2`. Con otro valor el widget no trae nada.
  final Future<bool> Function()? newsV2Enabled;

  /// El plan, o `null` si todavía no cargó.
  final SubscriptionTier? Function()? currentTier;

  /// Interruptor remoto de los avisos de esta plataforma.
  final Future<bool> Function()? teasersEnabled;

  /// Avisos, meta, desvío y perfil de la app abierta (opcional).
  final WidgetFeedExtras Function()? feedExtras;

  /// Nombres y logos de lo que nombra el widget (opcional: sin esto, tickers).
  final WidgetBrandLoader? brandLoader;
  final Duration debounce;
  final DateTime Function() _now;

  String _lang;
  _Known? _known;

  /// Ya se escribió un snapshot `ready` en esta sesión.
  bool _wroteReady = false;
  Timer? _timer;
  Future<void> Function()? _pendingHome;
  Future<void> _queue = Future.value();

  /// Sube al cerrar sesión: lo que estaba en vuelo de la sesión anterior no
  /// escribe (no resucita datos de otra cuenta).
  int _epoch = 0;
  bool _disposed = false;

  /// La búsqueda de novedades en curso. Va FUERA de [_queue]: puede tardar
  /// (red, búsqueda del servidor) y no puede demorar la escritura del widget.
  Future<void>? _refreshing;
  bool _refreshAgain = false;

  /// Lo que decían las noticias del último widget escrito.
  Map<String, String> _writtenNotes = const {};

  // Disparadores ------------------------------------------------------------

  /// La Home cambió. Solo cuenta lo que llegó bien: no escribe con la carga
  /// fallida (se queda el último bueno) ni con el caché (no pisa datos de un
  /// refresco de fondo más nuevos).
  void onHome(HomeState? previous, HomeState next) {
    _log(
      'home: loading=${next.loading} cache=${next.fromCache} '
      'error=${next.quoteError != null} '
      'positions=${next.summary?.valuations.length} wroteReady=$_wroteReady',
    );
    if (next.loading) return;
    final summary = next.summary;
    if (summary == null) return;
    // El caché o una carga con error no pisan un snapshot bueno de esta
    // sesión (puede haber uno más nuevo del refresco de fondo). Pero si en
    // esta sesión todavía no se escribió la cartera, lo guardado es mejor
    // que dejar el widget en "cargá tu cartera" o sin datos.
    final degraded = next.fromCache || next.quoteError != null;
    if (degraded && (_wroteReady || summary.valuations.isEmpty)) {
      _log('home: skipped (cache or error)');
      return;
    }
    if (previous != null &&
        identical(previous.summary, summary) &&
        identical(previous.history, next.history) &&
        !previous.fromCache &&
        previous.quoteError == null) {
      return;
    }
    final epoch = _epoch;
    final history = next.history;
    final dataAsOf = _now();
    _timer?.cancel();
    _pendingHome = () => _captureHome(epoch, summary, history, dataAsOf);
    _timer = Timer(debounce, _fireHome);
  }

  void _fireHome() {
    final job = _pendingHome;
    _pendingHome = null;
    if (job != null) _enqueue(job);
  }

  /// "Ocultar posiciones en el widget" cambió: reescribe en el acto, sin red.
  /// Si todavía no hay datos buenos de esta sesión (arranque sin red o con
  /// la Home desde el caché), igual saca los montos del snapshot guardado.
  void onHiddenChanged() => _enqueue(() async {
    if (_known == null) {
      if (amountsHidden()) await store.scrubStoredPositions();
      return;
    }
    await _publish();
  });

  /// Cambió un insumo del feed (avisos de la Home, metas, desvío del plan o
  /// perfil): reescribe desde lo último conocido, sin red.
  void onFeedInputsChanged() => _enqueue(_publish);

  /// El plan cargó o cambió: vuelve a elegir las novedades (el repositorio
  /// pide de nuevo porque cambió el plan).
  void onTierChanged() => _enqueue(_publish);

  /// El idioma de la app. Idempotente: se puede llamar en cada build.
  void onLanguage(String languageCode) {
    final lang = AppLanguage.normalize(languageCode);
    if (lang == _lang) return;
    _lang = lang;
    _enqueue(_publish);
  }

  /// Cerrar sesión (o borrar la cuenta, que termina en signOut): primero el
  /// uid, después el snapshot `signed_out`. El JSON entero se reemplaza.
  void onSignedOut() {
    _epoch++;
    _wroteReady = false;
    _timer?.cancel();
    _pendingHome = null;
    _known = null;
    _enqueue(() async {
      await prefs.remove(WidgetPrefsKeys.ownerUid);
      for (final key in WidgetPrefsKeys.promptKeys) {
        await prefs.remove(key);
      }
      await WidgetItemsCache(prefs).clear();
      await store.clearRenderLog();
      await store.clearCursor();
      final texts = await loadTexts(_lang);
      await store.writeSnapshot(
        WidgetSnapshotBuilder.signedOut(lang: _lang, now: _now(), texts: texts),
      );
      await scheduler.cancel();
    });
  }

  /// Al arrancar: qué widgets hay instalados. Loguea solo si cambió respecto
  /// de lo último guardado, y deja el refresco de fondo acorde.
  Future<void> reportPresence() async {
    try {
      final sizes = await store.installedSizes();
      final stored = prefs.getStringList(WidgetPrefsKeys.presence) ?? const [];
      if (!listEquals(sizes, stored)) {
        events.log(ProductEvent.widgetPresence, {
          'platform': store.platform,
          'sizes': sizes,
        });
        await prefs.setStringList(WidgetPrefsKeys.presence, sizes);
      }
      if (sizes.isEmpty) await scheduler.cancel();
    } catch (_) {}
  }

  /// Al abrir: loguea una vez por tamaño lo que el nativo dibujó desde la
  /// última vez (aproximación de impresiones; nunca ticker ni titular).
  Future<void> reportItemsRendered({SubscriptionTier? tier}) async {
    try {
      final log = await store.readRenderLog();
      if (log == null) return;
      final lastLogged = prefs.getInt(WidgetItemsCache.renderLoggedKey) ?? 0;
      var newest = lastLogged;
      for (final size in const ['small', 'medium', 'large']) {
        final entry = log[size];
        if (entry is! Map) continue;
        final at = entry['at'];
        if (at is! int || at <= lastLogged) continue;
        if (at > newest) newest = at;
        final teaser = entry['teaser'];
        final kinds = entry['kinds'] is Map ? entry['kinds'] as Map : const {};
        int count(String kind) {
          final v = kinds[kind] ?? entry[kind];
          return v is int ? v : 0;
        }

        final line = entry['line'];
        final shownKind = entry['shown_kind'];
        final shownPrio = entry['shown_prio'];
        final live = entry['live'];
        events.log(ProductEvent.widgetItemsRendered, {
          'size': size,
          'news_count': count('news'),
          'earnings_count': count('earnings'),
          'insight_count': count('insight'),
          'mover_count': count('mover'),
          'biggest_count': count('biggest'),
          'live_count': live is int ? live : 0,
          'teaser': teaser == 'news' || teaser == 'earnings' ? teaser : 'none',
          if (size == 'small')
            'line_kind': _renderLines.contains(line) ? line : 'none',
          if (size == 'medium') ...{
            'shown_kind':
                WidgetFeedKind.fromWire(
                  shownKind is String ? shownKind : null,
                )?.wire,
            'shown_prio': shownPrio is int ? shownPrio : null,
          },
          'tier': (tier ?? currentTier?.call())?.name,
          'positions_hidden': amountsHidden(),
          'platform': store.platform,
        });
      }
      if (newest > lastLogged) {
        await prefs.setInt(WidgetItemsCache.renderLoggedKey, newest);
      }
      await _reportFeedAdvanced(log);
    } catch (_) {}
  }

  static const _renderLines = {
    'dated',
    'insight',
    'chart',
    'hidden_count',
    'none',
  };

  /// Clave privada: hasta qué `next_taps` del mediano ya se registró.
  @visibleForTesting
  static const nextTapsLoggedKey = 'widget_next_taps_logged';

  /// Los toques de "siguiente" no abren la app: el nativo los cuenta en el
  /// render log y acá se registra la diferencia desde la última vez.
  Future<void> _reportFeedAdvanced(Map<String, Object?> log) async {
    final medium = log['medium'];
    final taps = medium is Map ? medium['next_taps'] : null;
    if (taps is! int) return;
    final logged = prefs.getInt(nextTapsLoggedKey) ?? 0;
    // El contador volvió a cero (reinstalación, otro widget): se reancla.
    if (taps < logged) {
      await prefs.setInt(nextTapsLoggedKey, taps);
      return;
    }
    if (taps == logged) return;
    events.log(ProductEvent.widgetFeedAdvanced, {
      'platform': store.platform,
      'size': 'medium',
      'taps': taps - logged,
    });
    await prefs.setInt(nextTapsLoggedKey, taps);
  }

  /// La app se va a segundo plano: lo que esperaba el debounce se escribe
  /// ya. Si no, iOS suspende la app antes de los 500 ms y el widget queda
  /// con lo anterior (p. ej. "cargá tu cartera" después de cargarla).
  ///
  /// Y si mientras estuvo abierta llegaron resúmenes de las noticias que
  /// muestra el widget, también.
  void onAppBackground() {
    if (_pendingHome == null) {
      final uid = currentUserId();
      final entry = _storedItems();
      if (_known is _KnownReady && uid != null && entry != null) {
        if (!mapEquals(_newsNotes(uid, entry), _writtenNotes)) {
          _enqueue(_write);
        }
      }
      return;
    }
    _timer?.cancel();
    _fireHome();
  }

  /// La app vuelve: reescribe con lo último conocido, por si una escritura
  /// quedó cortada en segundo plano (y para que "hace X" arranque de cero).
  void onAppResumed() {
    if (_known == null || _pendingHome != null) return;
    _enqueue(_publish);
  }

  /// Escribe ya lo que esté pendiente (tests).
  @visibleForTesting
  Future<void> flush() async {
    _timer?.cancel();
    _fireHome();
    await _queue;
    while (_refreshing != null) {
      await _refreshing;
      await _queue;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }

  // Escritura ----------------------------------------------------------------

  /// Diagnóstico, solo en desarrollo: qué recibe y qué escribe el widget.
  static void _log(String message) {
    if (kDebugMode) debugPrint('[home_widget] $message');
  }

  void _enqueue(Future<void> Function() job) {
    if (_disposed) return;
    _queue = _queue.then((_) async {
      try {
        await job();
      } catch (e, st) {
        // Un widget desactualizado no le cuesta nada al usuario, pero en
        // desarrollo se tiene que ver por qué no se escribió.
        if (kDebugMode) debugPrint('[home_widget] sync failed: $e\n$st');
      }
    });
  }

  Future<void> _captureHome(
    int epoch,
    PortfolioSummary summary,
    List<PortfolioHistoryPoint> history,
    DateTime dataAsOf,
  ) async {
    if (epoch != _epoch) return;
    _log('capture: ${summary.valuations.length} positions');
    if (summary.valuations.isEmpty) {
      _known = const _KnownEmpty();
      await prefs.remove(WidgetPrefsKeys.ownerUid);
      await _publish();
      return;
    }
    try {
      final lots = summary.lots.isNotEmpty ? summary.lots : summary.valuations;
      final positions = [for (final v in lots) v.position];
      final candles = await _candlesFor(positions);
      if (epoch != _epoch) return;
      final move = PortfolioDayMove.compute(
        history: history,
        positions: positions,
        candlesByTicker: candles,
        now: _now(),
      );
      final chart = await loadWidgetChart(
        positions: positions,
        dailyCandles: candles,
        movePercent: move.percent,
        dailyValues: [for (final p in history) p.totalValue],
        loadIntraday: loadIntraday,
      );
      if (epoch != _epoch) return;
      _known = _KnownReady(
        chart: chart,
        holdings: _holdingsOf(summary),
        facts: [
          for (final v in summary.valuations)
            WidgetPositionFact(
              ticker: v.position.ticker,
              marketValue: v.marketValue,
              dayPct: WidgetPortfolioFacts.dayPct(
                candles[v.position.ticker] ?? const [],
              ),
            ),
        ],
        totalValue: summary.totalValue,
        move: move,
        dataAsOf: dataAsOf,
      );
    } catch (e, st) {
      // Con posiciones, el widget nunca vuelve a "Cargá tu cartera": si falla
      // el detalle (velas, gráfico, datos por ticker), queda la variación del
      // día de la Home y con qué posiciones buscar novedades.
      if (kDebugMode) debugPrint('[home_widget] capture failed: $e\n$st');
      if (epoch != _epoch) return;
      _known = _KnownReady(
        holdings: _holdingsOf(summary),
        facts: [
          for (final v in summary.valuations)
            WidgetPositionFact(
              ticker: v.position.ticker,
              marketValue: v.marketValue,
            ),
        ],
        totalValue: summary.totalValue,
        move: PortfolioDayMove.compute(history: history, now: _now()),
        dataAsOf: dataAsOf,
      );
    }
    final uid = currentUserId();
    if (uid != null) await prefs.setString(WidgetPrefsKeys.ownerUid, uid);
    await _publish();
  }

  static List<WidgetHolding> _holdingsOf(PortfolioSummary summary) => [
    for (final v in summary.valuations)
      WidgetHolding(
        ticker: v.position.ticker,
        marketValue: v.marketValue,
        isCrypto: v.position.source.isBinance,
      ),
  ];

  /// Las velas salen del caché de Yahoo que la Home ya llenó. Un ticker que
  /// falla queda afuera y el "mayor aporte" pasa a `null`.
  Future<Map<String, List<PriceCandle>>> _candlesFor(
    List<Position> positions,
  ) async {
    final candles = <String, List<PriceCandle>>{};
    for (final ticker in {for (final p in positions) p.ticker}) {
      try {
        candles[ticker] = await loadCandles(ticker);
      } catch (_) {}
    }
    return candles;
  }

  /// Escribe YA con las novedades guardadas y después busca las nuevas: si el
  /// usuario sale de la app enseguida, el widget ya quedó al día.
  Future<void> _publish() async {
    await _write();
    if (_known is _KnownReady) _startItemsRefresh();
  }

  void _startItemsRefresh() {
    if (_disposed || (items == null && brandLoader == null)) return;
    if (_refreshing != null) {
      _refreshAgain = true;
      return;
    }
    _refreshing = _refreshItems().whenComplete(() {
      _refreshing = null;
      if (!_refreshAgain) return;
      _refreshAgain = false;
      if (_known is _KnownReady) _startItemsRefresh();
    });
  }

  /// Trae las novedades y, si la caché cambió, reescribe el widget.
  Future<void> _refreshItems() async {
    final known = _known;
    final repo = items;
    if (known is! _KnownReady) return;
    final epoch = _epoch;
    if (repo == null) return _refreshBrands(known, epoch);
    try {
      final before = prefs.getString(WidgetItemsCache.key);
      await _fetchItems(known, _now());
      if (epoch != _epoch) {
        // Se cerró sesión mientras tanto: lo traído era de la otra cuenta.
        await repo.cache.clearItems();
        return;
      }
      if (prefs.getString(WidgetItemsCache.key) != before) _enqueue(_write);
    } catch (e, st) {
      if (kDebugMode) debugPrint('[home_widget] items failed: $e\n$st');
    }
    await _refreshBrands(known, epoch);
  }

  /// Los nombres y logos que faltan de lo que el widget puede nombrar.
  Future<void> _refreshBrands(_KnownReady known, int epoch) async {
    final loader = brandLoader;
    if (loader == null || epoch != _epoch) return;
    try {
      final cache = WidgetBrandCache(prefs);
      final missing = cache.missing([
        if (WidgetPortfolioFacts.mover(known.facts) case final m?) m.ticker,
        for (final i in _storedItems()?.items ?? const <WidgetCachedItem>[])
          i.ticker,
        for (final i in feedExtras?.call().insights ?? const [])
          if (i.ticker case final String ticker?) ticker,
      ], _now());
      if (missing.isEmpty) return;
      final found = await loader.load(missing);
      if (epoch != _epoch || found.isEmpty) return;
      await cache.write(found, _now());
      _enqueue(_write);
    } catch (e, st) {
      if (kDebugMode) debugPrint('[home_widget] brands failed: $e\n$st');
    }
  }

  /// Qué pasó en cada noticia guardada, en el idioma del widget.
  Map<String, String> _newsNotes(String uid, WidgetItemsCacheEntry? entry) =>
      widgetNewsNotes(
        prefs: prefs,
        uid: uid,
        lang: _lang,
        entry: entry,
        now: _now,
      );

  Future<void> _write() async {
    final known = _known;
    if (known == null) return;
    final epoch = _epoch;
    final lang = _lang;
    final texts = await loadTexts(lang);
    if (epoch != _epoch) return;
    final now = _now();
    WidgetSnapshot snapshot;
    Future<void> Function()? afterWrite;
    if (known is _KnownReady) {
      try {
        final entry = _storedItems();
        final uid = currentUserId();
        final tier = currentTier?.call() ?? SubscriptionTier.free;
        final extras = feedExtras?.call() ?? const WidgetFeedExtras();
        final hidden = amountsHidden();
        final feedCache = WidgetFeedCache(prefs);
        final biggest = WidgetPortfolioFacts.biggest(known.facts);
        final notes =
            uid == null ? const <String, String>{} : _newsNotes(uid, entry);
        _writtenNotes = notes;
        final built = WidgetSnapshotBuilder.readyBuild(
          move: known.move,
          chart: known.chart,
          positionsHidden: hidden,
          brands: WidgetBrandCache(prefs).read(),
          newsNotes: notes,
          lang: lang,
          now: now,
          dataAsOf: known.dataAsOf,
          texts: texts,
          tier: tier,
          platform: _platform,
          selection: entry?.selection(now),
          planUntil: entry?.planUntil,
          insights: extras.insights,
          mover: WidgetPortfolioFacts.mover(known.facts),
          biggest: biggest,
          questionContext: WidgetQuestionContext(
            tier: tier,
            goalLabel: extras.goalLabel,
            hasDrift: extras.driftTicker != null,
            driftTicker: extras.driftTicker,
            biggestTicker: biggest?.ticker,
            profileRisk: extras.profileRisk,
          ),
          feedState:
              uid == null
                  ? const WidgetFeedState()
                  : feedCache.readState(uid: uid),
        );
        snapshot = built.snapshot;
        afterWrite = () async {
          if (uid == null) return;
          // Lo que el refresco de fondo y el toque de una pregunta necesitan.
          // Va después de escribir el widget: si falla, el widget ya está.
          try {
            await feedCache.write(
              WidgetFeedCacheEntry(
                uid: uid,
                writtenAt: now,
                insights: extras.insights,
                goalLabel: extras.goalLabel,
                driftTicker: extras.driftTicker,
                profileRisk: extras.profileRisk,
                biggest: biggest,
                questions: feedCache.read(uid: uid)?.questions ?? const {},
              ),
            );
            await feedCache.rememberQuestions(
              uid: uid,
              drafts: built.questionDrafts,
              hidden: hidden,
              now: now,
            );
            // Con posiciones ocultas no hay ids en el JSON: no se toca el estado.
            if (!hidden) {
              await feedCache.writeState(uid: uid, state: built.feedState);
            }
          } catch (e, st) {
            if (kDebugMode) debugPrint('[home_widget] feed cache: $e\n$st');
          }
        };
      } catch (e, st) {
        // Si el armado completo falla (novedades, preguntas, caché), el
        // widget igual muestra la cartera: nunca se queda en un estado viejo
        // como "Cargá tu cartera" teniendo posiciones.
        if (kDebugMode) debugPrint('[home_widget] full build failed: $e\n$st');
        if (epoch != _epoch) return;
        final hidden = amountsHidden();
        final built = WidgetSnapshotBuilder.readyBuild(
          move: known.move,
          chart: known.chart,
          positionsHidden: hidden,
          lang: lang,
          now: now,
          dataAsOf: known.dataAsOf,
          texts: texts,
          platform: _platform,
          mover: WidgetPortfolioFacts.mover(known.facts),
          biggest: WidgetPortfolioFacts.biggest(known.facts),
        );
        snapshot = built.snapshot;
        // Sus preguntas también se tienen que poder tocar.
        afterWrite = () async {
          final uid = currentUserId();
          if (uid == null) return;
          final feedCache = WidgetFeedCache(prefs);
          if (feedCache.read(uid: uid) == null) {
            await feedCache.write(
              WidgetFeedCacheEntry(uid: uid, writtenAt: now),
            );
          }
          await feedCache.rememberQuestions(
            uid: uid,
            drafts: built.questionDrafts,
            hidden: hidden,
            now: now,
          );
        };
      }
    } else {
      snapshot = WidgetSnapshotBuilder.noPortfolio(
        lang: lang,
        now: now,
        texts: texts,
      );
    }
    await prefs.setString(WidgetPrefsKeys.lang, lang);
    await store.writeSnapshot(snapshot);
    _log('wrote ${snapshot.state.wire}');
    await afterWrite?.call();
    if (snapshot.state == WidgetSnapshotState.ready) {
      _wroteReady = true;
      await _syncBackgroundTask();
    }
  }

  WidgetPlatform get _platform =>
      store.platform == 'ios' ? WidgetPlatform.ios : WidgetPlatform.android;

  /// Las novedades guardadas de este usuario, sin red. Solo sirven si se
  /// trajeron con este mismo plan (un Gold que pasó a Free no sigue viendo
  /// resultados ni noticias); sin el plan cargado no se sabe qué se puede
  /// mostrar: sin novedades hasta `onTierChanged`.
  WidgetItemsCacheEntry? _storedItems() {
    final uid = currentUserId();
    final tier = currentTier?.call();
    if (uid == null || tier == null) return null;
    final stored = items?.cached(uid);
    return stored != null && stored.tier == tier.name ? stored : null;
  }

  /// Trae lo nuevo a la caché si pasó el freno de 30 min (o cambió el top 5,
  /// el plan o el aviso). Si falla, queda la caché anterior, sin error.
  Future<void> _fetchItems(_KnownReady known, DateTime now) async {
    final repo = items;
    final uid = currentUserId();
    final tier = currentTier?.call();
    if (repo == null || uid == null || tier == null) return;
    if (!(await (newsV2Enabled?.call() ?? Future.value(false)))) {
      await repo.cache.clearItems();
      return;
    }
    final teasers = await (teasersEnabled?.call() ?? Future.value(false));
    await repo.refresh(
      WidgetItemsRequest(
        uid: uid,
        holdings: known.holdings,
        tier: tier,
        teasersEnabled: teasers,
        platform: _platform,
        now: now,
      ),
    );
  }

  /// El refresco de fondo solo corre si hay algún widget instalado.
  Future<void> _syncBackgroundTask() async {
    final sizes = await store.installedSizes();
    if (sizes.isEmpty) {
      await scheduler.cancel();
    } else {
      await scheduler.ensureRegistered();
    }
  }
}

final widgetTextsLoaderProvider =
    Provider<Future<WidgetTexts> Function(String lang)>(
      (ref) => WidgetTexts.load,
    );

final widgetIntradayLoaderProvider =
    Provider<Future<List<PriceCandle>> Function(String ticker)?>((ref) {
      final QuoteRepository quotes = ref.watch(quoteRepositoryProvider);
      return quotes.getIntradayCandles;
    });

final widgetCandleLoaderProvider =
    Provider<Future<List<PriceCandle>> Function(String ticker)>((ref) {
      final QuoteRepository quotes = ref.watch(quoteRepositoryProvider);
      return (ticker) async {
        final result = await quotes.getHistoricalDaily(ticker);
        return result.fold<List<PriceCandle>>(
          (e) => throw StateError(e.message ?? e.code),
          (c) => c,
        );
      };
    });

/// Noticias (el mismo feed que la pantalla de Noticias) y resultados (`sec`).
final widgetItemsRepositoryProvider = Provider<WidgetItemsRepository>((ref) {
  final EarningsSource earnings = SecEarningsFetcher();
  return WidgetItemsRepository(
    news: WidgetFeedNewsRepository(
      feed: () => ref.read(newsFeedRepositoryProvider),
      fallback: GdeltHeadlinesRepositoryImpl(),
    ),
    earnings: earnings,
    prefs: ref.watch(sharedPreferencesProvider),
    counts: EdgeWidgetCountsClient(),
  );
});

final widgetBrandLoaderProvider = Provider<WidgetBrandLoader>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      responseType: ResponseType.bytes,
    ),
  );
  ref.onDispose(dio.close);
  return WidgetBrandLoader(
    loadBrand: (ticker) => ref.read(companyBrandLoaderProvider).load(ticker),
    loadBytes: (url) async {
      final response = await dio.get<List<int>>(url);
      final data = response.data;
      return data == null ? null : Uint8List.fromList(data);
    },
  );
});

final widgetBackgroundSchedulerProvider = Provider<WidgetBackgroundScheduler>(
  (ref) => const WorkmanagerWidgetScheduler(),
);

/// Los insumos del feed que solo tiene la app abierta, con los mismos
/// avisos que la bandeja de la Home.
/// Lee un insumo del feed sin romper: si un provider falla (sin red, sin
/// Supabase), el widget se escribe igual con lo demás.
T? _safeRead<T>(T Function() read) {
  try {
    return read();
  } catch (_) {
    return null;
  }
}

/// Los avisos de la Home como los usa el widget.
List<WidgetInsightInput> widgetInsightInputs(List<PortyInsight> insights) => [
  for (final i in insights)
    if (WidgetInsightKind.fromName(i.kind.name) case final kind?)
      WidgetInsightInput(
        id: i.id,
        kind: kind,
        score: i.score,
        ticker: i.ticker,
        goalLabel: i.goalLabel,
        numbers: i.numbers,
      ),
];

WidgetFeedExtras _feedExtras(Ref ref) {
  final insights = widgetInsightInputs(
    _safeRead(() => ref.read(portyInsightsProvider)) ?? const [],
  );
  // La meta del primer aviso de meta; si no, la activa con fecha más cercana.
  String? goal;
  for (final i in insights) {
    if (i.kind.isGoal && (i.goalLabel?.isNotEmpty ?? false)) {
      goal = i.goalLabel;
      break;
    }
  }
  if (goal == null) {
    final active = [...?_safeRead(() => ref.read(goalsProvider).active)]
      ..sort((a, b) => a.targetDate.compareTo(b.targetDate));
    if (active.isNotEmpty) goal = active.first.label;
  }
  final drift = _safeRead(() => ref.read(allocationDriftProvider));
  return WidgetFeedExtras(
    insights: insights,
    goalLabel: goal,
    driftTicker: drift?.ticker,
    profileRisk: _safeRead<String?>(
      () => ref.read(investorProfileProvider).profile?.risk.storageValue,
    ),
  );
}

/// Vive mientras está montado el shell (lo lee `AppShell`).
final homeWidgetSyncProvider = Provider<HomeWidgetSyncController>((ref) {
  final controller = HomeWidgetSyncController(
    store: ref.watch(homeWidgetStoreProvider),
    prefs: ref.watch(sharedPreferencesProvider),
    events: ref.watch(productEventsProvider),
    scheduler: ref.watch(widgetBackgroundSchedulerProvider),
    loadTexts: ref.watch(widgetTextsLoaderProvider),
    loadCandles: ref.watch(widgetCandleLoaderProvider),
    loadIntraday: ref.watch(widgetIntradayLoaderProvider),
    currentUserId: ref.read(widgetCurrentUserIdProvider),
    amountsHidden: () => ref.read(widgetPositionsHiddenProvider),
    initialLang: AppLanguage.code,
    items: ref.watch(widgetItemsRepositoryProvider),
    brandLoader: ref.watch(widgetBrandLoaderProvider),
    newsV2Enabled:
        () async => await NewsProviderConfig.instance.load() == NewsProvider.v2,
    currentTier: () {
      final state = _safeRead(() => ref.read(subscriptionProvider));
      return state == null || state.isLoading ? null : state.tier;
    },
    feedExtras: () => _feedExtras(ref),
    teasersEnabled: () async {
      final android = defaultTargetPlatform != TargetPlatform.iOS;
      return android
          ? await ref.read(widgetTeasersAndroidEnabledProvider.future)
          : await ref.read(widgetTeasersIosEnabledProvider.future);
    },
  );
  ref.onDispose(controller.dispose);
  final lifecycle = AppLifecycleListener(
    onInactive: controller.onAppBackground,
    onHide: controller.onAppBackground,
    onResume: controller.onAppResumed,
  );
  ref.onDispose(lifecycle.dispose);
  ref.listen<HomeState>(homeProvider, controller.onHome, fireImmediately: true);
  ref.listen<bool>(
    widgetPositionsHiddenProvider,
    (_, __) => controller.onHiddenChanged(),
  );
  ref.listen<SubscriptionState>(subscriptionProvider, (previous, next) {
    if (previous?.tier != next.tier || previous?.isLoading != next.isLoading) {
      controller.onTierChanged();
    }
  });
  // Cualquier insumo del feed que cambie reescribe (mismo debounce y cola).
  ref.listen(
    portyInsightsProvider,
    (_, __) => controller.onFeedInputsChanged(),
  );
  ref.listen(goalsProvider, (_, __) => controller.onFeedInputsChanged());
  ref.listen(
    allocationDriftProvider,
    (_, __) => controller.onFeedInputsChanged(),
  );
  ref.listen(
    investorProfileProvider,
    (_, __) => controller.onFeedInputsChanged(),
  );
  ref.listen<AsyncValue<Session?>>(authSessionProvider, (previous, next) {
    if (previous?.valueOrNull != null && next.valueOrNull == null) {
      controller.onSignedOut();
    }
  });
  unawaited(controller.reportPresence());
  unawaited(controller.reportItemsRendered());
  return controller;
});
