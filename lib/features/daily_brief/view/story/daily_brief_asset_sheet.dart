import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_numbers.dart';
import 'package:portfolio_assistant/features/daily_brief/view/daily_brief_format.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_pages.dart';
import 'package:portfolio_assistant/features/daily_brief/view/story/daily_brief_story_widgets.dart';
import 'package:portfolio_assistant/features/display_currency/view/display_money_scope.dart';
import 'package:portfolio_assistant/features/news_feed/view/widgets/news_cards.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// El detalle de un activo: lo que en la pantalla no se ve de entrada (lo que
/// aportó al cierre y cuánto pesa en la cartera) y las otras notas, con las
/// acciones de siempre ("¿Cómo me afecta?", "Comparar").
class BriefAssetSheet extends StatelessWidget {
  const BriefAssetSheet({
    super.key,
    required this.ticker,
    required this.brief,
    required this.actions,
    this.mover,
    this.weightPct,
    this.group,
    this.skipFirstNote = false,
  });

  final String ticker;
  final DailyBrief brief;
  final BriefStoryActions actions;
  final BriefMover? mover;

  /// El peso en la cartera si no lo trae [mover].
  final double? weightPct;
  final BriefNoteGroup? group;

  /// La primera nota ya está en la pantalla: acá van solo las otras.
  final bool skipFirstNote;

  static Future<void> show(
    BuildContext context, {
    required String ticker,
    required DailyBrief brief,
    required BriefStoryActions actions,
    BriefMover? mover,
    double? weightPct,
    BriefNoteGroup? group,
    bool skipFirstNote = false,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (_) => BriefAssetSheet(
          ticker: ticker,
          brief: brief,
          actions: actions,
          mover: mover,
          weightPct: weightPct,
          group: group,
          skipFirstNote: skipFirstNote,
        ),
  );

  void _then(BuildContext context, VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    QaColors.resolve(Theme.of(context).brightness);
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final money = DisplayMoneyScope.of(context);
    final m = mover;
    final weight = m?.weightPct ?? weightPct;
    final g = group;
    final first = g?.first;
    final firstSource = brief.sourceOf(first?.newsId);
    final citations = BriefCitations();
    // La nota de la pantalla ya lleva la cita 1: las otras siguen la cuenta.
    if (skipFirstNote && first?.newsId != null) {
      citations.indexOf(first!.newsId!);
    }
    final notes = [if (g != null) ...g.lines.skip(skipFirstNote ? 1 : 0)];
    final bullet = tt.bodyLarge?.copyWith(
      height: 1.45,
      color: colors.textPrimary,
    );
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ),
          Text(
            value,
            style: tt.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        AppDimens.sp4,
        AppDimens.pageHorizontal,
        AppDimens.sp24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(child: QaTickerAvatar(ticker: ticker, size: 40)),
              const SizedBox(width: AppDimens.sp12),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    ticker,
                    style: tt.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              if (m != null && m.pct.isFinite)
                Text(
                  DailyBriefFormat.pct(m.pct),
                  style: tt.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.pnlColor(m.pct),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppDimens.sp8),
          if (m != null && m.contributionAbs.isFinite) ...[
            Divider(height: 1, color: colors.border),
            row(
              'brief_story_contribution'.tr(),
              money.signedMoney(m.contributionAbs),
            ),
          ],
          if (weight != null && weight.isFinite) ...[
            Divider(height: 1, color: colors.border),
            row('brief_story_weight'.tr(), DailyBriefFormat.weight(weight)),
          ],
          if (notes.isNotEmpty) ...[
            Divider(height: 1, color: colors.border),
            const SizedBox(height: AppDimens.sp16),
            if (skipFirstNote)
              Padding(
                padding: const EdgeInsets.only(bottom: AppDimens.sp8),
                child: Text(
                  'brief_story_more'.tr(),
                  style: tt.labelLarge?.copyWith(color: colors.textSecondary),
                ),
              ),
            for (final l in notes)
              Padding(
                padding: const EdgeInsets.only(bottom: AppDimens.sp12),
                child: BriefCitedText(
                  text: l.text,
                  style: bullet,
                  source: brief.sourceOf(l.newsId),
                  index: citations.indexOf(l.newsId!),
                  onTap:
                      () => actions.onRead(
                        g!.watch ? 'watch' : 'headline',
                        brief.sourceOf(l.newsId),
                      ),
                ),
              ),
          ],
          if (g != null) ...[
            const SizedBox(height: AppDimens.sp4),
            Wrap(
              spacing: AppDimens.sp8,
              children: [
                NewsPill(
                  filled: true,
                  label: 'daily_brief_how_affects'.tr(),
                  onTap:
                      () => _then(
                        context,
                        () => actions.onAskAffects(
                          firstSource?.title ?? first!.text,
                          source: firstSource,
                          ticker: ticker,
                        ),
                      ),
                ),
                if (actions.canCompare)
                  NewsPill(
                    label: 'news_feed_compare'.tr(),
                    onTap:
                        () => _then(
                          context,
                          () => actions.onCompare(
                            ticker,
                            held: !g.watch,
                            url: firstSource?.url,
                          ),
                        ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
