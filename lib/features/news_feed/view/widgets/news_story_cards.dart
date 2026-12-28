import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_nav.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/home_widget/view/widget_news_sheet.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';
import 'package:portfolio_assistant/features/news_feed/nav/market_today_router.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_topic_router.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_explain_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_actions.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_cards.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_states.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_video_sheet.dart';
import 'package:portfolio_assistant/features/news_preferences/nav/news_preferences_router.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_chips.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_image.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_chat_link.dart';

String _pct(double v, {bool signed = true}) =>
    AppNumberFormat.percent(v, signed: signed);

/// La frase de Porty sobre una nota, ya traducida.
String newsStoryLine(NewsArticle a, {double? weight, double? dayPct}) {
  final (key, args) = newsStoryLineKey(
    a,
    weight: weight,
    dayPct: dayPct,
    formatPct: _pct,
  );
  return key.tr(namedArgs: args);
}

/// Lo que Porty dice al abrir el feed.
String newsIntroText(NewsIntroStory s) {
  switch (s.kind) {
    case NewsIntroKind.locked:
      return 'news_feed_locked'.tr(namedArgs: {'count': '${s.count}'});
    case NewsIntroKind.unavailable:
      return 'news_feed_unavailable_mine'.tr();
    case NewsIntroKind.empty:
      return 'news_story_intro_empty'.tr();
    case NewsIntroKind.searching:
      final tickers = s.searchingTickers;
      if (tickers.isEmpty) return 'news_feed_searching_generic'.tr();
      return (tickers.length > 3
              ? 'news_feed_searching_more'
              : 'news_feed_searching')
          .tr(namedArgs: {'tickers': tickers.take(3).join(', ')});
    case NewsIntroKind.mine:
      final count =
          s.count == 1
              ? 'news_story_intro_one'.tr()
              : 'news_story_intro_many'.tr(namedArgs: {'n': '${s.count}'});
      final ticker = s.leadTicker;
      final weight = s.leadWeight;
      final lead =
          ticker == null
              ? ''
              : weight == null
              ? 'news_story_intro_lead'.tr(namedArgs: {'ticker': ticker})
              : 'news_story_intro_lead_pct'.tr(
                namedArgs: {
                  'ticker': ticker,
                  'pct': _pct(weight, signed: false),
                },
              );
      final fresh = switch (s.newCount) {
        0 => '',
        1 => 'news_story_intro_new_one'.tr(),
        final n => 'news_story_intro_new_many'.tr(namedArgs: {'n': '$n'}),
      };
      final more = s.stillSearching ? 'news_story_intro_searching'.tr() : '';
      return [count, fresh, lead, more].where((t) => t.isNotEmpty).join(' ');
  }
}

/// Pantalla chica (iPhone SE con la barra de abajo): menos líneas y
/// video más bajo para que todo entre sin scroll interno.
bool isCompactStory(BoxConstraints box) => box.maxHeight < 560;

/// Alto máximo del video de una tarjeta: el 24 % en pantallas chicas y el
/// 40 % en las demás, así siempre queda lugar para el titular y el resumen
/// de Porty.
double videoMaxHeight(BoxConstraints box) =>
    box.maxHeight * (isCompactStory(box) ? 0.24 : 0.40);

/// Las acciones de una tarjeta, apiladas.
class _PillRow extends StatelessWidget {
  const _PillRow({required this.children});
  final List<Widget> children;

  /// Uno debajo del otro y a todo el ancho: en fila se cortaba el último
  /// ("Qué dice cada me…").
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const SizedBox(height: AppDimens.sp8),
        children[i],
      ],
    ],
  );
}

/// Centra el contenido de una tarjeta en el alto disponible; si no entra
/// (pantalla chica, texto largo), se desliza adentro en vez de cortarse con
/// "…". Al llegar al borde, seguir arrastrando pasa de nota (lo maneja el
/// feed). [builder] recibe el alto real de la tarjeta.
class _CenteredScroll extends StatelessWidget {
  const _CenteredScroll({required this.builder});
  final Widget Function(BuildContext context, BoxConstraints box) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, box) => SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Align(child: builder(context, box)),
          ),
        ),
  );
}

