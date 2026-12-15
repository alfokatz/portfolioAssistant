import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_bundle.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_format.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_asset_sheet.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_pages.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_widgets.dart';
import 'package:portfolio_assistant/features/daily_brief/view/widgets/daily_brief_feedback.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_cards.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_chips.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/news_headline_row.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// Portada: Porty con la cara del día, el titular grande y una frase corta.
/// Sin montos: el detalle está en cada activo.
class BriefCoverView extends StatelessWidget {
  const BriefCoverView({super.key, required this.brief});

  final DailyBrief brief;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final pct = brief.numbers.pct;
    final flat = !pct.isFinite || pct.abs() < 0.05;
    final headline = (flat
            ? 'brief_story_headline_flat'
            : pct > 0
            ? 'brief_story_headline_up'
            : 'brief_story_headline_down')
        .tr(namedArgs: {'pct': '\u0001'});
    final parts = headline.split('\u0001');
    final courtesyText =
        !brief.courtesy
            ? null
            : brief.courtesyNumber != null && brief.courtesyTotal != null
            ? 'daily_brief_courtesy_n'.tr(
              namedArgs: {
                'n': '${brief.courtesyNumber}',
                'total': '${brief.courtesyTotal}',
              },
            )
            : 'daily_brief_courtesy'.tr();
    return BriefStoryFrame(
      bottom: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              'brief_story_hint'.tr(),
              textAlign: TextAlign.center,
              style: tt.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
          const SizedBox(width: AppDimens.sp4),
          Icon(
            Icons.chevron_right_rounded,
            size: AppDimens.iconMd,
            color: colors.textSecondary,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppDimens.sp24),
          ExcludeSemantics(
            // El dibujo de Porty trae aire a la izquierda: se corre para que
            // su borde quede en el margen, como el titular.
            child: Transform.translate(
              offset: const Offset(-13, 0),
              child: PortyAvatar(
                size: 96,
                state: DailyBriefFormat.moodOf(pct),
                animated: true,
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp32),
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: parts.first),
                  if (!flat)
                    TextSpan(
                      text: AppNumberFormat.percent(pct.abs(), signed: false),
                      style: TextStyle(color: colors.pnlColor(pct)),
                    ),
                  if (parts.length > 1) TextSpan(text: parts.last),
                ],
              ),
              style: tt.displayMedium?.copyWith(
                fontSize: 38,
                height: 1.1,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp12),
          Text(
            'brief_porty_intro'.tr(),
            style: tt.bodyLarge?.copyWith(
              fontSize: 19,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
          if (courtesyText != null) ...[
            const SizedBox(height: AppDimens.sp16),
            Text(
              courtesyText,
              style: tt.bodyMedium?.copyWith(
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un activo: logo grande, ticker, % del día y la nota (con su cita) o, si no
/// hay nota, solo si sumó o restó. Aporte y peso van en el detalle.
class BriefAssetView extends StatelessWidget {
  const BriefAssetView({
    super.key,
    required this.page,
    required this.brief,
    required this.actions,
    required this.weights,
  });

  final BriefAssetPage page;
  final DailyBrief brief;
  final BriefStoryActions actions;
  final Map<String, double> weights;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final m = page.mover;
    final g = page.group;
    final first = g?.first;
    final source = brief.sourceOf(first?.newsId);
    final String? fallback =
        m == null || g != null || m.contributionAbs == 0
            ? null
            : (m.contributionAbs > 0
                ? 'brief_story_mover_up'
                : 'brief_story_mover_down');
    return BriefStoryFrame(
      bottom: Align(
        alignment: Alignment.centerLeft,
        child: NewsPill(
          label: 'brief_story_detail'.tr(),
          onTap:
              () => BriefAssetSheet.show(
                context,
                ticker: page.ticker,
                brief: brief,
                actions: actions,
                mover: m,
                weightPct: weights[page.ticker.trim().toUpperCase()],
                group: g,
                skipFirstNote: true,
              ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppDimens.sp16),
          ExcludeSemantics(
            child: QaTickerAvatar(ticker: page.ticker, size: 96),
          ),
          const SizedBox(height: AppDimens.sp20),
          Semantics(
            header: true,
            child: Text(
              page.ticker,
              style: tt.titleLarge?.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (m != null && m.pct.isFinite)
            Text(
              DailyBriefFormat.pct(m.pct),
              style: tt.displayLarge?.copyWith(
                fontSize: 56,
                color: colors.pnlColor(m.pct),
              ),
            ),
          const SizedBox(height: AppDimens.sp20),
          if (first != null)
            BriefCitedText(
              text: first.text,
              style: tt.bodyLarge?.copyWith(
                fontSize: 20,
                height: 1.4,
                color: colors.textPrimary,
              ),
              source: source,
              index: BriefCitations().indexOf(first.newsId!),
              onTap: () => actions.onRead('headline', source),
            )
          else if (fallback != null)
            Text(
              fallback.tr(),
              style: tt.bodyLarge?.copyWith(
                fontSize: 20,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Los seguidos: una fila por ticker con su logo y la nota; tocarla abre el
/// detalle.
class BriefWatchView extends StatelessWidget {
  const BriefWatchView({
    super.key,
    required this.page,
    required this.brief,
    required this.actions,
  });

  final BriefWatchPage page;
  final DailyBrief brief;
  final BriefStoryActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final citations = BriefCitations();
    return BriefStoryFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BriefStoryTitle('brief_chapter_watch'.tr()),
          const SizedBox(height: AppDimens.sp16),
          for (final g in page.groups)
            BriefLogoRow(
              ticker: g.ticker,
              semanticsLabel: '${g.ticker}. ${g.first.text}',
              onTap:
                  () => BriefAssetSheet.show(
                    context,
                    ticker: g.ticker,
                    brief: brief,
                    actions: actions,
                    group: g,
                  ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.ticker,
                    style: tt.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp4),
                  BriefCitedText(
                    text: g.first.text,
                    style: tt.bodyLarge?.copyWith(
                      height: 1.4,
                      color: colors.textPrimary,
                    ),
                    source: brief.sourceOf(g.first.newsId),
                    index: citations.indexOf(g.first.newsId!),
                    onTap:
                        () => actions.onRead(
                          'watch',
                          brief.sourceOf(g.first.newsId),
                        ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Mercado: los hechos del día, cada uno con su cita, cómo te toca (si Porty
/// lo conecta con tu cartera) y el acceso al tema.
class BriefMarketView extends StatelessWidget {
  const BriefMarketView({
    super.key,
    required this.brief,
    required this.actions,
  });

  final DailyBrief brief;
  final BriefStoryActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final citations = BriefCitations();
    return BriefStoryFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BriefStoryTitle('brief_chapter_market'.tr()),
          const SizedBox(height: AppDimens.sp16),
          for (final fact in brief.market)
            Builder(
              builder: (context) {
                final id = fact.sourceIds.firstWhere(
                  (i) => brief.sourceOf(i) != null,
                  orElse: () => '',
                );
                final source = brief.sourceOf(id.isEmpty ? null : id);
                final topic = fact.topicId;
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: colors.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BriefCitedText(
                        text: fact.text,
                        style: tt.bodyLarge?.copyWith(
                          fontSize: 18,
                          height: 1.45,
                          color: colors.textPrimary,
                        ),
                        source: source,
                        index: id.isEmpty ? 0 : citations.indexOf(id),
                        onTap: () => actions.onRead('macro', source),
                      ),
                      if (fact.connection != null) ...[
                        const SizedBox(height: AppDimens.sp8),
                        WhyChip(fact.connection!),
                      ],
                      if (topic != null)
                        TextButton(
                          onPressed: () => actions.onOpenTopic(topic),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, AppDimens.touchTarget),
                            padding: EdgeInsets.zero,
                            foregroundColor: colors.accentBlue,
                          ),
                          child: Text('brief_see_topic'.tr()),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// "Atento a": resultados (con el logo de la empresa) y la señal de
/// concentración.
class BriefHeadsView extends StatelessWidget {
  const BriefHeadsView({super.key, required this.brief, required this.actions});

  final DailyBrief brief;
  final BriefStoryActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final line = tt.bodyLarge?.copyWith(
      height: 1.35,
      fontWeight: FontWeight.w600,
      color: colors.textPrimary,
    );
    TextButton link(String label, VoidCallback onTap) => TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, AppDimens.touchTarget),
        padding: EdgeInsets.zero,
        foregroundColor: colors.accentBlue,
      ),
      child: Text(label),
    );
    return BriefStoryFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BriefStoryTitle('brief_story_heads_title'.tr()),
          const SizedBox(height: AppDimens.sp16),
          for (final e in brief.earnings)
            BriefLogoRow(
              ticker: e.ticker,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppDimens.sp4),
                    child: Text(
                      DailyBriefFormat.earnings(context, e),
                      style: line,
                    ),
                  ),
                  if (!e.reported)
                    Text(
                      'daily_brief_estimated'.tr(),
                      style: tt.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  if (e.reported && (e.url ?? '').isNotEmpty)
                    link(
                      'daily_brief_earnings_source'.tr(),
                      () => actions.onRead(
                        'earnings',
                        BriefSource(
                          title: e.ticker,
                          source: 'SEC',
                          domain: 'sec.gov',
                          url: e.url ?? '',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          for (final s in brief.signals)
            if (s.kind == 'concentration' &&
                s.ticker != null &&
                s.weightPct != null)
              BriefLogoRow(
                ticker: s.ticker!,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppDimens.sp4),
                  child: Text(
                    'daily_brief_signal_concentration'.tr(
                      namedArgs: {
                        'ticker': s.ticker!,
                        'pct': DailyBriefFormat.weight(s.weightPct!),
                      },
                    ),
                    style: line,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Cierre: Porty se despide, el aviso de plan (Free), "Ver todas las
/// noticias" y "Preguntale a Porty", "¿Te sirvió?" y el pie de resumen
/// automático (obligatorio: no es una recomendación).
class BriefCloseView extends StatelessWidget {
  const BriefCloseView({super.key, required this.brief, required this.actions});

  final DailyBrief brief;
  final BriefStoryActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return BriefStoryFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppDimens.sp16),
          PortySays(
            messageKey: 'brief-close',
            message: Text(
              'brief_story_close_line'.tr(),
              style: PortySays.style(context),
            ),
          ),
          if (brief.teaser != null) _Teaser(onTap: actions.onTeaser),
          const SizedBox(height: AppDimens.sp24),
          Align(
            alignment: Alignment.centerLeft,
            child: NewsHeadlineActions(
              // "Ver todas las noticias": solo con el feed prendido.
              readLabel:
                  actions.feedAvailable ? 'daily_brief_see_all'.tr() : null,
              onRead: actions.feedAvailable ? actions.onSeeAll : null,
              askLabel: 'daily_brief_ask_porty'.tr(),
              onAsk: actions.onAskPorty,
            ),
          ),
          const SizedBox(height: AppDimens.sp16),
          DailyBriefFeedback(onAnswer: actions.onFeedback),
          const SizedBox(height: AppDimens.sp24),
          Divider(height: 1, thickness: 1, color: colors.border),
          const SizedBox(height: AppDimens.sp16),
          Text(
            DailyBriefFormat.asOf(context, brief.asOf),
            textAlign: TextAlign.center,
            style: tt.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppDimens.sp8),
          Text(
            'news_ai_notice'.tr(),
            textAlign: TextAlign.center,
            style: tt.labelSmall?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// El aviso de plan de Free: dice qué trae el plan siguiente, sin ticker ni
/// cifras de lo que se pierde.
class _Teaser extends StatelessWidget {
  const _Teaser({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.sp24),
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppDimens.radiusLg),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppDimens.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppDimens.sp8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'daily_brief_teaser_premium'.tr(),
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textPrimary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: AppDimens.sp4),
                        Text(
                          'daily_brief_teaser_cta'.tr(),
                          style: tt.labelLarge?.copyWith(
                            color: colors.accentBlue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
