import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/navigation/app_shell.dart';
import 'package:portfolio_assistant/features/daily_brief/providers/daily_brief_provider.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_bottom_nav_bar.dart';
import 'package:portfolio_assistant/config/navigation/shell_branch_pager.dart';
import 'package:portfolio_assistant/config/navigation/go_router_refresh.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/fade_through_page.dart';
import 'package:portfolio_assistant/presentation/flows/auth/nav/auth_router.dart';
import 'package:portfolio_assistant/presentation/flows/error_page/nav/error_router.dart';
import 'package:portfolio_assistant/features/allocation/nav/allocation_router.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_router.dart';
import 'package:portfolio_assistant/features/binance/nav/binance_router.dart';
import 'package:portfolio_assistant/features/snaptrade/nav/snaptrade_router.dart';
import 'package:portfolio_assistant/features/broker_connect/nav/connect_broker_router.dart';
import 'package:portfolio_assistant/features/etoro/nav/etoro_router.dart';
import 'package:portfolio_assistant/features/practice_trading/nav/practice_router.dart';
import 'package:portfolio_assistant/features/porty_activity/nav/porty_activity_router.dart';
import 'package:portfolio_assistant/features/porty_agent/nav/porty_agent_router.dart';
import 'package:portfolio_assistant/features/porty_inbox/nav/porty_message_router.dart';
import 'package:portfolio_assistant/features/porty_memory/nav/porty_memory_router.dart';
import 'package:portfolio_assistant/features/goals/nav/goals_router.dart';
import 'package:portfolio_assistant/features/performance/nav/performance_router.dart';
import 'package:portfolio_assistant/features/porty_outfit/nav/porty_outfit_router.dart';
import 'package:portfolio_assistant/features/investor_profile/nav/investor_profile_router.dart';
import 'package:portfolio_assistant/features/statement_import/nav/statement_import_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/nav/portfolio_diagnosis_router.dart';
import 'package:portfolio_assistant/features/notifications/nav/notifications_router.dart';
import 'package:portfolio_assistant/features/watchlist/nav/watchlist_router.dart';
import 'package:portfolio_assistant/features/news_feed/nav/market_today_router.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_feed_router.dart';
import 'package:portfolio_assistant/features/news_feed/nav/news_topic_router.dart';
import 'package:portfolio_assistant/features/portfolio_setup/nav/portfolio_setup_router.dart';
import 'package:portfolio_assistant/features/news_preferences/nav/news_preferences_router.dart';
import 'package:portfolio_assistant/features/weekly_report/nav/weekly_report_router.dart';
import 'package:portfolio_assistant/presentation/flows/home/nav/home_router.dart';
import 'package:portfolio_assistant/presentation/flows/onboarding/nav/onboarding_router.dart';
import 'package:portfolio_assistant/presentation/flows/position/nav/position_router.dart';
import 'package:portfolio_assistant/presentation/flows/settings/nav/settings_router.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/dismiss_keyboard_on_tap.dart';

/// El pager del shell. Con el interruptor `daily_brief` (y su pieza `feed`)
/// apagado la rama de Noticias no existe para el usuario: ni pestaña ni
/// deslizamiento, la app queda con las cuatro de siempre.
class _ShellPager extends ConsumerWidget {
  const _ShellPager({
    required this.currentIndex,
    required this.onPageSwiped,
    required this.children,
  });

  final int currentIndex;
  final ValueChanged<int> onPageSwiped;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showNews = ref.watch(newsFeedAvailableProvider);
    return ShellBranchPager(
      currentIndex: currentIndex,
      onPageSwiped: onPageSwiped,
      hiddenBranches: {if (!showNews) AppNavDestination.news.index},
      children: children,
    );
  }
}

class AppRouter {
  final Ref ref;

  AppRouter({required this.ref});

