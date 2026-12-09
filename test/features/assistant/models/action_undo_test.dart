// El inverso de una acción: JSON v1 y precondición.
// Correr: flutter test test/features/assistant/models/action_undo_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';

void main() {
  group('ActionUndo', () {
    test('round-trips through the flat v1 JSON', () {
      const undo = ActionUndo(
        op: UndoOp.deletePosition,
        args: {'position_id': 'lot-1'},
        expect: {'ticker': 'VOO', 'quantity': 3, 'purchase_price': 520.0},
      );
      final json = undo.toJson();
      expect(json['v'], 1);
      expect(json['op'], 'delete_position');
      expect(json['position_id'], 'lot-1');
      final back = ActionUndo.fromJson(json)!;
      expect(back.op, UndoOp.deletePosition);
      expect(back.args, {'position_id': 'lot-1'});
      expect(back.expect['ticker'], 'VOO');
    });

    test('rejects an unknown version or op instead of guessing', () {
      expect(ActionUndo.fromJson({'v': 2, 'op': 'delete_position'}), isNull);
      expect(ActionUndo.fromJson({'v': 1, 'op': 'sell_everything'}), isNull);
      expect(ActionUndo.fromJson(null), isNull);
    });

    test('the expectation needs every key to match; extra keys are fine', () {
      const undo = ActionUndo(
        op: UndoOp.deletePosition,
        expect: {'ticker': 'VOO', 'quantity': 3},
      );
      expect(undo.expectationMet({'ticker': 'VOO', 'quantity': 3.0, 'x': 1}), isTrue);
      expect(undo.expectationMet({'ticker': 'VOO', 'quantity': 2}), isFalse);
      expect(undo.expectationMet({'ticker': 'VOO'}), isFalse);
    });

    test('compares lists and maps deeply', () {
      const undo = ActionUndo(
        op: UndoOp.restoreAllocation,
        expect: {
          'plan': {'targets': {'VOO': 60.0, 'QQQ': 40.0}},
        },
      );
      expect(
        undo.expectationMet({
          'plan': {'targets': {'QQQ': 40, 'VOO': 60}},
        }),
        isTrue,
      );
      expect(
        undo.expectationMet({
          'plan': {'targets': {'VOO': 50, 'QQQ': 50}},
        }),
        isFalse,
      );
    });

    test('an inverse that does not fit the column is not stored', () {
      final big = ActionUndo(
        op: UndoOp.restoreSettings,
        args: {'changes': {'k': 'x' * 4000}},
      );
      expect(big.toColumn(), isNull);
      expect(
        const ActionUndo(op: UndoOp.unwatch, args: {'ticker': 'VOO'}).toColumn(),
        isNotNull,
      );
    });
  });
}
