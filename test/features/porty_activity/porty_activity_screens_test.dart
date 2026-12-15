// Pantallas de porty_activity: "Lo que hizo Porty", la hoja de
// consentimiento de muestras y "Respuestas que mandaste". Repos falsos a
// mano (sin Supabase), tema real claro y oscuro, 375 de ancho y textos en
// español. Correr con: flutter test test/features/porty_activity
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_activity/data/eval_samples_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/view/porty_activity_screen.dart';
import 'package:portfolio_assistant/features/porty_activity/view/sample_consent_sheet.dart';
import 'package:portfolio_assistant/features/porty_activity/view/sent_samples_screen.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';

import '../../helpers/load_spanish_translations.dart';

final _now = DateTime(2026, 12, 9, 15);

PortyActionRecord _record(
  String id, {
  PortyActionKind kind = PortyActionKind.alert,
  String labelKey = 'porty_action_alert_create',
  Map<String, Object?> args = const {'ticker': 'MELI'},
  bool undoable = true,
  PortyActionStatus status = PortyActionStatus.done,
  DateTime? undoUntil,
  DateTime? at,
}) => PortyActionRecord(
  id: id,
  proposalId: 'p-$id',
  kind: kind,
  labelKey: labelKey,
  labelArgs: args,
  undo: undoable ? const {'v': 1, 'op': 'x'} : null,
  undoUntil: undoable ? (undoUntil ?? _now.add(const Duration(days: 3))) : null,
  status: status,
  createdAt: at ?? DateTime(2026, 12, 9, 10),
);

PortyActionRecord _actionRecord(String id) => _record(id);

class _FakeActivityRepo extends PortyActivityRepository {
  _FakeActivityRepo(this.items, {this.fail = false, this.records = const []})
    : super(client: () => null);

  final List<PortyActivityItem> items;

  /// Las acciones completas (con inverso) que devuelve `actionById`.
  final List<PortyActionRecord> records;
  bool fail;
  final marked = <(String, bool)>[];

  @override
  Future<List<PortyActivityItem>> listActivity({int limit = 100}) async {
    if (fail) throw const PortyActivityRequestFailed();
    return items;
  }

  @override
  Future<PortyActionRecord?> actionById(String id) async =>
      records.where((r) => r.id == id).firstOrNull;

  @override
  Future<void> markUndone(String id, {required bool ok}) async =>
      marked.add((id, ok));
}

PortyActivityItem _chatItem(
  String id, {
  String labelKey = 'porty_action_alert_create',
  Map<String, Object?> args = const {'ticker': 'MELI'},
  bool undoable = true,
  String status = 'done',
  DateTime? undoUntil,
  DateTime? at,
}) => PortyActivityItem(
  id: id,
  at: at ?? DateTime(2026, 12, 9, 10),
  source: PortyActivitySource.chat,
  kind: 'alert',
  labelKey: labelKey,
  labelArgs: args,
  status: status,
  undoable: undoable,
  undoUntil: undoable ? (undoUntil ?? _now.add(const Duration(days: 3))) : null,
);

PortyActivityItem _run(
  String id, {
  String labelKey = 'activity_run_silent',
  String status = 'silent',
  Map<String, Object?> args = const {'items': 3},
  DateTime? at,
}) => PortyActivityItem(
  id: id,
  at: at ?? DateTime(2026, 12, 9, 8),
  source: PortyActivitySource.background,
  kind: 'heartbeat',
  labelKey: labelKey,
  labelArgs: args,
  status: status,
);

class _Undoer implements PortyActionUndoer {
  _Undoer(this.result);

  PortyUndoResult result;
  final undone = <String>[];

  @override
  Future<PortyUndoResult> undo(PortyActionRecord record) async {
    undone.add(record.id);
    return result;
  }
}

class _FakeSamplesRepo extends EvalSamplesRepository {
  _FakeSamplesRepo(this.samples, {this.fail = false})
    : super(client: () => null);

  List<PortyEvalSample> samples;
  bool fail;
  final deleted = <String>[];
  var cleared = false;
  final submitted = <PortyEvalSampleDraft>[];

  @override
  Future<List<PortyEvalSample>> list() async {
    if (fail) throw const EvalSamplesRequestFailed();
    return samples;
  }

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
  }

  @override
  Future<void> deleteAll() async => cleared = true;

  @override
  Future<void> submit(PortyEvalSampleDraft draft) async => submitted.add(draft);
}

PortyEvalSample _sample(String id, {String question = 'Pregunta'}) =>
    PortyEvalSample(
      id: id,
      question: question,
      answer: 'Respuesta de Porty $id',
      createdAt: DateTime.utc(2026, 12, 1, 12),
    );

