// El estilo de respuesta (F6, contrato §13.1): setStyle manda siempre las
// cuatro columnas y nunca `style_source`; el notifier refleja el cambio.
// Correr con: flutter test test/features/porty_agent/porty_agent_style_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';

import '../../helpers/supabase_http_fake.dart';

final _now = DateTime.utc(2026, 12, 9, 15);

void main() {
  late SupabaseHttpFake http;
  late PortyAgentSettingsRepository repo;

  setUp(() {
    http = SupabaseHttpFake();
    repo = PortyAgentSettingsRepository(
      client: () => http.client,
      userId: () => 'u1',
      clock: () => _now,
    );
  });
  tearDown(() => http.dispose());

  test('setStyle upserts the four columns and no server-owned ones', () async {
    await repo.setStyle(
      length: PortyAnswerLength.long,
      tone: PortyAnswerTone.casual,
      notes: '  Pide ejemplos  ',
    );
    final body = http.requests.single.json as Map;
    expect(body['answer_length'], 'long');
    expect(body['answer_level'], isNull);
    expect(body.containsKey('answer_level'), isTrue);
    expect(body['answer_tone'], 'casual');
    expect(body['style_notes'], 'Pide ejemplos');
    expect(body.containsKey('style_source'), isFalse);
    expect(body.containsKey('style_updated_at'), isFalse);
  });

  test('setStyle with nothing resets all four to null', () async {
    await repo.setStyle();
    final body = http.requests.single.json as Map;
    for (final k in [
      'answer_length',
      'answer_level',
      'answer_tone',
      'style_notes',
    ]) {
      expect(body.containsKey(k), isTrue, reason: k);
      expect(body[k], isNull, reason: k);
    }
  });

  test('notes are clipped to 140', () async {
    await repo.setStyle(notes: 'a' * 200);
    expect(
      ((http.requests.single.json as Map)['style_notes'] as String).length,
      140,
    );
  });

  test(
    'notifier marks the style as the user\'s, and reset clears it',
    () async {
      final container = ProviderContainer(
        overrides: [
          portyAgentSettingsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      final n = container.read(portyAgentSettingsProvider.notifier);
      await n.setStyle(level: PortyAnswerLevel.advanced);
      var s = container.read(portyAgentSettingsProvider).settings;
      expect(s.answerLevel, PortyAnswerLevel.advanced);
      expect(s.styleSource, PortyStyleSource.user);
      expect(s.hasStyle, isTrue);
      await n.setStyle();
      s = container.read(portyAgentSettingsProvider).settings;
      expect(s.styleSource, isNull);
      expect(s.hasStyle, isFalse);
    },
  );

  test('a failed save throws and keeps the previous style', () async {
    final container = ProviderContainer(
      overrides: [portyAgentSettingsRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    http.respond = (_) => SupabaseHttpFake.error('XX000', status: 500);
    await expectLater(
      container
          .read(portyAgentSettingsProvider.notifier)
          .setStyle(tone: PortyAnswerTone.neutral),
      throwsA(isA<PortyAgentSettingsRequestFailed>()),
    );
    expect(
      container.read(portyAgentSettingsProvider).settings.hasStyle,
      isFalse,
    );
  });
}