/// El marco de cada pantalla: márgenes de página y lugar para la barra
/// flotante de abajo.
class NewsStoryFrame extends StatelessWidget {
  const NewsStoryFrame({super.key, required this.child, this.bottomInset = 0});

  final Widget child;

  /// Lo que tapa la barra de navegación flotante.
  final double bottomInset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      AppDimens.pageHorizontal,
      AppDimens.sp8,
      AppDimens.pageHorizontal,
      AppDimens.sp16 + bottomInset,
    ),
    child: child,
  );
}

/// "Deslizá para ver más": la pista de que hay otra pantalla abajo. Es un
/// botón (lectores de pantalla y quien no descubre el gesto).
class NewsSwipeHint extends StatelessWidget {
  const NewsSwipeHint({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Center(
      child: TextButton.icon(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, AppDimens.touchTarget),
          foregroundColor: colors.textSecondary,
        ),
        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
        label: Text('news_story_swipe_hint'.tr()),
      ),
    );
  }
}

/// Porty abre: cuántas notas hay y por dónde arranca (o por qué no hay).
class NewsIntroCard extends ConsumerStatefulWidget {
  const NewsIntroCard({super.key, required this.story, required this.onNext});

  final NewsIntroStory story;

  /// Pasa a la pantalla siguiente; `null` si no hay otra.
  final VoidCallback? onNext;

  @override
  ConsumerState<NewsIntroCard> createState() => _NewsIntroCardState();
}

class _NewsIntroCardState extends ConsumerState<NewsIntroCard> {
  /// Lo mínimo que se ve a Porty buscando: el servidor puede contestar en el
  /// acto (recuerda la falla unos minutos) y parecía que el botón no andaba.
  static const _minRetry = Duration(milliseconds: 900);

  bool _retrying = false;

  /// Ya reintentó acá y siguió sin poder.
  bool _retried = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    await Future.wait([
      ref.read(newsFeedProvider.notifier).load(),
      Future<void>.delayed(_minRetry),
    ]);
    if (!mounted) return;
    setState(() {
      _retrying = false;
      _retried = true;
    });
  }

  String _text(NewsIntroStory story) {
    if (story.kind == NewsIntroKind.unavailable) {
      if (_retrying) return 'news_feed_searching_generic'.tr();
      if (_retried) return 'news_feed_unavailable_again'.tr();
    }
    return newsIntroText(story);
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final onNext = widget.onNext;
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final mood = switch (story.kind) {
      NewsIntroKind.searching => PortyAvatarState.thinking,
      NewsIntroKind.unavailable when _retrying => PortyAvatarState.thinking,
      NewsIntroKind.unavailable => PortyAvatarState.concerned,
      _ => PortyAvatarState.idle,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(),
        PortyChatLink(
          child: ExcludeSemantics(
            child: PortyAvatar(size: 64, state: mood, animated: true),
          ),
        ),
        const SizedBox(height: AppDimens.sp20),
        Semantics(
          liveRegion: true,
          child: Text(
            _text(story),
            style: tt.headlineSmall?.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
              height: 1.3,
              color: colors.textPrimary,
            ),
          ),
        ),
        if (story.kind == NewsIntroKind.locked) ...[
          const SizedBox(height: AppDimens.sp16),
          NewsPill(
            label: 'daily_brief_teaser_cta'.tr(),
            filled: true,
            onTap:
                () => NewsActions.openPaywall(
                  context,
                  ref,
                  source: PaywallSource.newsFeed,
                ),
          ),
        ],
        if (story.kind == NewsIntroKind.unavailable && !_retrying) ...[
          const SizedBox(height: AppDimens.sp16),
          NewsPill(
            label: 'retry'.tr(),
            onTap: _retry,
          ),
        ],
        const Spacer(),
        if (onNext != null) NewsSwipeHint(onTap: onNext),
      ],
    );
  }
}

