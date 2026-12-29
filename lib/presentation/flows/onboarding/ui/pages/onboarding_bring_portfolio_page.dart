import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/portfolio_setup/view/portfolio_ways_list.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/onboarding/providers/onboarding_provider.dart';
import 'package:portfolio_assistant/presentation/flows/onboarding/ui/widgets/onboarding_page_entrance.dart';
import 'package:portfolio_assistant/presentation/flows/onboarding/ui/widgets/onboarding_page_header.dart';

/// El paso que importa: traer la cartera. Con ella, Porty muestra lo que ve
/// (el primer diagnóstico). Cuatro caminos; primero conectar el bróker, que
/// además la mantiene al día sola.
class OnboardingBringPortfolioPage extends StatelessWidget {
  const OnboardingBringPortfolioPage({
    super.key,
    required this.activePage,
    required this.onChoose,
    this.enabled = true,
  });

  static const pageIndex = 1;

  final int activePage;
  final void Function(OnboardingExit exit) onChoose;
  final bool enabled;

  static OnboardingExit _exitOf(PortfolioWay way) => switch (way) {
    PortfolioWay.broker => OnboardingExit.connectBroker,
    PortfolioWay.file => OnboardingExit.importFile,
    PortfolioWay.write => OnboardingExit.writeIt,
    PortfolioWay.manual => OnboardingExit.addPosition,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    Widget enter(int i, Widget child) => OnboardingStaggeredEntrance(
      pageIndex: pageIndex,
      activePage: activePage,
      itemIndex: i,
      child: child,
    );
    return OnboardingPageEntrance(
      pageIndex: pageIndex,
      activePage: activePage,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimens.pageHorizontal,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: AppDimens.sp8),
                  enter(
                    0,
                    Center(
                      child: ExcludeSemantics(
                        child: PortyAvatar(
                          size: 64,
                          state: PortyAvatarState.answered,
                          animated: activePage == pageIndex,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp16),
                  enter(
                    1,
                    OnboardingPageHeader(
                      title: 'onboarding_bring_title'.tr(),
                      subtitle: 'onboarding_bring_subtitle'.tr(),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp24),
                  enter(
                    2,
                    PortfolioWaysList(
                      onChoose:
                          enabled ? (way) => onChoose(_exitOf(way)) : null,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp16),
                  enter(
                    3,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: AppDimens.iconSm + 2,
                          color: colors.textSecondary,
                        ),
                        const SizedBox(width: AppDimens.sp8),
                        Expanded(
                          child: Text(
                            'onboarding_finish_disclaimer'.tr(),
                            style: tt.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp16),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
