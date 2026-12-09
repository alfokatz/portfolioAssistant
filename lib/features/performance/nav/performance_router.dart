import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/performance/view/price_performance_screen.dart';

/// La pantalla "Tu rendimiento (por precio)". Con `?undated=1` abre con la
/// sección "Sin fecha de compra" a la vista.
class PerformanceRouter {
  static const routeName = 'PricePerformance';
  static const path = '/performance';

  static GoRoute getRoute() => GoRoute(
    name: routeName,
    path: path,
    pageBuilder: (context, state) => MaterialPage<void>(
      key: state.pageKey,
      name: routeName,
      child: PricePerformanceScreen(
        focusUndated: state.uri.queryParameters['undated'] == '1',
      ),
    ),
  );

  static void open(BuildContext context, {bool undated = false}) =>
      context.pushNamed(
        routeName,
        queryParameters: {if (undated) 'undated': '1'},
      );
}
