// La barra, la hoja y el recibo de varias acciones (F2) con tema real,
// claro y oscuro, y los textos en español.
// Correr: flutter test test/features/assistant/view/action_batch_widgets_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/action_batch_bar.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/action_batch_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/action_receipt.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_data.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

import '../../subscription/paywall_test_harness.dart' show FakeProductEvents;

ActionProposal _buy() => ActionProposal(
  id: 'p-buy',
  kind: ActionKind.buy,
  ticker: 'VOO',
  shares: 3,
  price: 520,
  priceSource: PriceSource.user,
  date: DateTime(2026, 9, 28),
);

const _alert = ActionProposal(
  id: 'p-alert',
  kind: ActionKind.alert,
  ticker: 'MELI',
  alertCondition: 'above',
  alertTarget: 2000,
  price: 1700,
);

const _plan = ActionProposal(
  id: 'p-plan',
  kind: ActionKind.manage,
  ticker: '',
  manageOp: ManageOp.allocationSave,
  params: {
    'targets': {'VOO': 60.0, 'QQQ': 40.0},
  },
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = false,
}) async {
  tester.view.physicalSize = const Size(375, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: container.read(
        dark ? themeDataDarkProvider : themeDataLightProvider,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  // La cara de Porty (PortySays) no se anima sola: pumpAndSettle termina.
  setUpAll(() => PortyAvatar.ambientMotion = false);
  group('ActionBatchBar', () {
    for (final dark in [false, true]) {
      testWidgets('says how many actions and opens the review (dark: $dark)', (
        tester,
      ) async {
        var opened = 0;
        await _pump(
          tester,
          ActionBatchBar(count: 3, onReview: () => opened++),
          dark: dark,
        );
        expect(find.text('3 acciones'), findsOneWidget);
        expect(find.text('Revisar y aprobar'), findsOneWidget);
        // Texto en tinta (AA en claro); el acento va en el chevron.
        final colors = tester.element(find.byType(ActionBatchBar)).customColors;
        final review = tester.widget<Text>(find.text('Revisar y aprobar'));
        expect(review.style?.color, colors.textPrimary);
        expect(
          tester.widget<Icon>(find.byIcon(Icons.chevron_right_rounded)).color,
          colors.accentBlue,
        );
        await tester.tap(find.byKey(const Key('action_batch_bar')));
        expect(opened, 1);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('ActionBatchSheet', () {
    List<BatchSheetLine> lines() => [
      BatchSheetLine.of(BatchItem(proposal: _buy(), line: BatchLine.requested)),
      BatchSheetLine.of(
        const BatchItem(proposal: _alert, line: BatchLine.idea),
      ),
      BatchSheetLine.of(
        const BatchItem(proposal: _plan, line: BatchLine.needsInput),
      ),
    ];

    testWidgets('only what the user asked for comes checked; an idea is '
        'labelled and unchecked; a model plan needs input', (tester) async {
      List<ActionDraft>? result;
      await _pump(
        tester,
        Builder(
          builder:
              (context) => TextButton(
                onPressed: () async {
                  result = await ActionBatchSheet.show(context, lines: lines());
                },
                child: const Text('abrir'),
              ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      // Porty presenta lo que armó, con su cara.
      expect(find.byType(PortySays), findsOneWidget);
      expect(
        find.text('Te dejé 3 cosas listas. Marcá las que querés que haga.'),
        findsOneWidget,
      );
      // Dice que no se manda ninguna orden.
      expect(find.textContaining('no le mando ninguna orden'), findsOneWidget);
      expect(find.text('Idea mía'), findsOneWidget);
      // La alerta dice qué va a vigilar, no solo el ticker.
      expect(find.text(r'Te aviso si MELI sube a $2,000.00'), findsOneWidget);
      expect(
        find.text('Falta un dato tuyo para guardar esto.'),
        findsOneWidget,
      );
      expect(find.text('Aprobar 1'), findsOneWidget);
      SemanticsProperties tile(String id) =>
          tester
              .widget<Semantics>(find.byKey(Key('batch_line_$id')))
              .properties;
      expect(tile('p-buy').checked, isTrue);
      expect(tile('p-alert').checked, isFalse);
      expect(tile('p-plan').checked, isFalse);
      // La que necesita un dato no se puede marcar.
      expect(tile('p-plan').enabled, isFalse);
      await tester.tap(find.byKey(const Key('batch_line_p-plan')));
      await tester.pump();
      expect(find.text('Aprobar 1'), findsOneWidget);

      // Marcar la idea suma una; aprobar devuelve lo marcado, en orden.
      await tester.tap(find.byKey(const Key('batch_line_p-alert')));
      await tester.pump();
      expect(find.text('Aprobar 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('action_batch_approve')));
      await tester.pumpAndSettle();
      expect(result!.map((d) => d.proposalId), ['p-buy', 'p-alert']);
    });

    testWidgets('closing it approves nothing', (tester) async {
      List<ActionDraft>? result = const [];
      await _pump(
        tester,
        Builder(
          builder:
              (context) => TextButton(
                onPressed: () async {
                  result = await ActionBatchSheet.show(context, lines: lines());
                },
                child: const Text('abrir'),
              ),
        ),
        dark: true,
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('action_batch_cancel')));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('warns on what cannot be undone', (tester) async {
      const sell = ActionProposal(
        id: 'p-sell',
        kind: ActionKind.sell,
        ticker: 'NVDA',
        shares: 1,
        price: 180,
        priceSource: PriceSource.user,
      );
      await _pump(
        tester,
        ActionBatchSheet(
          lines: [
            BatchSheetLine(
              item: const BatchItem(proposal: sell, line: BatchLine.requested),
              draft: ActionDraft(
                proposalId: 'p-sell',
                kind: ActionKind.sell,
                ticker: 'NVDA',
                shares: 1,
                price: 180,
                date: DateTime(2026, 10, 1),
              ),
            ),
          ],
        ),
      );
      expect(find.text('No se puede deshacer'), findsOneWidget);
    });
  });

  group('ActionReceipt', () {
    final record = PortyActionRecord(
      id: 'rec-1',
      proposalId: 'p-alert',
      kind: PortyActionKind.alert,
      labelKey: 'porty_action_alert_create',
      labelArgs: const {'ticker': 'MELI'},
      undo: const {'v': 1, 'op': 'delete_alert', 'alert_id': 'a1'},
      undoUntil: DateTime(2099),
      createdAt: DateTime(2026, 10, 1),
    );

    ActionBatch batch() => ActionBatch(
      id: 'b',
      surfaceId: 's',
      sheetRan: true,
      items: [
        BatchItem(proposal: _buy(), line: BatchLine.requested),
        const BatchItem(proposal: _alert, line: BatchLine.requested),
      ],
      outcomes: {
        'p-buy': const ActionFailed('Sin conexión'),
        'p-alert': ActionDone(record: record),
      },
    );

    testWidgets('a failure does not hide what went well, which can be undone', (
      tester,
    ) async {
      final undoer = _Undoer();
      final repo = _ActivityRepo();
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          portyActionUndoerProvider.overrideWithValue(undoer),
          portyActivityRepositoryProvider.overrideWithValue(repo),
          productEventsProvider.overrideWithValue(FakeProductEvents()),
        ],
      );
      addTearDown(container.dispose);
      ActionProposalProgress progress(String id) => ActionProposalProgress(
        id == 'p-buy' ? ActionProposalStatus.failed : ActionProposalStatus.done,
        draft: ActionDraft(
          proposalId: id,
          kind: id == 'p-buy' ? ActionKind.buy : ActionKind.alert,
          ticker: id == 'p-buy' ? 'VOO' : 'MELI',
          shares: 3,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: container.read(themeDataLightProvider),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ActionReceipt(batch: batch(), progressOf: progress),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Hecho'), findsOneWidget);
      expect(find.textContaining('1 de 2 hechas'), findsOneWidget);
      // Rótulo neutro: no se contradice con "Compra registrada".
      expect(find.text('No pude registrar: 3 VOO'), findsOneWidget);
      expect(find.textContaining('Compra registrada'), findsNothing);
      final colors = tester.element(find.byType(ActionReceipt)).customColors;
      expect(
        tester.widget<Text>(find.text('Deshacer')).style?.color,
        colors.textPrimary,
      );
      expect(find.text('Alerta de precio creada: MELI'), findsOneWidget);
      expect(
        find.text(
          'Registrado en Porty. No se envió ninguna orden a tu bróker.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('receipt_undo_p-alert')));
      await tester.pump();
      expect(undoer.undone, ['rec-1']);
      expect(repo.marked, [('rec-1', true)]);
      // El aviso de "Deshecho" tiene su propio temporizador.
      await tester.pump(const Duration(seconds: 10));
    });
  });
}

class _Undoer implements PortyActionUndoer {
  final undone = <String>[];

  @override
  Future<PortyUndoResult> undo(PortyActionRecord record) async {
    undone.add(record.id);
    return PortyUndoResult.done;
  }
}

class _ActivityRepo implements PortyActivityRepository {
  final marked = <(String, bool)>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<void> markUndone(String id, {required bool ok}) async =>
      marked.add((id, ok));
}
