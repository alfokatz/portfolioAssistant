import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/assistant/nav/assistant_router.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_chat_link.dart';

const _porty = Key('porty');

Widget _app(Widget screen) {
  final router = GoRouter(
    initialLocation: '/goals/1',
    routes: [
      GoRoute(
        path: '/goals/1',
        builder: (_, __) => Scaffold(body: Center(child: screen)),
      ),
      GoRoute(
        name: AssistantRouter.routeName,
        path: AssistantRouter.path,
        builder: (_, __) => const Scaffold(body: Text('chat')),
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router);
}

const _avatar = SizedBox(key: _porty, width: 44, height: 44);

void main() {
  testWidgets('tapping Porty opens the chat', (tester) async {
    await tester.pumpWidget(_app(const PortyChatLink(child: _avatar)));
    await tester.tap(find.byKey(_porty));
    await tester.pumpAndSettle();
    expect(find.text('chat'), findsOneWidget);
  });

  testWidgets('off in a screen mid-task', (tester) async {
    await tester.pumpWidget(
      _app(const PortyChatLink(enabled: false, child: _avatar)),
    );
    expect(find.byKey(const Key('porty_chat_link')), findsNothing);
    await tester.tap(find.byKey(_porty));
    await tester.pumpAndSettle();
    expect(find.text('chat'), findsNothing);
  });

  testWidgets('off inside a sheet, so the sheet is not left on top', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () => showModalBottomSheet<void>(
                      context: context,
                      builder: (_) => const PortyChatLink(child: _avatar),
                    ),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(_porty), findsOneWidget);
    expect(find.byKey(const Key('porty_chat_link')), findsNothing);
  });
}
