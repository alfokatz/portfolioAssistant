import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_images.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';

/// Las formas de traer la cartera, una por fila (el onboarding y la Home sin
/// cartera). Tocar una la elige.
class PortfolioWaysList extends StatelessWidget {
  const PortfolioWaysList({super.key, required this.onChoose, this.exclude});

  /// `null`: las filas no responden (ya eligió).
  final void Function(PortfolioWay way)? onChoose;

  /// La que ya se ofrece aparte.
  final PortfolioWay? exclude;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final onChoose = this.onChoose;
    final ways = [
      for (final way in PortfolioWay.values)
        if (way != exclude) way,
    ];
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(AppDimens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, way) in ways.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 64,
                color: colors.border,
              ),
            _WayRow(
              icon: way.icon,
              title:
                  way == PortfolioWay.broker
                      ? Wrap(
                        spacing: AppDimens.sp8,
                        runSpacing: AppDimens.sp4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(way.titleKey.tr()),
                          AppImages.etoroLogo(height: 13),
                          AppImages.binanceMark(size: 14),
                        ],
                      )
                      : Text(way.titleKey.tr()),
              semanticsLabel: way.titleKey.tr(),
              body: way.bodyKey.tr(),
              onTap: onChoose == null ? null : () => onChoose(way),
            ),
          ],
        ],
      ),
    );
  }
}

class _WayRow extends StatelessWidget {
  const _WayRow({
    required this.icon,
    required this.title,
    required this.semanticsLabel,
    required this.body,
    required this.onTap,
  });

  final IconData icon;
  final Widget title;
  final String semanticsLabel;
  final String body;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: semanticsLabel,
      hint: body,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.sp16,
                vertical: AppDimens.sp12,
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.chip,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 18, color: colors.onChip),
                  ),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DefaultTextStyle.merge(
                          style: tt.titleSmall?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          child: title,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          body,
                          style: tt.bodySmall?.copyWith(
                            color: colors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