  GoRouter getRouter() {
    final refresh = GoRouterRefresh(
      ref.read(supabaseClientProvider).auth.onAuthStateChange,
    );
    ref.onDispose(refresh.dispose);
    // El evento de recovery y el refresh del router llegan por el mismo
    // stream, sin orden garantizado: se reevalúa también cuando cambia el
    // provider que lee el redirect.
    ref.listen<bool>(passwordRecoveryProvider, (_, __) => refresh.refresh());

    return GoRouter(
      debugLogDiagnostics: true,
      observers: [HideKeyboardOnPop()],
      refreshListenable: refresh,
      redirect: (context, state) {
        final isAuthenticated = ref.read(isAuthenticatedProvider);
        final location = state.matchedLocation;
        final isLoginRoute = location == AuthRouter.loginPath;
        final isResetPasswordRoute = location == AuthRouter.resetPasswordPath;
        final isOnboardingRoute = location == OnboardingRouter.path;
        final onboardingDone =
            ref.read(preferenceManagerProvider).hasCompletedOnboarding();

        if (!isAuthenticated) {
          if (!isLoginRoute) return AuthRouter.loginPath;
          return null;
        }

        // Entró con el link de "restablecer contraseña": primero elige una
        // nueva. La sesión de recovery no habilita el resto de la app.
        if (ref.read(passwordRecoveryProvider)) {
          return isResetPasswordRoute ? null : AuthRouter.resetPasswordPath;
        }

        if (isResetPasswordRoute) {
          if (!onboardingDone) return OnboardingRouter.path;
          return state.namedLocation(HomeRouter.homeRouteName);
        }

        if (isLoginRoute) {
          if (!onboardingDone) return OnboardingRouter.path;
          return state.namedLocation(HomeRouter.homeRouteName);
        }

        if (!onboardingDone && !isOnboardingRoute) {
          return OnboardingRouter.path;
        }

        if (onboardingDone && isOnboardingRoute) {
          return state.namedLocation(HomeRouter.homeRouteName);
        }

        return null;
      },
      routes: [
        GoRoute(
          path: '/',
          redirect: (context, state) {
            final isAuthenticated = ref.read(isAuthenticatedProvider);
            if (!isAuthenticated) return AuthRouter.loginPath;
            final onboardingDone =
                ref.read(preferenceManagerProvider).hasCompletedOnboarding();
            if (!onboardingDone) return OnboardingRouter.path;
            return state.namedLocation(HomeRouter.homeRouteName);
          },
        ),
        ...AuthRouter.getRoutes(),
        OnboardingRouter.getRoute(),
        StatefulShellRoute(
          // Se entra al shell solo desde login u onboarding: fade, no slide.
          pageBuilder:
              (context, state, navigationShell) => FadeThroughPage<void>(
                key: state.pageKey,
                child: AppShell(navigationShell: navigationShell),
              ),
          // Las pestañas se pasan deslizando el dedo, como en Instagram.
          navigatorContainerBuilder:
              (context, navigationShell, children) => _ShellPager(
                currentIndex: navigationShell.currentIndex,
                onPageSwiped: navigationShell.goBranch,
                children: children,
              ),
          // El orden es el de `AppNavDestination` y el de la barra (deslizar
          // pasa por las pestañas en ese orden). Noticias es la segunda rama
          // pero solo se ve con `daily_brief` + `feed` prendidos.
          branches: [
            StatefulShellBranch(routes: [HomeRouter.getRoute()]),
            StatefulShellBranch(routes: [NewsFeedRouter.getRoute()]),
            StatefulShellBranch(routes: [AssistantRouter.getRoute()]),
            StatefulShellBranch(routes: [GoalsRouter.getRoute()]),
            StatefulShellBranch(routes: [SettingsRouter.getRoute()]),
          ],
        ),
        ...PositionRouter.getRoutes(),
        InvestorProfileRouter.getRoute(),
        PortyMemoryRouter.getRoute(),
        PortyActivityRouter.getRoute(),
        PortyAgentRouter.getRoute(),
        PortyMessageRouter.getRoute(),
        SentSamplesRouter.getRoute(),
        GoalsRouter.getDetailRoute(),
        PerformanceRouter.getRoute(),
        PortyOutfitRouter.getRoute(),
        ...EtoroRouter.getRoutes(),
        ...PracticeRouter.getRoutes(),
        StatementImportRouter.getRoute(),
        PortfolioDiagnosisRouter.getRoute(),
        PortfolioSetupRouter.getRoute(),
        AllocationRouter.getRoute(),
        WatchlistRouter.getRoute(),
        WatchlistRouter.getDetailRoute(),
        BinanceRouter.getRoute(),
        SnaptradeRouter.getRoute(),
        ConnectBrokerRouter.getRoute(),
        WeeklyReportRouter.getRoute(),
        MarketTodayRouter.getRoute(),
        NewsTopicRouter.getRoute(),
        NewsPreferencesRouter.getRoute(),
        ...NotificationsRouter.getRoutes(),
        AssistantRouter.getLegacyRedirect(),
      ],
      errorPageBuilder:
          (context, state) => ErrorNav.getErrorPage(exception: state.error),
    );
  }
}

final appRouterProvider = Provider<GoRouter>(
  (ref) => AppRouter(ref: ref).getRouter(),
);
