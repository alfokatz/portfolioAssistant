import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_claim.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_intro_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_cards.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_states.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_story_cards.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_welcome.dart';
import 'package:portfolio_assistant/features/news_preferences/nav/news_preferences_router.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';

/// Noticias: un solo feed vertical, una pantalla por vez. Porty abre con lo
/// tuyo, sigue con cada nota (con el video de su activo si hay), los videos
/// de tus activos, el mercado, tus temas y sus videos, y cierra con "Ya
/// estás al día". Tiene fin a propósito: no es un scroll infinito.
///
/// [tab] (`mine` | `topics` | `market` | `videos`, de links viejos y
/// pushes) elige la primera pantalla que se muestra.
class NewsFeedScreen extends ConsumerStatefulWidget {
  const NewsFeedScreen({super.key, this.tab = 'mine', this.source = 'home'});

  final String tab;

  /// `brief` | `home` | `push`.
  final String source;

  @override
  ConsumerState<NewsFeedScreen> createState() => _NewsFeedScreenState();
}

class _NewsFeedScreenState extends ConsumerState<NewsFeedScreen> {
  final _pager = PageController();
  var _page = 0;
  var _jumped = false;
  var _marketLogged = false;

  /// La pantalla que se está viendo ([newsStoryKey]).
  String? _currentKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(productEventsProvider).log(ProductEvent.newsFeedOpened, {
        'tab': widget.tab,
        'source': widget.source,
      });
    });
  }

  /// Volver a la pestaña refresca por atrás solo si pasó un rato: la precarga
  /// o la visita anterior ya trajeron lo último.
  static const _staleAfter = Duration(minutes: 5);
  bool? _visible;

  /// Después de cada frame: avisa si se está leyendo una nota (lo nuevo
  /// espera), anota lo que ya se vio y refresca al volver.
  void _afterFrame(List<NewsStory> stories, int page, bool visible) {
    final feed = ref.read(newsFeedProvider.notifier);
    if (visible && _visible != true) feed.refreshIfOlder(_staleAfter);
    _visible = visible;
    feed.reading = visible && page > 0;
    if (!visible || stories.isEmpty) return;
    final story = stories[page];
    ref.read(newsSeenUrlsProvider.notifier).markSeen([
      // La portada dice cuántas hay y cuántas son nuevas: es verlas.
      if (story is NewsIntroStory)
        for (final s in stories)
          if (s is NewsArticleStory) s.article.url,
      if (story is NewsArticleStory) story.article.url,
    ]);
  }

  /// "Hay noticias nuevas": las trae y vuelve a la portada.
  void _showNew() {
    _currentKey = null;
    _page = 0;
    ref.read(newsFeedProvider.notifier)
      ..reading = false
      ..showPending();
    _goTo(0);
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Duration get _motion =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250);

  void _goTo(int page) {
    if (!_pager.hasClients) return;
    if (_motion == Duration.zero) {
      _pager.jumpToPage(page);
    } else {
      _pager.animateToPage(page, duration: _motion, curve: Curves.easeOutCubic);
    }
  }

  /// Un link viejo a una pestaña abre en la primera pantalla de ese bloque.
  /// Se reintenta hasta que el bloque aparece o el feed termina de cargar
  /// (un bundle viejo o una búsqueda en curso pueden no traerlo todavía).
  void _jumpToTab(List<NewsStory> stories, {required bool settled}) {
    if (_jumped) return;
    final target = stories.indexWhere(
      (s) => switch (widget.tab) {
        'market' => s is NewsMarketStory,
        'topics' => s is NewsTopicStory,
        'videos' => s is NewsVideoStory || s is NewsHoldingVideoStory,
        _ => false,
      },
    );
    if (target <= 0) {
      if (settled) _jumped = true;
      return;
    }
    _jumped = true;
    _currentKey = newsStoryKey(stories[target]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pager.hasClients) _pager.jumpToPage(target);
    });
  }

  /// Si el feed cambió (recarga, terminó la búsqueda) y la pantalla que se
  /// estaba viendo cambió de lugar, el pager la sigue.
  void _keepCurrent(List<NewsStory> stories) {
    final key = _currentKey;
    if (key == null || stories.isEmpty) return;
    final at = _page.clamp(0, stories.length - 1);
    if (newsStoryKey(stories[at]) == key) return;
    final found = stories.indexWhere((s) => newsStoryKey(s) == key);
    if (found < 0) return;
    _page = found;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pager.hasClients) _pager.jumpToPage(found);
    });
  }

  /// Lo que se siguió arrastrando contra el borde del texto de una tarjeta.
  var _innerOverscroll = 0.0;

  /// Distancia que hay que seguir arrastrando contra el borde del texto para
  /// pasar de nota.
  static const _handoffDistance = 48.0;

  /// El texto largo de una tarjeta se desliza adentro; al llegar a su borde,
  /// seguir arrastrando pasa a la nota siguiente (o a la anterior). Sin esto
  /// el gesto quedaba atrapado en el texto.
  bool _onInnerOverscroll(OverscrollNotification n) {
    // Solo el texto de adentro de una tarjeta (no el pager) y solo un
    // arrastre del dedo (no la inercia).
    if (n.depth == 0 || n.dragDetails == null || !_pager.hasClients) {
      return false;
    }
    if (n.metrics.axis != Axis.vertical) return false;
    if (_innerOverscroll.sign != n.overscroll.sign) _innerOverscroll = 0;
    _innerOverscroll += n.overscroll;
    if (_innerOverscroll.abs() < _handoffDistance) return false;
    final forward = _innerOverscroll > 0;
    _innerOverscroll = 0;
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250);
    if (duration == Duration.zero) {
      final page = (_pager.page ?? 0).round() + (forward ? 1 : -1);
      if (page >= 0) _pager.jumpToPage(page);
    } else if (forward) {
      _pager.nextPage(duration: duration, curve: Curves.easeOutCubic);
    } else {
      _pager.previousPage(duration: duration, curve: Curves.easeOutCubic);
    }
    return true;
  }

  void _onPage(int page, List<NewsStory> stories) {
    _innerOverscroll = 0;
    setState(() {
      _page = page;
      if (page < stories.length) _currentKey = newsStoryKey(stories[page]);
    });
    if (!_marketLogged &&
        page < stories.length &&
        stories[page] is NewsMarketStory) {
      _marketLogged = true;
      ref.read(productEventsProvider).log(ProductEvent.marketTodayOpened, {
        'source': 'feed',
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(newsStatusProvider).valueOrNull;
    final canPrefs =
        (status?.piece('topics') ?? true) || (status?.piece('sources') ?? true);
    final pieces = NewsStoryPieces(
      market: status?.piece('market') ?? true,
      topics: status?.piece('topics') ?? true,
      videos: status?.piece('videos') ?? true,
    );
    final state = ref.watch(newsFeedProvider);
    final bundle = state.bundle;
    final weights = ref.watch(newsHoldingWeightsProvider);
    final dayMoves = ref.watch(newsHoldingDayMovesProvider);
    final stories =
        bundle == null
            ? const <NewsStory>[]
            : buildNewsStories(
              bundle,
              weights: weights,
              dayMoves: dayMoves,
              searching: state.searching,
              newUrls: state.newUrls,
              pieces: pieces,
            );
    if (stories.isNotEmpty) {
      _jumpToTab(
        stories,
        settled: state.phase == NewsLoadPhase.loaded && !state.searching,
      );
      _keepCurrent(stories);
    }
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    // La barra flotante de abajo: el shell usa `extendBody`, así que su alto
    // (con el área segura) ya viene en el padding de abajo. Antes se le
    // sumaban otros 72 px y quedaba un hueco vacío arriba de la barra.
    final navInset = MediaQuery.paddingOf(context).bottom;
    final page = stories.isEmpty ? 0 : _page.clamp(0, stories.length - 1);
    // La pestaña que no se ve tiene los tickers apagados (ShellBranchPager).
    // La primera vez, la presentación va antes que el feed (que ya se está
    // cargando por atrás). Un link a un bloque puntual no se interrumpe.
    final welcome =
        !ref.watch(newsIntroSeenProvider) &&
        widget.tab == 'mine' &&
        (status?.piece('topics') ?? false);
    // Con la presentación encima el feed no se está viendo: nada queda leído.
    final visible = !welcome && TickerMode.valuesOf(context).enabled;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _afterFrame(stories, page, visible);
      // Los resúmenes de Porty de esta nota y de las que siguen, de antemano.
      if (visible && stories.isNotEmpty) {
        prefetchNewsExplanations(ref, stories, page);
      }
    });
    final seen = ref.watch(newsSeenUrlsProvider);
    final hasNew =
        page > 0 &&
        [
          if (state.pending == null) ...?bundle?.mine,
          ...?state.pending?.mine,
        ].any((a) => !seen.contains(a.url));
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimens.pageHorizontal,
                AppDimens.sp4,
                AppDimens.sp12,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'news_feed_title'.tr(),
                        style: tt.headlineMedium?.copyWith(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  // En el encabezado y no sobre la nota: nada puede tapar el
                  // reproductor de YouTube, y así tampoco se mueve la nota.
                  if (welcome)
                    const SizedBox(height: AppDimens.touchTarget)
                  else if (hasNew)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Semantics(
                          liveRegion: true,
                          child: NewsPill(
                            key: const Key('news-new-stories'),
                            label: 'news_feed_new_stories'.tr(),
                            filled: true,
                            onTap: _showNew,
                          ),
                        ),
                      ),
                    )
                  else if (stories.length > 1)
                    Text(
                      'news_story_counter'.tr(
                        namedArgs: {
                          'i': '${page + 1}',
                          'n': '${stories.length}',
                        },
                      ),
                      style: tt.labelLarge?.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  if (canPrefs && !welcome)
                    IconButton(
                      tooltip: 'news_feed_prefs'.tr(),
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(AppDimens.touchTarget),
                        foregroundColor: colors.textPrimary,
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 20),
                      onPressed:
                          () => context.pushNamed(
                            NewsPreferencesRouter.routeName,
                          ),
                    ),
                ],
              ),
            ),
            if (stories.length > 1 && !welcome)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.pageHorizontal,
                ),
                child: _Progress(value: (page + 1) / stories.length),
              ),
            if (welcome)
              Expanded(
                child: NewsWelcome(
                  bottomInset: navInset,
                  onDone: ({required topicsChanged}) {
                    ref.read(newsIntroSeenProvider.notifier).markSeen();
                    // Lo que se cargó por atrás era con los temas de antes.
                    if (topicsChanged) {
                      ref.read(newsFeedProvider.notifier).load();
                    }
                  },
                ),
              )
            else
              Expanded(
                child: LoadingSwitcher(
                  loading:
                      bundle == null && state.phase == NewsLoadPhase.loading,
                  placeholder:
                      (_) => PortyLoader(messages: LoaderPhrases.news.lines()),
                  child: (context) {
                    if (bundle == null) {
                      return NewsStoryFrame(
                        bottomInset: navInset,
                        child: NewsMessage(
                          messageKey: 'feed_error',
                          failed: !state.disabled,
                          text: 'news_feed_error'.tr(),
                          actionLabel: state.disabled ? null : 'retry'.tr(),
                          onAction:
                              () => ref.read(newsFeedProvider.notifier).load(),
                        ),
                      );
                    }
                    return NotificationListener<OverscrollNotification>(
                      onNotification: _onInnerOverscroll,
                      child: PageView.builder(
                        key: const Key('news-feed-pager'),
                        controller: _pager,
                        scrollDirection: Axis.vertical,
                        itemCount: stories.length,
                        onPageChanged: (p) => _onPage(p, stories),
                        itemBuilder:
                            (context, i) => NewsStoryFrame(
                              bottomInset: navInset,
                              child: _story(
                                stories,
                                i,
                                bundle,
                                canPrefs,
                                status,
                              ),
                            ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _story(
    List<NewsStory> stories,
    int i,
    NewsBundle bundle,
    bool canPrefs,
    DailyBriefStatus? status,
  ) {
    final story = stories[i];
    final next = i + 1 < stories.length ? () => _goTo(i + 1) : null;
    return switch (story) {
      NewsIntroStory() => NewsIntroCard(story: story, onNext: next),
      NewsArticleStory() => NewsArticleCard(
        key: ValueKey('article-${story.article.url}'),
        story: story,
        canCompare: status?.piece('compare') ?? true,
      ),
      NewsHoldingVideoStory() => NewsHoldingVideoCard(
        key: ValueKey('hvideo-${story.video.videoId}'),
        story: story,
      ),
      NewsMarketStory() => const NewsMarketCard(),
      NewsTopicStory() => NewsTopicCard(digest: story.digest, bundle: bundle),
      NewsVideoStory() => NewsTopicVideoCard(
        key: ValueKey('video-${story.video.videoId}'),
        video: story.video,
      ),
      NewsOutroStory() => NewsOutroCard(
        story: story,
        canPickTopics: canPrefs,
        onRestart: () => _goTo(0),
      ),
    };
  }
}

/// Cuánto del feed ya viste: una línea fina, tinta sobre `track`.
class _Progress extends StatelessWidget {
  const _Progress({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value),
          duration:
              MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          builder:
              (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 2,
                backgroundColor: colors.track,
                color: colors.textPrimary,
              ),
        ),
      ),
    );
  }
}
