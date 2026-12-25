import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/providers/goal_contribution_ask_provider.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/next_step_chips.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/view/goal_contribution_sheet.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';

/// "¿Esto fue un aporte para {goal}?": la pregunta de la apertura del chat
/// cuando la sincronización trajo una compra de algo vinculado a una meta
/// (B6.2). Sin modelo: la línea es la plantilla `goal_contrib_ask` y los datos
/// los pone la app.
///
/// Reglas (H13c, revisión de compliance): nunca se guarda un aporte sin que el
/// usuario toque Guardar en la hoja; las dos respuestas pesan igual (mismo
/// chip); se muestra como mucho 2 veces (`seen` al mostrarse; el servidor
/// corta) y "No fue un aporte" no vuelve a preguntarse; ignorarla no guarda
/// nada. Nunca por push ni en la bandeja.
class GoalContributionAskCard extends ConsumerStatefulWidget {
  const GoalContributionAskCard({super.key, required this.ask});

  final GoalContributionAsk ask;

  @override
  ConsumerState<GoalContributionAskCard> createState() =>
      _GoalContributionAskCardState();
}

class _GoalContributionAskCardState
    extends ConsumerState<GoalContributionAskCard> {
  bool _hidden = false;
  bool _busy = false;

  GoalContributionCandidate get _c => widget.ask.candidate;

  @override
  void initState() {
    super.initState();
    // Una vez por tarjeta mostrada: suma una aparición (el servidor las
    // limita a 2). Si falla, no pasa nada: no se guarda ningún aporte.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(goalContributionsRepositoryProvider)
          .markAsk(_c.goalId, _c.positionId, notContribution: false);
    });
  }

  /// Abre la hoja con lo detectado, SIN guardar: el aporte se registra solo si
  /// el usuario toca Guardar (la hoja llama `goal_contribution_add` con
  /// `source = sync` y `position_id`).
  Future<void> _register() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final saved = await goalContributionSheetShow(
        context,
        ref,
        _c.goalId,
        prefill: GoalContributionPrefill(
          amount: _c.amountUsd,
          date: _c.purchaseDate,
          kind: GoalContributionKind.invested,
          positionId: _c.positionId,
        ),
      );
      if (saved && mounted) setState(() => _hidden = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _notContribution() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _hidden = true;
    });
    ref.read(productEventsProvider).log(ProductEvent.goalContribAskAnswered, {
      'answer': 'not_contribution',
    });
    await ref
        .read(goalContributionsRepositoryProvider)
        .markAsk(_c.goalId, _c.positionId, notContribution: true);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Container(
      key: const ValueKey('goal_contrib_ask_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimens.cardPadding),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'goal_contrib_ask'.tr(
              namedArgs: {
                'goal': widget.ask.goalLabel,
                'qty': AppNumberFormat.shares(_c.quantity),
                'ticker': _c.ticker,
                'fecha': DateFormat.MMMd(locale).format(_c.purchaseDate),
              },
            ),
            style: tt.bodyMedium?.copyWith(
              color: colors.textPrimary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: AppDimens.sp12),
          // Mismo chip, mismo peso: ninguna respuesta empuja a la otra.
          Wrap(
            spacing: AppDimens.sp8,
            runSpacing: AppDimens.sp8,
            children: [
              PortyChoiceChip(
                key: const ValueKey('goal_contrib_ask_register'),
                label: 'goal_contrib_register'.tr(),
                icon: Icons.add_rounded,
                enabled: !_busy,
                onTap: _register,
              ),
              PortyChoiceChip(
                key: const ValueKey('goal_contrib_ask_no'),
                label: 'goal_contrib_no'.tr(),
                icon: Icons.close_rounded,
                enabled: !_busy,
                onTap: _notContribution,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
