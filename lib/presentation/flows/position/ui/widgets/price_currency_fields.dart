import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/states/price_entry.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';

/// "Pesos o dólares": en qué moneda escribe el precio. Solo si lo que compró
/// no cotiza en dólares.
class PriceCurrencyChoice extends StatelessWidget {
  const PriceCurrencyChoice({
    super.key,
    required this.entry,
    required this.onChanged,
  });

  final PriceEntry entry;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    if (entry.lacksRate) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppDimens.sp12),
        child: Text(
          'price_entry_no_rate'.tr(namedArgs: {'currency': entry.native!}),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.customColors.textSecondary,
          ),
        ),
      );
    }
    if (!entry.hasChoice) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp12),
      child: SegmentedChoice<bool>(
        selected: entry.inNative,
        onChanged: onChanged,
        options: [
          (value: true, label: 'price_entry_in'.tr(args: [entry.native!])),
          (value: false, label: 'price_entry_in'.tr(args: const ['USD'])),
        ],
      ),
    );
  }
}

/// "Son US$ 4,26, con el dólar MEP de ese día (1.643 ARS)". Vacío si ya
/// escribe en dólares.
class PriceInUsdHint extends StatelessWidget {
  const PriceInUsdHint({super.key, required this.entry, required this.usd});

  final PriceEntry entry;

  /// El precio ya pasado a dólares; `null` si todavía no hay uno válido.
  final double? usd;

  @override
  Widget build(BuildContext context) {
    final price = usd;
    if (!entry.isNative || price == null || price <= 0) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.sp8, left: AppDimens.sp4),
      child: Text(
        (entry.native == 'ARS' ? 'price_entry_usd_mep' : 'price_entry_usd').tr(
          namedArgs: {
            'usd': AppNumberFormat.money(price),
            'rate': NumberFormat.decimalPatternDigits(
              decimalDigits: entry.rate! >= 100 ? 0 : 4,
            ).format(entry.rate!),
            'currency': entry.native!,
          },
        ),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: context.customColors.accentBlue,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
