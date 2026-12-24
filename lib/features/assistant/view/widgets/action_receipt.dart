import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_activity/nav/porty_activity_router.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// El recibo debajo de la respuesta: "Hecho", una línea por acción con su
/// estado ("Deshacer" mientras se pueda; "No se puede deshacer" en las
/// ventas y borrados) y "Registrado en Porty. No se envió ninguna orden a
/// tu bróker." Las fallas no tapan lo que salió bien. Fuera del catálogo.
class ActionReceipt extends ConsumerWidget {
  const ActionReceipt({
    super.key,
    required this.batch,
    required this.progressOf,
  });

  final ActionBatch batch;
  final ActionProposalProgress Function(String proposalId) progressOf;

  Future<void> _undo(
    BuildContext context,
    WidgetRef ref,
    PortyActionRecord record,
  ) async {
    final result = await ref
        .read(portyActivityProvider.notifier)
        .undo(record, source: PortyUndoSource.receipt);
    final alerts = ref.read(alertProvider.notifier);
    switch (result) {
      case PortyUndoResult.done:
        alerts.showSuccess(message: 'porty_undo_done'.tr());
      case PortyUndoResult.changed:
        alerts.showError(message: 'porty_undo_changed'.tr());
      case PortyUndoResult.failed:
        alerts.showError(message: 'porty_undo_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final activity = ref.watch(portyActivityProvider);
    final notifier = ref.read(portyActivityProvider.notifier);
    final entries = [
      for (final item in batch.items)
        if (batch.outcomes[item.proposal.id] case final outcome?)
          (item.proposal, outcome),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();
    final done = entries.where((e) => e.$2 is ActionDone).length;

    PortyActionRecord latest(PortyActionRecord r) =>
        activity.records.where((x) => x.id == r.id).firstOrNull ?? r;

    Widget line(String text, {String? note, Widget? trailing, bool bad = false}) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppDimens.sp4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: tt.bodyMedium?.copyWith(
                        color: bad ? colors.loss : colors.textPrimary,
                        height: 1.35,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note,
                        style: tt.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
        ),
      );
    }

    final lines = <Widget>[];
    for (final (proposal, outcome) in entries) {
      final draft = progressOf(proposal.id).draft;
      final label = draft == null ? '' : ActionLabel.forDraft(draft).text;
      switch (outcome) {
        case ActionDone(:final record):
          if (record == null) {
            lines.add(line(label));
            break;
          }
          final r = latest(record);
          final undone = r.status == PortyActionStatus.undone;
          final changed = r.status == PortyActionStatus.undoFailed;
          final canUndo = notifier.canUndoRecord(r);
          lines.add(
            line(
              r.labelKey.tr(namedArgs: r.namedArgs),
              note:
                  undone
                      ? 'porty_activity_undone'.tr()
                      : changed
                      ? 'porty_undo_changed'.tr()
                      : r.neverUndoable
                      ? 'porty_undo_not_possible'.tr()
                      : null,
              trailing:
                  canUndo
                      ? TextButton.icon(
                        key: Key('receipt_undo_${r.proposalId}'),
                        onPressed:
                            activity.undoing.contains(r.id)
                                ? null
                                : () => _undo(context, ref, r),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.textPrimary,
                          iconColor: colors.accentBlue,
                          minimumSize: const Size(AppDimens.touchTarget, 44),
                        ),
                        // Texto en tinta (AA en claro); el acento va en el ícono.
                        icon: const Icon(Icons.undo_rounded, size: 16),
                        label: Text(
                          'porty_undo'.tr(),
                          style: tt.titleSmall?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                      : null,
            ),
          );
        case ActionFailed(:final message):
          lines.add(
            line(
              failedReceiptLine(proposal, draft),
              note: message.isEmpty ? null : message,
              bad: true,
            ),
          );
        case ActionNeedsPlan():
          lines.add(
            line('batch_receipt_needs_plan'.tr(namedArgs: {'label': label})),
          );
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp12),
      child: Semantics(
        liveRegion: true,
        child: Column(
          key: const Key('action_receipt'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_rounded, size: 16, color: colors.profit),
                const SizedBox(width: AppDimens.sp4),
                Text(
                  'batch_receipt_title'.tr(),
                  style: tt.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (entries.length > 1)
                  Text(
                    ' · ${'batch_receipt_summary'.tr(namedArgs: {'done': '$done', 'total': '${entries.length}'})}',
                    style: tt.titleSmall?.copyWith(color: colors.textSecondary),
                  ),
              ],
            ),
            const SizedBox(height: AppDimens.sp4),
            ...lines,
            if (done > 0) ...[
              const SizedBox(height: AppDimens.sp4),
              Text(
                'batch_receipt_record_note'.tr(),
                style: tt.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
              TextButton(
                key: const Key('receipt_see_activity'),
                onPressed: () => context.pushNamed(PortyActivityRouter.routeName),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(AppDimens.touchTarget, 44),
                  alignment: Alignment.centerLeft,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'batch_receipt_see_activity'.tr(),
                      style: tt.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: AppDimens.sp4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: colors.accentBlue,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
