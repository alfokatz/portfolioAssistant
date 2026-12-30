import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_provider.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_messages.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_label.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_order_view.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_position_facts.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// La compra que eligió vender en cada tarjeta (por id de tarjeta). Vive
/// fuera del widget: si la tarjeta sale de pantalla, vuelve con la misma.
final _saleChoiceProvider = StateProvider.family<PracticeSellRequest?, String>(
  (ref, id) => null,
);

/// Una orden de práctica pedida en el chat. Compra: directo a la tarjeta.
/// Venta: primero elige cuál de sus compras, porque eToro cierra compra por
/// compra.
class PracticeChatCard extends StatelessWidget {
  const PracticeChatCard({
    super.key,
    required this.id,
    required this.side,
    required this.ticker,
    this.amountUsd,
    this.units,
  });

  final String id;
  final PracticeSide side;
  final String ticker;
  final double? amountUsd;
  final double? units;

  @override
  Widget build(BuildContext context) => switch (side) {
    PracticeSide.buy => PracticeOrderView(
      request: PracticeBuyRequest(
        id: id,
        origin: PracticeOrigin.chat,
        ticker: ticker,
        amountUsd: amountUsd!,
      ),
    ),
    PracticeSide.sell => _Sale(id: id, ticker: ticker, units: units),
  };
}

class _Sale extends ConsumerStatefulWidget {
  const _Sale({required this.id, required this.ticker, this.units});

  final String id;
  final String ticker;
  final double? units;

  @override
  ConsumerState<_Sale> createState() => _SaleState();
}

class _SaleState extends ConsumerState<_Sale> {
  @override
  void initState() {
    super.initState();
    if (ref.read(_saleChoiceProvider(widget.id)) != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(practiceProvider.notifier).load();
    });
  }

  void _pick(PracticePosition position) {
    final units = widget.units;
    ref
        .read(_saleChoiceProvider(widget.id).notifier)
        .state = PracticeSellRequest(
      id: widget.id,
      origin: PracticeOrigin.chat,
      positionId: position.positionId,
      units: units == null || units >= position.units ? null : units,
    );
  }

  @override
  Widget build(BuildContext context) {
    final choice = ref.watch(_saleChoiceProvider(widget.id));
    if (choice != null) return PracticeOrderView(request: choice);

    final state = ref.watch(practiceProvider);
    final tt = Theme.of(context).textTheme;
    final style = tt.bodyMedium?.copyWith(
      color: context.customColors.textPrimary,
      height: 1.45,
    );
    final named = {'ticker': widget.ticker};
    final portfolio = state.portfolio;
    final held = portfolio?.of(widget.ticker) ?? const <PracticePosition>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PracticeLabel(),
        const SizedBox(height: AppDimens.sp12),
        if (portfolio == null && !state.loaded)
          SkeletonText(null, placeholder: 'Apple · 0.41', style: tt.bodyMedium)
        else if (portfolio == null)
          Text(
            PracticeMessages.error(switch (state.status) {
              PracticeConnectionStatus.notConnected => 'practice_not_connected',
              PracticeConnectionStatus.reconnectRequired =>
                'practice_reconnect_required',
              PracticeConnectionStatus.connected => 'practice_unavailable',
            }),
            style: style,
          )
        else if (held.isEmpty)
          Text('practice_chat_none_held'.tr(namedArgs: named), style: style)
        else ...[
          Text(
            'practice_chat_pick_purchase'.tr(namedArgs: named),
            style: style,
          ),
          FactSection(
            children: [
              for (final p in held)
                Semantics(
                  button: true,
                  child: InkWell(
                    onTap: () => _pick(p),
                    child: PracticePositionFacts(position: p),
                  ),
                ),
            ],
          ),
          if (widget.units case final units?
              when held.any((p) => p.units < units)) ...[
            const SizedBox(height: AppDimens.sp8),
            FactNote(
              'practice_chat_smaller_purchase'.tr(
                namedArgs: {'units': AppNumberFormat.shares(units)},
              ),
            ),
          ],
        ],
      ],
    );
  }
}
