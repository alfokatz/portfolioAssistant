import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/view/widgets/trading_order_parts.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

String tradingDate(BuildContext context, DateTime at) => DateFormat.MMMd(
  Localizations.localeOf(context).toString(),
).format(at.toLocal());

/// Una compra: qué, cuántas, cuándo y cuánto vale.
class TradingPositionFacts extends StatelessWidget {
  const TradingPositionFacts({
    super.key,
    required this.position,
    this.showAsset = true,
  });

  final TradingPosition position;

  /// `false` cuando ya se dijo arriba de qué acción son todas.
  final bool showAsset;

  @override
  Widget build(BuildContext context) {
    final shares = (position.units == 1
            ? 'position_shares_one'
            : 'position_shares')
        .tr(namedArgs: {'count': AppNumberFormat.shares(position.units)});
    final price = AppNumberFormat.money(position.openPrice);
    final date = switch (position.openedAt) {
      final at? => tradingDate(context, at),
      null => null,
    };
    final row = FactRow(
      label: showAsset ? position.name ?? position.ticker : shares,
      caption: [
        showAsset
            ? 'trading_position_units'.tr(
              namedArgs: {'shares': shares, 'price': price},
            )
            : 'trading_position_bought_at'.tr(namedArgs: {'price': price}),
        if (date != null) date,
      ].join(' · '),
      value: AppNumberFormat.money(position.valueUsd),
    );
    return Row(
      children: [
        if (showAsset) ...[
          TradingAssetAvatar(ticker: position.ticker),
          const SizedBox(width: AppDimens.sp12),
        ],
        Expanded(child: row),
        const SizedBox(width: AppDimens.sp4),
        ExcludeSemantics(
          child: Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: context.customColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
