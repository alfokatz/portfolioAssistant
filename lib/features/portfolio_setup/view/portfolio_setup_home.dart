import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/portfolio_setup/nav/portfolio_setup_router.dart';
import 'package:portfolio_assistant/features/portfolio_setup/providers/portfolio_setup_provider.dart';
import 'package:portfolio_assistant/features/portfolio_setup/view/portfolio_ways_list.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// La Home sin cartera: Porty pregunta cómo la traen y muestra las formas.
/// Si ya había elegido una y no la terminó, ofrece seguir por ahí primero.
class PortfolioSetupHome extends ConsumerWidget {
  const PortfolioSetupHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final started = ref.watch(portfolioSetupProvider);

    void open(PortfolioWay way) {
      PortyHapticsService.maybeOf(context)?.selectionTap();
      PortfolioSetupRouter.open(context, way);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimens.pageHorizontal,
        AppDimens.sp12,
        AppDimens.pageHorizontal,
        AppDimens.sp24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PortySays(
            messageKey: started ?? 'choose',
            message: Text(
              (started == null
                      ? 'portfolio_setup_home_title'
                      : 'portfolio_setup_home_resume')
                  .tr(),
            ),
            footnote:
                started == null ? Text('portfolio_setup_home_body'.tr()) : null,
          ),
          const SizedBox(height: AppDimens.sp24),
          if (started != null) ...[
            PositionPrimaryButton(
              label: 'portfolio_setup_resume_${started.name}'.tr(),
              onPressed: () => open(started),
            ),
            const SizedBox(height: AppDimens.sectionGap),
            Text(
              'portfolio_setup_home_other'.tr(),
              style: tt.titleSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppDimens.sp12),
          ],
          PortfolioWaysList(exclude: started, onChoose: open),
        ],
      ),
    );
  }
}
