// Deshacer lo que Porty vigila desde el chat: sacar lo que se sumó y volver a
// sumar lo que se sacó, sin pisar un cambio posterior del usuario.
// Correr: flutter test test/features/assistant/services/porty_undo_watch_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_undo_executor.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_watch_provider.dart';

import '../../porty_agent/fakes/porty_agent_fakes.dart';

PortyActionRecord _record(ActionUndo undo) => PortyActionRecord(
  id: 'rec',
  proposalId: 'p',
  kind: PortyActionKind.manage,
  op: 'watch_add',
  labelKey: 'porty_action_watch_add',
  createdAt: DateTime(2026, 12, 9),
  undo: undo.toJson(),
  undoUntil: DateTime(2099),
);

const _delete = ActionUndo(
  op: UndoOp.deleteWatch,
  args: {'watch_id': 'w1'},
  expect: {'exists': true},
);

ActionUndo _restore({bool enabled = true}) => ActionUndo(
  op: UndoOp.restoreWatch,
  args: {
    'kind': 'big_move',
    'params': {'ticker': 'NVDA', 'threshold': 8},
    'source': 'porty',
    'reason_key': 'chat',
    'reason_args': <String, Object?>{},
    'cooldown_days': 14,
    'enabled': enabled,
  },
  expect: const {'present': false},
);

void main() {
  late FakeAgentRepo repo;
  late ProviderContainer container;

  PortyActionUndoer start(List<PortyWatchItem> stored) {
    repo = FakeAgentRepo([])..watch = stored;
    container = ProviderContainer(
      overrides: [
        portyAgentRepositoryProvider.overrideWithValue(repo),
        portyWatchProvider.overrideWith(
          (ref) => PortyWatchNotifier(
            repo,
            () async => true,
            () => true,
            (_) async {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container.read(portyUndoProvider);
  }

  test('the wire names of the new ops', () {
    expect(UndoOp.deleteWatch.wire, 'delete_watch');
    expect(UndoOp.restoreWatch.wire, 'restore_watch');
    expect(UndoOp.parse('restore_watch'), UndoOp.restoreWatch);
  });

  test('delete_watch removes the one the chat added', () async {
    final undoer = start([watchItem('w1')]);
    expect(await undoer.undo(_record(_delete)), PortyUndoResult.done);
    expect(repo.calls, ['watch_remove:w1']);
  });

  test(
    'delete_watch: already gone is "changed"; unreadable list fails',
    () async {
      var undoer = start([]);
      expect(await undoer.undo(_record(_delete)), PortyUndoResult.changed);
      expect(repo.calls, isEmpty);
      undoer = start([watchItem('w1')]);
      repo.failWith = const PortyAgentRequestFailed();
      expect(await undoer.undo(_record(_delete)), PortyUndoResult.failed);
    },
  );

  test('restore_watch adds it again with the same fields', () async {
    final undoer = start([]);
    expect(await undoer.undo(_record(_restore())), PortyUndoResult.done);
    expect(repo.calls.single, startsWith('watch_add:big_move:'));
    expect(repo.calls.single, contains('NVDA'));
  });

  test('restore_watch of a paused one leaves it paused', () async {
    final undoer = start([]);
    expect(
      await undoer.undo(_record(_restore(enabled: false))),
      PortyUndoResult.done,
    );
    expect(repo.calls, hasLength(2));
    expect(repo.calls.last, 'watch_enabled:new-big_move:false');
  });

  test(
    'restore_watch does not duplicate what the user asked for again',
    () async {
      final undoer = start([
        watchItem(
          'w9',
          kind: PortyWatchKind.bigMove,
          params: {'ticker': 'NVDA', 'threshold': 8},
        ),
      ]);
      expect(await undoer.undo(_record(_restore())), PortyUndoResult.changed);
      expect(repo.calls, isEmpty);
    },
  );

  test('restore_watch with a broken payload fails', () async {
    final undoer = start([]);
    expect(
      await undoer.undo(
        _record(const ActionUndo(op: UndoOp.restoreWatch, args: {'kind': 'x'})),
      ),
      PortyUndoResult.failed,
    );
  });
}
