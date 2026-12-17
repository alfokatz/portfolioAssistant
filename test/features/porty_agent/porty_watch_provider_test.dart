// PortyWatchNotifier con un repositorio falso a mano: carga, alta con flag,
// duplicado y tope, quitar, prender/apagar y el heartbeat según el plan.
// Correr con: flutter test test/features/porty_agent/porty_watch_provider_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_watch_provider.dart';

import 'fakes/porty_agent_fakes.dart';

const _draft = PortyWatchDraft(
  kind: PortyWatchKind.bigMove,
  params: {'ticker': 'NVDA'},
);

PortyWatchNotifier notifier(
  FakeAgentRepo repo, {
  bool flag = true,
  bool plan = true,
  List<bool>? saved,
}) => PortyWatchNotifier(
  repo,
  () async => flag,
  () => plan,
  (on) async => saved?.add(on),
);

void main() {
  test('load fills the list and a failure is a flag', () async {
    final repo = FakeAgentRepo([])..watch = [watchItem('a')];
    final n = notifier(repo);
    await n.load();
    expect(n.state.loaded, isTrue);
    expect(n.state.items.single.id, 'a');
    repo.failWith = const PortyAgentRequestFailed();
    await n.load();
    expect(n.state.loadFailed, isTrue);
    expect(n.state.items, hasLength(1));
  });

  group('add', () {
    test('adds and exposes the new item', () async {
      final n = notifier(FakeAgentRepo([]));
      final saved = await n.add(_draft);
      expect(saved.kind, PortyWatchKind.bigMove);
      expect(n.state.items, hasLength(1));
    });

    test('flag off: disabled, nothing is sent', () async {
      final repo = FakeAgentRepo([]);
      await expectLater(
        notifier(repo, flag: false).add(_draft),
        throwsA(isA<PortyHeartbeatDisabled>()),
      );
      expect(repo.calls, isEmpty);
    });

    test('the same kind and params is already there', () async {
      final repo =
          FakeAgentRepo([])
            ..watch = [
              watchItem(
                'a',
                kind: PortyWatchKind.bigMove,
                params: const {'ticker': 'NVDA'},
              ),
            ];
      await expectLater(
        notifier(repo).add(_draft),
        throwsA(isA<PortyWatchAlreadyExists>()),
      );
      expect(repo.calls, isEmpty);
    });

    test('20 items is the fixed limit', () async {
      final repo =
          FakeAgentRepo([])
            ..watch = [
              for (var i = 0; i < 20; i++)
                watchItem(
                  'w$i',
                  kind: PortyWatchKind.topicMove,
                  params: {'ticker': 'T$i'},
                ),
            ];
      await expectLater(
        notifier(repo).add(_draft),
        throwsA(isA<PortyWatchLimitReached>()),
      );
    });
  });

  test('remove and removeMatching take the item out', () async {
    final repo =
        FakeAgentRepo([])
          ..watch = [
            watchItem(
              'a',
              kind: PortyWatchKind.bigMove,
              params: const {'ticker': 'NVDA'},
            ),
            watchItem('b'),
          ];
    final n = notifier(repo);
    await n.load();
    expect(
      await n.removeMatching(PortyWatchKind.bigMove, {'ticker': 'NVDA'}),
      isTrue,
    );
    expect(await n.removeMatching(PortyWatchKind.planDrift, {}), isFalse);
    await n.remove('b');
    expect(repo.calls, ['watch_remove:a', 'watch_remove:b']);
    expect(n.state.items, isEmpty);
    expect(n.state.busy, isEmpty);
  });

  test('setEnabled updates the row; a failure keeps it and frees busy', () async {
    final repo = FakeAgentRepo([])..watch = [watchItem('a')];
    final n = notifier(repo);
    await n.load();
    await n.setEnabled('a', false);
    expect(n.state.items.single.enabled, isFalse);
    repo.failWith = const PortyAgentRequestFailed();
    await expectLater(
      n.setEnabled('a', true),
      throwsA(isA<PortyAgentRequestFailed>()),
    );
    expect(n.state.items.single.enabled, isFalse);
    expect(n.state.busy, isEmpty);
  });

  group('setHeartbeat', () {
    test('turns it on and off when the plan has it', () async {
      final saved = <bool>[];
      final n = notifier(FakeAgentRepo([]), saved: saved);
      await n.setHeartbeat(true);
      await n.setHeartbeat(false);
      expect(saved, [true, false]);
    });

    test('free plan: locked on, but off is always allowed', () async {
      final saved = <bool>[];
      final n = notifier(FakeAgentRepo([]), plan: false, saved: saved);
      await expectLater(
        n.setHeartbeat(true),
        throwsA(isA<PortyHeartbeatLocked>()),
      );
      await n.setHeartbeat(false);
      expect(saved, [false]);
    });
  });
}
