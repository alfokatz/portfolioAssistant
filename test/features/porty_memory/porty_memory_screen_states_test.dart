// "Lo que sé de vos" con la memoria de charlas (F1) y el estilo (F6): con los
// flags apagados la pantalla es la de antes (sin "Recordar mis charlas" ni
// "Charlas recientes"), con el flag prendido aparecen, y si el servidor falla
// (sin red) la pantalla sigue en pie sin romper. Repositorios falsos a mano,
// textos en español y en inglés.
// Correr con: flutter test test/features/porty_memory/porty_memory_screen_states_test.dart
import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_topics_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/data/user_memory_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_topic.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/user_memory.dart';
import 'package:portfolio_assistant/features/porty_memory/view/porty_memory_screen.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

class _Memories extends UserMemoryRepository {
  _Memories({this.fail = false}) : super(client: () => null);
  final bool fail;

  @override
  Future<List<UserMemory>> list() async {
    if (fail) throw Exception('offline');
    return [
      UserMemory(
        id: '1',
        content: 'Ahorra unos 500 dólares por mes',
        category: UserMemoryCategory.values.first,
        source: UserMemorySource.values.first,
        updatedAt: DateTime(2026, 10, 10),
      ),
    ];
  }
}

class _Topics extends PortyTopicsRepository {
  _Topics() : super(client: () => null);

  @override
  Future<List<PortyTopic>> list() async => const [];
}

class _Episodes extends PortyEpisodesRepository {
  _Episodes({this.episodes = const [], this.fail = false})
    : super(client: () => null, edge: () => throw UnimplementedError());
  final List<PortyEpisode> episodes;
  final bool fail;

  @override
  Future<List<PortyEpisode>> list({int limit = 50}) async {
    if (fail) throw const PortyEpisodesRequestFailed();
    return episodes;
  }
}

class _Settings extends PortyAgentSettingsRepository {
  _Settings({this.fail = false}) : super(client: () => null);
  final bool fail;

  @override
  Future<PortyAgentSettings?> fetch() async {
    if (fail) throw Exception('offline');
    return PortyAgentSettings.defaults;
  }
}

class _Activity extends PortyActivityRepository {
  _Activity({this.fail = false}) : super(client: () => null);
  final bool fail;

  @override
  Future<List<PortyActivityItem>> listActivity({int limit = 50}) async {
    if (fail) throw const PortyActivityRequestFailed();
    return const [];
  }
}

final _episode = PortyEpisode(
  id: 'e1',
  conversationId: 'c1',
  endedAt: DateTime.now().subtract(const Duration(days: 1)),
  summary: 'Hablamos de cómo viene la cartera.',
);

void _loadTranslations(String file, Locale locale) => Localization.load(
  locale,
  translations: Translations(
    jsonDecode(File('assets/translations/$file.json').readAsStringSync())
        as Map<String, dynamic>,
  ),
  ignorePluralRules: false,
);

Future<void> _pump(
  WidgetTester tester, {
  bool episodesFlag = false,
  bool dreamingFlag = false,
  bool offline = false,
  List<PortyEpisode> episodes = const [],
  Locale locale = const Locale('es', 'ES'),
  bool dark = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        userMemoryRepositoryProvider.overrideWithValue(
          _Memories(fail: offline),
        ),
        portyTopicsRepositoryProvider.overrideWithValue(_Topics()),
        portyEpisodesRepositoryProvider.overrideWithValue(
          _Episodes(episodes: episodes, fail: offline),
        ),
        portyAgentSettingsRepositoryProvider.overrideWithValue(
          _Settings(fail: offline),
        ),
        portyActivityRepositoryProvider.overrideWithValue(
          _Activity(fail: offline),
        ),
        portyEpisodesEnabledProvider.overrideWith((ref) async => episodesFlag),
        portyDreamingEnabledProvider.overrideWith((ref) async => dreamingFlag),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: [locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: base.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        home: const PortyMemoryScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('en');
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  group('PortyMemoryScreen with the agent flags off', () {
    setUp(() => _loadTranslations('es-ES', const Locale('es', 'ES')));

    testWidgets('no remember switch, no recent chats, no style', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.text('Lo que sé de vos'), findsOneWidget);
      expect(find.text('Ahorra unos 500 dólares por mes'), findsOneWidget);
      expect(find.text('Recordar mis charlas'), findsNothing);
      expect(find.text('Charlas recientes'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('saved chats stay visible and deletable even with the flag '
        'off', (tester) async {
      await _pump(tester, episodes: [_episode]);
      expect(find.text('Recordar mis charlas'), findsOneWidget);
      expect(find.text('Charlas recientes'), findsOneWidget);
      expect(find.text('Hablamos de cómo viene la cartera.'), findsOneWidget);
    });
  });

  group('PortyMemoryScreen with the flags on', () {
    setUp(() => _loadTranslations('es-ES', const Locale('es', 'ES')));

    for (final dark in [false, true]) {
      testWidgets('remember switch and empty recent chats '
          '(${dark ? 'dark' : 'light'}, 375)', (tester) async {
        await _pump(tester, episodesFlag: true, dreamingFlag: true, dark: dark);
        expect(find.text('Recordar mis charlas'), findsOneWidget);
        expect(find.text('Charlas recientes'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('PortyMemoryScreen offline', () {
    setUp(() => _loadTranslations('es-ES', const Locale('es', 'ES')));

    testWidgets('every server read fails: the screen stands, no crash', (
      tester,
    ) async {
      await _pump(
        tester,
        episodesFlag: true,
        dreamingFlag: true,
        offline: true,
      );
      expect(find.text('Lo que sé de vos'), findsOneWidget);
      expect(find.text('Charlas recientes'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('saved chats fail to load: notice with retry, not silence', (
      tester,
    ) async {
      await _pump(tester, episodesFlag: true, offline: true);
      expect(
        find.byKey(const Key('porty_memory_episodes_error')),
        findsOneWidget,
      );
      expect(
        find.text('No pude cargar tus charlas guardadas.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('flag off: no load-error notice', (tester) async {
      await _pump(tester, offline: true);
      expect(
        find.byKey(const Key('porty_memory_episodes_error')),
        findsNothing,
      );
    });
  });

  group('PortyMemoryScreen in English', () {
    setUp(() => _loadTranslations('en-US', const Locale('en', 'US')));

    testWidgets('texts come translated, none left as a key', (tester) async {
      await _pump(
        tester,
        episodesFlag: true,
        dreamingFlag: true,
        episodes: [_episode],
        locale: const Locale('en', 'US'),
      );
      expect(find.text('What I know about you'), findsOneWidget);
      expect(find.text('Remember my chats'), findsOneWidget);
      expect(find.text('Recent chats'), findsOneWidget);
      expect(find.textContaining('remember_'), findsNothing);
      expect(find.textContaining('porty_memory_'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