Future<void> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  required List<Override> overrides,
  bool dark = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(375, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = ProviderContainer();
  addTearDown(base.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.read(dark ? themeDataDarkProvider : themeDataLightProvider),
        home: home,
      ),
    ),
  );
  // Dos pumps antes del largo: el loader aparece a los 300 ms.
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  setUpAll(() {
    loadSpanishTranslations();
    PortyAvatar.ambientMotion = false;
  });
  tearDownAll(() => PortyAvatar.ambientMotion = true);

  group('PortyActivityScreen', () {
    List<Override> overrides(_FakeActivityRepo repo, [_Undoer? undoer]) => [
      portyActivityRepositoryProvider.overrideWithValue(repo),
      portyActivityClockProvider.overrideWithValue(() => _now),
      portyActionUndoerProvider.overrideWithValue(undoer),
    ];

    testWidgets('empty: Porty explains and there is no list', (tester) async {
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(
          _FakeActivityRepo([]),
          _Undoer(PortyUndoResult.done),
        ),
      );
      expect(find.text('Todavía no hice nada por vos'), findsOneWidget);
      expect(find.text('Deshacer'), findsNothing);
    });

    testWidgets('error with no data (offline) offers to retry', (tester) async {
      final repo = _FakeActivityRepo([], fail: true);
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(repo, _Undoer(PortyUndoResult.done)),
      );
      expect(find.text('No pude traer lo que hice'), findsOneWidget);
      repo.fail = false;
      repo.items.add(_chatItem('a1'));
      await tester.tap(find.text('Probar de nuevo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.textContaining('MELI'), findsOneWidget);
    });

    testWidgets('list: weeks, labels and the state note of each row', (
      tester,
    ) async {
      final repo = _FakeActivityRepo([
        _chatItem('a1'),
        _chatItem(
          'a2',
          labelKey: 'porty_action_sell',
          args: const {'ticker': 'VOO', 'quantity': 2},
          undoable: false,
        ),
        _chatItem('a3', status: 'undone', undoable: false),
        _chatItem('a4', status: 'undo_failed', undoable: false),
        _chatItem(
          'a5',
          undoUntil: _now.subtract(const Duration(days: 1)),
          at: DateTime(2026, 12, 8, 9),
        ),
        _chatItem('a6', at: DateTime(2026, 12, 2, 9), undoable: false),
        _chatItem('a7', at: DateTime(2026, 11, 18, 9), undoable: false),
      ]);
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(repo, _Undoer(PortyUndoResult.done)),
      );
      expect(find.text('Esta semana'), findsOneWidget);
      // La lista es perezosa: una pantalla alta para que construya todo.
      await tester.binding.setSurfaceSize(const Size(375, 3000));
      await tester.pump();
      expect(find.text('La semana pasada'), findsOneWidget);
      expect(find.textContaining('Semana del'), findsOneWidget);
      expect(find.textContaining('Hoy · 10:00'), findsWidgets);
      expect(find.textContaining('Ayer'), findsOneWidget);
      expect(find.textContaining('No se puede deshacer'), findsNWidgets(3));
      expect(find.textContaining('Deshecho'), findsOneWidget);
      expect(find.textContaining('Ya cambió desde entonces'), findsOneWidget);
      expect(
        find.textContaining('Pasó el plazo para deshacer'),
        findsOneWidget,
      );
      // Solo la primera se puede deshacer ahora.
      expect(find.text('Deshacer'), findsOneWidget);
    });

    testWidgets('silent runs of a week collapse into one line', (tester) async {
      final repo = _FakeActivityRepo([
        _run('r1'),
        _chatItem('a1'),
        _run('r2', args: const {'items': 2}, at: DateTime(2026, 12, 7, 8)),
        _run('r3', args: const {'items': 0}, at: DateTime(2026, 12, 8, 8)),
        // Semana anterior: otra línea.
        _run('r4', args: const {'items': 1}, at: DateTime(2026, 12, 2, 8)),
        _run(
          'r5',
          labelKey: 'activity_run_heartbeat',
          status: 'delivered',
          args: const {'message_id': 'm1'},
          at: DateTime(2026, 12, 3, 8),
        ),
      ]);
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(repo, _Undoer(PortyUndoResult.done)),
      );
      expect(
        find.text('Revisé 5 cosas de tu cartera; nada para avisarte'),
        findsOneWidget,
      );
      expect(find.text('3 revisiones'), findsOneWidget);
      expect(
        find.text('Revisé 1 cosa de tu cartera; nada para avisarte'),
        findsOneWidget,
      );
      expect(find.text('Te avisé de algo de tu cartera'), findsOneWidget);
      // Las silenciosas no tienen "Deshacer".
      expect(find.text('Deshacer'), findsOneWidget);
    });

    testWidgets('silent runs that did not report a count say it generically', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(
          _FakeActivityRepo([_run('r1', args: const {})]),
          _Undoer(PortyUndoResult.done),
        ),
      );
      expect(
        find.text('Revisé tu cartera; nada para avisarte'),
        findsOneWidget,
      );
      expect(find.text('1 revisión'), findsOneWidget);
    });

    testWidgets('unknown label keys fall back to a generic text', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(
          _FakeActivityRepo([
            _run('r1', labelKey: 'activity_run_nueva', status: 'done'),
            _chatItem('a1', labelKey: 'porty_action_nueva', undoable: false),
          ]),
          _Undoer(PortyUndoResult.done),
        ),
      );
      expect(find.text('Hice una revisión por mi cuenta'), findsOneWidget);
      expect(find.text('Hice algo por vos desde el chat'), findsOneWidget);
    });

    testWidgets('without an undoer there is no Deshacer button', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(_FakeActivityRepo([_chatItem('a1')])),
      );
      expect(find.textContaining('MELI'), findsOneWidget);
      expect(find.text('Deshacer'), findsNothing);
    });

    testWidgets('Deshacer loads the action, runs the inverse and updates', (
      tester,
    ) async {
      final repo = _FakeActivityRepo(
        [_chatItem('a1')],
        records: [_actionRecord('a1')],
      );
      final undoer = _Undoer(PortyUndoResult.done);
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(repo, undoer),
      );
      await tester.tap(find.text('Deshacer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(undoer.undone, ['a1']);
      expect(repo.marked, [('a1', true)]);
      expect(find.text('Deshacer'), findsNothing);
      expect(find.textContaining('Deshecho'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a precondition that changed marks it as failed to undo', (
      tester,
    ) async {
      final repo = _FakeActivityRepo(
        [_chatItem('a1')],
        records: [_actionRecord('a1')],
      );
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(repo, _Undoer(PortyUndoResult.changed)),
      );
      await tester.tap(find.text('Deshacer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.marked, [('a1', false)]);
      expect(find.text('Deshacer'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('if the action cannot be loaded, nothing is undone', (
      tester,
    ) async {
      final repo = _FakeActivityRepo([_chatItem('a1')]);
      final undoer = _Undoer(PortyUndoResult.done);
      await _pumpApp(
        tester,
        home: PortyActivityScreen(clock: () => _now),
        overrides: overrides(repo, undoer),
      );
      await tester.tap(find.text('Deshacer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(undoer.undone, isEmpty);
      expect(find.text('Deshacer'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    for (final dark in [false, true]) {
      testWidgets('renders at 375 wide in ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        await _pumpApp(
          tester,
          dark: dark,
          home: PortyActivityScreen(clock: () => _now),
          overrides: overrides(
            _FakeActivityRepo([
              _chatItem('a1'),
              _run('r1'),
              _chatItem('a2', at: DateTime(2026, 11, 2), undoable: false),
            ]),
            _Undoer(PortyUndoResult.done),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('MELI'), findsNWidgets(2));
        expect(find.textContaining('nada para avisarte'), findsOneWidget);
      });
    }
  });

  group('SampleConsentSheet', () {
    Future<void> open(
      WidgetTester tester,
      void Function(bool?) onResult, {
      bool dark = false,
    }) async {
      await _pumpApp(
        tester,
        dark: dark,
        overrides: const [],
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed:
                        () async => onResult(
                          await SampleConsentSheet.show(
                            context,
                            question: '¿Qué es un ETF?',
                            answer: 'Un fondo que cotiza en bolsa.',
                          ),
                        ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('buttons stay pinned on screen at 375x667 with large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, (_) {});
      await tester.binding.setSurfaceSize(const Size(375, 667));
      await tester.pumpAndSettle();
      final send = tester.getRect(find.byKey(const Key('sample_consent_send')));
      expect(send.bottom, lessThanOrEqualTo(667));
      expect(send.top, greaterThan(0));
      expect(find.text('Mandar'), findsOneWidget);
    });

    testWidgets('shows exactly what is sent and two equal buttons', (
      tester,
    ) async {
      await open(tester, (_) {});
      expect(
        find.text('¿Mandar esta respuesta al equipo de Porty?'),
        findsOneWidget,
      );
      expect(find.text('Esto es lo que se manda'), findsOneWidget);
      expect(find.text('¿Qué es un ETF?'), findsOneWidget);
      expect(find.text('Un fondo que cotiza en bolsa.'), findsOneWidget);
      final send = tester.getSize(find.byKey(const Key('sample_consent_send')));
      final skip = tester.getSize(find.byKey(const Key('sample_consent_skip')));
      expect(send, skip);
    });

    testWidgets('Mandar returns true', (tester) async {
      bool? result;
      await open(tester, (r) => result = r);
      await tester.ensureVisible(find.byKey(const Key('sample_consent_send')));
      await tester.tap(find.byKey(const Key('sample_consent_send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sample_consent_send')), findsNothing);
      expect(result, isTrue);
    });

    testWidgets('No mandar returns false', (tester) async {
      bool? result;
      await open(tester, (r) => result = r);
      await tester.ensureVisible(find.byKey(const Key('sample_consent_skip')));
      await tester.tap(find.byKey(const Key('sample_consent_skip')));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('closing without choosing is the same as not sending', (
      tester,
    ) async {
      bool? result;
      await open(tester, (r) => result = r, dark: true);
      await tester.binding.handlePopRoute(); // atrás, sin elegir
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('offerSampleToTeam uploads only after Mandar', (tester) async {
      final repo = _FakeSamplesRepo([]);
      late WidgetRef widgetRef;
      await _pumpApp(
        tester,
        overrides: [evalSamplesRepositoryProvider.overrideWithValue(repo)],
        home: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed:
                          () => offerSampleToTeam(
                            context,
                            widgetRef,
                            question: 'q',
                            answer: 'a',
                            language: 'es',
                            clock: () => _now,
                          ),
                      child: const Text('mandar'),
                    ),
              ),
            );
          },
        ),
      );
      await tester.tap(find.text('mandar'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('sample_consent_skip')));
      await tester.tap(find.byKey(const Key('sample_consent_skip')));
      await tester.pumpAndSettle();
      expect(repo.submitted, isEmpty);

      await tester.tap(find.text('mandar'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('sample_consent_send')));
      await tester.tap(find.byKey(const Key('sample_consent_send')));
      await tester.pumpAndSettle();
      expect(repo.submitted, hasLength(1));
      expect(
        repo.submitted.single.consentVersion,
        EvalSampleConsent.currentVersion,
      );
      expect(repo.submitted.single.consentedAt, _now);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('SentSamplesScreen', () {
    List<Override> overrides(_FakeSamplesRepo repo) => [
      evalSamplesRepositoryProvider.overrideWithValue(repo),
    ];

    testWidgets('empty state', (tester) async {
      await _pumpApp(
        tester,
        home: const SentSamplesScreen(),
        overrides: overrides(_FakeSamplesRepo([])),
      );
      expect(find.text('No mandaste ninguna respuesta'), findsOneWidget);
    });

    testWidgets('load error offers retry', (tester) async {
      final repo = _FakeSamplesRepo([], fail: true);
      await _pumpApp(
        tester,
        home: const SentSamplesScreen(),
        overrides: overrides(repo),
      );
      expect(find.text('No pude traer tus respuestas'), findsOneWidget);
      repo
        ..fail = false
        ..samples = [_sample('s1')];
      await tester.tap(find.text('Probar de nuevo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Pregunta'), findsOneWidget);
    });

    testWidgets('lists samples with sent and expiry dates; delete one', (
      tester,
    ) async {
      final repo = _FakeSamplesRepo([
        _sample('s1'),
        _sample('s2', question: 'Otra'),
      ]);
      await _pumpApp(
        tester,
        home: const SentSamplesScreen(),
        overrides: overrides(repo),
      );
      expect(find.text('Pregunta'), findsOneWidget);
      expect(find.textContaining('Mandada el'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Borrar esta respuesta').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.deleted, ['s1']);
      expect(find.text('Pregunta'), findsNothing);
      expect(find.text('Otra'), findsOneWidget);
    });

    testWidgets('delete all asks first, then clears', (tester) async {
      final repo = _FakeSamplesRepo([_sample('s1')]);
      await _pumpApp(
        tester,
        home: const SentSamplesScreen(),
        overrides: overrides(repo),
      );
      await tester.tap(find.text('Borrar todas las respuestas'));
      await tester.pumpAndSettle();
      expect(find.text('¿Borrar las respuestas que mandaste?'), findsOneWidget);
      expect(repo.cleared, isFalse);
      await tester.tap(find.text('Borrar respuestas'));
      await tester.pumpAndSettle();
      expect(repo.cleared, isTrue);
      expect(find.text('No mandaste ninguna respuesta'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      testWidgets('renders at 375 wide in ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        await _pumpApp(
          tester,
          dark: dark,
          home: const SentSamplesScreen(),
          overrides: overrides(_FakeSamplesRepo([_sample('s1')])),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Pregunta'), findsOneWidget);
      });
    }
  });
}
