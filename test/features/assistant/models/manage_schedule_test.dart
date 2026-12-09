// Los textos de la card de un aviso agendado (ManageOp.schedule*) salen de la
// app, no del modelo; sin "IA" ni guion largo.
// Correr: flutter test test/features/assistant/models/manage_schedule_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/utils/action_request_check.dart';

const _create = ManageTarget(
  ticker: '',
  label: 'Cómo cerró tu semana',
  params: {
    'template': 'weekly_recap',
    'cadence': 'weekly',
    'weekday': 1,
    'local_time': '09:00',
  },
);

void main() {
  test('create says when it runs, from the params', () {
    final text = ManageOp.scheduleCreate.describe(_create);
    expect(text, contains('Cómo cerró tu semana'));
    expect(text, contains('lunes'));
    expect(text, contains('09:00'));
    expect(ManageOp.scheduleCreate.confirmLabel(_create), 'Agendar aviso');
    expect(ManageOp.scheduleCreate.done(_create), startsWith('Agendé'));
    expect(ManageOp.scheduleCreate.doneTag, 'Agendado');
  });

  test('earnings and monthly read right', () {
    const earnings = ManageTarget(
      ticker: '',
      label: 'NVDA',
      params: {
        'cadence': 'on_event',
        'tickers': ['NVDA'],
        'local_time': '09:00',
      },
    );
    expect(ManageOp.scheduleCreate.describe(earnings), contains('NVDA'));
    const monthly = ManageTarget(
      ticker: '',
      label: 'x',
      params: {'cadence': 'monthly', 'monthday': 5, 'local_time': '08:30'},
    );
    expect(ManageOp.scheduleCreate.describe(monthly), contains('5'));
  });

  test('pause, resume, cancel texts and flags', () {
    const t = ManageTarget(ticker: '', id: 's', label: 'Resumen');
    for (final op in [
      ManageOp.schedulePause,
      ManageOp.scheduleResume,
      ManageOp.scheduleCancel,
    ]) {
      expect(op.describe(t), contains('Resumen'));
      expect(op.link, ManageLink.agenda);
      for (final s in [
        op.describe(t),
        op.confirmLabel(t),
        op.done(t),
        op.eyebrow,
      ]) {
        expect(s, isNot(contains('—')));
        expect(s, isNot(matches(RegExp(r'\b(IA|AI)\b'))));
      }
    }
    expect(ManageOp.scheduleCancel.destructive, isTrue);
    expect(ManageOp.schedulePause.destructive, isFalse);
  });

  test('cancel has no undo in the sheet; create does', () {
    ActionProposal p(ManageOp op) => ActionProposal(
      id: 'p',
      kind: ActionKind.manage,
      ticker: '',
      manageOp: op,
      targetId: 's',
      targetLabel: 'x',
    );
    expect(neverUndoable(p(ManageOp.scheduleCancel)), isTrue);
    expect(neverUndoable(p(ManageOp.scheduleCreate)), isFalse);
    expect(draftFromProposal(p(ManageOp.schedulePause)), isNotNull);
  });

  test('the request check wants a scheduling or managing verb', () {
    final p = ActionProposal(
      id: 'p',
      kind: ActionKind.manage,
      ticker: '',
      manageOp: ManageOp.scheduleCreate,
      targetLabel: 'x',
    );
    expect(
      ActionRequestCheck.requested(
        p,
        'avisame cada lunes cómo cerró mi semana',
      ),
      isTrue,
    );
    expect(ActionRequestCheck.requested(p, 'hola, qué tal'), isFalse);
  });
}
