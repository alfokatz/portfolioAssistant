import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/trading/data/trading_authenticator.dart';
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_order_provider.dart';
import 'package:portfolio_assistant/features/trading/view/trading_messages.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_connect_button.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_label.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// Una orden: qué va a pasar, el botón que la manda y cómo
/// terminó. La usan la pantalla y el chat. Todos los números los
/// pone el servidor.
class TradingOrderView extends ConsumerStatefulWidget {
  const TradingOrderView({super.key, required this.request, this.onDone});

  final TradingRequest request;

  /// Cierra la hoja que la contiene. En el chat no hay nada que cerrar.
  final VoidCallback? onDone;

  @override
  ConsumerState<TradingOrderView> createState() => _TradingOrderViewState();
}

class _TradingOrderViewState extends ConsumerState<TradingOrderView> {
  late final AppLifecycleListener _lifecycle;

  TradingOrderNotifier get _notifier =>
      ref.read(tradingOrderProvider(widget.request).notifier);

  @override
  void initState() {
    super.initState();
    // Volvió a la app con una orden en curso: se pregunta cómo va.
    _lifecycle = AppLifecycleListener(onResume: () => _notifier.check());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<bool> _authenticate(TradingOrder order) async {
    final result = await ref.read(tradingAuthenticatorProvider).authenticate();
    if (result != TradingAuthResult.unavailable || !mounted) {
      return result == TradingAuthResult.confirmed;
    }
    // Con plata real no alcanza con un toque.
    if (!order.demo) throw const TradingException('lock_required');
    return ConfirmSheet.show(
      context,
      title: _title(order),
      body: TradingMessages.account('trading_disclaimer', demo: order.demo),
      confirmLabel: _confirmLabel(order),
      destructive: false,
    );
  }

  static String _name(TradingOrder o) =>
      o.companyName == null || o.companyName == o.ticker
          ? o.ticker
          : '${o.companyName} (${o.ticker})';

  static String _title(TradingOrder o) => switch (o.side) {
    TradingSide.buy => 'trading_order_buy_title'.tr(
      namedArgs: {
        'amount': AppNumberFormat.money(o.estimatedTotalUsd),
        'name': _name(o),
      },
    ),
    TradingSide.sell when o.units == null => 'trading_order_sell_all_title'.tr(
      namedArgs: {'name': _name(o)},
    ),
    TradingSide.sell => 'trading_order_sell_title'.tr(
      namedArgs: {'units': AppNumberFormat.shares(o.units!), 'name': _name(o)},
    ),
  };

  static String _confirmLabel(TradingOrder o) => TradingMessages.account(
    o.side == TradingSide.buy ? 'trading_buy_cta' : 'trading_sell_cta',
    demo: o.demo,
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tradingOrderProvider(widget.request));
    final order = state.order;
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;

    final children = <Widget>[
      // Sin orden todavía no se sabe de qué cuenta es.
      if (order != null) ...[
        TradingLabel(demo: order.demo),
        const SizedBox(height: AppDimens.sp12),
      ],
    ];

    if (order == null) {
      children.addAll(
        state.loading
            ? _skeleton(tt)
            : [
              Semantics(
                liveRegion: true,
                child: Text(
                  TradingMessages.error(state.error ?? ''),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                    height: 1.45,
                  ),
                ),
              ),
              if (TradingMessages.needsConnection(state.error)) ...[
                const SizedBox(height: AppDimens.sp8),
                TradingConnectButton(
                  explain: true,
                  onConnected: _notifier.requote,
                ),
              ],
              if (TradingMessages.canRetry(state.error ?? ''))
                _TextAction(
                  label: 'trading_retry_quote'.tr(),
                  onPressed: _notifier.requote,
                ),
            ],
      );
    } else {
      children.addAll([
        Semantics(
          header: true,
          child: Text(
            _title(order),
            style: tt.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              height: 1.3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp4),
        ...switch (order.status) {
          TradingOrderStatus.previewed => _preview(state, order),
          _ => _outcome(order),
        },
      ]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  List<Widget> _skeleton(TextTheme tt) => [
    SkeletonText(
      null,
      placeholder: 'Comprar \$100 de Apple',
      style: tt.titleMedium,
    ),
    for (var i = 0; i < 3; i++) ...[
      const SizedBox(height: AppDimens.sp16),
      SkeletonText(
        null,
        placeholder: 'Precio aproximado',
        style: tt.bodyMedium,
      ),
    ],
  ];

  List<Widget> _preview(TradingOrderState state, TradingOrder order) {
    final buy = order.side == TradingSide.buy;
    final colors = context.customColors;
    final rows = [
      FactRow(
        label: 'trading_row_price'.tr(),
        value: AppNumberFormat.money(order.quotePrice),
      ),
      if (order.estimatedUnits case final units?)
        FactRow(
          label: 'trading_row_shares'.tr(),
          value: AppNumberFormat.shares(units),
        ),
      if (!buy)
        FactRow(
          label: 'trading_row_receive'.tr(),
          value: AppNumberFormat.money(order.estimatedTotalUsd),
        ),
      FactRow(
        label: 'trading_row_cost'.tr(),
        value:
            order.estimatedCostUsd == null
                ? 'trading_cost_unknown'.tr()
                : AppNumberFormat.money(order.estimatedCostUsd!),
      ),
      if (order.cashAfterUsd case final cash?)
        FactRow(
          label: 'trading_row_cash_after'.tr(),
          value: AppNumberFormat.money(cash),
        ),
      if (order.weightAfterPct case final weight?)
        FactRow(
          label: 'trading_row_weight_after'.tr(
            namedArgs: {'ticker': order.ticker},
          ),
          value: AppNumberFormat.percent(weight, signed: false),
        ),
    ];
    return [
      if (state.priceMoved) ...[
        const SizedBox(height: AppDimens.sp4),
        Semantics(
          liveRegion: true,
          child: Text(
            'trading_price_moved'.tr(),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colors.textPrimary,
              height: 1.45,
            ),
          ),
        ),
      ],
      FactSection(children: [for (final r in rows) MergeSemantics(child: r)]),
      const SizedBox(height: AppDimens.sp8),
      FactNote(TradingMessages.account('trading_disclaimer', demo: order.demo)),
      if (state.error case final error?) ...[
        const SizedBox(height: AppDimens.sp12),
        Semantics(
          liveRegion: true,
          child: Text(
            TradingMessages.error(error),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.loss, height: 1.4),
          ),
        ),
      ],
      const SizedBox(height: AppDimens.sp16),
      PositionPrimaryButton(
        key: const Key('trading_confirm'),
        label: _confirmLabel(order),
        loading: state.confirming,
        onPressed: () => _notifier.confirm(() => _authenticate(order)),
      ),
      _TextAction(
        label: 'cancel'.tr(),
        onPressed:
            state.confirming
                ? null
                : () {
                  _notifier.cancel();
                  widget.onDone?.call();
                },
      ),
    ];
  }

  List<Widget> _outcome(TradingOrder order) {
    final (text, mood) = switch (order.status) {
      TradingOrderStatus.filled => (_filledText(order), PortyAvatarState.idle),
      TradingOrderStatus.rejected => (
        TradingMessages.rejected(order.rejectReason),
        PortyAvatarState.concerned,
      ),
      TradingOrderStatus.unresolved => (
        'trading_outcome_unresolved'.tr(),
        PortyAvatarState.concerned,
      ),
      TradingOrderStatus.unknown => (
        'trading_outcome_unknown'.tr(),
        PortyAvatarState.concerned,
      ),
      TradingOrderStatus.cancelled => (
        'trading_outcome_cancelled'.tr(),
        PortyAvatarState.idle,
      ),
      TradingOrderStatus.expired => (
        'trading_outcome_expired'.tr(),
        PortyAvatarState.idle,
      ),
      _ => ('trading_outcome_sent'.tr(), PortyAvatarState.idle),
    };
    final done = widget.onDone;
    return [
      const SizedBox(height: AppDimens.sp12),
      FactPortyLine(text: text, messageKey: order.status, mood: mood),
      if (order.status == TradingOrderStatus.expired)
        _TextAction(
          label: 'trading_retry_quote'.tr(),
          onPressed: _notifier.requote,
        ),
      if (order.status == TradingOrderStatus.unresolved ||
          order.status == TradingOrderStatus.unknown)
        _TextAction(
          label: 'trading_check_again'.tr(),
          onPressed: _notifier.check,
        ),
      if (done != null) ...[
        const SizedBox(height: AppDimens.sp16),
        PositionPrimaryButton(label: 'trading_done'.tr(), onPressed: done),
      ],
    ];
  }

  static String _filledText(TradingOrder o) {
    final buy = o.side == TradingSide.buy;
    final (units, price) = (o.filledUnits, o.filledPrice);
    if (units == null || price == null) {
      return TradingMessages.account(
        buy ? 'trading_filled_buy_plain' : 'trading_filled_sell_plain',
        demo: o.demo,
        args: {'ticker': o.ticker},
      );
    }
    return TradingMessages.account(
      buy ? 'trading_filled_buy' : 'trading_filled_sell',
      demo: o.demo,
      args: {
        'units': AppNumberFormat.shares(units),
        'ticker': o.ticker,
        'price': AppNumberFormat.money(price),
      },
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Center(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: colors.textSecondary,
          minimumSize: const Size(AppDimens.touchTarget, AppDimens.touchTarget),
        ),
        child: Text(label),
      ),
    );
  }
}
