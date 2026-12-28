import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';

/// Carga las noticias antes de que el usuario entre a la pestaña y las
/// mantiene al día con la app abierta:
///
/// - Arranca [startDelay] después de que la Home tiene posiciones: nunca le
///   compite. Sin posiciones no precarga (no hay "lo tuyo").
/// - Vuelve a mirar cada [refreshEvery] con la app en primer plano, y al
///   volver a ella si pasó [resumeAfter].
/// - Si cambia el plan, pide de nuevo (Free no ve las notas).
/// - Si cambian los activos, espera [holdingsDelay] (carga varios seguidos) y
///   pide de nuevo. Si cambia el idioma, enseguida.
/// - Con el feed listo pide el resumen de las primeras notas.
class NewsPreloader extends ConsumerStatefulWidget {
  const NewsPreloader({
    super.key,
    required this.child,
    required this.language,
    this.startDelay = const Duration(seconds: 2),
    this.refreshEvery = const Duration(minutes: 15),
    this.resumeAfter = const Duration(minutes: 5),
    this.holdingsDelay = const Duration(seconds: 20),
  });

  final Widget child;
  final String language;
  final Duration startDelay;
  final Duration refreshEvery;
  final Duration resumeAfter;
  final Duration holdingsDelay;

  /// Las primeras notas que llevan su resumen listo al entrar.
  static const explainAhead = 1;

  @override
  ConsumerState<NewsPreloader> createState() => _NewsPreloaderState();
}

class _NewsPreloaderState extends ConsumerState<NewsPreloader>
    with WidgetsBindingObserver {
  Timer? _start;
  Timer? _every;
  Timer? _holdings;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _start?.cancel();
    _every?.cancel();
    _holdings?.cancel();
    super.dispose();
  }

  /// Ya hay un feed para mantener al día (precargado o abierto a mano).
  bool get _started => ref.exists(newsFeedProvider);

  @override
  void didUpdateWidget(covariant NewsPreloader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language == widget.language) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _started) ref.read(newsFeedProvider.notifier).load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _refresh(widget.resumeAfter);
  }

  void _refresh(Duration age) {
    if (!mounted || !_started || !_foreground) return;
    if (!ref.read(newsFeedAvailableProvider)) return;
    ref.read(newsFeedProvider.notifier).refreshIfOlder(age);
  }

  void _begin() {
    _start = null;
    if (!mounted) return;
    ref.read(newsPreloadedProvider.notifier).state = true;
    // Escucharlo lo crea, y crearlo es pedirlo; si ya estaba (entró a la
    // pestaña antes), no se pide de nuevo.
    ref.listenManual(
      newsFeedProvider,
      (_, next) => _explainFirst(next),
      fireImmediately: true,
    );
    _every ??= Timer.periodic(
      widget.refreshEvery,
      // Un poco menos que el intervalo: si no, el redondeo saltea una vuelta.
      (_) => _refresh(widget.refreshEvery - const Duration(minutes: 1)),
    );
  }

  void _explainFirst(NewsScopeState state) {
    final bundle = state.bundle;
    if (bundle == null || state.phase != NewsLoadPhase.loaded) return;
    prefetchNewsExplanations(
      ref,
      buildNewsStories(
        bundle,
        weights: ref.read(newsHoldingWeightsProvider),
        newUrls: state.newUrls,
      ),
      0,
      ahead: NewsPreloader.explainAhead,
    );
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(newsFeedAvailableProvider);
    final holdings = ref.watch(
      homeProvider.select(
        (s) => ({
                for (final v in s.summary?.valuations ?? const [])
                  PortfolioCalculator.normalizeTicker(v.position.ticker),
              }.toList()
              ..sort())
            .join(','),
      ),
    );
    final started = ref.watch(newsPreloadedProvider);
    if (available && holdings.isNotEmpty && _every == null) {
      _start ??= Timer(widget.startDelay, _begin);
    }
    ref.listen(dailyBriefTierProvider, (_, __) {
      if (_started) ref.read(newsFeedProvider.notifier).load();
    });
    if (_lastHoldings != holdings) {
      final before = _lastHoldings;
      _lastHoldings = holdings;
      if (started && before != null && before.isNotEmpty) {
        _holdings?.cancel();
        _holdings = Timer(widget.holdingsDelay, () {
          if (mounted) ref.read(newsFeedProvider.notifier).load();
        });
      }
    }
    return widget.child;
  }

  String? _lastHoldings;
}
