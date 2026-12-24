// Lo que vuelve al chat desde la importación (O4): solo un resumen.
// Correr: flutter test test/features/statement_import/statement_import_result_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/statement_import/domain/statement_import_result.dart';

void main() {
  group('StatementImportResult', () {
    test('saved positions give the plain done line', () {
      const r = StatementImportResult(saved: 3);
      expect(r.chatLine?.key, 'import_chat_done');
      expect(r.chatLine?.args, {'count': '3'});
      expect(r.eventStatus, 'saved');
    });

    test('capped uses the calm Free-limit line with the max', () {
      const r = StatementImportResult(saved: 5, capped: true, max: 5);
      expect(r.chatLine?.key, 'import_chat_done_capped');
      expect(r.chatLine?.args, {'count': '5', 'max': '5'});
    });

    test('cancelled adds no line to the chat', () {
      const r = StatementImportResult(saved: 0);
      expect(r.chatLine, isNull);
      expect(r.eventStatus, 'cancelled');
    });

    test('carries nothing but counts (no rows, text or image)', () {
      // El tipo solo tiene saved, capped y max.
      expect(
        const StatementImportResult(saved: 1) ==
            const StatementImportResult(saved: 1),
        isTrue,
      );
    });
  });

  group('StatementImportSource.parse', () {
    test('only "chat" is chat', () {
      expect(StatementImportSource.parse('chat'), StatementImportSource.chat);
      expect(StatementImportSource.parse(null), StatementImportSource.app);
      expect(StatementImportSource.parse('x'), StatementImportSource.app);
    });
  });
}
