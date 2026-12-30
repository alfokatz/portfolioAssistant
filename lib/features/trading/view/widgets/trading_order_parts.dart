import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/etoro/view/widgets/etoro_brand.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_label.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/skeleton_text.dart';

/// Las piezas de la tarjeta de una orden: qué acción y dónde, cuánto, y cómo
/// queda la cuenta después.

/// El logo de la acción, con el de eToro encima cuando es una operación.
class TradingAssetAvatar extends StatelessWidget {
  const TradingAssetAvatar({
    super.key,
    required this.ticker,
    this.size = 36,
    this.onEtoro = false,
  });

  final String ticker;
  final double size;
  final bool onEtoro;

  @override
  Widget build(BuildContext context) {
    // El kit resuelve los colores por brillo; esta vista también vive fuera
    // del chat.
    QaColors.resolve(Theme.of(context).brightness);
    final avatar = QaTickerAvatar(ticker: ticker, size: size);
    if (!onEtoro) return ExcludeSemantics(child: avatar);
    final badge = size * 0.4;
    return ExcludeSemantics(
      child: SizedBox(
        width: size + badge * 0.45,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            avatar,
            Positioned(
              right: 0,
              bottom: -badge * 0.25,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: context.customColors.surfaceCard,
                  shape: BoxShape.circle,
                ),
                child: EtoroAppIcon(size: badge),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Qué acción es, que se opera en eToro y si es plata de verdad.
class TradingAssetHeader extends StatelessWidget {
  const TradingAssetHeader({
    super.key,
    required this.ticker,
    this.name,
    required this.demo,
  });

  final String ticker;
  final String? name;

  /// `null` = todavía no se sabe.
  final bool? demo;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        children: [
          TradingAssetAvatar(ticker: ticker, size: 44, onEtoro: true),
          const SizedBox(width: AppDimens.sp12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name ?? ticker,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'trading_on_etoro'.tr(namedArgs: {'ticker': ticker}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
          if (demo case final demo?) ...[
            const SizedBox(width: AppDimens.sp8),
            TradingLabel(demo: demo, short: true),
          ],
        ],
      ),
    );
  }
}

/// Lo que se compra o se vende, en grande, y una frase que lo traduce.
class TradingOrderHero extends StatelessWidget {
  const TradingOrderHero({
    super.key,
    required this.order,
    required this.semanticTitle,
  });

  final TradingOrder order;
  final String semanticTitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final buy = order.side == TradingSide.buy;
    final pending = order.status == TradingOrderStatus.previewed;
    final units = order.estimatedUnits ?? order.units;
    String shares(double n) =>
        (n == 1 ? 'position_shares_one' : 'position_shares').tr(
          namedArgs: {'count': AppNumberFormat.shares(n)},
        );
    final price = AppNumberFormat.money(order.quotePrice);
    final total = AppNumberFormat.money(order.estimatedTotalUsd);

    final (label, figure) =
        buy
            ? (pending ? 'trading_hero_buy' : 'trading_hero_bought', total)
            : (
              !pending
                  ? 'trading_hero_sold'
                  : order.units == null
                  ? 'trading_hero_sell_all'
                  : 'trading_hero_sell',
              units == null ? total : shares(units),
            );
    final detail =
        units == null
            ? null
            : buy
            ? 'trading_hero_buy_detail'.tr(
              namedArgs: {'shares': shares(units), 'price': price},
            )
            : 'trading_hero_sell_detail'.tr(
              namedArgs: {'amount': total, 'price': price},
            );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          label: semanticTitle,
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.tr(),
                style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  figure,
                  maxLines: 1,
                  style: tt.displaySmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    letterSpacing: -0.8,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
        // Una vez mandada, los números de verdad los cuenta Porty.
        if (pending && detail != null) ...[
          const SizedBox(height: AppDimens.sp4),
          Text(
            detail,
            style: tt.bodyMedium?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// Cómo queda la cuenta: el efectivo, el costo y cuánto va a pesar la acción.
class TradingOrderImpact extends StatelessWidget {
  const TradingOrderImpact({super.key, required this.order});

  final TradingOrder order;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final cost = order.estimatedCostUsd;
    final weight = order.weightAfterPct;
    final name = order.companyName ?? order.ticker;
    final stats = [
      if (order.cashAfterUsd case final cash?)
        _Stat(
          icon: Icons.account_balance_wallet_outlined,
          label: 'trading_row_cash_after'.tr(),
          value: AppNumberFormat.money(cash),
        ),
      _Stat(
        icon: Icons.receipt_long_outlined,
        label: 'trading_row_cost'.tr(),
        value:
            cost == null
                ? 'trading_cost_unknown'.tr()
                : AppNumberFormat.money(cost),
        quiet: cost == null,
      ),
    ];
    // Con letra muy grande, de a uno por renglón.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppDimens.sp12),
          decoration: BoxDecoration(
            color: colors.inset,
            borderRadius: BorderRadius.circular(AppDimens.sp12),
          ),
          child:
              stacked
                  ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, s) in stats.indexed) ...[
                        if (i > 0) const SizedBox(height: AppDimens.sp12),
                        s,
                      ],
                    ],
                  )
                  : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, s) in stats.indexed) ...[
                        if (i > 0) const SizedBox(width: AppDimens.sp12),
                        Expanded(child: s),
                      ],
                    ],
                  ),
        ),
        if (weight != null) ...[
          const SizedBox(height: AppDimens.sp16),
          FactPortyLine(
            messageKey: order.id,
            text:
                weight < 0.05
                    ? 'trading_porty_none_left'.tr(namedArgs: {'name': name})
                    : 'trading_porty_weight'.tr(
                      namedArgs: {
                        'name': name,
                        'pct': AppNumberFormat.percent(weight, signed: false),
                      },
                    ),
          ),
          if (weight >= 0.05) ...[
            const SizedBox(height: AppDimens.sp12),
            // Alineada con lo que dice Porty.
            Padding(
              padding: const EdgeInsets.only(left: 30 + AppDimens.sp12),
              child: FactBar(fraction: weight / 100),
            ),
          ],
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.label,
    required this.value,
    this.quiet = false,
  });

  final IconData icon;
  final String label;
  final String value;

  /// Falta el dato: no compite con los números.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: colors.textSecondary),
              const SizedBox(width: AppDimens.sp6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.sp4),
          Text(
            value,
            style: tt.titleSmall?.copyWith(
              color: quiet ? colors.textSecondary : colors.textPrimary,
              fontWeight: quiet ? FontWeight.w500 : FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lo mismo, mientras se busca el precio.
class TradingOrderSkeleton extends StatelessWidget {
  const TradingOrderSkeleton({super.key, this.ticker});

  final String? ticker;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ticker case final ticker?)
          TradingAssetHeader(ticker: ticker, demo: null)
        else
          SkeletonText(null, placeholder: 'Apple · AAPL', style: tt.titleLarge),
        const SizedBox(height: AppDimens.sp20),
        SkeletonText(null, placeholder: r'$100.00', style: tt.displaySmall),
        const SizedBox(height: AppDimens.sp8),
        SkeletonText(
          null,
          placeholder: '0.4112 acciones a 243.18',
          style: tt.bodyMedium,
        ),
        const SizedBox(height: AppDimens.sp20),
        SkeletonText(
          null,
          placeholder: 'Efectivo que te queda',
          style: tt.titleLarge,
        ),
      ],
    );
  }
}
