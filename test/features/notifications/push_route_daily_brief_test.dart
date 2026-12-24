// Ruta del push `daily_brief`: parseo del data y navegación a la Home, donde
// vive la tarjeta "Hoy en tu cartera" (ya no hay pantalla de brief). Correr:
// flutter test test/features/notifications/push_route_daily_brief_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/notifications/domain/push_route.dart';
import 'package:portfolio_assistant/features/notifications/view/push_open_listener.dart';
import 'package:portfolio_assistant/presentation/flows/home/nav/home_router.dart';

void main() {
  group('PushRoute.fromData daily_brief', () {
    test('carries a valid day', () {
      final r =
          PushRoute.fromData({'route': 'daily_brief', 'day': '2026-12-02'})
              as PushRouteDailyBrief;
      expect(r.day, '2026-12-02');
    });

    test('a missing or malformed day means today', () {
      expect(
        (PushRoute.fromData({'route': 'daily_brief'}) as PushRouteDailyBrief)
            .day,
        isNull,
      );
      expect(
        (PushRoute.fromData({'route': 'daily_brief', 'day': "x'; drop"})
                as PushRouteDailyBrief)
            .day,
        isNull,
      );
    });
  });

  testWidgets('opens the Home, where today\'s card is', (tester) async {
    late BuildContext captured;
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(
          path: '/start',
          builder: (context, state) {
            captured = context;
            return const Text('start');
          },
        ),
        GoRoute(
          name: HomeRouter.homeRouteName,
          path: '/home',
          builder: (context, state) => const Text('home'),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    openPushRoute(
      captured,
      const PushRouteDailyBrief(day: '2026-12-02'),
      holds: (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
