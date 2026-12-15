// "Ordené tu memoria" (F6): la fila de dreaming de "Lo que hizo Porty", el
// RPC `dream_undo` con sus fallas tipadas y el Deshacer del notifier.
// Correr con: flutter test test/features/porty_activity/porty_dream_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/view/dream_summary.dart';
import 'package:portfolio_assistant/features/porty_activity/view/porty_activity_screen.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';
import '../../helpers/supabase_http_fake.dart';

final _now = DateTime(2026, 12, 9, 15);

PortyActivityItem _dream({
  String id = 'd1',
  Map<String, Object?> args = const {
    'merged_from': 3,
    'updated': 0,
    'deleted': 2,
    'style_changed': false,
  },
  bool undoable = true,
  String? reason,
}) => PortyActivityItem(
  id: id,
  at: DateTime(2026, 12, 7, 7),
  source: PortyActivitySource.background,
  kind: 'dream',
  labelKey: 'activity_run_dream',
  labelArgs: args,
  status: 'done',
  reason: reason,
  undoable: undoable,
  undoUntil: undoable ? DateTime(2026, 12, 14, 7) : null,
);

class _FakeRepo extends PortyActivityRepository {
  _FakeRepo(this.items) : super(client: () => null);

  List<PortyActivityItem> items;
  PortyDreamUndoError? undoError;
  final undone = <String>[];

  @override
  Future<List<PortyActivityItem>> listActivity({int limit = 100}) async =>
      items;

  @override
  Future<void> undoDream(String runId) async {
    if (undoError != null) throw PortyDreamUndoFailure(undoError!);
    undone.add(runId);
  }
}

void main() {
  setUpAll(() {
    loadSpanishTranslations();
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  group('PortyActivityItem dream', () {
    test('offers undo while the window is open, and counts omit zeros', () {
      final d = _dream();
      expect(d.isDream, isTrue);
      expect(d.canUndo(_now), isTrue);
      expect(d.canUndo(DateTime(2026, 12, 15)), isFalse);
      expect(d.dreamMerged, 3);
      expect(d.dreamUpdated, 0);
      expect(d.dreamDeleted, 2);
      expect(dreamSummary(d), 'Ordené tu memoria: junté 3 y borré 2 viejas');
    });

    test('summary with one count, three counts, style only and nothing', () {
      expect(
        dreamSummary(_dream(args: const {'deleted': 1})),
        'Ordené tu memoria: borré 1 vieja',
      );
      expect(
        dreamSummary(
          _dream(args: const {'merged_from': 2, 'updated': 1, 'deleted': 4}),
        ),
        'Ordené tu memoria: junté 2, reescribí 1 y borré 4 viejas',
      );
      expect(
        dreamSummary(_dream(args: const {'style_changed': true})),
        'Ordené tu memoria y ajusté cómo te respondo',
      );
      expect(dreamSummary(_dream(args: const {})), 'Ordené tu memoria');
    });
  });

  group('PortyActivityRepository.undoDream', () {
    late SupabaseHttpFake fake;
    late PortyActivityRepository repo;
    setUp(() {
      fake = SupabaseHttpFake();
      repo = PortyActivityRepository(
        client: () => fake.client,
        userId: () => 'u1',
      );
    });
    tearDown(() => fake.dispose());

    http.Response pg(String message) => http.Response(
      '{"code":"P0001","message":"$message","details":null}',
      400,
      headers: {'content-type': 'application/json'},
    );

    test('calls the rpc with the run id', () async {
      await repo.undoDream('d1');
      final req = fake.requests.single;
      expect(req.path, 'rpc/dream_undo');
      expect(req.json, {'p_run_id': 'd1'});
    });

    test('maps contract errors to typed failures', () async {
      final cases = {
        'porty_dream_not_undoable': PortyDreamUndoError.notUndoable,
        'user_memory_limit_reached': PortyDreamUndoError.memoryLimitReached,
        'unauthorized': PortyDreamUndoError.unavailable,
        'boom': PortyDreamUndoError.requestFailed,
      };
      for (final e in cases.entries) {
        fake.respond = (_) => pg(e.key);
        await expectLater(
          repo.undoDream('d1'),
          throwsA(
            isA<PortyDreamUndoFailure>().having(
              (f) => f.error,
              'error',
              e.value,
            ),
          ),
          reason: e.key,
        );
      }
    });

    test('without a session it is unavailable and sends nothing', () async {
      final out = PortyActivityRepository(
        client: () => fake.client,
        userId: () => null,
      );
      await expectLater(
        out.undoDream('d1'),
        throwsA(isA<PortyDreamUndoFailure>()),
      );
      expect(fake.requests, isEmpty);
    });
  });

  group('PortyActivityNotifier.undoDream', () {
    test('success marks the run as undone and not undoable', () async {
      final repo = _FakeRepo([_dream()]);
      final container = ProviderContainer(
        overrides: [
          portyActivityRepositoryProvider.overrideWithValue(repo),
          portyActivityClockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(container.dispose);
      final n = container.read(portyActivityProvider.notifier);
      await n.load();
      final run = n.undoableDream;
      expect(run?.id, 'd1');
      expect(await n.undoDream(run!), isNull);
      expect(repo.undone, ['d1']);
      final after = container.read(portyActivityProvider).items.single;
      expect(after.undoable, isFalse);
      expect(after.reason, 'undone');
      expect(n.undoableDream, isNull);
    });

    test('notUndoable refreshes the list', () async {
      final repo = _FakeRepo([_dream()])
        ..undoError = PortyDreamUndoError.notUndoable;
      final container = ProviderContainer(
        overrides: [
          portyActivityRepositoryProvider.overrideWithValue(repo),
          portyActivityClockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(container.dispose);
      final n = container.read(portyActivityProvider.notifier);
      await n.load();
      repo.items = [_dream(undoable: false, reason: 'undone')];
      expect(
        await n.undoDream(n.undoableDream!),
        PortyDreamUndoError.notUndoable,
      );
      expect(n.undoableDream, isNull);
    });
  });

  group('PortyActivityScreen dream row', () {
    Future<void> pump(
      WidgetTester tester,
      _FakeRepo repo, {
      bool dark = false,
    }) async {
      await tester.binding.setSurfaceSize(const Size(375, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final base = ProviderContainer();
      addTearDown(base.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
          portyActivityRepositoryProvider.overrideWithValue(repo),
          portyActivityClockProvider.overrideWithValue(() => _now),
        ],
          child: MaterialApp(
            theme: base.read(
              dark ? themeDataDarkProvider : themeDataLightProvider,
            ),
            home: PortyActivityScreen(clock: () => _now),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
    }

    for (final dark in [false, true]) {
      testWidgets('shows the summary and Deshacer undoes it (dark=$dark)', (
        tester,
      ) async {
        final repo = _FakeRepo([_dream()]);
        await pump(tester, repo, dark: dark);
        expect(
          find.text('Ordené tu memoria: junté 3 y borré 2 viejas'),
          findsOneWidget,
        );
        await tester.tap(find.text('Deshacer'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(repo.undone, ['d1']);
        expect(find.text('Deshacer'), findsNothing);
        expect(find.textContaining('Deshecho'), findsOneWidget);
        await tester.pump(const Duration(seconds: 10));
      });
    }

    testWidgets('an expired dream has no Deshacer', (tester) async {
      await pump(tester, _FakeRepo([_dream(undoable: false)]));
      expect(find.text('Deshacer'), findsNothing);
      expect(find.textContaining('Ordené tu memoria'), findsOneWidget);
    });
  });
}
