import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_provider.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_messages.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_trade_sheet.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_label.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_position_facts.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// Ajustes → Operar en práctica: la cuenta demo de eToro. Vive aparte de la
/// cartera: nada de acá suma en Inicio.
class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({super.key});

  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(practiceProvider.notifier).load();
    });
  }

  Future<void> _disconnect() async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'practice_disconnect_title'.tr(),
      body: 'practice_disconnect_body'.tr(),
      confirmLabel: 'practice_disconnect'.tr(),
    );
    if (confirmed) await ref.read(practiceProvider.notifier).disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(practiceProvider);
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(practiceProvider.notifier).load(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.pageHorizontal,
              0,
              AppDimens.pageHorizontal,
              AppDimens.sp48,
            ),
            children: [
              const PracticeLabel(),
              const SizedBox(height: AppDimens.sp20),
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

  List<Widget> _connect(PracticeState state) {
    final reconnect =
        state.status == PracticeConnectionStatus.reconnectRequired;
    return [
      PortySays(
        messageKey: reconnect,
        opensChat: false,
        message: Text(
          (reconnect ? 'practice_reconnect_intro' : 'practice_intro').tr(),
          style: PortySays.style(context),
        ),
      ),
      const SizedBox(height: AppDimens.sectionGap),
      if (!reconnect) ...[
        FactSection(
          children: [
            for (final i in [1, 2, 3])
              FactRow(
                label: 'practice_point_${i}_title'.tr(),
                caption: 'practice_point_${i}_body'.tr(),
              ),
          ],
        ),
        const SizedBox(height: AppDimens.sp24),
      ],
      PositionPrimaryButton(
        label:
            (reconnect ? 'practice_reconnect_cta' : 'practice_connect_cta')
                .tr(),
        loading: state.busy,
        onPressed: () => ref.read(practiceProvider.notifier).connect(),
      ),
      if (state.error case final error?) _Error(error),
    ];
  }

  List<Widget> _account(PracticeState state) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final portfolio = state.portfolio;
    return [
      if (state.loadFailed) ...[
        _Error(portfolio == null ? 'practice_unavailable' : 'network'),
        const SizedBox(height: AppDimens.sp16),
      ],
      if (portfolio != null) ...[
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'practice_cash'.tr(),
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
          label: 'practice_buy_cta'.tr(),
          onPressed: () => PracticeTradeSheet.show(context),
        ),
        const SizedBox(height: AppDimens.sectionGap),
        if (portfolio.positions.isEmpty)
          FactNote('practice_positions_empty'.tr())
        else ...[
          FactSection(
            title: 'practice_positions'.tr(),
            children: [
              for (final p in portfolio.positions) _PositionRow(position: p),
            ],
          ),
          const SizedBox(height: AppDimens.sp8),
          FactNote('practice_positions_hint'.tr()),
        ],
      ],
      if (state.orders.isNotEmpty) ...[
        const SizedBox(height: AppDimens.sectionGap),
        FactSection(
          title: 'practice_recent_orders'.tr(),
          children: [for (final o in state.orders) _OrderRow(order: o)],
        ),
      ],
      const SizedBox(height: AppDimens.sectionGap),
      FactNote('practice_disclaimer'.tr()),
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
          child: Text('practice_disconnect'.tr()),
        ),
      ),
    ];
  }
}

/// Tocarla vende esa compra.
class _PositionRow extends StatelessWidget {
  const _PositionRow({required this.position});

  final PracticePosition position;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    hint: 'practice_sell_cta'.tr(),
    child: InkWell(
      onTap: () => PracticeTradeSheet.show(context, position: position),
      child: PracticePositionFacts(position: position),
    ),
  );
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});

  final PracticeOrder order;

  @override
  Widget build(BuildContext context) {
    final buy = order.side == PracticeSide.buy;
    final amount =
        order.filledUnits != null && order.filledPrice != null
            ? order.filledUnits! * order.filledPrice!
            : order.estimatedTotalUsd;
    return MergeSemantics(
      child: FactRow(
        label: (buy ? 'practice_order_bought' : 'practice_order_sold').tr(
          namedArgs: {'ticker': order.ticker},
        ),
        caption: [
          PracticeMessages.status(order.status),
          if (order.createdAt case final at?) practiceDate(context, at),
        ].join(' · '),
        value: amount > 0 ? AppNumberFormat.money(amount) : null,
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
        PracticeMessages.error(type),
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
          placeholder: 'Efectivo virtual',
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
