// Qué entra en la hoja y cómo (S8 de la revisión de compliance): lo pedido
// va marcado, lo que agregó Porty va sin marcar, los valores del modelo en
// plan/metas/ajustes quedan como "falta un dato" y las compras o ventas que
// el usuario no contó no se ofrecen.
// Correr: flutter test test/features/assistant/models/action_batch_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/alert_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/manage_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/action_request_check.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';

ToolCallRecord _call(String tool, ActionProposal p) =>
    ToolCallRecord(name: tool, args: const {}, result: p.toToolResult());

ActionProposal _buy(String id, String ticker) => ActionProposal(
  id: id,
  kind: ActionKind.buy,
  ticker: ticker,
  shares: 3,
  price: 520,
  priceSource: PriceSource.user,
  date: DateTime(2026, 9, 28),
);

ActionProposal _alert(String id, String ticker) => ActionProposal(
  id: id,
  kind: ActionKind.alert,
  ticker: ticker,
  alertCondition: 'above',
  alertTarget: 2000,
);

ActionProposal _plan(String id, Map<String, Object?> targets) => ActionProposal(
  id: id,
  kind: ActionKind.manage,
  ticker: '',
  manageOp: ManageOp.allocationSave,
  params: {'targets': targets},
);

void main() {
  group('ActionBatch.build', () {
    test('marks what the user asked for and leaves Porty ideas unchecked', () {
      final batch = ActionBatch.build(
        surfaceId: 's1',
        userText: 'Compré 3 VOO a 520 y avisame si MELI llega a 2000',
        calls: [
          _call(ActionTools.proposeBuy, _buy('p1', 'VOO')),
          _call(AlertTools.proposePriceAlert, _alert('p2', 'MELI')),
          // Nadie pidió seguir QQQ.
          _call(
            'propose_watch',
            const ActionProposal(id: 'p3', kind: ActionKind.watch, ticker: 'QQQ'),
          ),
        ],
      )!;
      expect(batch.items.map((i) => i.line), [
        BatchLine.requested,
        BatchLine.requested,
        BatchLine.idea,
      ]);
      expect(batch.items[2].preChecked, isFalse);
    });

    test('a buy or sell the user did not tell is not offered in the sheet', () {
      final batch = ActionBatch.build(
        surfaceId: 's1',
        userText: '¿Qué tal está VOO?',
        calls: [_call(ActionTools.proposeBuy, _buy('p1', 'VOO'))],
      )!;
      expect(batch.items.single.line, BatchLine.outsideSheet);
      expect(batch.sheetItems, isEmpty);
    });

    test('plan weights chosen by the model need input; the user\'s own do not',
        () {
      final modelChose = ActionBatch.build(
        surfaceId: 's1',
        userText: 'armame un plan de cartera',
        calls: [
          _call(ManageTools.names.first, _plan('p1', {'VOO': 60.0, 'QQQ': 40.0})),
        ],
      )!;
      expect(modelChose.items.single.line, BatchLine.needsInput);

      final userChose = ActionBatch.build(
        surfaceId: 's1',
        userText: 'guardá mi plan: VOO 60 y QQQ 40',
        calls: [
          _call(ManageTools.names.first, _plan('p1', {'VOO': 60.0, 'QQQ': 40.0})),
        ],
      )!;
      expect(userChose.items.single.line, BatchLine.requested);
    });

    test('dedupes by proposal id and ignores non ok results', () {
      final p = _alert('p1', 'MELI');
      final batch = ActionBatch.build(
        surfaceId: 's1',
        userText: 'avisame si MELI llega a 2000',
        calls: [
          _call(AlertTools.proposePriceAlert, p),
          _call(AlertTools.proposePriceAlert, p),
          const ToolCallRecord(
            name: AlertTools.proposePriceAlert,
            args: {},
            result: {'status': 'needs_input'},
          ),
        ],
      )!;
      expect(batch.items, hasLength(1));
      expect(
        ActionBatch.build(surfaceId: 's', userText: 'x', calls: const []),
        isNull,
      );
    });
  });

  group('ActionBatch.showsBar', () {
    ActionProposalProgress pending(String _) => ActionProposalProgress.pending;

    test('needs two pending lines that fit in the sheet', () {
      final two = ActionBatch(
        id: 'b',
        surfaceId: 's',
        items: [
          BatchItem(proposal: _buy('a', 'VOO'), line: BatchLine.requested),
          BatchItem(proposal: _alert('b', 'MELI'), line: BatchLine.idea),
        ],
      );
      expect(two.showsBar(pending), isTrue);
      expect(two.copyWith(sheetRan: true).showsBar(pending), isFalse);
      final oneFits = ActionBatch(
        id: 'b',
        surfaceId: 's',
        items: [
          BatchItem(proposal: _buy('a', 'VOO'), line: BatchLine.requested),
          BatchItem(proposal: _plan('b', const {}), line: BatchLine.needsInput),
        ],
      );
      expect(oneFits.showsBar(pending), isFalse);
    });
  });

  group('draftFromProposal', () {
    test('a USD amount becomes shares at the proposed price', () {
      final d = draftFromProposal(
        ActionProposal(
          id: 'p',
          kind: ActionKind.buy,
          ticker: 'VOO',
          amountUsd: 1000,
          unit: AmountUnit.usd,
          price: 500,
          priceSource: PriceSource.closeOnDate,
          date: DateTime(2026, 9, 28),
        ),
      )!;
      expect(d.shares, 2);
    });

    test('a missing price means a missing datum', () {
      expect(
        draftFromProposal(
          ActionProposal(
            id: 'p',
            kind: ActionKind.buy,
            ticker: 'VOO',
            shares: 1,
            date: DateTime(2026, 9, 28),
          ),
        ),
        isNull,
      );
    });
  });

  group('ActionRequestCheck', () {
    test('a ticker alone does not make an alert requested', () {
      expect(
        ActionRequestCheck.requested(_alert('p', 'MELI'), 'tengo MELI hace años'),
        isFalse,
      );
    });

    test('works in English and ignores accents and case', () {
      expect(
        ActionRequestCheck.requested(
          _alert('p', 'MELI'),
          'Let me know if MELI hits 2000',
        ),
        isTrue,
      );
      expect(
        ActionRequestCheck.requested(_buy('p', 'VOO'), 'COMPRÉ 3 voo ayer'),
        isTrue,
      );
    });
  });
}
