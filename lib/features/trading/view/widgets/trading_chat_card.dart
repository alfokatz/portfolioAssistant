import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_provider.dart';
import 'package:portfolio_assistant/features/trading/view/trading_messages.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_connect_button.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_order_parts.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_order_view.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_position_facts.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// La compra que eligió vender en cada tarjeta (por id de tarjeta). Vive
/// fuera del widget: si la tarjeta sale de pantalla, vuelve con la misma.
final _saleChoiceProvider = StateProvider.family<TradingSellRequest?, String>(
  (ref, id) => null,
);

/// Una orden pedida en el chat. Compra: directo a la tarjeta.
/// Venta: primero elige cuál de sus compras, porque eToro cierra compra por
/// compra.
class TradingChatCard extends StatelessWidget {
  const TradingChatCard({
    super.key,
    required this.id,
    required this.side,
    required this.ticker,
    this.amountUsd,
    this.units,
    this.practice = false,
  });

  final String id;
  final TradingSide side;
  final String ticker;
  final double? amountUsd;
  final double? units;

  /// Pidió practicar: con la cuenta real no se le ofrece la orden.
  final bool practice;

  @override
  Widget build(BuildContext context) =>
      practice ? _DemoOnly(child: _order()) : _order();

  Widget _order() => switch (side) {
    TradingSide.buy => TradingOrderView(
      request: TradingBuyRequest(
        id: id,
        origin: TradingOrigin.chat,
        ticker: ticker,
        amountUsd: amountUsd!,
      ),
    ),
    TradingSide.sell => _Sale(id: id, ticker: ticker, units: units),
  };
}

/// Muestra [child] solo si este entorno opera la cuenta demo.
class _DemoOnly extends ConsumerStatefulWidget {
  const _DemoOnly({required this.child});

  final Widget child;

  @override
  ConsumerState<_DemoOnly> createState() => _DemoOnlyState();
}

class _DemoOnlyState extends ConsumerState<_DemoOnly> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(tradingProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final (loaded, demo) = ref.watch(
      tradingProvider.select((s) => (s.loaded, s.demo)),
    );
    if (demo) return widget.child;
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: context.customColors.textPrimary,
      height: 1.45,
    );
    return loaded
        ? Text('trading_chat_no_practice'.tr(), style: style)
        : SkeletonText(null, placeholder: 'Apple · 0.41', style: style);
  }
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
      if (mounted) ref.read(tradingProvider.notifier).load();
    });
  }

  void _pick(TradingPosition position) {
    final units = widget.units;
    ref
        .read(_saleChoiceProvider(widget.id).notifier)
        .state = TradingSellRequest(
      id: widget.id,
      origin: TradingOrigin.chat,
      positionId: position.positionId,
      units: units == null || units >= position.units ? null : units,
    );
  }

  @override
  Widget build(BuildContext context) {
    final choice = ref.watch(_saleChoiceProvider(widget.id));
    if (choice != null) return TradingOrderView(request: choice);

    final state = ref.watch(tradingProvider);
    final tt = Theme.of(context).textTheme;
    final style = tt.bodyMedium?.copyWith(
      color: context.customColors.textPrimary,
      height: 1.45,
    );
    final named = {'ticker': widget.ticker};
    final portfolio = state.portfolio;
    final held = portfolio?.of(widget.ticker) ?? const <TradingPosition>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (portfolio != null) ...[
          TradingAssetHeader(
            ticker: widget.ticker,
            name: held.firstOrNull?.name,
            demo: state.demo,
          ),
          const SizedBox(height: AppDimens.sp16),
        ],
        if (portfolio == null && !state.loaded)
          TradingOrderSkeleton(ticker: widget.ticker)
        else if (portfolio == null) ...[
          if (!state.loadFailed && !state.isConnected) ...[
            TradingConnectLockup(
              broken: state.status == TradingConnectionStatus.reconnectRequired,
            ),
            const SizedBox(height: AppDimens.sp16),
          ],
          Text(
            TradingMessages.error(switch (state.status) {
              // No se pudo preguntar: no se sabe si está conectada.
              _ when state.loadFailed => 'trading_unavailable',
              TradingConnectionStatus.notConnected => 'trading_not_connected',
              TradingConnectionStatus.reconnectRequired =>
                'trading_reconnect_required',
              TradingConnectionStatus.connected => 'trading_unavailable',
            }),
            style: style,
          ),
          if (!state.loadFailed && !state.isConnected) ...[
            const SizedBox(height: AppDimens.sp8),
            // Al conectar, la lista de compras aparece sola.
            const TradingConnectButton(explain: true),
          ],
        ] else if (held.isEmpty)
          Text('trading_chat_none_held'.tr(namedArgs: named), style: style)
        else ...[
          Text('trading_chat_pick_purchase'.tr(namedArgs: named), style: style),
          FactSection(
            children: [
              for (final p in held)
                Semantics(
                  button: true,
                  child: InkWell(
                    onTap: () => _pick(p),
                    child: TradingPositionFacts(position: p, showAsset: false),
                  ),
                ),
            ],
          ),
          if (widget.units case final units?
              when held.any((p) => p.units < units)) ...[
            const SizedBox(height: AppDimens.sp8),
            FactNote(
              'trading_chat_smaller_purchase'.tr(
                namedArgs: {'units': AppNumberFormat.shares(units)},
              ),
            ),
          ],
        ],
      ],
    );
  }
}
