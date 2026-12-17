// Los textos de la card de lo que Porty vigila (ManageOp.watch*) salen de la
// app, no del modelo; sin "IA" ni guion largo, y sin prometer nada.
// Correr: flutter test test/features/assistant/models/manage_watch_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/models/watch_copy.dart';
import 'package:portfolio_assistant/features/assistant/utils/action_request_check.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';

const _t = ManageTarget(ticker: '', id: 'w1', label: 'Que NVDA se mueva 8%');

void main() {
  test('titles use the same words as the screen', () {
    expect(
      AssistantWatchCopy.title(PortyWatchKind.bigMove, {
        'ticker': 'NVDA',
        'threshold': 8,
      }),
      'Que NVDA se mueva 8% o más en el día',
    );
    expect(
      AssistantWatchCopy.title(PortyWatchKind.concentration, const {}),
      contains('40%'),
    );
    expect(
      AssistantWatchCopy.title(PortyWatchKind.planDrift, const {}),
      isNotEmpty,
    );
  });

  test('add and remove texts, flags and link', () {
    expect(ManageOp.watchAdd.describe(_t), contains('Que NVDA se mueva 8%'));
    expect(ManageOp.watchAdd.describe(_t), contains('nunca para decirte qué'));
    expect(ManageOp.watchAdd.confirmLabel(_t), 'Vigilar esto');
    expect(ManageOp.watchAdd.done(_t), startsWith('Listo, vigilo'));
    expect(ManageOp.watchAdd.doneTag, 'Vigilando');
    expect(ManageOp.watchRemove.confirmLabel(_t), 'Dejar de vigilar');
    expect(ManageOp.watchRemove.done(_t), startsWith('Dejé de vigilar'));
    expect(ManageOp.watchRemove.destructive, isTrue);
    expect(ManageOp.watchAdd.destructive, isFalse);
    for (final op in [ManageOp.watchAdd, ManageOp.watchRemove]) {
      expect(op.link, ManageLink.agenda);
      for (final s in [
        op.describe(_t),
        op.confirmLabel(_t),
        op.done(_t),
        op.eyebrow,
      ]) {
        expect(s, isNot(contains('—')));
        expect(s, isNot(matches(RegExp(r'\b(IA|AI)\b'))));
        expect(s, isNot(contains('qa_ma_')));
      }
    }
  });

  test('both have an inverse in the sheet and a record label', () {
    ActionProposal p(ManageOp op) => ActionProposal(
      id: 'p',
      kind: ActionKind.manage,
      ticker: '',
      manageOp: op,
      targetId: 'w1',
      targetLabel: 'x',
    );
    expect(neverUndoable(p(ManageOp.watchAdd)), isFalse);
    expect(neverUndoable(p(ManageOp.watchRemove)), isFalse);
    expect(draftFromProposal(p(ManageOp.watchRemove)), isNotNull);
    expect(ManageOp.parse('watch_add'), ManageOp.watchAdd);
    expect(
      PortyActionLabels.manageOps,
      containsAll(['watch_add', 'watch_remove']),
    );
  });

  test('the request check wants a watching verb', () {
    final p = ActionProposal(
      id: 'p',
      kind: ActionKind.manage,
      ticker: '',
      manageOp: ManageOp.watchAdd,
      targetLabel: 'x',
    );
    for (final text in [
      'vigilame NVDA',
      'avisame si se mueve más de 5%',
      'keep an eye on my concentration',
      'dejá de vigilar eso',
    ]) {
      expect(ActionRequestCheck.requested(p, text), isTrue, reason: text);
    }
    expect(ActionRequestCheck.requested(p, 'hola, qué tal'), isFalse);
  });
}
