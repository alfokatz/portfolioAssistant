// Las preferencias del agente (porty_agent_settings): la fila, los defaults
// de S1 (todo lo proactivo apagado), el aviso reconocido, el repositorio con
// el HTTP falso y el upsert de la zona horaria.
// Correr con: flutter test test/features/porty_agent
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';

import '../../helpers/supabase_http_fake.dart';

final _now = DateTime.utc(2026, 12, 9, 15);

void main() {
  group('PortyAgentSettings', () {
    test(
      'defaults: remember on but ineffective; proactive things off (S1)',
      () {
        const s = PortyAgentSettings.defaults;
        expect(s.rememberConversations, isTrue);
        expect(s.heartbeatEnabled, isFalse);
        expect(s.proactivePush, isFalse);
        expect(s.timezone, 'America/Argentina/Buenos_Aires');
        expect(s.rememberNoticeAcknowledged, isFalse);
        expect(s.rememberEffective, isFalse);
      },
    );

    test('remember is effective only with the current notice acknowledged', () {
      final acknowledged = PortyAgentSettings.defaults.copyWith(
        rememberNoticeVersion: PortyAgentSettings.currentRememberNoticeVersion,
        rememberNoticeAt: _now,
      );
      expect(acknowledged.rememberEffective, isTrue);
      expect(
        acknowledged.copyWith(rememberConversations: false).rememberEffective,
        isFalse,
      );
      // Una versión vieja del aviso no alcanza.
      final stale = acknowledged.copyWith(rememberNoticeVersion: 0);
      expect(stale.rememberNoticeAcknowledged, isFalse);
      expect(stale.rememberEffective, isFalse);
    });

    test('fromRow reads every column, and toJson round-trips', () {
      final row = {
        'user_id': 'u1',
        'remember_conversations': false,
        'heartbeat_enabled': true,
        'proactive_push': true,
        'timezone': 'Europe/Madrid',
        'remember_notice_version': 1,
        'remember_notice_at': '2026-12-09T15:00:00+00:00',
        'answer_length': 'short',
        'answer_level': 'advanced',
        'answer_tone': 'casual',
        'style_notes': ' Directo y sin vueltas ',
        'style_source': 'dream',
        'style_updated_at': '2026-12-08T10:00:00Z',
        'updated_at': '2026-12-09T15:00:00Z',
      };
      final s = PortyAgentSettings.fromRow(row);
      expect(s.rememberConversations, isFalse);
      expect(s.heartbeatEnabled, isTrue);
      expect(s.proactivePush, isTrue);
      expect(s.timezone, 'Europe/Madrid');
      expect(s.rememberNoticeVersion, 1);
      expect(s.rememberNoticeAt, _now);
      expect(s.answerLength, PortyAnswerLength.short);
      expect(s.answerLevel, PortyAnswerLevel.advanced);
      expect(s.answerTone, PortyAnswerTone.casual);
      expect(s.styleNotes, 'Directo y sin vueltas');
      expect(s.styleSource, PortyStyleSource.dream);
      expect(PortyAgentSettings.fromRow(s.toJson().cast<String, dynamic>()), s);
    });

    test('a bare row falls back to the defaults and ignores unknown enums', () {
      final s = PortyAgentSettings.fromRow({
        'user_id': 'u1',
        'answer_length': 'huge',
        'timezone': '  ',
      });
      expect(s, PortyAgentSettings.defaults);
      expect(s.answerLength, isNull);
    });
  });

  group('PortyAgentSettingsRepository', () {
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

    test('fetch reads the user row', () async {
      http.respond =
          (_) => SupabaseHttpFake.ok({
            'user_id': 'u1',
            'timezone': 'America/Bogota',
            'proactive_push': true,
          });
      final s = await repo.fetch();
      expect(s!.timezone, 'America/Bogota');
      expect(s.proactivePush, isTrue);
      final req = http.requests.single;
      expect(req.method, 'GET');
      expect(req.path, 'porty_agent_settings');
      expect(req.url.queryParameters['user_id'], 'eq.u1');
    });

    test('syncTimezone is a partial upsert on user_id', () async {
      await repo.syncTimezone('America/Montevideo');
      final req = http.requests.single;
      expect(req.method, 'POST');
      expect(req.path, 'porty_agent_settings');
      expect(req.url.queryParameters['on_conflict'], 'user_id');
      expect(req.headers['Prefer'], contains('resolution=merge-duplicates'));
      expect(req.json, {
        'user_id': 'u1',
        'timezone': 'America/Montevideo',
        'updated_at': '2026-12-09T15:00:00.000Z',
      });
    });

    test('acknowledging the notice stores version and time only', () async {
      await repo.acknowledgeRememberNotice();
      expect(http.requests.single.json, {
        'user_id': 'u1',
        'remember_notice_version':
            PortyAgentSettings.currentRememberNoticeVersion,
        'remember_notice_at': '2026-12-09T15:00:00.000Z',
        'updated_at': '2026-12-09T15:00:00.000Z',
      });
    });

    test('toggles write only their column', () async {
      await repo.setRememberConversations(false);
      await repo.setHeartbeatEnabled(true);
      await repo.setProactivePush(true);
      await repo.setAiConsent(true);
      await repo.setLanguage('en');
      final bodies = [for (final r in http.requests) r.json as Map];
      expect(bodies[0]['remember_conversations'], false);
      expect(bodies[1]['heartbeat_enabled'], true);
      expect(bodies[2]['proactive_push'], true);
      expect(bodies[3]['ai_consent'], true);
      expect(bodies[4]['language'], 'en');
      for (final b in bodies) {
        expect(b.keys.length, 3, reason: 'user_id + columna + updated_at');
      }
    });

    test(
      'without a session: fetch is null and writes are unavailable',
      () async {
        final signedOut = PortyAgentSettingsRepository(
          client: () => http.client,
          userId: () => null,
        );
        expect(await signedOut.fetch(), isNull);
        expect(
          () => signedOut.syncTimezone('UTC'),
          throwsA(isA<PortyAgentSettingsUnavailable>()),
        );
        expect(http.requests, isEmpty);
      },
    );

    test('a database error becomes a typed failure', () async {
      http.respond = (_) => SupabaseHttpFake.error('42501', status: 403);
      expect(
        () => repo.setProactivePush(true),
        throwsA(isA<PortyAgentSettingsRequestFailed>()),
      );
      expect(
        () => repo.fetch(),
        throwsA(isA<PortyAgentSettingsRequestFailed>()),
      );
    });
  });

  group('PortyAgentSettingsNotifier.syncTimezone', () {
    late SupabaseHttpFake http;

    setUp(() => http = SupabaseHttpFake());
    tearDown(() => http.dispose());

    ProviderContainer containerWith(String? deviceTz, {bool agentOn = true}) {
      final container = ProviderContainer(
        overrides: [
          portyAgentSettingsRepositoryProvider.overrideWithValue(
            PortyAgentSettingsRepository(
              client: () => http.client,
              userId: () => 'u1',
              clock: () => _now,
            ),
          ),
          deviceTimezoneProvider.overrideWithValue(() async => deviceTz),
          portyAgentEnabledProvider.overrideWith((ref) async => agentOn),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    int upserts() => http.requests.where((r) => r.method == 'POST').length;

    Map<String, Object?> row(String tz) => {
      'user_id': 'u1',
      'timezone': tz,
      'updated_at': '2026-12-01T00:00:00Z',
    };

    test('does nothing while every agent flag is off', () async {
      http.respond = null;
      final container = containerWith('America/Lima', agentOn: false);
      await container.read(portyAgentSettingsProvider.notifier).syncTimezone();
      expect(http.requests, isEmpty);
    });

    test('portyAgentEnabled is on when any of the four flags is on', () async {
      Future<bool> enabled(List<bool> f) async {
        final c = ProviderContainer(
          overrides: [
            portyEpisodesEnabledProvider.overrideWith((ref) async => f[0]),
            portyOpeningEnabledProvider.overrideWith((ref) async => f[1]),
            portyActionBatchEnabledProvider.overrideWith((ref) async => f[2]),
            portyAnswerFeedbackEnabledProvider.overrideWith(
              (ref) async => f[3],
            ),
          ],
        );
        addTearDown(c.dispose);
        return c.read(portyAgentEnabledProvider.future);
      }

      expect(await enabled([false, false, false, false]), isFalse);
      for (var i = 0; i < 4; i++) {
        final f = [false, false, false, false]..[i] = true;
        expect(await enabled(f), isTrue, reason: 'flag $i');
      }
    });

    test('saves the device zone when there is no row yet', () async {
      // Sin fila, maybeSingle() recibe una lista vacía (la respuesta por
      // defecto del fake) y devuelve null.
      http.respond = null;
      final container = containerWith('America/Lima');
      await container.read(portyAgentSettingsProvider.notifier).syncTimezone();
      expect(upserts(), 1);
      expect(
        container.read(portyAgentSettingsProvider).settings.timezone,
        'America/Lima',
      );
    });

    test('does not write when the saved zone is the device zone', () async {
      http.respond =
          (r) =>
              r.method == 'GET'
                  ? SupabaseHttpFake.ok(row('America/Lima'))
                  : null;
      final container = containerWith('America/Lima');
      await container.read(portyAgentSettingsProvider.notifier).syncTimezone();
      expect(upserts(), 0);
    });

    test('writes when the zone changed', () async {
      http.respond =
          (r) =>
              r.method == 'GET'
                  ? SupabaseHttpFake.ok(row('America/Lima'))
                  : null;
      final container = containerWith('Europe/Madrid');
      await container.read(portyAgentSettingsProvider.notifier).syncTimezone();
      expect(upserts(), 1);
      expect((http.requests.last.json as Map)['timezone'], 'Europe/Madrid');
    });

    test('never throws: no device zone, or a failing database', () async {
      final noZone = containerWith(null);
      await noZone.read(portyAgentSettingsProvider.notifier).syncTimezone();
      expect(http.requests, isEmpty);

      http.respond = (_) => SupabaseHttpFake.error('500', status: 500);
      final failing = containerWith('America/Lima');
      await failing.read(portyAgentSettingsProvider.notifier).syncTimezone();
      expect(upserts(), 0);
    });
  });
}
