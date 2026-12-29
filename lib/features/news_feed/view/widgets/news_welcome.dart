import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_states.dart';
import 'package:portfolio_assistant/features/news_preferences/data/news_preferences_repository.dart';
import 'package:portfolio_assistant/features/news_preferences/domain/news_preferences.dart';
import 'package:portfolio_assistant/features/news_preferences/providers/news_preferences_provider.dart';
import 'package:portfolio_assistant/features/news_preferences/view/widgets/topic_grid.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_timing.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// La primera vez en Noticias, dos pasos: Porty cuenta qué hay acá y después
/// pregunta qué temas le interesan (los mismos bloques de Ajustes →
/// Noticias; cada toque ya se guarda).
class NewsWelcome extends ConsumerStatefulWidget {
  const NewsWelcome({
    super.key,
    required this.bottomInset,
    required this.onDone,
  });

  /// Lo que tapa la barra de abajo.
  final double bottomInset;

  /// Terminó. [topicsChanged]: tocó algún tema (el feed se pide de nuevo).
  final void Function({required bool topicsChanged}) onDone;

  @override
  ConsumerState<NewsWelcome> createState() => _NewsWelcomeState();
}

class _NewsWelcomeState extends ConsumerState<NewsWelcome> {
  bool _picking = false;
  final _changed = <String>{};

  void _pick() {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    setState(() => _picking = true);
    if (!ref.read(newsPreferencesProvider).loaded) {
      ref.read(newsPreferencesProvider.notifier).load();
    }
  }

  void _done(String exit) {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    ref.read(productEventsProvider).log(ProductEvent.newsIntroDone, {
      'exit': exit,
      'changed': _changed.length,
    });
    widget.onDone(topicsChanged: _changed.isNotEmpty);
  }

  Future<void> _toggle(NewsTopic topic, bool followed) async {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    final failure = await ref
        .read(newsPreferencesProvider.notifier)
        .setTopic(topic, followed: followed);
    if (failure == null) {
      _changed.add(topic.id);
      return;
    }
    if (!mounted) return;
    ref
        .read(alertProvider.notifier)
        .showError(
          message:
              failure is TopicLimitReached
                  ? 'news_prefs_topic_limit'.tr(
                    namedArgs: {'max': '${NewsPreferencesLimits.topics}'},
                  )
                  : 'news_prefs_error'.tr(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration:
                reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            child: SingleChildScrollView(
              key: ValueKey(_picking),
              padding: const EdgeInsets.fromLTRB(
                AppDimens.pageHorizontal,
                AppDimens.sp16,
                AppDimens.pageHorizontal,
                AppDimens.sp24,
              ),
              child: _picking ? _topics() : const _About(),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppDimens.pageHorizontal,
            AppDimens.sp8,
            AppDimens.pageHorizontal,
            AppDimens.sp8 + widget.bottomInset,
          ),
          child: Column(
            children: [
              PositionPrimaryButton(
                label:
                    (_picking ? 'news_welcome_done' : 'news_welcome_pick').tr(),
                onPressed: _picking ? () => _done('topics') : _pick,
              ),
              if (!_picking)
                Padding(
                  padding: const EdgeInsets.only(top: AppDimens.sp4),
                  child: TextButton(
                    onPressed: () => _done('skip'),
                    style: TextButton.styleFrom(
                      foregroundColor: context.customColors.textPrimary,
                      minimumSize: const Size(
                        AppDimens.touchTarget,
                        AppDimens.touchTarget,
                      ),
                    ),
                    child: Text('news_welcome_skip'.tr()),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topics() {
    final state = ref.watch(newsPreferencesProvider);
    final language = AppLanguage.code;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PortySays(
          opensChat: false,
          messageKey: 'topics',
          mood: PortyAvatarState.answered,
          message: Text('news_welcome_topics_title'.tr()),
          footnote: Text('news_welcome_topics_body'.tr()),
        ),
        const SizedBox(height: AppDimens.sp24),
        LoadingSwitcher(
          loading: !state.loaded && !state.loadFailed,
          placeholder:
              (_) => SizedBox(
                height: 240,
                child: PortyLoader(
                  messages: LoaderPhrases.newsPreferences.lines(),
                ),
              ),
          child:
              (_) =>
                  state.loaded
                      ? TopicGrid(
                        items: [
                          for (final topic in state.topics)
                            (
                              id: topic.id,
                              label: topic.label(language),
                              followed: state.isFollowed(topic),
                            ),
                        ],
                        onToggle:
                            (id, followed) => _toggle(
                              state.topics.firstWhere((t) => t.id == id),
                              followed,
                            ),
                      )
                      : NewsMessage(
                        messageKey: 'prefs_error',
                        failed: true,
                        text: 'news_prefs_error'.tr(),
                        actionLabel: 'retry'.tr(),
                        onAction:
                            () =>
                                ref
                                    .read(newsPreferencesProvider.notifier)
                                    .load(),
                      ),
        ),
      ],
    );
  }
}

/// Qué hay en Noticias, en tres líneas sin card.
class _About extends ConsumerWidget {
  const _About();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final empty = ref.watch(
      homeProvider.select((s) => s.summary?.valuations.isEmpty ?? false),
    );
    final rows = [
      (
        Icons.pie_chart_outline_rounded,
        'news_welcome_mine_title',
        // Sin cartera todavía no hay "lo tuyo": se dice, no se promete.
        empty ? 'news_welcome_mine_body_empty' : 'news_welcome_mine_body',
      ),
      (
        Icons.public_rounded,
        'news_welcome_market_title',
        'news_welcome_market_body',
      ),
      (
        Icons.tune_rounded,
        'news_welcome_topics_row_title',
        'news_welcome_topics_row_body',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PortySays(
          opensChat: false,
          messageKey: 'about',
          message: Text('news_welcome_title'.tr()),
        ),
        const SizedBox(height: AppDimens.sectionGap),
        for (final (i, (icon, title, body)) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: AppDimens.sp24),
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: PortySays.avatarSize,
                  child: Container(
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.chip,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 18, color: colors.onChip),
                  ),
                ),
                const SizedBox(width: AppDimens.sp12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.tr(),
                        style: tt.titleMedium?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppDimens.sp4),
                      Text(
                        body.tr(),
                        style: tt.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
