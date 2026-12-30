import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/fact_rows.dart';

String practiceDate(BuildContext context, DateTime at) => DateFormat.MMMd(
  Localizations.localeOf(context).toString(),
).format(at.toLocal());

/// Una compra: qué, cuántas, cuándo y cuánto vale.
class PracticePositionFacts extends StatelessWidget {
  const PracticePositionFacts({super.key, required this.position});

  final PracticePosition position;

  @override
  Widget build(BuildContext context) => FactRow(
    label: position.name ?? position.ticker,
    caption: [
      'practice_position_units'.tr(
        namedArgs: {
          'shares': (position.units == 1
                  ? 'position_shares_one'
                  : 'position_shares')
              .tr(namedArgs: {'count': AppNumberFormat.shares(position.units)}),
          'price': AppNumberFormat.money(position.openPrice),
        },
      ),
      if (position.openedAt case final at?) practiceDate(context, at),
    ].join(' · '),
    value: AppNumberFormat.money(position.valueUsd),
  );
}