/// La fila "Reuters · hace 2 h".
class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.source, this.publishedAt});
  final String source;
  final DateTime? publishedAt;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final published = publishedAt;
    return Row(
      children: [
        SourceMark(source),
        const SizedBox(width: AppDimens.sp8),
        Flexible(
          child: Text(
            source,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
        if (published != null) ...[
          const SizedBox(width: AppDimens.sp4),
          Flexible(
            child: Text(
              '· ${WidgetNewsSheet.ageLabel(published, DateTime.now())}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelLarge?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ],
    );
  }
}

/// Ticker, variación del día y, en un comunicado, el chip de la SEC.
class _Chips extends StatelessWidget {
  const _Chips({
    this.ticker,
    this.dayPct,
    this.filingForm,
    this.filing = false,
    this.isNew = false,
    this.bottom = AppDimens.sp12,
  });
  final String? ticker;
  final double bottom;
  final double? dayPct;
  final bool filing;
  final bool isNew;
  final String? filingForm;

  @override
  Widget build(BuildContext context) {
    final pct = dayPct;
    if (ticker == null && pct == null && !filing && !isNew) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Wrap(
        spacing: AppDimens.sp8,
        runSpacing: AppDimens.sp8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (ticker != null) TickerChip(ticker!),
          if (pct != null) DayMoveChip(percent: pct, suffix: 'news_today'.tr()),
          if (filing) FilingChip(form: filingForm),
          if (isNew) const NewStoryChip(),
        ],
      ),
    );
  }
}

TextStyle? _headline(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      height: 1.25,
      color: context.customColors.textPrimary,
    );

/// Una nota de lo tuyo a pantalla completa: arriba el video del activo (o
/// la foto de la nota), abajo el titular, el medio, la frase de Porty y
/// las acciones. Tocar la foto o el titular abre la nota en el medio.
class NewsArticleCard extends ConsumerStatefulWidget {
  const NewsArticleCard({
    super.key,
    required this.story,
    required this.canCompare,
  });

  final NewsArticleStory story;

  /// La pieza `compare` está prendida.
  final bool canCompare;

  @override
  ConsumerState<NewsArticleCard> createState() => _NewsArticleCardState();
}

class _NewsArticleCardState extends ConsumerState<NewsArticleCard> {
  var _photoFailed = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.story;
    final a = s.article;
    final video = s.video;
    final hasPhoto =
        video == null &&
        !a.isFiling &&
        !_photoFailed &&
        NewsPhoto.usable(a.imageUrl);
    void read() => NewsActions.read(
      ref,
      a.url,
      kind: a.watch ? 'watch' : 'held',
      preferred: a.preferred,
    );
    final ticker = a.ticker;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = isCompactStory(box);
        return _articleBody(
          context,
          a,
          s,
          video,
          hasPhoto,
          ticker,
          read,
          compact,
          box,
        );
      },
    );
  }

  Widget _articleBody(
    BuildContext context,
    NewsArticle a,
    NewsArticleStory s,
    NewsVideo? video,
    bool hasPhoto,
    String? ticker,
    VoidCallback read,
    bool compact,
    BoxConstraints box,
  ) {
    final explaining = ref.watch(
      newsExplanationProvider(newsExplainRequestFor(a)),
    );
    final explanation = explaining.valueOrNull;
    // Mientras llega el resumen, Porty avisa que está leyendo la nota; si no
    // hay resumen (fuente que no se puede leer), queda la frase de siempre.
    final reading = explaining.isLoading;
    final chips = _Chips(
      ticker: ticker,
      dayPct: s.dayPct,
      filing: a.isFiling,
      filingForm: a.filingForm,
      isNew: s.isNew,
      bottom: video != null || hasPhoto ? AppDimens.sp12 : 0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (video != null) ...[
          NewsInlineVideo(video: video, maxHeight: videoMaxHeight(box)),
          const SizedBox(height: AppDimens.sp16),
        ] else if (hasPhoto) ...[
          SizedBox(
            height: box.maxHeight * (compact ? 0.26 : 0.32),
            child: GestureDetector(
              onTap: read,
              child: NewsPhoto(
                url: a.imageUrl,
                radius: AppDimens.radiusXl,
                credit: 'news_photo_credit'.tr(namedArgs: {'source': a.source}),
                onUnavailable: () => setState(() => _photoFailed = true),
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp16),
        ] else ...[
          // Sin video ni foto (p. ej. un comunicado de la SEC): el logo chico
          // al lado de los chips. Antes ocupaba media pantalla y el texto
          // quedaba apretado abajo.
          Row(
            children: [
              if (ticker != null) ...[
                ExcludeSemantics(
                  child: QaTickerAvatar(ticker: ticker, size: 44),
                ),
                const SizedBox(width: AppDimens.sp12),
              ],
              Expanded(child: chips),
            ],
          ),
          const SizedBox(height: AppDimens.sp16),
        ],
        // Flexible y no Expanded: los botones van justo después del texto
        // (antes quedaba un hueco grande en una nota sin foto); si el texto
        // no entra, se desliza.
        Flexible(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (video != null || hasPhoto)
                  if (!(compact && video != null)) chips,
                Semantics(
                  button: true,
                  label: [newsReadLabel(a), a.title].join('. '),
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: read,
                    borderRadius: BorderRadius.circular(AppDimens.radiusMd),
                    child: Text(a.title, style: _headline(context)),
                  ),
                ),
                const SizedBox(height: AppDimens.sp8),
                _SourceLine(source: a.source, publishedAt: a.publishedAt),
                SizedBox(height: compact ? AppDimens.sp12 : AppDimens.sp20),
                // El resumen de Porty (news-explain) reemplaza la frase de
                // siempre cuando llega; sin resumen, queda la frase.
                NewsPortyLine(
                  messageKey:
                      reading
                          ? '${a.id}:reading'
                          : explanation == null
                          ? a.id
                          : '${a.id}:explained',
                  mood:
                      reading
                          ? PortyAvatarState.thinking
                          : PortyAvatarState.idle,
                  text:
                      reading
                          ? 'news_explain_reading'.tr()
                          : explanation?.summary ??
                              newsStoryLine(
                                a,
                                weight: s.weight,
                                dayPct: s.dayPct,
                              ),
                  alignTop: explanation != null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp12),
        _PillRow(
          children: [
            NewsPill(
              label: 'news_feed_how_affects'.tr(),
              filled: true,
              onTap:
                  () => NewsActions.askAffects(
                    context,
                    ref,
                    title: a.title,
                    from: 'feed',
                    source: a.source,
                    url: a.url,
                    publishedAt: a.publishedAt,
                    ticker: ticker,
                    filingForm: a.filingForm,
                    summary: explanation?.summary,
                    points: explanation?.points ?? const [],
                  ),
            ),
            NewsPill(label: newsReadLabel(a), onTap: read),
            if (widget.canCompare && ticker != null)
              NewsPill(
                label: 'news_feed_compare'.tr(),
                onTap:
                    () => NewsActions.compare(
                      context,
                      ref,
                      subject: ticker,
                      kind: NewsCompareSubject.ticker,
                      from: 'feed',
                      held: !a.watch,
                      url: a.url,
                    ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Un video de un activo de la cartera, sin nota (en Free, o de un activo
/// sin notas en 48 h).
class NewsHoldingVideoCard extends ConsumerWidget {
  const NewsHoldingVideoCard({super.key, required this.story});
  final NewsHoldingVideoStory story;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = story.video;
    final ticker = v.ticker!;
    final weight = story.weight;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = isCompactStory(box);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NewsInlineVideo(video: v, maxHeight: videoMaxHeight(box)),
            const SizedBox(height: AppDimens.sp16),
            // El título y la frase de Porty se deslizan si no entran.
            Flexible(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!compact) _Chips(ticker: ticker, dayPct: story.dayPct),
                    Text(v.title, style: _headline(context)),
                    const SizedBox(height: AppDimens.sp16),
                    NewsPortyLine(
                      messageKey: v.videoId,
                      text:
                          weight == null
                              ? 'news_story_video_line'.tr(
                                namedArgs: {'ticker': ticker},
                              )
                              : 'news_story_video_line_pct'.tr(
                                namedArgs: {
                                  'ticker': ticker,
                                  'pct': _pct(weight, signed: false),
                                },
                              ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppDimens.sp12),
            _PillRow(
              children: [
                NewsPill(
                  label: 'news_feed_how_affects'.tr(),
                  filled: true,
                  onTap:
                      () => NewsActions.askAffects(
                        context,
                        ref,
                        title: v.title,
                        from: 'feed_video',
                        source: v.channel,
                        url: v.url,
                        publishedAt: v.publishedAt,
                        ticker: ticker,
                      ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Un video de un tema o del mercado.
class NewsTopicVideoCard extends StatelessWidget {
  const NewsTopicVideoCard({super.key, required this.video});
  final NewsVideo video;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return _CenteredScroll(
      builder:
          (context, box) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'news_story_video_label'.tr(),
                style: tt.labelLarge?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppDimens.sp8),
              NewsInlineVideo(video: video, maxHeight: videoMaxHeight(box)),
              const SizedBox(height: AppDimens.sp16),
              Text(video.title, style: _headline(context)),
            ],
          ),
    );
  }
}

/// El video dentro de la tarjeta: primero la miniatura con el botón de
/// reproducir (no hay reproducción automática); al tocarlo, el reproductor
/// oficial de YouTube en el mismo lugar. Si falla (no embebible, error 153
/// de las WebView de Android), queda "Ver en YouTube". Al pasar a otra
/// tarjeta el reproductor se desarma (el PageView no guarda las páginas que
/// no se ven) y al cambiar de pestaña también (TickerMode), así que el
/// video se corta solo.
class NewsInlineVideo extends ConsumerStatefulWidget {
  const NewsInlineVideo({super.key, required this.video, this.maxHeight});
  final NewsVideo video;

  /// Alto máximo del video (en pantallas chicas se achica y se centra).
  final double? maxHeight;

  @override
  ConsumerState<NewsInlineVideo> createState() => _NewsInlineVideoState();
}

class _NewsInlineVideoState extends ConsumerState<NewsInlineVideo> {
  var _playing = false;
  late var _failed = !widget.video.embeddable;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Noticias es una rama del shell: al cambiar de pestaña sigue viva pero
    // con TickerMode apagado. El WebView no lo respeta, así que se desarma
    // el reproductor para que el video no siga sonando.
    if (!TickerMode.valuesOf(context).enabled && _playing) _playing = false;
  }

  void _openOnYoutube() {
    final uri = Uri.tryParse(widget.video.url);
    if (uri == null) return;
    ref.read(dailyBriefUrlLauncherProvider)(uri).catchError((_) => false);
  }

  void _play() {
    NewsActions.videoOpened(ref, widget.video);
    if (_failed) {
      // Ya estaba caído: el servidor lo marcó no embebible o el reproductor
      // falló antes en esta tarjeta (ese motivo ya se registró).
      if (!widget.video.embeddable) {
        NewsActions.videoFailed(
          ref,
          widget.video,
          reason: 'server_not_embeddable',
          where: 'feed',
        );
      }
      _openOnYoutube();
      return;
    }
    setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final video = widget.video;
    final attribution = 'news_video_attribution'.tr(
      namedArgs: {'channel': video.channel},
    );
    final Widget media;
    if (_playing && !_failed) {
      media = ref.watch(newsVideoPlayerBuilderProvider)(
        context,
        video.videoId,
        (reason) {
          NewsActions.videoFailed(ref, video, reason: reason, where: 'feed');
          if (mounted) {
            setState(() {
              _failed = true;
              _playing = false;
            });
          }
        },
      );
    } else {
      media = Semantics(
        button: true,
        label:
            '${_failed ? 'news_video_open'.tr() : 'news_story_play'.tr()}. '
            '${video.title}. $attribution',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: _play,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: colors.inverse),
              NewsPhoto(url: video.thumbnail, radius: 0),
              Positioned(
                left: AppDimens.sp8,
                right: AppDimens.sp8,
                bottom: AppDimens.sp8,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.inverse.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(AppDimens.radiusSm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        _failed ? 'news_video_open'.tr() : attribution,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelSmall?.copyWith(color: colors.onInverse),
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.onInverse,
                  ),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(
                      _failed
                          ? Icons.open_in_new_rounded
                          : Icons.play_arrow_rounded,
                      size: 32,
                      color: colors.inverse,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final player = ClipRRect(
      borderRadius: BorderRadius.circular(AppDimens.radiusXl),
      child: AspectRatio(aspectRatio: 16 / 9, child: media),
    );
    final max = widget.maxHeight;
    if (max == null) return player;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max * 16 / 9),
        child: player,
      ),
    );
  }
}

/// "El mercado hoy": el porqué en una frase, las referencias y el acceso a
/// la pantalla completa. Se pide recién al llegar a esta tarjeta.
class NewsMarketCard extends ConsumerStatefulWidget {
  const NewsMarketCard({super.key});

  @override
  ConsumerState<NewsMarketCard> createState() => _NewsMarketCardState();
}

class _NewsMarketCardState extends ConsumerState<NewsMarketCard> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      if (ref.read(marketTodayProvider).phase != NewsLoadPhase.loading) {
        ref.read(marketTodayProvider.notifier).load();
      }
    });
  }

  static const maxInstruments = 4;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final state = ref.watch(marketTodayProvider);
    final bundle = state.bundle;
    return _CenteredScroll(
      builder:
          (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NewsSectionTitle('news_story_market_title'.tr()),
              const SizedBox(height: AppDimens.sp12),
              LoadingSwitcher(
                loading: bundle == null && state.phase == NewsLoadPhase.loading,
                placeholder:
                    (_) => SizedBox(
                      height: 160,
                      child: PortyLoader(
                        messages: LoaderPhrases.marketToday.lines(),
                      ),
                    ),
                child: (context) {
                  if (bundle == null ||
                      (bundle.pulse.isEmpty && bundle.instruments.isEmpty)) {
                    return NewsPortyLine(
                      messageKey: 'market_empty',
                      mood:
                          bundle == null && !state.disabled
                              ? PortyAvatarState.concerned
                              : PortyAvatarState.idle,
                      text:
                          bundle == null
                              ? 'market_today_error'.tr()
                              : 'market_today_empty'.tr(),
                    );
                  }
                  final fact = bundle.pulse.firstOrNull;
                  final source =
                      fact == null ? null : bundle.sourceOf(fact.sourceIds);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NewsPortyLine(
                        messageKey: 'market',
                        text: 'news_porty_market'.tr(),
                      ),
                      if (fact != null) ...[
                        const SizedBox(height: AppDimens.sp12),
                        Text(
                          fact.text,
                          style: tt.bodyLarge?.copyWith(
                            color: colors.textPrimary,
                            height: 1.45,
                          ),
                        ),
                        if (source != null) ...[
                          const SizedBox(height: AppDimens.sp6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: CitationChip(
                              source: source.source,
                              onTap:
                                  () => NewsActions.read(
                                    ref,
                                    source.url,
                                    kind: 'market',
                                  ),
                            ),
                          ),
                        ],
                      ],
                      if (bundle.instruments.isNotEmpty) ...[
                        const SizedBox(height: AppDimens.sp12),
                        for (final i in bundle.instruments.take(maxInstruments))
                          _InstrumentLine(instrument: i),
                      ],
                      const SizedBox(height: AppDimens.sp8),
                      Text(
                        'news_ai_notice_short'.tr(),
                        style: tt.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppDimens.sp12),
              Align(
                alignment: Alignment.centerLeft,
                child: NewsPill(
                  label: 'news_story_market_cta'.tr(),
                  onTap: () => context.pushNamed(MarketTodayRouter.routeName),
                ),
              ),
            ],
          ),
    );
  }
}

class _InstrumentLine extends StatelessWidget {
  const _InstrumentLine({required this.instrument});
  final NewsInstrument instrument;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final pct = instrument.pct;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Row(
        children: [
          Expanded(
            child: Text(
              instrument.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.bodyLarge?.copyWith(color: colors.textPrimary),
            ),
          ),
          Text(
            pct == null ? '—' : AppNumberFormat.percent(pct),
            style: tt.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: pct == null ? colors.textSecondary : colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Un tema que sigue: hasta tres frases del resumen, el medio de la primera
/// y el acceso al tema completo.
class NewsTopicCard extends StatelessWidget {
  const NewsTopicCard({super.key, required this.digest, required this.bundle});

  final NewsTopicDigest digest;
  final NewsBundle bundle;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final source = bundle.sourceOf(digest.lines.first.sourceIds);
    return _CenteredScroll(
      builder:
          (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'news_story_topic_label'.tr(),
                style: tt.labelLarge?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppDimens.sp4),
              NewsSectionTitle(digest.label),
              const SizedBox(height: AppDimens.sp16),
              for (final line in digest.lines.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: AppDimens.sp12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 9),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.accentWarm,
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox(width: 6, height: 6),
                        ),
                      ),
                      const SizedBox(width: AppDimens.sp12),
                      Expanded(
                        child: Text(
                          line.text,
                          style: tt.bodyLarge?.copyWith(
                            color: colors.textPrimary,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (source != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: CitationChip(source: source.source),
                ),
              const SizedBox(height: AppDimens.sp8),
              Text(
                'news_ai_notice_short'.tr(),
                style: tt.bodySmall?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppDimens.sp12),
              Align(
                alignment: Alignment.centerLeft,
                child: NewsPill(
                  label: 'news_story_topic_cta'.tr(),
                  onTap:
                      () => context.pushNamed(
                        NewsTopicRouter.routeName,
                        extra: digest.topicId,
                      ),
                ),
              ),
            ],
          ),
    );
  }
}

/// Porty cierra: "Ya estás al día", con atajos al brief, al chat, a elegir
/// temas y de vuelta al principio.
class NewsOutroCard extends ConsumerWidget {
  const NewsOutroCard({
    super.key,
    required this.story,
    required this.onRestart,
    required this.canPickTopics,
  });

  final NewsOutroStory story;
  final VoidCallback onRestart;
  final bool canPickTopics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(),
        PortyChatLink(
          child: const ExcludeSemantics(
            child: PortyAvatar(
              size: 64,
              state: PortyAvatarState.answered,
              animated: true,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp20),
        Semantics(
          header: true,
          child: Text(
            'news_story_outro_title'.tr(),
            style: tt.headlineSmall?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp8),
        Text(
          'news_story_outro_body'.tr(),
          style: tt.bodyLarge?.copyWith(
            color: colors.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: AppDimens.sp16),
        Wrap(
          spacing: AppDimens.sp8,
          children: [
            NewsPill(
              label: 'news_story_outro_ask'.tr(),
              filled: true,
              onTap: () => GotoAssistant().navigate(context: context),
            ),
            if (!story.hasTopics && canPickTopics)
              NewsPill(
                label: 'news_story_outro_topics'.tr(),
                onTap: () => context.pushNamed(NewsPreferencesRouter.routeName),
              ),
          ],
        ),
        const Spacer(),
        const NewsDisclaimer(),
        Center(
          child: TextButton.icon(
            onPressed: onRestart,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, AppDimens.touchTarget),
              foregroundColor: colors.textSecondary,
            ),
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
            label: Text('news_story_restart'.tr()),
          ),
        ),
      ],
    );
  }
}
