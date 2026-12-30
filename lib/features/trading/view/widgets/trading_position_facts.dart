import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

String tradingDate(BuildContext context, DateTime at) => DateFormat.MMMd(
  Localizations.localeOf(context).toString(),
).format(at.toLocal());

/// Una compra: qué, cuántas, cuándo y cuánto vale.
class TradingPositionFacts extends StatelessWidget {
  const TradingPositionFacts({super.key, required this.position});

  final TradingPosition position;

  @override
  Widget build(BuildContext context) => FactRow(
    label: position.name ?? position.ticker,
    caption: [
      'trading_position_units'.tr(
        namedArgs: {
          'shares': (position.units == 1
                  ? 'position_shares_one'
                  : 'position_shares')
              .tr(namedArgs: {'count': AppNumberFormat.shares(position.units)}),
          'price': AppNumberFormat.money(position.openPrice),
        },
      ),
      if (position.openedAt case final at?) tradingDate(context, at),
    ].join(' · '),
    value: AppNumberFormat.money(position.valueUsd),
  );
}
