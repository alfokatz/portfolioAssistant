import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/app_language_sync_provider.dart';

void main() {
  test('the app language goes to the server on open and on every change; '
      'push is registered again only on a change', () async {
    final saved = <String>[];
    var push = 0;
    final sync = AppLanguageSync(
      save: (c) async => saved.add(c),
      updatePush: () async => push++,
    );

    sync.onLanguage('en');
    sync.onLanguage('en');
    await pumpEventQueue();
    expect(saved, ['en']);
    expect(push, 0);

    sync.onLanguage('es');
    await pumpEventQueue();
    expect(saved, ['en', 'es']);
    expect(push, 1);
  });

  test('offline: it never throws, and push still follows', () async {
    var push = 0;
    final sync = AppLanguageSync(
      save: (_) async => throw StateError('offline'),
      updatePush: () async => push++,
    );
    sync.onLanguage('es');
    sync.onLanguage('en');
    await pumpEventQueue();
    expect(push, 1);
  });
}
