import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_history_point.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_bundle.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_numbers.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_format.dart';
import 'package:portfolio_assistant/features/display_currency/domain/display_money.dart';
import 'package:portfolio_assistant/features/display_currency/view/display_money_scope.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_feed_router.dart';
import 'package:portfolio_assistant/features/news_feed/view/news_actions.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/motion_aware_size.dart';

/// Una fila de la tarjeta: una posición que movió la cartera y, si Porty la
/// explicó con una nota, su línea y la nota de la que cuelga.
class TodayMover {
  const TodayMover({required this.mover, this.line, this.source});

  final BriefMover mover;

  /// La línea de Porty sobre por qué se movió (`brief.why`), si hay.
  final String? line;

  /// La nota de esa línea (medio, título, link).
  final BriefSource? source;

  /// Las posiciones que más pesaron en el día (por aporte en $, de mayor a
  /// menor), cada una con su línea de "por qué" si el brief la tiene.
  static List<TodayMover> of(DailyBrief brief, {int max = 3}) {
    final movers = [...brief.numbers.movers]..sort(
      (a, b) => b.contributionAbs.abs().compareTo(a.contributionAbs.abs()),
    );
    return [
      for (final m in movers.take(max))
        () {
          final why =
              brief.why
                  .where(
                    (l) => l.ticker.toUpperCase() == m.ticker.toUpperCase(),
                  )
                  .firstOrNull;
          return TodayMover(
            mover: m,
            line: why?.text.trim().isEmpty ?? true ? null : why!.text.trim(),
            source: brief.sourceOf(why?.newsId),
          );
        }(),
    ];
  }
}

/// "Hoy en tu cartera": la tarjeta destacada de la Home, debajo del valor de
/// la cartera, y todo lo que queda del brief del día (2026-12-15: la pantalla
/// del brief se pisaba con el informe semanal). Porty dice cuánto se movió la
/// cartera y abajo van las 3 posiciones que más pesaron, con logo, % y la
/// línea de por qué; tocar una abre "¿Cómo me afecta?" con su nota. Sigue
/// "Ver todas las noticias" si la pestaña Noticias está disponible y, al pie,
/// [footer] (en la Home, "También te marco N cosas").
///
/// Cuándo aparece (decisión de producto, simple y coherente con el brief):
/// - Con el interruptor `daily_brief` apagado, sin cartera, en fin de semana,
///   en un día sin cierre nuevo o sin respuesta del servidor
///   (`DailyBriefPhase.hidden`): **no ocupa lugar**. No se muestra "la última
///   nota" de otro día: la tarjeta es de *hoy*; el resto de las noticias
///   están en la pestaña Noticias.
/// - Mientras se calcula (o Porty escribe): Porty pensando y "estoy
///   preparando tu brief", sin botón.
/// - Con brief: la frase y las filas. Sin notas (plan Free, día sin
///   titulares), cada fila dice cuánto sumó o restó.
class DailyBriefTodayCard extends ConsumerStatefulWidget {
  const DailyBriefTodayCard({
    super.key,
    required this.history,
    required this.lots,
    this.footer,
    this.footerCount = 0,
  });

  /// Lo que va al pie del detalle, debajo de las noticias (en la Home, lo
  /// que Porty marca hoy: un solo bloque de Porty). Se encarga de su propio
  /// divisor y, sin nada para mostrar, no ocupa lugar.
  final Widget? footer;

  /// Cuántas cosas trae [footer]: la franja lo avisa en una línea.
  final int footerCount;

  /// El historial de la Home (`HomeState.history`): de ahí sale el número.
  final List<PortfolioHistoryPoint> history;

  /// Las compras de la cartera (de `PortfolioSummary.lots`).
  final List<Position> lots;

  /// Cuántas posiciones se muestran.
  static const maxMovers = 3;

  @override
  ConsumerState<DailyBriefTodayCard> createState() =>
      _DailyBriefTodayCardState();
}

class _DailyBriefTodayCardState extends ConsumerState<DailyBriefTodayCard> {
  @override
  void initState() {
    super.initState();
    _ensure();
  }

