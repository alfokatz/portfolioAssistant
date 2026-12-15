import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/porty_screen_context.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_nav.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_bundle.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_numbers.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_format.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_stories.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_pages.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_topic_router.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_seen_provider.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_actions.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_feed_router.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_headline_row.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// El brief del día, como historias con scroll horizontal (ver
/// [DailyBriefStories]): ¿cómo cerró mi cartera?, ¿qué pesó?, ¿con qué noticias
/// coincidió? y ¿qué pasa en el mercado? Una pantalla sin nada que contar no
/// existe, y nada se muestra sin medio y link. Los números los pone la app
/// (los mismos de la línea 1D de la Home); el texto es de Porty.
class DailyBriefScreen extends ConsumerStatefulWidget {
  const DailyBriefScreen({super.key, this.day, this.source = 'home'});

  /// `YYYY-MM-DD`; sin valor, el de hoy.
  final String? day;

  /// De dónde se abrió (`push` | `home` | `feed`), para el evento.
  final String source;

  @override
  ConsumerState<DailyBriefScreen> createState() => _DailyBriefScreenState();
}

class _DailyBriefScreenState extends ConsumerState<DailyBriefScreen> {
  bool _opened = false;

  void _logOpened(DailyBrief brief) {
    if (_opened) return;
    _opened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Abrir el brief de hoy apaga el punto de Noticias.
      ref
          .read(newsSeenProvider.notifier)
          .markSeen(NewsSeenNotifier.markerFor(brief.day));
      ref.read(productEventsProvider).log(ProductEvent.dailyBriefOpened, {
        'source': widget.source,
        'variant': brief.variant.name,
        'courtesy': brief.courtesy,
        'tier': ref.read(dailyBriefTierProvider).name,
      });
    });
  }

  void _tapped(String kind) => ref.read(productEventsProvider).log(
    ProductEvent.dailyBriefItemTapped,
    {'kind': kind},
  );

  void _read(String kind, BriefSource? source) {
    final uri = Uri.tryParse(source?.url ?? '');
    if (uri == null) return;
    _tapped(kind);
    ref.read(dailyBriefUrlLauncherProvider)(uri).catchError((_) => false);
  }

  void _ask(String question, {required String from}) {
    ref.read(productEventsProvider).log(ProductEvent.dailyBriefAskPorty, {
      'from': from,
    });
    GotoAssistant(initialQuestion: question).navigate(context: context);
  }

  void _askAffects(String title, {BriefSource? source, String? ticker}) {
    ref.read(productEventsProvider).log(ProductEvent.newsHowAffectsTapped, {
      'from': 'brief',
    });
    GotoAssistant(
      initialQuestion: 'daily_brief_ask_affects'.tr(
        namedArgs: {'title': title},
      ),
      screen: PortyScreenContext.newsItem(
        PortyNewsItem(
          title: title,
          source: source?.source,
          url: source?.url,
          publishedAt: source?.publishedAt,
          ticker: ticker,
        ),
      ),
    ).navigate(context: context);
  }

  void _compare(String ticker, {required bool held, String? url}) =>
      NewsActions.compare(
        context,
        ref,
        subject: ticker,
        kind: NewsCompareSubject.ticker,
        from: 'brief',
        held: held,
        url: url,
      );

  void _openPaywall() {
    PortyHapticsService.maybeOf(context)?.lockedTap();
    _tapped('teaser');
    SubscriptionPaywallSheet.show(
      context,
      ref,
      reason: PaywallReason.heldNews,
      source: PaywallSource.dailyBrief,
      onUpgraded: () => ref.read(subscriptionProvider.notifier).refresh(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dailyBriefControllerProvider);
    final today = DailyBriefNumbers.dayKey(DateTime.now());
    final wanted = widget.day ?? today;
    final brief = state.brief?.day == wanted ? state.brief : null;
    if (brief != null) _logOpened(brief);
    final loading = brief == null && state.phase == DailyBriefPhase.loading;
    final colors = context.customColors;
    final date = brief == null ? null : DateTime.tryParse(brief.day);
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title:
            brief == null || date == null
                ? null
                : Text(
                  'brief_dateline'.tr(
                    namedArgs: {
                      'day': DailyBriefFormat.weekdayDay(context, date),
                      'min': '${DailyBriefFormat.readMinutes(brief)}',
                    },
                  ),
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
                ),
      ),
      body: LoadingSwitcher(
        loading: loading,
        placeholder:
            (_) => PortyLoader(
              message:
                  state.generating
                      ? 'daily_brief_generating'.tr()
                      : 'loader_one_moment'.tr(),
            ),
        child:
            (_) =>
                brief == null
                    ? _Empty(
                      failed: state.failed,
                      onRetry:
                          () =>
                              ref
                                  .read(dailyBriefControllerProvider.notifier)
                                  .retry(),
                    )
                    : DailyBriefStories(
                      key: ValueKey(brief.day),
                      brief: brief,
                      actions: BriefStoryActions(
                        canCompare: state.status.piece('compare'),
                        feedAvailable: ref.watch(newsFeedAvailableProvider),
                        onRead: _read,
                        onAskAffects: _askAffects,
                        onCompare: _compare,
                        onAskPorty:
                            () => _ask(
                              'daily_brief_ask_question'.tr(),
                              from: 'footer',
                            ),
                        onTeaser: _openPaywall,
                        onOpenTopic: (id) {
                          _tapped('topic');
                          context.pushNamed(
                            NewsTopicRouter.routeName,
                            extra: id,
                          );
                        },
                        onSeeAll: () {
                          _tapped('see_all');
                          // Noticias es una pestaña: se va a ella (no se apila).
                          context.goNamed(
                            NewsFeedRouter.routeName,
                            extra: NewsFeedRouter.args(source: 'brief'),
                          );
                        },
                        onFeedback:
                            (useful, reason) => ref
                                .read(productEventsProvider)
                                .log(ProductEvent.dailyBriefFeedback, {
                                  'useful': useful,
                                  if (reason != null) 'reason': reason,
                                }),
                      ),
                    ),
      ),
    );
  }
}

/// Sin brief de hoy (o no se pudo armar): Porty lo dice, sin caja vacía.
class _Empty extends StatelessWidget {
  const _Empty({required this.failed, required this.onRetry});
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(AppDimens.pageHorizontal),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PortySays(
            messageKey: failed ? 'error' : 'empty',
            mood: failed ? PortyAvatarState.concerned : PortyAvatarState.idle,
            message: Text(
              (failed ? 'daily_brief_error_title' : 'daily_brief_empty_title')
                  .tr(),
              style: PortySays.style(context),
            ),
          ),
          const SizedBox(height: AppDimens.sp12),
          Text(
            (failed ? 'daily_brief_error_body' : 'daily_brief_empty_body').tr(),
            style: tt.bodyMedium?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
          if (failed) ...[
            const SizedBox(height: AppDimens.sp16),
            NewsHeadlineActions(readLabel: 'retry'.tr(), onRead: onRetry),
          ],
        ],
      ),
    );
  }
}
