import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_provider.dart';
import 'package:portfolio_assistant/features/trading/view/trading_messages.dart';
import 'package:portfolio_assistant/features/trading/view/trading_trade_sheet.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_connect_button.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_label.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_position_facts.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_order_parts.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// Ajustes → Comprar y vender: la cuenta de eToro del usuario.
class TradingScreen extends ConsumerStatefulWidget {
  const TradingScreen({super.key});

  @override
  ConsumerState<TradingScreen> createState() => _TradingScreenState();
}

class _TradingScreenState extends ConsumerState<TradingScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(tradingProvider.notifier).load();
    });
  }

  Future<void> _disconnect() async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'trading_disconnect_title'.tr(),
      body: 'trading_disconnect_body'.tr(),
      confirmLabel: 'trading_disconnect'.tr(),
    );
    if (confirmed) await ref.read(tradingProvider.notifier).disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tradingProvider);
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(tradingProvider.notifier).load(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              0,
              AppDimens.pageHorizontal,
              AppDimens.sp48,
            ),
            children: [
              // Hasta saber qué cuenta es, no se dice nada.
              if (state.loaded) ...[
                TradingLabel(demo: state.demo),
                const SizedBox(height: AppDimens.sp20),
              ],
              if (!state.loaded)
                const _Loading()
              else if (!state.isConnected)
                ..._connect(state)
              else
                ..._account(state),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _connect(TradingState state) {
    final reconnect = state.status == TradingConnectionStatus.reconnectRequired;
    return [
      PortySays(
        messageKey: reconnect,
        opensChat: false,
        message: Text(
          (reconnect ? 'trading_reconnect_intro' : 'trading_intro').tr(),
          style: PortySays.style(context),
        ),
      ),
      const SizedBox(height: AppDimens.sectionGap),
      if (!reconnect) ...[
        FactSection(
          children: [
            for (final i in [1, 2, 3])
              FactRow(
                label: TradingMessages.account(
                  'trading_point_${i}_title',
                  demo: state.demo,
                ),
                caption: TradingMessages.account(
                  'trading_point_${i}_body',
                  demo: state.demo,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppDimens.sp24),
      ],
      const TradingConnectButton(),
    ];
  }

  List<Widget> _account(TradingState state) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final portfolio = state.portfolio;
    return [
      if (state.loadFailed) ...[
        _Error(portfolio == null ? 'trading_unavailable' : 'network'),
        const SizedBox(height: AppDimens.sp16),
      ],
      if (portfolio != null) ...[
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                TradingMessages.account('trading_cash', demo: state.demo),
                style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppDimens.sp4),
              Text(
                portfolio.cashUsd == null
                    ? '—'
                    : AppNumberFormat.money(portfolio.cashUsd!),
                style: tt.displaySmall?.copyWith(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  color: colors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppDimens.sp20),
        PositionPrimaryButton(
          label: TradingMessages.account('trading_buy_cta', demo: state.demo),
          onPressed: () => TradingTradeSheet.show(context, demo: state.demo),
        ),
        const SizedBox(height: AppDimens.sectionGap),
        if (portfolio.positions.isEmpty)
          FactNote('trading_positions_empty'.tr())
        else ...[
          FactSection(
            title: 'trading_positions'.tr(),
            children: [
              for (final p in portfolio.positions)
                _PositionRow(position: p, demo: state.demo),
            ],
          ),
          const SizedBox(height: AppDimens.sp8),
          FactNote('trading_positions_hint'.tr()),
        ],
      ],
      if (state.orders.isNotEmpty) ...[
        const SizedBox(height: AppDimens.sectionGap),
        FactSection(
          title: 'trading_recent_orders'.tr(),
          children: [for (final o in state.orders) _OrderRow(order: o)],
        ),
      ],
      const SizedBox(height: AppDimens.sectionGap),
      FactNote(TradingMessages.account('trading_disclaimer', demo: state.demo)),
      if (state.error case final error?) _Error(error),
      const SizedBox(height: AppDimens.sp8),
      Center(
        child: TextButton(
          onPressed: state.busy ? null : _disconnect,
          style: TextButton.styleFrom(
            foregroundColor: colors.loss,
            minimumSize: const Size(
              AppDimens.touchTarget,
              AppDimens.touchTarget,
            ),
          ),
          child: Text('trading_disconnect'.tr()),
        ),
      ),
    ];
  }
}

/// Tocarla vende esa compra.
class _PositionRow extends StatelessWidget {
  const _PositionRow({required this.position, required this.demo});

  final bool demo;

  final TradingPosition position;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    hint: TradingMessages.account('trading_sell_cta', demo: demo),
    child: InkWell(
      onTap:
          () => TradingTradeSheet.show(context, position: position, demo: demo),
      child: TradingPositionFacts(position: position),
    ),
  );
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});

  final TradingOrder order;

  @override
  Widget build(BuildContext context) {
    final buy = order.side == TradingSide.buy;
    final amount =
        order.filledUnits != null && order.filledPrice != null
            ? order.filledUnits! * order.filledPrice!
            : order.estimatedTotalUsd;
    return MergeSemantics(
      child: Row(
        children: [
          TradingAssetAvatar(ticker: order.ticker),
          const SizedBox(width: AppDimens.sp12),
          Expanded(
            child: FactRow(
              label: (buy ? 'trading_order_bought' : 'trading_order_sold').tr(
                namedArgs: {'ticker': order.ticker},
              ),
              caption: [
                TradingMessages.status(order.status),
                if (order.createdAt case final at?) tradingDate(context, at),
              ].join(' · '),
              value: amount > 0 ? AppNumberFormat.money(amount) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error(this.type);

  final String type;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppDimens.sp12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        TradingMessages.error(type),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: context.customColors.loss,
          height: 1.4,
        ),
      ),
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonText(
          null,
          placeholder: 'Efectivo disponible',
          style: tt.bodyMedium,
        ),
        const SizedBox(height: AppDimens.sp8),
        SkeletonText(null, placeholder: '\$100,000.00', style: tt.displaySmall),
        for (var i = 0; i < 3; i++) ...[
          const SizedBox(height: AppDimens.sp24),
          SkeletonText(null, placeholder: 'Apple · 0.41', style: tt.bodyMedium),
        ],
      ],
    );
  }
}
