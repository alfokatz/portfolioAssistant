import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/providers/goal_contributions_provider.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';

/// Lo que la hoja trae cargado. Con [positionId] el aporte viene de una
/// compra que trajo la sincronización: el tipo queda en "compré algo" y no
/// se guarda hasta que el usuario toca Guardar.
class GoalContributionPrefill {
  const GoalContributionPrefill({
    this.amount,
    this.date,
    this.kind,
    this.positionId,
  });

  final double? amount;
  final DateTime? date;
  final GoalContributionKind? kind;
  final String? positionId;

  bool get fromSync => positionId != null;
}

/// Abre la hoja "Registrar un aporte". Devuelve `true` si se guardó.
Future<bool> goalContributionSheetShow(
  BuildContext context,
  WidgetRef ref,
  String goalId, {
  GoalContributionPrefill? prefill,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => GoalContributionSheet(goalId: goalId, prefill: prefill),
  );
  return saved ?? false;
}

class GoalContributionSheet extends ConsumerStatefulWidget {
  const GoalContributionSheet({super.key, required this.goalId, this.prefill});

  final String goalId;
  final GoalContributionPrefill? prefill;

  @override
  ConsumerState<GoalContributionSheet> createState() =>
      _GoalContributionSheetState();
}

class _GoalContributionSheetState extends ConsumerState<GoalContributionSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: _initialAmount(),
  );
  final _note = TextEditingController();
  late DateTime _date = widget.prefill?.date ?? DateTime.now();
  late GoalContributionKind _kind =
      widget.prefill?.kind ?? GoalContributionKind.outside;
  bool _saving = false;
  String? _errorKey;

  String _initialAmount() {
    final v = widget.prefill?.amount;
    if (v == null) return '';
    return v == v.roundToDouble() ? v.round().toString() : v.toString();
  }

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() => _errorKey = null));
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _fromSync => widget.prefill?.fromSync ?? false;

  /// `null` si no es un número válido o es cero. Solo lo de afuera puede ser
  /// negativo (un retiro).
  double? get _value {
    final v = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (v == null || v == 0) return null;
    if (v < 0 && _kind != GoalContributionKind.outside) return null;
    return v;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final value = _value;
    if (value == null) {
      setState(() => _errorKey = 'goal_contrib_err_amount');
      return;
    }
    setState(() {
      _saving = true;
      _errorKey = null;
    });
    try {
      await ref
          .read(goalContributionActionsProvider)
          .add(
            goalId: widget.goalId,
            amount: value,
            on: _date,
            kind: _kind,
            note: _note.text,
            source:
                _fromSync
                    ? GoalContributionSource.sync
                    : GoalContributionSource.app,
            positionId: widget.prefill?.positionId,
          );
      ref
          .read(alertProvider.notifier)
          .showSuccess(message: 'goal_contrib_saved'.tr());
      if (mounted) Navigator.of(context).pop(true);
    } on GoalContributionFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorKey = switch (e.type) {
          GoalContributionFailureType.insufficientSavings =>
            'goal_contrib_err_savings',
          GoalContributionFailureType.futureDate => 'goal_contrib_err_future',
          GoalContributionFailureType.invalid => 'goal_contrib_err_amount',
          _ => 'goal_contrib_err_generic',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final goal = ref.watch(goalsProvider).byId(widget.goalId);
    final symbol =
        goal == null || goal.currency.isUsd ? r'$' : goal.currency.symbol;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        0,
        AppDimens.pageHorizontal,
        MediaQuery.viewInsetsOf(context).bottom + AppDimens.sp24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'goal_contrib_sheet_title'.tr(),
              style: tt.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp16),
          Text(
            'goal_contrib_sheet_amount'.tr(),
            style: tt.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppDimens.sp4),
          TextField(
            controller: _amount,
            autofocus: !_fromSync,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]')),
            ],
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            decoration: InputDecoration(prefixText: '$symbol ', hintText: '0'),
          ),
          if (_errorKey != null) ...[
            const SizedBox(height: AppDimens.sp4),
            Text(
              _errorKey!.tr(),
              style: tt.bodySmall?.copyWith(color: colors.loss),
            ),
          ],
          const SizedBox(height: AppDimens.sp16),
          Text(
            'goal_contrib_sheet_date'.tr(),
            style: tt.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppDimens.sp4),
          InkWell(
            onTap: _saving ? null : _pickDate,
            borderRadius: BorderRadius.circular(AppDimens.radiusMd),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimens.touchTarget,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      DateFormat.yMMMd(locale).format(_date),
                      style: tt.bodyLarge?.copyWith(color: colors.textPrimary),
                    ),
                  ),
                  Icon(
                    Icons.calendar_today_outlined,
                    size: AppDimens.iconSm + 2,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (!_fromSync) ...[
            const SizedBox(height: AppDimens.sp16),
            Text(
              'goal_contrib_sheet_kind'.tr(),
              style: tt.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppDimens.sp8),
            SegmentedChoice<GoalContributionKind>(
              selected: _kind,
              onChanged:
                  (k) => setState(() {
                    _kind = k;
                    _errorKey = null;
                  }),
              options: [
                (
                  value: GoalContributionKind.outside,
                  label: 'goal_contrib_sheet_kind_outside'.tr(),
                ),
                (
                  value: GoalContributionKind.invested,
                  label: 'goal_contrib_sheet_kind_invested'.tr(),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppDimens.sp16),
          Text(
            'goal_contrib_sheet_note'.tr(),
            style: tt.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppDimens.sp4),
          TextField(
            controller: _note,
            maxLength: 140,
            textCapitalization: TextCapitalization.sentences,
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
          ),
          const SizedBox(height: AppDimens.sp8),
          PositionPrimaryButton(
            label: 'goal_contrib_sheet_save'.tr(),
            loading: _saving,
            onPressed: _saving || _value == null ? null : _save,
          ),
        ],
      ),
    );
  }
}