  @override
  void didUpdateWidget(DailyBriefTodayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lots, widget.lots) ||
        !identical(oldWidget.history, widget.history)) {
      _ensure();
    }
  }

  /// Después del frame: un provider no se modifica en medio de un build.
  void _ensure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(dailyBriefControllerProvider.notifier)
          .ensureFor(widget.history, widget.lots);
    });
  }

  void _seeNews() {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    _closeDetail();
    // Noticias es una pestaña: se va a ella (no se apila).
    context.goNamed(
      NewsFeedRouter.routeName,
      extra: NewsFeedRouter.args(source: 'home_card'),
    );
  }

  /// La hoja del detalle vive en el navegador raíz (por encima de la barra
  /// de pestañas): se cierra antes de ir a otra pestaña o de abrir el chat,
  /// que si no quedaría debajo de ella.
  void _closeDetail() => Navigator.of(
    context,
    rootNavigator: true,
  ).popUntil((r) => r is! ModalBottomSheetRoute);

  void _ask(TodayMover m) {
    final source = m.source;
    if (source == null) return;
    PortyHapticsService.maybeOf(context)?.selectionTap();
    _closeDetail();
    NewsActions.askAffects(
      context,
      ref,
      title: source.title.trim().isEmpty ? m.line! : source.title,
      from: 'home_card',
      source: source.source,
      url: source.url,
      publishedAt: source.publishedAt,
      ticker: m.mover.ticker,
    );
  }

  /// El detalle del día en una hoja con el fondo de las demás hojas (la
  /// superficie oscura es solo de la franja de la Home): las posiciones que más movieron, las noticias y, al pie, lo que Porty marca.
  void _openDetail() {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    showModalBottomSheet<void>(
      context: context,
      // Por encima de la barra de pestañas y del botón +, que viven en el
      // shell: con el navegador de la pestaña, la hoja queda debajo de ellos.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder:
          (sheet) => _TodayDetail(
            footer: widget.footer,
            onAsk: _ask,
            onSeeNews: _seeNews,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dailyBriefControllerProvider);
    if (state.phase == DailyBriefPhase.hidden) return const SizedBox.shrink();
    final brief = state.phase == DailyBriefPhase.ready ? state.brief : null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        AppDimens.sectionGap,
      ),
      child: MotionAwareSize(
        duration: const Duration(milliseconds: 220),
        child: AnimatedSwitcher(
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey(brief == null ? 'loading' : 'ready-${brief.day}'),
            child: _TodayShell(
              onTap: brief == null ? null : _openDetail,
              child:
                  brief == null
                      ? _Preparing(color: context.customColors.onInverse)
                      : _Strip(brief: brief, marks: widget.footerCount),
            ),
          ),
        ),
      ),
    );
  }
}

/// La superficie oscura de la tarjeta (token `inverse`: tinta en claro, un
/// escalón sobre la card en oscuro). Plana, sin sombra.
class _TodayShell extends StatelessWidget {
  const _TodayShell({required this.child, this.onTap});
  final Widget child;

  /// Null mientras Porty prepara el día: no hay detalle que abrir.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppDimens.radiusXl),
      side: BorderSide(color: colors.inverseLine),
    );
    return Semantics(
      button: onTap != null,
      onTapHint: onTap == null ? null : 'today_card_open_hint'.tr(),
      child: Material(
        color: colors.inverse,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimens.cardPadding,
              vertical: AppDimens.sp16,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// La hoja del detalle: lo que antes era la tarjeta entera. Lee el brief en
/// vivo (si se oculta una fila de lo marcado, la hoja lo refleja).
class _TodayDetail extends ConsumerWidget {
  const _TodayDetail({
    required this.footer,
    required this.onAsk,
    required this.onSeeNews,
  });

  final Widget? footer;
  final ValueChanged<TodayMover> onAsk;
  final VoidCallback onSeeNews;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(dailyBriefControllerProvider);
    final brief = state.phase == DailyBriefPhase.ready ? state.brief : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.cardPadding,
        0,
        AppDimens.cardPadding,
        AppDimens.sp24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (brief == null)
            _Preparing(color: context.customColors.textPrimary)
          else
            _Ready(
              brief: brief,
              onAsk: onAsk,
              onSeeNews:
                  ref.watch(newsFeedAvailableProvider) ? onSeeNews : null,
            ),
          if (footer case final f?) f,
        ],
      ),
    );
  }
}

/// La franja de la Home: Porty, cómo cerró el día en una frase, los logos
/// de las que más movieron y, si hay, "También te marco N cosas". Tocarla
/// abre el detalle.
class _Strip extends StatelessWidget {
  const _Strip({required this.brief, required this.marks});

