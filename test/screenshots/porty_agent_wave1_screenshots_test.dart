// Screenshots de la ola 1 de Porty agente: hoja de consentimiento de
// muestras, tarjeta de primer uso de "Recordar mis charlas", "Lo que hizo
// Porty" y "Charlas recientes", en claro y oscuro, iPhone SE y Pro, con
// fuentes y textos reales. No corre en la suite normal (escribe PNGs):
//
//   RUN_SCREENSHOTS=1 SCREENSHOTS_OUT=/tmp/shots \
//     flutter test test/screenshots/porty_agent_wave1_screenshots_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// Viene con el SDK (y con easy_localization); solo para estos screenshots.
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/view/porty_activity_screen.dart';
import 'package:portfolio_assistant/features/assistant/models/answer_feedback_choice.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/answer_feedback_bar.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/answer_feedback.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/view/remember_notice_card.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_topics_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/data/user_memory_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_topic.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/user_memory.dart';
import 'package:portfolio_assistant/features/porty_memory/view/porty_memory_screen.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/app_background_gradient.dart';

final _out = Platform.environment['SCREENSHOTS_OUT'] ?? 'build/screenshots';
final _enabled = Platform.environment['RUN_SCREENSHOTS'] == '1';

const _devices = {'se': (Size(375, 667), 2.0), 'pro': (Size(402, 874), 3.0)};

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        File(f).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    }
    await loader.load();
  }

  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/Development/flutter';
  await load('MaterialIcons', [
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  const weights = {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700};
  for (final MapEntry(key: name, value: w) in weights.entries) {
    final file = 'assets/fonts/PlusJakartaSans-$name.ttf';
    await load('PlusJakartaSans_${w == 400 ? 'regular' : w}', [file]);
    await load('Plus Jakarta Sans', [file]);
  }
}

class _Memories implements UserMemoryRepository {
  @override
  Future<List<UserMemory>> list() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Topics implements PortyTopicsRepository {
  @override
  Future<List<PortyTopic>> list() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Episodes implements PortyEpisodesRepository {
  @override
  Future<List<PortyEpisode>> list({int limit = 50}) async => [
    PortyEpisode(
      id: 'e1',
      conversationId: 'c1',
      endedAt: DateTime(2026, 12, 7, 20),
      summary:
          'Hablaron de si sumar más Amazon después de los resultados y de '
          'cuánto pesa hoy en la cartera.',
      openLoops: const [
        PortyOpenLoop(id: 'l1', text: 'Mirar el precio de AMZN el viernes'),
      ],
    ),
    PortyEpisode(
      id: 'e2',
      conversationId: 'c2',
      endedAt: DateTime(2026, 12, 2, 9),
      summary: 'Repasaron por qué bajó NVDA y qué es el riesgo de sector.',
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Activity extends PortyActivityRepository {
  _Activity() : super(client: () => null);

  @override
  Future<List<PortyActionRecord>> list({int limit = 100}) async => [
    PortyActionRecord(
      id: 'a1',
      proposalId: 'p1',
      kind: PortyActionKind.alert,
      labelKey: 'porty_action_alert_create',
      labelArgs: const {'ticker': 'MELI'},
      undo: const {'v': 1, 'op': 'x'},
      undoUntil: DateTime(2026, 12, 12),
      status: PortyActionStatus.done,
      createdAt: DateTime(2026, 12, 9, 10),
    ),
    PortyActionRecord(
      id: 'a2',
      proposalId: 'p2',
      kind: PortyActionKind.alert,
      labelKey: 'porty_action_alert_create',
      labelArgs: const {'ticker': 'VOO'},
      status: PortyActionStatus.undone,
      createdAt: DateTime(2026, 12, 8, 9),
    ),
  ];
}

typedef _Scene = ({Widget home, List<Override> overrides});

final Map<String, _Scene Function()> _scenes = {
  for (final (id, choice) in const [
    ('feedback_reasons', AnswerFeedbackChoice(AnswerFeedbackRating.notIt)),
    (
      'feedback_sent',
      AnswerFeedbackChoice(
        AnswerFeedbackRating.notIt,
        reason: AnswerFeedbackReason.notWhatIAsked,
        sampleSent: true,
      ),
    ),
  ])
    id:
        () => (
          home: Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: AnswerFeedbackBar(
                  choice: choice,
                  onRate: (_) {},
                  onReason: (_) {},
                  onUndoSample: () {},
                ),
              ),
            ),
          ),
          overrides: <Override>[],
        ),
  'remember_notice':
      () => (
        home: const Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: RememberNoticeCard(),
            ),
          ),
        ),
        overrides: <Override>[],
      ),
  'porty_activity':
      () => (
        home: PortyActivityScreen(clock: () => DateTime(2026, 12, 9, 15)),
        overrides: <Override>[
          portyActivityRepositoryProvider.overrideWithValue(_Activity()),
          portyActionUndoerProvider.overrideWithValue(null),
        ],
      ),
  'recent_chats':
      () => (
        home: const PortyMemoryScreen(),
        overrides: <Override>[
          userMemoryRepositoryProvider.overrideWithValue(_Memories()),
          portyTopicsRepositoryProvider.overrideWithValue(_Topics()),
          portyEpisodesRepositoryProvider.overrideWithValue(_Episodes()),
        ],
      ),
};

Widget _app(Brightness brightness, _Scene scene) {
  final container = ProviderContainer();
  final theme = container.read(
    brightness == Brightness.light
        ? themeDataLightProvider
        : themeDataDarkProvider,
  );
  container.dispose();
  return ProviderScope(
    overrides: scene.overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('es', 'ES')],
      locale: const Locale('es', 'ES'),
      builder:
          (context, child) => Stack(
            children: [
              const Positioned.fill(child: AppBackgroundGradient()),
              child!,
            ],
          ),
      home: scene.home,
    ),
  );
}

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    PortyAvatar.ambientMotion = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    final es =
        jsonDecode(File('assets/translations/es-ES.json').readAsStringSync())
            as Map<String, dynamic>;
    Localization.load(const Locale('es', 'ES'), translations: Translations(es));
    await initializeDateFormatting('es_ES');
    await _loadFonts();
  });

  for (final MapEntry(key: name, value: build) in _scenes.entries) {
    for (final MapEntry(key: device, value: (size, dpr)) in _devices.entries) {
      for (final brightness in Brightness.values) {
        final id = 'w1_${name}_${device}_${brightness.name}';
        testWidgets(id, (tester) async {
          tester.view.physicalSize = size * dpr;
          tester.view.devicePixelRatio = dpr;
          tester.view.padding = FakeViewPadding(top: 47 * dpr);
          tester.view.viewPadding = FakeViewPadding(top: 47 * dpr);
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(tester.view.reset);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final boundary = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(key: boundary, child: _app(brightness, build())),
          );
          for (var i = 0; i < 3; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 200)),
            );
            await tester.pump(const Duration(seconds: 1));
          }
          if (name == 'recent_chats') {
            // Las charlas quedan debajo del pliegue: bajar hasta ellas.
            await tester.drag(find.byType(ListView), const Offset(0, -2000));
            await tester.pump(const Duration(seconds: 1));
          }
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image =
              (await tester.runAsync(() => render.toImage(pixelRatio: dpr)))!;
          final bytes =
              (await tester.runAsync(
                () => image.toByteData(format: ui.ImageByteFormat.png),
              ))!;
          File('$_out/$id.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes.buffer.asUint8List());
        }, skip: !_enabled);
      }
    }
  }
}
