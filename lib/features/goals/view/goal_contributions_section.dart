import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution_pace.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goal_contributions_provider.dart';
import 'package:portfolio_assistant/features/goals/view/goal_contribution_sheet.dart';
import 'package:portfolio_assistant/features/goals/view/goal_money.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';

/// "Aportes" en el detalle de la meta (B6): el ritmo de las últimas 4
/// semanas, los últimos aportes y "Registrar un aporte". Sin adjetivos ni
/// colores de bueno o malo. No muestra ningún "total aportado": el progreso
/// de la meta sigue siendo uno solo.
class GoalContributionsSection extends ConsumerWidget {
  const GoalContributionsSection({super.key, required this.goal, DateTime? now})
    : _now = now;

  final UserGoal goal;
  final DateTime? _now;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    GoalContribution c,
  ) async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'goal_contrib_delete_title'.tr(),
      body: 'goal_contrib_delete_body'.tr(),
      confirmLabel: 'goal_contrib_delete'.tr(),
    );
    if (!confirmed) return;
    try {
      await ref.read(goalContributionActionsProvider).delete(goal.id, c.id);
      ref
          .read(alertProvider.notifier)
          .showSuccess(message: 'goal_contrib_deleted'.tr());
    } on GoalContributionFailure {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'goal_contrib_delete_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final async = ref.watch(goalContributionsProvider(goal.id));
    final locale = Localizations.localeOf(context).toLanguageTag();
    final muted = tt.bodySmall?.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'goal_contrib_section_title'.tr(),
            style: tt.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp8),
        async.when(
          loading: () => const SizedBox(height: AppDimens.touchTarget),
          error: (_, _) => Text('goal_contrib_load_failed'.tr(), style: muted),
          data: (items) {
            final pace = GoalContributionPace.of(
              items,
              monthlyNeeded: goal.snapshot.inputs.monthlyContribution,
              now: _now ?? DateTime.now(),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (pace != null) ...[
                  Text(
                    'goal_pace_inbox'.tr(
                      namedArgs: {
                        'done': goal.money(pace.done),
                        'goal': goal.label,
                        'needed': goal.money(pace.needed),
                      },
                    ),
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp12),
                ],
                if (items.isEmpty)
                  Text('goal_contrib_section_empty'.tr(), style: muted)
                else
                  for (var i = 0; i < items.length; i++) ...[
                    _ContributionRow(
                      contribution: items[i],
                      goal: goal,
                      locale: locale,
                      onDelete: () => _delete(context, ref, items[i]),
                    ),
                    if (i < items.length - 1)
                      Divider(height: 1, thickness: 1, color: colors.border),
                  ],
              ],
            );
          },
        ),
        const SizedBox(height: AppDimens.sp8),
        InkWell(
          onTap: () => goalContributionSheetShow(context, ref, goal.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppDimens.touchTarget),
            child: Row(
              children: [
                Icon(
                  Icons.add_rounded,
                  color: colors.accentBlue,
                  size: AppDimens.iconMd,
                ),
                const SizedBox(width: AppDimens.sp8),
                Text(
                  'goal_contrib_section_more'.tr(),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.accentBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ContributionRow extends StatelessWidget {
  const _ContributionRow({
    required this.contribution,
    required this.goal,
    required this.locale,
    required this.onDelete,
  });

  final GoalContribution contribution;
  final UserGoal goal;
  final String locale;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final c = contribution;
    final origin = switch (c.source) {
      GoalContributionSource.porty => 'goal_contrib_source_porty'.tr(),
      GoalContributionSource.sync => 'goal_contrib_source_sync'.tr(),
      GoalContributionSource.app => null,
    };
    final sub = [
      DateFormat.yMMMd(locale).format(c.contributedOn),
      if (origin != null) origin,
      if (c.note != null) c.note!,
    ].join(' · ');
    final sign = c.amount < 0 ? '-' : '';
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppDimens.touchTarget + 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$sign${goal.money(c.amount.abs())}',
                  style: tt.bodyLarge?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  sub,
                  style: tt.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'goal_contrib_delete'.tr(),
            onPressed: onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              color: colors.textSecondary,
              size: AppDimens.iconMd,
            ),
          ),
        ],
      ),
    );
  }
}
