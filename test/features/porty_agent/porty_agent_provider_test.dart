// PortyAgentNotifier con un repositorio falso a mano: carga, alta con tope y
// flag, pausar/reanudar/borrar y fallas.
// Correr con: flutter test test/features/porty_agent/porty_agent_provider_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_provider.dart';

import 'fakes/porty_agent_fakes.dart';

const _draft = PortyScheduleDraft(
  template: PortyScheduleTemplate.reminder,
  title: 'Revisar',
  cadence: PortyScheduleCadence.daily,
);

PortyAgentNotifier notifier(
  FakeAgentRepo repo, {
  int limit = 2,
  bool enabled = true,
  String? tz = 'America/Argentina/Buenos_Aires',
}) =>
    PortyAgentNotifier(repo, () => limit, () async => enabled, () async => tz);

void main() {
  group('load', () {
    test('fills the list', () async {
      final n = notifier(FakeAgentRepo([schedule('a'), schedule('b')]));
      await n.load();
      expect(n.state.loaded, isTrue);
      expect(n.state.schedules, hasLength(2));
      expect(n.state.activeCount, 2);
    });

    test('a failure is a flag, not an exception', () async {
      final repo = FakeAgentRepo([])
        ..failWith = const PortyAgentRequestFailed();
      final n = notifier(repo);
      await n.load();
      expect(n.state.loaded, isTrue);
      expect(n.state.loadFailed, isTrue);
    });
  });

  group('create', () {
    test('adds to the top and uses the phone timezone', () async {
      final repo = FakeAgentRepo([schedule('a')]);
      final n = notifier(repo);
      final saved = await n.create(_draft);
      expect(saved.id, 'new');
      expect(n.state.schedules.map((s) => s.id), ['new', 'a']);
      expect(repo.lastDraft!.timezone, 'America/Argentina/Buenos_Aires');
    });

    test('flag off: disabled, nothing sent', () async {
      final repo = FakeAgentRepo([]);
      final n = notifier(repo, enabled: false);
      await expectLater(n.create(_draft), throwsA(isA<PortyAgentDisabled>()));
      expect(repo.lastDraft, isNull);
    });

    test('plan limit full: limitReached before asking the server', () async {
      final repo = FakeAgentRepo([schedule('a'), schedule('b')]);
      final n = notifier(repo, limit: 2);
      await expectLater(
        n.create(_draft),
        throwsA(isA<PortyAgentLimitReached>()),
      );
      expect(repo.lastDraft, isNull);
    });

    test('paused ones do not count against the limit', () async {
      final repo = FakeAgentRepo([
        schedule('a'),
        schedule('b', status: PortyScheduleStatus.paused),
      ]);
      final n = notifier(repo, limit: 2);
      await n.create(_draft);
      expect(n.state.activeCount, 2);
    });

    test('the server limit error also surfaces', () async {
      final repo = FakeAgentRepo([])..failWith = const PortyAgentLimitReached();
      final n = notifier(repo);
      await expectLater(
        n.create(_draft),
        throwsA(isA<PortyAgentLimitReached>()),
      );
    });

    test('without a timezone it fails typed', () async {
      final n = notifier(FakeAgentRepo([]), tz: null);
      await expectLater(
        n.create(_draft),
        throwsA(isA<PortyAgentRequestFailed>()),
      );
    });
  });

  group('changes', () {
    test('pause then resume updates the row and the count', () async {
      final repo = FakeAgentRepo([schedule('a')]);
      final n = notifier(repo);
      await n.load();
      await n.pause('a');
      expect(n.state.schedules.single.isPaused, isTrue);
      expect(n.state.schedules.single.statusReason, 'user');
      expect(n.state.activeCount, 0);
      await n.resume('a');
      expect(n.state.schedules.single.isActive, isTrue);
      expect(repo.calls, ['pause:a', 'resume:a']);
    });

    test('resume with the plan full is limitReached', () async {
      final repo = FakeAgentRepo([
        schedule('a'),
        schedule('b', status: PortyScheduleStatus.paused),
      ]);
      final n = notifier(repo, limit: 1);
      await n.load();
      await expectLater(n.resume('b'), throwsA(isA<PortyAgentLimitReached>()));
      expect(repo.calls, isEmpty);
    });

    test('cancel and delete take it out of the list', () async {
      final repo = FakeAgentRepo([schedule('a'), schedule('b')]);
      final n = notifier(repo);
      await n.load();
      await n.cancel('a');
      await n.delete('b');
      expect(n.state.schedules, isEmpty);
      expect(repo.calls, ['cancel:a', 'delete:b']);
    });

    test('a failed change keeps the list and clears busy', () async {
      final repo = FakeAgentRepo([schedule('a')]);
      final n = notifier(repo);
      await n.load();
      repo.failWith = const PortyAgentRequestFailed();
      await expectLater(n.pause('a'), throwsA(isA<PortyAgentRequestFailed>()));
      expect(n.state.schedules.single.isActive, isTrue);
      expect(n.state.busy, isEmpty);
    });

    test('setLocalTime updates the shown time', () async {
      final repo = FakeAgentRepo([schedule('a')]);
      final n = notifier(repo);
      await n.load();
      await n.setLocalTime('a', '18:30');
      expect(n.state.schedules.single.localTime, '18:30');
      expect(repo.calls, ['time:a:18:30']);
    });
  });
}
