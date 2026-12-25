import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/next_step_chips.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/porty_opening/providers/porty_opening_provider.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// La apertura del chat (F3): si pasó un rato desde la última charla, hasta
/// 3 líneas de lo que cambió, como mucho 1 pendiente y como mucho 2 chips.
/// Va fuera del catálogo y sin modelo: cada línea es una plantilla i18n de la
/// lista que aprobó compliance (revisión §5.5) con los datos ya formateados
/// por la app; nunca texto del modelo (S9, S10). Sin adjetivos de juicio ni
/// verbos de acción.
///
/// Cada vez que se muestra suma una aparición al pendiente
/// ([PortyOpeningLoopShownNotifier.markShown], como mucho 2: S10).
class PortyOpeningCard extends ConsumerStatefulWidget {
  const PortyOpeningCard({
    super.key,
    required this.opening,
    required this.onAsk,
    this.askEnabled = true,
    this.policy,
    this.beforeNavigate,
  });

  final PortyOpening opening;

  /// Manda la pregunta de un chip `ask` al chat.
  final ValueChanged<String> onAsk;
  final bool askEnabled;
  final NextStepTickerPolicy? policy;
  final VoidCallback? beforeNavigate;

  @override
  ConsumerState<PortyOpeningCard> createState() => _PortyOpeningCardState();
}

class _PortyOpeningCardState extends ConsumerState<PortyOpeningCard> {
  bool _dismissing = false;
  bool _loopHidden = false;

  @override
  void initState() {
    super.initState();
    // Una vez por tarjeta mostrada.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(portyOpeningLoopShownProvider.notifier)
          .markShown(widget.opening);
    });
  }

  /// "Ya no": el pendiente deja de aparecer (queda `dismissed`). Si no se
  /// puede guardar, igual se oculta acá; el tope de apariciones lo frena.
  Future<void> _dismissLoop(OpeningLoop loop) async {
    if (_dismissing) return;
    setState(() {
      _dismissing = true;
      _loopHidden = true;
    });
    try {
      await ref
          .read(portyEpisodesProvider.notifier)
          .dismissLoop(loop.episodeId, loop.loopId);
    } catch (_) {}
    if (mounted) setState(() => _dismissing = false);
  }

  Widget _upsellLink(OpeningUpsell upsell, TextStyle? body) {
    final colors = context.customColors;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const ValueKey('porty_opening_upsell'),
        onPressed:
            () => SubscriptionPaywallSheet.show(
              context,
              ref,
              reason: PaywallReason.heldNews,
              source: upsell.paywallSource,
              lockedFeature: PlanFeature.heldNews,
            ),
        style: TextButton.styleFrom(
          foregroundColor: colors.textSecondary,
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, AppDimens.touchTarget),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          alignment: Alignment.centerLeft,
        ),
        child: Text(
          upsell.textKey.tr(namedArgs: upsell.args),
          style: body?.copyWith(color: colors.textSecondary),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final opening = widget.opening;
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final loop = _loopHidden ? null : opening.loop;
    final quiet = opening.lines.isEmpty && loop == null;
    final body = tt.bodyMedium?.copyWith(
      color: colors.textPrimary,
      height: 1.45,
    );

    Widget line(String text) => Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp8),
      child: Text(text, style: body),
    );

    return Container(
      key: const ValueKey('porty_opening_card'),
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
          if (quiet)
            line(
              PortyOpening.quietTextKey.tr(namedArgs: opening.quietArgs),
            ),
          for (final l in opening.lines.take(PortyOpening.maxLines)) ...[
            line(l.textKey.tr(namedArgs: l.args)),
            // O8: Free no tiene el aviso de lo que se publicó; en vez del
            // chip, un texto sobrio con acceso tranquilo a Premium.
            if (l.upsell case final upsell?) _upsellLink(upsell, body),
          ],
          if (loop != null) ...[
            line(OpeningLoop.textKey.tr(namedArgs: loop.args)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('porty_opening_dismiss_loop'),
                onPressed: _dismissing ? null : () => _dismissLoop(loop),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textSecondary,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, AppDimens.touchTarget),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'remember_loop_dismiss'.tr(),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
          if (opening.chips.isNotEmpty) ...[
            const SizedBox(height: AppDimens.sp4),
            NextStepChips(
              steps: opening.chips,
              surface: NextStepSurface.opening,
              onAsk: widget.onAsk,
              askEnabled: widget.askEnabled,
              policy: widget.policy,
              beforeNavigate: widget.beforeNavigate,
            ),
          ],
        ],
      ),
    );
  }
}
