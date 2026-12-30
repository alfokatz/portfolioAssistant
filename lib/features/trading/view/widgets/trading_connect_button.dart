import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/etoro/view/widgets/etoro_brand.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_provider.dart';
import 'package:portfolio_assistant/features/trading/view/trading_messages.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

/// Porty y eToro: encabeza la tarjeta del chat cuando falta conectar.
class TradingConnectLockup extends StatelessWidget {
  const TradingConnectLockup({super.key, this.broken = false});

  final bool broken;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: EtoroPortyLockup(
      state: broken ? EtoroLinkState.broken : EtoroLinkState.idle,
      size: 44,
    ),
  );
}

/// Conecta (o reconecta) eToro, desde la pantalla o desde el chat.
class TradingConnectButton extends ConsumerStatefulWidget {
  const TradingConnectButton({
    super.key,
    this.onConnected,
    this.explain = false,
  });

  /// Dice qué permiso se va a pedir (en el chat; la pantalla ya lo explica).
  final bool explain;

  final VoidCallback? onConnected;

  @override
  ConsumerState<TradingConnectButton> createState() =>
      _TradingConnectButtonState();
}

class _TradingConnectButtonState extends ConsumerState<TradingConnectButton> {
  @override
  void initState() {
    super.initState();
    // En el chat nadie preguntó todavía qué cuenta es ni si hay que reconectar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ref.read(tradingProvider).loaded) {
        ref.read(tradingProvider.notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tradingProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.explain) ...[
          FactNote(
            TradingMessages.account('trading_point_1_body', demo: state.demo),
          ),
          const SizedBox(height: AppDimens.sp16),
        ],
        PositionPrimaryButton(
          label:
              state.status == TradingConnectionStatus.reconnectRequired
                  ? 'trading_reconnect_cta'.tr()
                  : TradingMessages.account(
                    'trading_connect_cta',
                    demo: state.demo,
                  ),
          loading: state.busy,
          onPressed: () async {
            await ref.read(tradingProvider.notifier).connect();
            if (!context.mounted) return;
            if (ref.read(tradingProvider).isConnected)
              widget.onConnected?.call();
          },
        ),
        if (state.error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: AppDimens.sp12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                TradingMessages.error(error),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.customColors.loss,
                  height: 1.4,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
