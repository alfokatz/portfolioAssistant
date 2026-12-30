// Una orden de práctica de punta a punta. Regla: una duda nunca se resuelve
// mandando la orden otra vez.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_order_provider.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';

import 'practice_fakes.dart';

const _request = PracticeBuyRequest(
  id: 'r1',
  origin: PracticeOrigin.chat,
  ticker: 'AAPL',
  amountUsd: 100,
);

Future<bool> _yes() async => true;

void main() {
  late FakePracticeRepository repo;
  late RecordedEvents events;
  late ProviderContainer container;

  setUp(() {
    repo = FakePracticeRepository();
    events = RecordedEvents();
    container = ProviderContainer(
      overrides: practiceOverrides(repository: repo, events: events),
    );
  });

  final provider = practiceOrderProvider(_request);
  PracticeOrderState state() => container.read(provider);
  PracticeOrderNotifier notifier() => container.read(provider.notifier);

  /// Corre [body] con la cotización ya en pantalla.
  void run(void Function(FakeAsync async) body) => fakeAsync((async) {
    container.listen(provider, (_, _) {});
    async.flushMicrotasks();
    body(async);
    container.dispose();
  });

  test('quotes once with the request id, and only what the user asked', () {
    run((async) {
      expect(repo.previews.single, {
        'clientRequestId': 'r1',
        'origin': 'chat',
        'side': 'buy',
        'ticker': 'AAPL',
        'amountUsd': 100.0,
      });
      expect(state().order?.status, PracticeOrderStatus.previewed);
      expect(repo.count('confirm'), 0);
    });
  });

  test('confirm, follow, and stop asking once the server says it filled', () {
    run((async) {
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().order?.status, PracticeOrderStatus.accepted);
      async.elapse(const Duration(seconds: 2));
      expect(state().order?.status, PracticeOrderStatus.filled);
      async.elapse(const Duration(minutes: 5));
      expect(repo.count('status'), 1);
      expect(repo.count('confirm'), 1);
    });
  });

  test('two taps ask for Face ID once and send once', () {
    run((async) {
      final gate = Completer<bool>();
      var asked = 0;
      Future<bool> auth() {
        asked++;
        return gate.future;
      }

      notifier().confirm(auth);
      notifier().confirm(auth);
      gate.complete(true);
      async.flushMicrotasks();
      expect(asked, 1);
      expect(repo.count('confirm'), 1);
    });
  });

  test('Face ID denied: nothing is sent and it can be tried again', () {
    run((async) {
      notifier().confirm(() async => false);
      async.flushMicrotasks();
      expect(repo.count('confirm'), 0);
      expect(state().canConfirm, isTrue);
    });
  });

  for (final type in [PracticeException.network, 'practice_failed']) {
    test(
      'no answer on confirm ($type): unknown, it asks and never resends',
      () {
        run((async) {
          repo.onConfirm = () => throw PracticeException(type);
          repo.onStatus = () => throw const PracticeException('network');
          notifier().confirm(_yes);
          async.flushMicrotasks();
          expect(state().order?.status, PracticeOrderStatus.unknown);
          expect(state().canConfirm, isFalse);
          notifier().confirm(_yes);
          notifier().requote();
          async.elapse(const Duration(minutes: 3));
          expect(repo.count('confirm'), 1);
          expect(repo.count('preview'), 1);
          expect(repo.count('status'), greaterThan(10));
          // 10 seguidos y después cada 15 s: no agota el tope del servidor.
          expect(repo.count('status'), lessThan(25));

          repo.onStatus = () => order(status: PracticeOrderStatus.filled);
          async.elapse(const Duration(seconds: 15));
          expect(state().order?.status, PracticeOrderStatus.filled);
        });
      },
    );
  }

  test('lost confirm and the server still has a draft: it is voided there '
      'before offering a new price', () {
    run((async) {
      repo.onConfirm = () => throw const PracticeException('network');
      repo.onStatus = order;
      notifier().confirm(_yes);
      async.elapse(const Duration(seconds: 2));
      expect(repo.count('cancel'), 1);
      expect(state().order?.status, PracticeOrderStatus.expired);
      expect(state().canConfirm, isFalse);
    });
  });

  test('the lost confirm was still running and took it first: it is followed, '
      'never offered again', () {
    run((async) {
      repo.onConfirm = () => throw const PracticeException('network');
      repo.onStatus = order;
      repo.onCancel = () => order(status: PracticeOrderStatus.submitting);
      notifier().confirm(_yes);
      async.elapse(const Duration(seconds: 2));
      expect(state().order?.status, PracticeOrderStatus.submitting);
      repo.onStatus = () => order(status: PracticeOrderStatus.filled);
      async.elapse(const Duration(seconds: 2));
      expect(state().order?.status, PracticeOrderStatus.filled);
      expect(repo.count('confirm'), 1);
    });
  });

  test('cancelling an order the server already took shows the truth', () {
    run((async) {
      repo.onCancel = () => order(status: PracticeOrderStatus.accepted);
      notifier().cancel();
      async.flushMicrotasks();
      expect(state().order?.status, PracticeOrderStatus.accepted);
    });
  });

  test('the account was disconnected: unresolved, and it stops asking', () {
    run((async) {
      repo.onStatus =
          () => throw const PracticeException('practice_not_connected');
      notifier().confirm(_yes);
      async.elapse(const Duration(minutes: 5));
      expect(state().order?.status, PracticeOrderStatus.unresolved);
      expect(repo.count('status'), 1);
    });
  });

  test('price moved: shows the new draft and needs another confirmation', () {
    run((async) {
      repo.onConfirm =
          () =>
              throw PracticeException(
                'price_moved',
                order: order(id: 'o2', price: 250),
              );
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().priceMoved, isTrue);
      expect(state().order?.id, 'o2');
      expect(state().canConfirm, isTrue);
      expect(repo.count('confirm'), 1);
    });
  });

  test('expired: a new price uses a new request id', () {
    run((async) {
      repo.onConfirm = () => throw const PracticeException('order_expired');
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().order?.status, PracticeOrderStatus.expired);
      notifier().requote();
      async.flushMicrotasks();
      expect(repo.previews, hasLength(2));
      expect(
        repo.previews.last['clientRequestId'],
        isNot(repo.previews.first['clientRequestId']),
      );
    });
  });

  test('a known refusal keeps the draft and says why', () {
    run((async) {
      repo.onConfirm = () => throw const PracticeException('insufficient_cash');
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().error, 'insufficient_cash');
      expect(state().order?.status, PracticeOrderStatus.previewed);
    });
  });

  test('cancel leaves nothing to confirm', () {
    run((async) {
      notifier().cancel();
      async.flushMicrotasks();
      expect(repo.count('cancel'), 1);
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(repo.count('confirm'), 0);
    });
  });

  test('events carry no ticker or amount', () {
    run((async) {
      notifier().confirm(_yes);
      async.elapse(const Duration(seconds: 2));
      expect(events.logged.map((e) => e.$1), [
        ProductEvent.practiceOrderPreviewed,
        ProductEvent.practiceOrderConfirmed,
        ProductEvent.practiceOrderResolved,
      ]);
      expect(
        {for (final e in events.logged) ...e.$2.keys},
        {'side', 'origin', 'seconds_to_confirm', 'status'},
      );
    });
  });

  test('an order status this version does not know is never a success', () {
    expect(
      PracticeOrder.fromJson({
        'id': 'o',
        'ticker': 'AAPL',
        'quotePrice': 1,
        'status': 'something_new',
      })?.status,
      PracticeOrderStatus.unknown,
    );
  });

  group('connection', () {
    PracticeNotifier build(FakePracticeRepository repo, Uri? callback) {
      final c = ProviderContainer(
        overrides: practiceOverrides(
          repository: repo,
          launcher: FakeLauncher(callback),
        ),
      );
      addTearDown(c.dispose);
      return c.read(practiceProvider.notifier);
    }

    test('links with the handle and loads the account', () async {
      final repo = FakePracticeRepository(
        connection: PracticeConnectionStatus.notConnected,
      );
      final n = build(repo, Uri.parse('porty://x?status=pending&handle=h1'));
      await n.connect();
      // ignore: invalid_use_of_protected_member
      final s = n.state;
      expect(repo.calls, contains('complete:h1'));
      expect(s.isConnected, isTrue);
      expect(s.portfolio?.cashUsd, 100000);
      expect(s.busy, isFalse);
    });

    test('a refused scope says so and stays disconnected', () async {
      final repo = FakePracticeRepository(
        connection: PracticeConnectionStatus.notConnected,
      )..linked = (status: 'error', reason: 'unexpected_scope');
      final n = build(repo, Uri.parse('porty://x?status=pending&handle=h1'));
      await n.connect();
      // ignore: invalid_use_of_protected_member
      final s = n.state;
      expect(s.error, 'unexpected_scope');
      expect(s.isConnected, isFalse);
    });

    test('closing the browser is not an error', () async {
      final repo = FakePracticeRepository(
        connection: PracticeConnectionStatus.notConnected,
      );
      final n = build(repo, null);
      await n.connect();
      // ignore: invalid_use_of_protected_member
      expect(n.state.error, isNull);
    });
  });
}
