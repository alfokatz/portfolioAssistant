// Un plan comprado fuera de la app (código de oferta canjeado en el App Store):
// RevenueCat arranca ya con la cuenta del usuario, y la app se entera sola.
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/domain/entities/subscription_status.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/repositories/subscription_repository.dart';
import 'package:portfolio_assistant/domain/subscription/ai_usage_tracker.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/services/revenue_cat_service.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session;

import 'paywall_test_harness.dart';

/// El plan del servidor: cambia a [to] después de [after] lecturas (el webhook).
class _Server implements SubscriptionRepository {
  _Server({this.from = SubscriptionTier.free, this.to, this.after = 1});

  final SubscriptionTier from;
  final SubscriptionTier? to;
  final int after;
  int reads = 0;

  @override
  Future<SubscriptionStatus> fetchStatus() async => SubscriptionStatus(
    tier: ++reads > after ? (to ?? from) : from,
    queriesUsed: 0,
    queriesLimit: 20,
    month: '2027-01',
  );

  @override
  Future<bool> consumeQuota(int weight) async => true;
}

class _SignedOut implements SupabaseAuthService {
  @override
  Session? get currentSession => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CustomerInfo _info(List<String> entitlements) {
  final active = {
    for (final id in entitlements)
      id: EntitlementInfo(id, true, true, '', '', 'p', false),
  };
  return CustomerInfo(
    EntitlementInfos(active, active),
    const {},
    const [],
    const [],
    const [],
    '',
    '',
    const {},
    '',
  );
}

void main() {
  group('identify', () {
    test(
      'starts the SDK with the account, never anonymous, only once',
      () async {
        final calls = <String>[];
        final service = RevenueCatService(
          configureSdk: (id) async {
            await Future<void>.delayed(Duration.zero);
            calls.add('configure:$id');
          },
          logInSdk: (id) async => calls.add('logIn:$id'),
        );
        expect(service.isConfigured, isFalse);

        // Dos seguidas (arranque y aviso de la sesión): no arranca dos veces.
        await Future.wait([service.identify('a'), service.identify('a')]);
        await service.identify('b');

        expect(calls, ['configure:a', 'logIn:a', 'logIn:b']);
        expect(service.isConfigured, isTrue);
      },
    );

    test('a failed start can be retried', () async {
      var attempts = 0;
      final service = RevenueCatService(
        configureSdk: (_) async {
          if (++attempts == 1) throw Exception('boom');
        },
      );
      await expectLater(service.identify('a'), throwsException);
      await service.identify('a');
      expect(attempts, 2);
      expect(service.isConfigured, isTrue);
    });
  });

  group('plan bought outside the app', () {
    late CustomerInfoUpdateListener notify;
    var removed = 0;

    SubscriptionNotifier build(_Server server, {SupabaseAuthService? auth}) =>
        SubscriptionNotifier(
          tracker: AiUsageTracker(repository: server),
          authService: auth ?? FakeSession(),
          revenueCat: RevenueCatService(
            addListener: (l) => notify = l,
            removeListener: (_) => removed++,
          ),
        );

    test('Gold from the store: re-reads until the server has it', () {
      fakeAsync((async) {
        final server = _Server(to: SubscriptionTier.gold, after: 2);
        final notifier = build(server);
        notify(_info(['gold', 'premium']));
        notify(_info(['gold', 'premium'])); // repetido: no se duplica
        async.elapse(const Duration(seconds: 20));

        expect(notifier.state.tier, SubscriptionTier.gold);
        expect(server.reads, 3);
        notifier.dispose();
      });
    });

    test('the server rules: the store alone never unlocks the plan', () {
      fakeAsync((async) {
        final notifier = build(_Server());
        notify(_info(['gold']));
        async.elapse(const Duration(seconds: 20));
        expect(notifier.state.tier, SubscriptionTier.free);
        notifier.dispose();
      });
    });

    test('same or lower plan, no plan, or no session: no extra reads', () {
      fakeAsync((async) {
        final gold = _Server(from: SubscriptionTier.gold);
        final a = build(gold);
        notify(_info(['gold']));
        notify(_info(['premium']));
        notify(_info([]));
        async.elapse(const Duration(seconds: 20));
        expect(gold.reads, 1);
        a.dispose();

        final out = _Server(to: SubscriptionTier.gold);
        final b = build(out, auth: _SignedOut());
        notify(_info(['gold']));
        async.elapse(const Duration(seconds: 20));
        expect(out.reads, 0);
        b.dispose();
      });
    });

    test('closing it mid-way stops listening and does not break', () {
      fakeAsync((async) {
        removed = 0;
        final server = _Server();
        final notifier = build(server);
        notify(_info(['gold']));
        async.elapse(const Duration(milliseconds: 600));
        notifier.dispose();
        async.elapse(const Duration(seconds: 20));
        expect(removed, 1);
        expect(server.reads, 2);
      });
    });
  });
}
