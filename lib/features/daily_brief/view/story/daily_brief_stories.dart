import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_pages.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_views.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_holdings_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// El brief como historias, una idea por pantalla: tocar la mitad derecha
/// avanza y la izquierda retrocede; también se desliza. Arriba, un segmento
/// por pantalla (tocarlo salta ahí). No avanza solo. Para el lector de
/// pantalla hay botones "anterior" y "siguiente", además del gesto.
class DailyBriefStories extends ConsumerStatefulWidget {
  const DailyBriefStories({
    super.key,
    required this.brief,
    required this.actions,
  });

  final DailyBrief brief;
  final BriefStoryActions actions;

  @override
  ConsumerState<DailyBriefStories> createState() => _DailyBriefStoriesState();
}

class _DailyBriefStoriesState extends ConsumerState<DailyBriefStories> {
  final _controller = PageController();
  int _index = 0;

  static const _pageDuration = Duration(milliseconds: 220);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int index, int count) {
    if (index < 0 || index >= count || index == _index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(index);
    } else {
      _controller.animateToPage(
        index,
        duration: _pageDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    QaColors.resolve(Theme.of(context).brightness);
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final brief = widget.brief;
    final pages = BriefStoryPage.of(brief);
    final index = _index.clamp(0, pages.length - 1);
    final isLast = index == pages.length - 1;
    final weights = ref.watch(newsHoldingWeightsProvider);

    Widget view(BriefStoryPage page) => switch (page) {
      BriefCoverPage() => BriefCoverView(brief: brief),
      final BriefAssetPage p => BriefAssetView(
        page: p,
        brief: brief,
        actions: widget.actions,
        weights: weights,
      ),
      final BriefWatchPage p => BriefWatchView(
        page: p,
        brief: brief,
        actions: widget.actions,
      ),
      BriefMarketPage() => BriefMarketView(
        brief: brief,
        actions: widget.actions,
      ),
      BriefHeadsPage() => BriefHeadsView(brief: brief, actions: widget.actions),
      BriefClosePage() => _KeepAlive(
        // El "¿Te sirvió?" se contesta una vez por apertura: volver al cierre
        // no lo reinicia.
        child: BriefCloseView(brief: brief, actions: widget.actions),
      ),
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimens.pageHorizontal,
          ),
          child: _Segments(
            pages: pages,
            index: index,
            onSelect: (i) => _go(i, pages.length),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              LayoutBuilder(
                builder:
                    (context, box) => GestureDetector(
                      // Los botones y citas de adentro ganan el toque; el resto
                      // de la pantalla avanza o retrocede según el lado.
                      behavior: HitTestBehavior.translucent,
                      excludeFromSemantics: true,
                      onTapUp:
                          (d) => _go(
                            d.localPosition.dx < box.maxWidth / 2
                                ? index - 1
                                : index + 1,
                            pages.length,
                          ),
                      child: PageView.builder(
                        controller: _controller,
                        itemCount: pages.length,
                        onPageChanged: (i) => setState(() => _index = i),
                        itemBuilder:
                            (context, i) => Semantics(
                              container: true,
                              label: 'brief_story_page'.tr(
                                namedArgs: {
                                  'n': '${i + 1}',
                                  'total': '${pages.length}',
                                },
                              ),
                              child: view(pages[i]),
                            ),
                      ),
                    ),
              ),
              // Para el lector de pantalla: lo mismo que el toque en cada
              // mitad, como botones. No se ven ni toman toques.
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _StepButton(
                    label: 'brief_story_prev'.tr(),
                    enabled: index > 0,
                    onTap: () => _go(index - 1, pages.length),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _StepButton(
                    label: 'brief_story_next'.tr(),
                    enabled: !isLast,
                    onTap: () => _go(index + 1, pages.length),
                  ),
                ),
              ),
            ],
          ),
        ),
        // El cierre trae el aviso completo; en las demás pantallas queda la
        // línea corta, para que nunca se lea un resumen sin saber que lo es.
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              AppDimens.sp4,
              AppDimens.pageHorizontal,
              AppDimens.sp12,
            ),
            child:
                isLast
                    ? const SizedBox.shrink()
                    : Text(
                      'news_ai_notice_short'.tr(),
                      textAlign: TextAlign.center,
                      style: tt.labelSmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
          ),
        ),
      ],
    );
  }
}

/// Un botón de avance solo para tecnologías de asistencia: no dibuja nada ni
/// toma toques (no tiene gesto, el toque lo resuelve la pantalla), pero el
/// lector de pantalla lo encuentra y lo activa.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: enabled ? onTap : null,
      child: const SizedBox(
        width: AppDimens.touchTarget,
        height: AppDimens.touchTarget,
      ),
    );
  }
}

/// Un segmento por pantalla: llenos hasta la actual. Tocar uno salta a esa
/// pantalla (la zona táctil es de 44 px; el segmento se ve de 4).
class _Segments extends StatelessWidget {
  const _Segments({
    required this.pages,
    required this.index,
    required this.onSelect,
  });

  final List<BriefStoryPage> pages;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Row(
      children: [
        for (var i = 0; i < pages.length; i++) ...[
          if (i > 0) const SizedBox(width: AppDimens.sp4),
          Expanded(
            child: Semantics(
              button: true,
              selected: i == index,
              label: 'brief_story_go'.tr(
                namedArgs: {
                  'n': '${i + 1}',
                  'total': '${pages.length}',
                  'title': pages[i].label,
                },
              ),
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onSelect(i),
                child: SizedBox(
                  height: AppDimens.touchTarget,
                  child: Center(
                    child: AnimatedContainer(
                      duration:
                          reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      height: 4,
                      decoration: BoxDecoration(
                        color:
                            i <= index
                                ? colors.textPrimary
                                : colors.textSecondary.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
