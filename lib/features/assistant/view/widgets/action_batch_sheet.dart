import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';

/// Una línea de la hoja: la propuesta, su lugar (S8) y lo que se confirma.
class BatchSheetLine {
  const BatchSheetLine({required this.item, required this.draft});

  factory BatchSheetLine.of(BatchItem item) =>
      BatchSheetLine(item: item, draft: draftFromProposal(item.proposal));

  final BatchItem item;

  /// Lo que se confirma; `null` si falta un dato.
  final ActionDraft? draft;

  /// Falta un dato del usuario: no se aprueba de a lote.
  bool get needsInput => item.line == BatchLine.needsInput || draft == null;

  bool get startsChecked => item.preChecked && !needsInput;
}

/// "Revisá lo que te propongo": todas las acciones de una respuesta en una
/// hoja, con su casilla. Solo vienen marcadas las que el usuario pidió en
/// ese turno; las que agregó Porty dicen "Idea de Porty" y van sin marcar
/// (S8). Dice que no se envía ninguna orden. Devuelve lo marcado al tocar
/// "Aprobar N"; cerrarla no hace nada.
class ActionBatchSheet extends StatefulWidget {
  const ActionBatchSheet({super.key, required this.lines});

  final List<BatchSheetLine> lines;

  static Future<List<ActionDraft>?> show(
    BuildContext context, {
    required List<BatchSheetLine> lines,
  }) => showModalBottomSheet<List<ActionDraft>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ActionBatchSheet(lines: lines),
  );

  @override
  State<ActionBatchSheet> createState() => _ActionBatchSheetState();
}

class _ActionBatchSheetState extends State<ActionBatchSheet> {
  late final Set<String> _checked = {
    for (final l in widget.lines)
      if (l.startsChecked) l.item.proposal.id,
  };

  List<ActionDraft> get _selected => [
    for (final l in widget.lines)
      if (_checked.contains(l.item.proposal.id) && l.draft != null) l.draft!,
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final count = _selected.length;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pageHorizontal,
          AppDimens.sp8,
          AppDimens.pageHorizontal,
          AppDimens.sp20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'batch_sheet_title'.tr(),
                style: tt.titleLarge?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(height: AppDimens.sp8),
            Text(
              'batch_sheet_body'.tr(),
              style: tt.bodyMedium?.copyWith(
                color: colors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: AppDimens.sp12),
            for (final (i, line) in widget.lines.indexed) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
              _Row(
                line: line,
                checked: _checked.contains(line.item.proposal.id),
                onChanged:
                    line.needsInput
                        ? null
                        : (v) => setState(() {
                          final id = line.item.proposal.id;
                          v ? _checked.add(id) : _checked.remove(id);
                        }),
              ),
            ],
            const SizedBox(height: AppDimens.sp20),
            PositionPrimaryButton(
              key: const Key('action_batch_approve'),
              label: 'batch_sheet_approve'.tr(namedArgs: {'n': '$count'}),
              onPressed:
                  count == 0 ? null : () => Navigator.of(context).pop(_selected),
            ),
            Center(
              child: TextButton(
                key: const Key('action_batch_cancel'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'batch_sheet_cancel'.tr(),
                  style: tt.titleSmall?.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.line, required this.checked, required this.onChanged});

  final BatchSheetLine line;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  /// "VOO · 3", "Meta MacBook"...: sobre qué es, sin inventar nada.
  String _subtitle() {
    final p = line.item.proposal;
    if (p.kind == ActionKind.manage && p.manageOp != null) {
      return p.manageOp!.describe(p.manageTarget);
    }
    final shares = line.draft?.shares ?? p.shares;
    return [
      if (p.ticker.isNotEmpty) p.ticker,
      if (shares != null) AppNumberFormat.shares(shares),
    ].join(' · ');
  }

  String _title() {
    final p = line.item.proposal;
    return switch (p.kind) {
      ActionKind.buy => 'qa_act_eyebrow_buy'.tr(),
      ActionKind.sell => 'qa_act_eyebrow_sell'.tr(),
      ActionKind.delete => 'qa_act_eyebrow_delete'.tr(),
      ActionKind.alert => 'qa_act_eyebrow_alert'.tr(),
      ActionKind.watch => 'qa_act_eyebrow_watch'.tr(),
      ActionKind.manage =>
        p.manageOp?.eyebrow ?? 'qa_act_eyebrow_manage'.tr(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final p = line.item.proposal;
    final notes = <String>[
      if (line.needsInput) 'batch_needs_input'.tr(),
      if (!line.needsInput && line.item.line == BatchLine.idea)
        'batch_sheet_idea_label'.tr(),
      if (neverUndoable(p)) 'porty_undo_not_possible'.tr(),
    ];
    final subtitle = _subtitle();
    return CheckboxListTile(
      key: Key('batch_line_${p.id}'),
      value: checked,
      onChanged: onChanged == null ? null : (v) => onChanged!(v == true),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      activeColor: colors.textPrimary,
      checkColor: colors.surfaceCard,
      title: Text(
        _title(),
        style: tt.bodyLarge?.copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              style: tt.bodyMedium?.copyWith(
                color: colors.textSecondary,
                height: 1.35,
              ),
            ),
          for (final note in notes)
            Text(
              note,
              style: tt.bodySmall?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}
