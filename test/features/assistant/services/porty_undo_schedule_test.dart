// Deshacer los avisos agendados desde el chat: borrar el recién agendado y
// volver pausa/reactivación, sin pisar un cambio posterior del usuario.
// Correr: flutter test test/features/assistant/services/porty_undo_schedule_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_undo_executor.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_provider.dart';

import '../../porty_agent/fakes/porty_agent_fakes.dart';

PortyActionRecord _record(ActionUndo undo) => PortyActionRecord(
  id: 'rec',
  proposalId: 'p',
  kind: PortyActionKind.manage,
  op: 'schedule_create',
  labelKey: 'porty_action_schedule_create',
  createdAt: DateTime(2026, 12, 9),
  undo: undo.toJson(),
  undoUntil: DateTime(2099),
);

void main() {
  late FakeAgentRepo repo;
  late ProviderContainer container;

  PortyActionUndoer start(List<PortySchedule> stored) {
    repo = FakeAgentRepo(stored);
    container = ProviderContainer(
      overrides: [
        portyAgentRepositoryProvider.overrideWithValue(repo),
        portyAgentProvider.overrideWith(
          (ref) => PortyAgentNotifier(
            repo,
            () => 5,
            () async => true,
            () async => 'America/Argentina/Buenos_Aires',
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container.read(portyUndoProvider);
  }

  test('the wire names of the new ops', () {
    expect(UndoOp.deleteSchedule.wire, 'delete_schedule');
    expect(UndoOp.setScheduleStatus.wire, 'set_schedule_status');
    expect(ManageOp.parse('schedule_cancel'), ManageOp.scheduleCancel);
  });

  test('delete_schedule removes the one the chat created', () async {
    final undoer = start([schedule('s1')]);
    final result = await undoer.undo(
      _record(
        const ActionUndo(
          op: UndoOp.deleteSchedule,
          args: {'schedule_id': 's1'},
          expect: {'exists': true, 'status': 'active'},
        ),
      ),
    );
    expect(result, PortyUndoResult.done);
    expect(repo.calls, ['delete:s1']);
  });

  test('delete_schedule does not touch one the user paused since', () async {
    final undoer = start([schedule('s1', status: PortyScheduleStatus.paused)]);
    final result = await undoer.undo(
      _record(
        const ActionUndo(
          op: UndoOp.deleteSchedule,
          args: {'schedule_id': 's1'},
          expect: {'exists': true, 'status': 'active'},
        ),
      ),
    );
    expect(result, PortyUndoResult.changed);
    expect(repo.calls, isEmpty);
  });

  test(
    'a schedule that is gone is "changed"; an unreadable list fails',
    () async {
      var undoer = start([]);
      const undo = ActionUndo(
        op: UndoOp.deleteSchedule,
        args: {'schedule_id': 's1'},
        expect: {'exists': true, 'status': 'active'},
      );
      expect(await undoer.undo(_record(undo)), PortyUndoResult.changed);
      undoer = start([]);
      repo.failWith = const PortyAgentRequestFailed();
      expect(await undoer.undo(_record(undo)), PortyUndoResult.failed);
    },
  );

  test(
    'set_schedule_status resumes a paused one and pauses an active one',
    () async {
      var undoer = start([schedule('s1', status: PortyScheduleStatus.paused)]);
      expect(
        await undoer.undo(
          _record(
            const ActionUndo(
              op: UndoOp.setScheduleStatus,
              args: {'schedule_id': 's1', 'active': true},
              expect: {'exists': true, 'status': 'paused'},
            ),
          ),
        ),
        PortyUndoResult.done,
      );
      expect(repo.calls, ['resume:s1']);
      undoer = start([schedule('s2')]);
      expect(
        await undoer.undo(
          _record(
            const ActionUndo(
              op: UndoOp.setScheduleStatus,
              args: {'schedule_id': 's2', 'active': false},
              expect: {'exists': true, 'status': 'active'},
            ),
          ),
        ),
        PortyUndoResult.done,
      );
      expect(repo.calls, ['pause:s2']);
    },
  );
}