  final DailyBrief brief;
  final int marks;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final movers = TodayMover.of(brief, max: DailyBriefTodayCard.maxMovers);
    return Row(
      children: [
        const ExcludeSemantics(child: PortyAvatar(size: 36, animated: true)),
        const SizedBox(width: AppDimens.sp12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'today_card_eyebrow'.tr(),
                style: tt.labelMedium?.copyWith(
                  color: colors.onInverseMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(
                  children: DailyBriefFormat.markedSpans(
                    _phrase(context, brief),
                    _bold,
                  ),
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: tt.titleSmall?.copyWith(
                  color: colors.onInverse,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                ),
              ),
              if (marks > 0) ...[
                const SizedBox(height: AppDimens.sp4),
                Text(
                  (marks == 1
                          ? 'porty_inbox_also_one'
                          : 'porty_inbox_also_many')
                      .tr(namedArgs: {'count': '$marks'}),
                  style: tt.labelMedium?.copyWith(
                    color: colors.accentWarm,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (movers.isNotEmpty) ...[
          const SizedBox(width: AppDimens.sp8),
          ExcludeSemantics(
            child: SizedBox(
              width: 24.0 + 16 * (movers.length - 1),
              height: 24,
              child: Stack(
                children: [
                  for (final (i, m) in movers.indexed)
                    Positioned(
                      left: 16.0 * i,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.inverse, width: 2),
                        ),
                        child: QaTickerAvatar(ticker: m.mover.ticker, size: 22),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(width: AppDimens.sp4),
        ExcludeSemantics(
          child: Icon(
            Icons.chevron_right_rounded,
            size: AppDimens.iconMd,
            color: colors.onInverseMuted,
          ),
        ),
      ],
    );
  }
}

const _bold = TextStyle(
  fontWeight: FontWeight.w700,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// "Tu cartera subió **0.4%**, **$21.00**." (o "quedó casi igual").
String _phrase(BuildContext context, DailyBrief brief) {
  final pct = brief.numbers.pct;
  final flat = !pct.isFinite || pct.abs() < 0.05;
  return (flat
          ? 'today_card_flat'
          : pct > 0
          ? 'today_card_up'
          : 'today_card_down')
      .tr(
        namedArgs: {
          'pct': DailyBriefFormat.weight(pct.abs()),
          'abs': _amount(context, brief.numbers.abs.abs()),
        },
      );
}

class _Preparing extends StatelessWidget {
  const _Preparing({required this.color});

  /// Texto según dónde va: la franja oscura o la hoja.
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          const ExcludeSemantics(
            child: PortyAvatar(
              size: 44,
              state: PortyAvatarState.thinking,
              animated: true,
            ),
          ),
          const SizedBox(width: AppDimens.sp12),
          Expanded(
            child: Text(
              'daily_brief_home_preparing'.tr(),
              style: tt.bodyLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Ready extends StatelessWidget {
  const _Ready({required this.brief, required this.onAsk, this.onSeeNews});

  final DailyBrief brief;
  final ValueChanged<TodayMover> onAsk;

  /// Null si la pestaña Noticias no está disponible: sin botón.
  final VoidCallback? onSeeNews;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final movers = TodayMover.of(brief, max: DailyBriefTodayCard.maxMovers);
    final phrase = _phrase(context, brief);
    const bold = _bold;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Cara normal: el contento/triste por rendimiento es solo del
            // informe semanal.
            const ExcludeSemantics(
              child: PortyAvatar(size: 40, animated: true),
            ),
            const SizedBox(width: AppDimens.sp12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'today_card_eyebrow'.tr(),
                    style: tt.labelMedium?.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Semantics(
                    liveRegion: true,
                    child: Text.rich(
                      TextSpan(
                        children: DailyBriefFormat.markedSpans(phrase, bold),
                      ),
                      style: tt.titleMedium?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        for (var i = 0; i < movers.length; i++) ...[
          i == 0
              ? const SizedBox(height: AppDimens.sp16)
              : Divider(height: 1, thickness: 1, color: colors.border),
          _MoverRow(
            item: movers[i],
            onTap: movers[i].source == null ? null : () => onAsk(movers[i]),
          ),
        ],
        if (onSeeNews case final see?) ...[
          Divider(height: 1, thickness: 1, color: colors.border),
          const SizedBox(height: AppDimens.sp4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: see,
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                minimumSize: const Size(0, AppDimens.touchTarget),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'today_card_cta'.tr(),
                    style: tt.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp4),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 16,
                    color: colors.textPrimary,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Logo, ticker y % del día; abajo, la línea de Porty sobre por qué se
/// movió o, sin nota, cuánto sumó o restó y cuánto pesa.
class _MoverRow extends StatelessWidget {
  const _MoverRow({required this.item, this.onTap});

  final TodayMover item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final m = item.mover;
    final detail =
        item.line ??
        (m.contributionAbs >= 0
                ? 'today_card_mover_added'
                : 'today_card_mover_subtracted')
            .tr(
              namedArgs: {
                'abs': _amount(context, m.contributionAbs.abs()),
                'weight': DailyBriefFormat.weight(m.weightPct),
              },
            );
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: QaTickerAvatar(ticker: m.ticker, size: 36)),
          const SizedBox(width: AppDimens.sp12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        m.ticker,
                        style: tt.titleSmall?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      DailyBriefFormat.pct(m.pct),
                      style: tt.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                    height: 1.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (item.source case final s?) ...[
                  const SizedBox(height: AppDimens.sp4),
                  Text(
                    'today_card_mover_ask'.tr(namedArgs: {'source': s.source}),
                    style: tt.labelMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      onTapHint: 'today_card_mover_hint'.tr(),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimens.radiusMd),
        child: row,
      ),
    );
  }
}

/// Un monto de tu plata en la tarjeta: oculto si el usuario tocó el ojito
/// del total (ver `amountsHiddenProvider`).
String _amount(BuildContext context, double usd) =>
    DisplayMoneyScope.of(context).hidden
        ? DisplayMoney.masked
        : AppNumberFormat.money(usd);
