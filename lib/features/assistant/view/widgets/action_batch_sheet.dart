import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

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
    final total = widget.lines.length;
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
            // Porty presenta lo que armó, con su cara y su voz: la hoja es
            // la continuación de su respuesta, no un formulario aparte.
            PortySays(
              messageKey: 'batch_sheet',
              mood: PortyAvatarState.answered,
              message: Semantics(
                header: true,
                child: Text(
                  total == 1
                      ? 'batch_sheet_title_one'.tr()
                      : 'batch_sheet_title_many'.tr(namedArgs: {'n': '$total'}),
                ),
              ),
              footnote: Text('batch_sheet_body'.tr()),
            ),
            const SizedBox(height: AppDimens.sp16),
            for (final (i, line) in widget.lines.indexed) ...[
              if (i > 0)
                Padding(
                  // Divisor alineado al texto, no al ícono.
                  padding: const EdgeInsets.only(left: _Row.textInset),
                  child: Divider(height: 1, thickness: 1, color: colors.border),
                ),
              _Row(
                line: line,
                checked: _checked.contains(line.item.proposal.id),
                onChanged:
                    line.needsInput
                        ? null
                        : (v) => setState(() {
                          PortyHapticsService.maybeOf(context)?.selectionTap();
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
                  count == 0
                      ? null
                      : () => Navigator.of(context).pop(_selected),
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

/// Una propuesta: su ícono en un círculo de acento suave, qué es y sobre
/// qué, y una casilla redonda a la derecha. Toda la fila se toca.
class _Row extends StatelessWidget {
  const _Row({
    required this.line,
    required this.checked,
    required this.onChanged,
  });

  final BatchSheetLine line;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  static const _iconSize = 36.0;
  static const textInset = _iconSize + AppDimens.sp12;

  IconData _icon() => switch (line.item.proposal.kind) {
    ActionKind.buy => Icons.add_rounded,
    ActionKind.sell => Icons.remove_rounded,
    ActionKind.delete => Icons.delete_outline_rounded,
    ActionKind.alert => Icons.notifications_active_outlined,
    ActionKind.watch => Icons.visibility_outlined,
    ActionKind.manage => Icons.tune_rounded,
  };

  /// "VOO · 3", "Te aviso si MELI sube a $2.000"...: sobre qué es, sin
  /// inventar nada.
  String _subtitle() {
    final p = line.item.proposal;
    if (p.kind == ActionKind.manage && p.manageOp != null) {
      return p.manageOp!.describe(p.manageTarget);
    }
    final target = line.draft?.alertTarget ?? p.alertTarget;
    final condition = line.draft?.alertCondition ?? p.alertCondition;
    if (p.kind == ActionKind.alert && target != null && target > 0) {
      final key = switch (condition) {
        'above' => 'batch_sheet_alert_above',
        'below' => 'batch_sheet_alert_below',
        'pct_up' => 'batch_sheet_alert_pct_up',
        'pct_down' => 'batch_sheet_alert_pct_down',
        _ => null,
      };
      if (key != null) {
        final value =
            condition!.startsWith('pct')
                ? AppNumberFormat.percent(target, decimals: 0, signed: false)
                : AppNumberFormat.money(target);
        return key.tr(namedArgs: {'ticker': p.ticker, 'value': value});
      }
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
      ActionKind.manage => p.manageOp?.eyebrow ?? 'qa_act_eyebrow_manage'.tr(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final p = line.item.proposal;
    final isIdea = !line.needsInput && line.item.line == BatchLine.idea;
    final notes = <String>[
      if (line.needsInput) 'batch_needs_input'.tr(),
      if (neverUndoable(p)) 'porty_undo_not_possible'.tr(),
    ];
    final subtitle = _subtitle();
    final enabled = onChanged != null;
    final noteStyle = tt.bodySmall?.copyWith(
      color: colors.textSecondary,
      fontWeight: FontWeight.w600,
      height: 1.4,
    );
    return Semantics(
      key: Key('batch_line_${p.id}'),
      checked: checked,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? () => onChanged!(!checked) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.6,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: _iconSize,
                    height: _iconSize,
                    decoration: BoxDecoration(
                      color: colors.chip,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(_icon(), size: 19, color: colors.onChip),
                  ),
                ),
                const SizedBox(width: AppDimens.sp12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title(),
                        style: tt.bodyLarge?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                            height: 1.35,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      if (isIdea) ...[
                        const SizedBox(height: AppDimens.sp6),
                        const _IdeaTag(),
                      ],
                      for (final note in notes) ...[
                        const SizedBox(height: AppDimens.sp4),
                        Text(note, style: noteStyle),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppDimens.sp12),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _RoundCheck(checked: checked),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Idea de Porty": su cara chiquita y el texto en terracota, para que se
/// vea de un vistazo qué agregó él y qué pediste vos.
class _IdeaTag extends StatelessWidget {
  const _IdeaTag();

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ExcludeSemantics(
          child: PortyAvatar(size: 18, state: PortyAvatarState.idle),
        ),
        const SizedBox(width: AppDimens.sp6),
        Text(
          'batch_sheet_idea_label'.tr(),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colors.onChip,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Casilla redonda: vacía con borde, o llena de terracota con la tilde.
class _RoundCheck extends StatelessWidget {
  const _RoundCheck({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? colors.accentBlue : Colors.transparent,
        border: Border.all(
          color: checked ? colors.accentBlue : colors.textSecondary,
          width: 1.5,
        ),
      ),
      child:
          checked
              ? Icon(Icons.check_rounded, size: 16, color: colors.onAccent)
              : null,
    );
  }
}
