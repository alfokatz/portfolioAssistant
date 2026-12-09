// Fakes a mano de la agenda de Porty, compartidos por los tests de
// `test/features/porty_agent` y `test/features/porty_inbox`. No es un test.
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';

PortySchedule schedule(
  String id, {
  PortyScheduleStatus status = PortyScheduleStatus.active,
}) => PortySchedule(
  id: id,
  template: PortyScheduleTemplate.reminder,
  title: 'Pedido $id',
  cadence: PortyScheduleCadence.daily,
  status: status,
  createdAt: DateTime.utc(2026, 12, 1),
);

class FakeAgentRepo extends PortyAgentRepository {
  FakeAgentRepo(this.stored) : super(client: () => null);

  List<PortySchedule> stored;
  Object? failWith;
  final calls = <String>[];
  PortyScheduleDraft? lastDraft;

  void _maybeFail() {
    if (failWith != null) throw failWith!;
  }

  @override
  Future<List<PortySchedule>> listSchedules() async {
    _maybeFail();
    return stored;
  }

  @override
  Future<PortySchedule> createSchedule(PortyScheduleDraft draft) async {
    _maybeFail();
    lastDraft = draft;
    return schedule('new');
  }

  @override
  Future<void> pauseSchedule(String id) async {
    _maybeFail();
    calls.add('pause:$id');
  }

  @override
  Future<void> resumeSchedule(String id) async {
    _maybeFail();
    calls.add('resume:$id');
  }

  @override
  Future<void> cancelSchedule(String id) async {
    _maybeFail();
    calls.add('cancel:$id');
  }

  @override
  Future<void> deleteSchedule(String id) async {
    _maybeFail();
    calls.add('delete:$id');
  }

  @override
  Future<void> setLocalTime(String id, String localTime) async {
    _maybeFail();
    calls.add('time:$id:$localTime');
  }

  /// Lo que Porty vigila (para los tests de F4b).
  List<PortyWatchItem> watch = [];

  @override
  Future<List<PortyWatchItem>> listWatchItems() async {
    _maybeFail();
    return watch;
  }

  @override
  Future<PortyWatchItem> addWatchItem(PortyWatchDraft draft) async {
    _maybeFail();
    calls.add('watch_add:${draft.identity}');
    return watchItem(
      'new-${draft.kind.wire}',
      kind: draft.kind,
      params: draft.params,
    );
  }

  @override
  Future<void> removeWatchItem(String id) async {
    _maybeFail();
    calls.add('watch_remove:$id');
  }

  @override
  Future<void> setWatchEnabled(String id, bool enabled) async {
    _maybeFail();
    calls.add('watch_enabled:$id:$enabled');
  }

  /// Mensajes de la bandeja (para los tests de `porty_inbox`).
  List<PortyMessage> messages = [];
  final marked = <(String, PortyMessageAction)>[];

  @override
  Future<List<PortyMessage>> listMessages({int limit = 30}) async {
    _maybeFail();
    return messages;
  }

  @override
  Future<PortyMessage?> getMessage(String id) async {
    _maybeFail();
    for (final m in messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  @override
  Future<void> markMessage(String id, PortyMessageAction action) async {
    _maybeFail();
    marked.add((id, action));
  }
}

PortyWatchItem watchItem(
  String id, {
  PortyWatchKind kind = PortyWatchKind.concentration,
  Map<String, Object?> params = const {},
  bool enabled = true,
  String? reasonKey,
  Map<String, String> reasonArgs = const {},
}) => PortyWatchItem(
  id: id,
  kind: kind,
  params: params,
  enabled: enabled,
  reasonKey: reasonKey,
  reasonArgs: reasonArgs,
  createdAt: DateTime.utc(2026, 12, 1),
);
