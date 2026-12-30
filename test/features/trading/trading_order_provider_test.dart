// Una orden de punta a punta. Regla: una duda nunca se resuelve
// mandando la orden otra vez.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_order_provider.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';

import 'trading_fakes.dart';

const _request = TradingBuyRequest(
  id: 'r1',
  origin: TradingOrigin.chat,
  ticker: 'AAPL',
  amountUsd: 100,
);

Future<bool> _yes() async => true;

void main() {
  late FakeTradingRepository repo;
  late RecordedEvents events;
  late ProviderContainer container;

  setUp(() {
    repo = FakeTradingRepository();
    events = RecordedEvents();
    container = ProviderContainer(
      overrides: tradingOverrides(repository: repo, events: events),
    );
  });

  final provider = tradingOrderProvider(_request);
  TradingOrderState state() => container.read(provider);
  TradingOrderNotifier notifier() => container.read(provider.notifier);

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
      expect(state().order?.status, TradingOrderStatus.previewed);
      expect(repo.count('confirm'), 0);
    });
  });

  test('confirm, follow, and stop asking once the server says it filled', () {
    run((async) {
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().order?.status, TradingOrderStatus.accepted);
      async.elapse(const Duration(seconds: 2));
      expect(state().order?.status, TradingOrderStatus.filled);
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

  test('no phone lock with real money: nothing is sent, and it says why', () {
    run((async) {
      notifier().confirm(() => throw const TradingException('lock_required'));
      async.flushMicrotasks();
      expect(repo.count('confirm'), 0);
      expect(state().error, 'lock_required');
      expect(state().canConfirm, isTrue);
    });
  });

  for (final (demo, status, times) in [
    (false, TradingOrderStatus.filled, 1),
    (true, TradingOrderStatus.filled, 0),
    (false, TradingOrderStatus.rejected, 0),
  ]) {
    test('Home is synced only after a real fill (demo: $demo, '
        '${status.name})', () {
      var synced = 0;
      container = ProviderContainer(
        overrides: tradingOverrides(
          repository: repo,
          syncPortfolio: () async => synced++,
        ),
      );
      repo.onStatus = () => order(status: status, demo: demo);
      run((async) {
        notifier().confirm(_yes);
        async.elapse(const Duration(seconds: 3));
        expect(state().order?.status, status);
        expect(synced, times);
      });
    });
  }

  for (final type in [TradingException.network, 'trading_failed']) {
    test(
      'no answer on confirm ($type): unknown, it asks and never resends',
      () {
        run((async) {
          repo.onConfirm = () => throw TradingException(type);
          repo.onStatus = () => throw const TradingException('network');
          notifier().confirm(_yes);
          async.flushMicrotasks();
          expect(state().order?.status, TradingOrderStatus.unknown);
          expect(state().canConfirm, isFalse);
          notifier().confirm(_yes);
          notifier().requote();
          async.elapse(const Duration(minutes: 3));
          expect(repo.count('confirm'), 1);
          expect(repo.count('preview'), 1);
          expect(repo.count('status'), greaterThan(10));
          // 10 seguidos y después cada 15 s: no agota el tope del servidor.
          expect(repo.count('status'), lessThan(25));

          repo.onStatus = () => order(status: TradingOrderStatus.filled);
          async.elapse(const Duration(seconds: 15));
          expect(state().order?.status, TradingOrderStatus.filled);
        });
      },
    );
  }

  test('lost confirm and the server still has a draft: it is voided there '
      'before offering a new price', () {
    run((async) {
      repo.onConfirm = () => throw const TradingException('network');
      repo.onStatus = order;
      notifier().confirm(_yes);
      async.elapse(const Duration(seconds: 2));
      expect(repo.count('cancel'), 1);
      expect(state().order?.status, TradingOrderStatus.expired);
      expect(state().canConfirm, isFalse);
    });
  });

  test('the lost confirm was still running and took it first: it is followed, '
      'never offered again', () {
    run((async) {
      repo.onConfirm = () => throw const TradingException('network');
      repo.onStatus = order;
      repo.onCancel = () => order(status: TradingOrderStatus.submitting);
      notifier().confirm(_yes);
      async.elapse(const Duration(seconds: 2));
      expect(state().order?.status, TradingOrderStatus.submitting);
      repo.onStatus = () => order(status: TradingOrderStatus.filled);
      async.elapse(const Duration(seconds: 2));
      expect(state().order?.status, TradingOrderStatus.filled);
      expect(repo.count('confirm'), 1);
    });
  });

  test('cancelling an order the server already took shows the truth', () {
    run((async) {
      repo.onCancel = () => order(status: TradingOrderStatus.accepted);
      notifier().cancel();
      async.flushMicrotasks();
      expect(state().order?.status, TradingOrderStatus.accepted);
    });
  });

  test('the account was disconnected: unresolved, and it stops asking', () {
    run((async) {
      repo.onStatus =
          () => throw const TradingException('trading_not_connected');
      notifier().confirm(_yes);
      async.elapse(const Duration(minutes: 5));
      expect(state().order?.status, TradingOrderStatus.unresolved);
      expect(repo.count('status'), 1);
    });
  });

  test('price moved: shows the new draft and needs another confirmation', () {
    run((async) {
      repo.onConfirm =
          () =>
              throw TradingException(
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
      repo.onConfirm = () => throw const TradingException('order_expired');
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().order?.status, TradingOrderStatus.expired);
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
      repo.onConfirm = () => throw const TradingException('insufficient_cash');
      notifier().confirm(_yes);
      async.flushMicrotasks();
      expect(state().error, 'insufficient_cash');
      expect(state().order?.status, TradingOrderStatus.previewed);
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
        ProductEvent.tradingOrderPreviewed,
        ProductEvent.tradingOrderConfirmed,
        ProductEvent.tradingOrderResolved,
      ]);
      expect(
        {for (final e in events.logged) ...e.$2.keys},
        {'side', 'origin', 'seconds_to_confirm', 'status'},
      );
    });
  });

  test('an order status this version does not know is never a success', () {
    expect(
      TradingOrder.fromJson({
        'id': 'o',
        'ticker': 'AAPL',
        'quotePrice': 1,
        'status': 'something_new',
      })?.status,
      TradingOrderStatus.unknown,
    );
  });

  group('connection', () {
    TradingNotifier build(FakeTradingRepository repo, Uri? callback) {
      final c = ProviderContainer(
        overrides: tradingOverrides(
          repository: repo,
          launcher: FakeLauncher(callback),
        ),
      );
      addTearDown(c.dispose);
      return c.read(tradingProvider.notifier);
    }

    test('links with the handle and loads the account', () async {
      final repo = FakeTradingRepository(
        connection: TradingConnectionStatus.notConnected,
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
      final repo = FakeTradingRepository(
        connection: TradingConnectionStatus.notConnected,
      )..linked = (status: 'error', reason: 'unexpected_scope');
      final n = build(repo, Uri.parse('porty://x?status=pending&handle=h1'));
      await n.connect();
      // ignore: invalid_use_of_protected_member
      final s = n.state;
      expect(s.error, 'unexpected_scope');
      expect(s.isConnected, isFalse);
    });

    test('closing the browser is not an error', () async {
      final repo = FakeTradingRepository(
        connection: TradingConnectionStatus.notConnected,
      );
      final n = build(repo, null);
      await n.connect();
      // ignore: invalid_use_of_protected_member
      expect(n.state.error, isNull);
    });
  });
}
