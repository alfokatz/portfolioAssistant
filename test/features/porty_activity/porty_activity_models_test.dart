// Modelos de porty_activity: PortyActionRecord y PortyEvalSample
// (fromRow/toJson, ventana de deshacer, recortes del borrador).
// Correr con: flutter test test/features/porty_activity
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';

final _now = DateTime.utc(2026, 12, 9, 15);

Map<String, dynamic> _row({Map<String, dynamic>? over}) => {
  'id': 'a1',
  'conversation_id': 'c1',
  'turn_id': 'turn-12345678',
  'proposal_id': 'p1',
  'batch_id': 'b1',
  'kind': 'buy',
  'op': null,
  'label_key': 'porty_action_buy',
  'label_args': {'ticker': 'VOO', 'quantity': 3},
  'target_ref': {'position_id': 'x'},
  'undo': {'v': 1, 'op': 'delete_position', 'position_id': 'x'},
  'undo_until': '2026-12-16T15:00:00Z',
  'status': 'done',
  'created_at': '2026-12-09T14:00:00Z',
  'undone_at': null,
  ...?over,
};

void main() {
  group('PortyActionRecord', () {
    test('fromRow parses every column', () {
      final r = PortyActionRecord.fromRow(_row())!;
      expect(r.id, 'a1');
      expect(r.kind, PortyActionKind.buy);
      expect(r.batchId, 'b1');
      expect(r.namedArgs, {'ticker': 'VOO', 'quantity': '3'});
      expect(r.undo!['op'], 'delete_position');
      expect(r.undoUntil, DateTime.utc(2026, 12, 16, 15));
      expect(r.status, PortyActionStatus.done);
      expect(r.neverUndoable, isFalse);
    });

    test('toJson then fromRow gives the same record', () {
      final r = PortyActionRecord.fromRow(_row())!;
      final back = PortyActionRecord.fromRow(r.toJson())!;
      expect(back.toJson(), r.toJson());
    });

    test('fromRow rejects rows missing id, proposal, kind, label or date', () {
      for (final key in ['id', 'proposal_id', 'label_key', 'created_at']) {
        expect(
          PortyActionRecord.fromRow(_row(over: {key: null})),
          isNull,
          reason: key,
        );
      }
      expect(PortyActionRecord.fromRow(_row(over: {'kind': 'bogus'})), isNull);
    });

    test('an unknown status falls back to done', () {
      expect(
        PortyActionRecord.fromRow(_row(over: {'status': '???'}))!.status,
        PortyActionStatus.done,
      );
      expect(
        PortyActionRecord.fromRow(
          _row(over: {'status': 'undo_failed'}),
        )!.status,
        PortyActionStatus.undoFailed,
      );
    });

    test('canUndo: done, with inverse and inside the window', () {
      final r = PortyActionRecord.fromRow(_row())!;
      expect(r.canUndo(_now), isTrue);
      expect(r.canUndo(DateTime.utc(2026, 12, 16, 15)), isFalse);
      expect(
        r.copyWith(status: PortyActionStatus.undone).canUndo(_now),
        isFalse,
      );
      final sale = PortyActionRecord.fromRow(_row(over: {'undo': null}))!;
      expect(sale.neverUndoable, isTrue);
      expect(sale.canUndo(_now), isFalse);
    });

    test('copyWith keeps everything else', () {
      final r = PortyActionRecord.fromRow(_row())!;
      final undone = r.copyWith(
        status: PortyActionStatus.undone,
        undoneAt: _now,
      );
      expect(undone.status, PortyActionStatus.undone);
      expect(undone.undoneAt, _now);
      expect(undone.labelKey, r.labelKey);
      expect(undone.undo, r.undo);
    });

    test('label keys: pattern and manage ops', () {
      expect(PortyActionLabels.keyFor(PortyActionKind.buy), 'porty_action_buy');
      expect(
        PortyActionLabels.keyFor(PortyActionKind.manage, op: 'goal_delete'),
        'porty_action_goal_delete',
      );
      for (final op in PortyActionLabels.manageOps) {
        expect(
          PortyActionLabels.isValidKey(
            PortyActionLabels.keyFor(PortyActionKind.manage, op: op),
          ),
          isTrue,
          reason: op,
        );
      }
      expect(PortyActionLabels.isValidKey('No Valida'), isFalse);
    });
  });

  group('PortyActionDraft', () {
    test('toJson has no user_id or status and sets the 7 day window', () {
      final d = PortyActionDraft(
        proposalId: 'p1',
        kind: PortyActionKind.alert,
        labelKey: PortyActionLabels.alertCreate,
        labelArgs: const {'ticker': 'MELI'},
        undo: const {'v': 1, 'op': 'delete_alert'},
        now: _now,
      );
      final json = d.toJson();
      expect(json.containsKey('user_id'), isFalse);
      expect(json.containsKey('status'), isFalse);
      expect(json['kind'], 'alert');
      expect(json['undo_until'], '2026-12-16T15:00:00.000Z');
    });

    test('without inverse there is no window', () {
      final d = PortyActionDraft(
        proposalId: 'p2',
        kind: PortyActionKind.sell,
        labelKey: PortyActionLabels.sell,
        now: _now,
      );
      expect(d.toJson()['undo'], isNull);
      expect(d.toJson()['undo_until'], isNull);
    });
  });

  group('PortyEvalSample', () {
    Map<String, dynamic> row() => {
      'id': 's1',
      'turn_id': 't1',
      'language': 'es',
      'question': '¿Qué es un ETF?',
      'answer': 'Un fondo que cotiza.',
      'reason': 'wrong_data',
      'consent_version': 1,
      'consented_at': '2026-12-09T14:00:00Z',
      'created_at': '2026-12-09T14:00:05Z',
    };

    test('fromRow and toJson round trip', () {
      final s = PortyEvalSample.fromRow(row())!;
      expect(s.consentVersion, 1);
      expect(s.consentedAt, DateTime.utc(2026, 12, 9, 14));
      expect(
        s.expiresAt,
        DateTime.utc(2026, 12, 9, 14, 0, 5).add(const Duration(days: 90)),
      );
      final json = s.toJson();
      expect(json['question'], '¿Qué es un ETF?');
      expect(PortyEvalSample.fromRow(json)!.toJson(), json);
    });

    test('fromRow needs id and created_at; texts default to empty', () {
      expect(PortyEvalSample.fromRow({...row(), 'id': null}), isNull);
      expect(PortyEvalSample.fromRow({...row(), 'created_at': 'x'}), isNull);
      final s =
          PortyEvalSample.fromRow({
            'id': 's2',
            'created_at': '2026-12-09T14:00:00Z',
          })!;
      expect(s.question, '');
      expect(s.consentVersion, isNull);
    });
  });

  group('PortyEvalSampleDraft', () {
    test('clips long texts and always carries the consent', () {
      final d = PortyEvalSampleDraft(
        question: 'q' * 800,
        answer: ' ${'a' * 3000} ',
        consentedAt: _now,
        language: 'es',
        tools: const [
          {'name': 'get_quote', 'status': 'ok'},
        ],
      );
      expect(d.question.length, PortyEvalSampleDraft.maxQuestion);
      expect(d.answer.length, PortyEvalSampleDraft.maxAnswer);
      final json = d.toJson('u1');
      expect(json['user_id'], 'u1');
      expect(json['source'], 'chat_consented');
      expect(json['consent_version'], EvalSampleConsent.currentVersion);
      expect(json['consented_at'], '2026-12-09T15:00:00.000Z');
    });

    test('fromJson round trips and rejects a draft without consent date', () {
      final d = PortyEvalSampleDraft(
        question: 'q',
        answer: 'a',
        consentedAt: _now,
        turnId: 't1',
        reason: 'r',
        tools: const [
          {'name': 'x'},
        ],
      );
      final back = PortyEvalSampleDraft.fromJson(d.toJson('u1'))!;
      expect(back.toJson('u1'), d.toJson('u1'));
      expect(
        PortyEvalSampleDraft.fromJson({'question': 'q', 'answer': 'a'}),
        isNull,
      );
    });
  });
}
