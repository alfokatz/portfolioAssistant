import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/portfolio_setup/view/portfolio_setup_screen.dart';

/// La guía para traer la cartera por una forma (`/portfolio-setup?way=file`):
/// se llega desde el onboarding y desde la Home sin cartera.
class PortfolioSetupRouter {
  static const routeName = 'PortfolioSetup';
  static const path = '/portfolio-setup';
  static const wayParam = 'way';

  static Future<void> open(BuildContext context, PortfolioWay way) =>
      context.pushNamed<void>(routeName, queryParameters: {wayParam: way.name});

  static GoRoute getRoute() => GoRoute(
    name: routeName,
    path: path,
    pageBuilder:
        (context, state) => MaterialPage<void>(
          key: state.pageKey,
          name: routeName,
          child: PortfolioSetupScreen(
            way:
                PortfolioWay.tryParse(state.uri.queryParameters[wayParam]) ??
                PortfolioWay.broker,
          ),
        ),
  );
}
