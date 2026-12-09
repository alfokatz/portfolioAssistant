// La hoja de varias acciones (F2): orden, éxito parcial, paywall sin cortar
// la hoja y registro con inverso. Fakes a mano, sin red.
// Correr: flutter test test/features/assistant/providers/assistant_batch_test.dart
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/entities/subscription_status.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/repositories/position_repository.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/repositories/subscription_repository.dart';
import 'package:portfolio_assistant/domain/subscription/ai_usage_tracker.dart';
import 'package:portfolio_assistant/domain/use_cases/add_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/delete_positions_by_ticker_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_benchmark_comparison_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_closed_positions_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_portfolio_history_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_portfolio_summary_use_case.dart';
import 'package:portfolio_assistant/features/assistant/models/action_batch.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/providers/assistant_provider.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_deps.dart';
import 'package:portfolio_assistant/features/assistant/states/assistant_state.dart';
import 'package:portfolio_assistant/features/notifications/data/price_alerts_repository.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/revenue_cat_provider.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/services/revenue_cat_service.dart';
import 'package:portfolio_assistant/features/watchlist/data/watchlist_repository.dart';
import 'package:portfolio_assistant/features/watchlist/domain/watchlist_item.dart';
import 'package:portfolio_assistant/features/watchlist/providers/watchlist_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/home/states/home_state.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../subscription/paywall_test_harness.dart' show FakeProductEvents;
import '../fakes/assistant_fakes.dart';

class _Unused {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected call: ${invocation.memberName}');
}

class _UnusedRevenueCat extends _Unused implements RevenueCatService {}

class _UnusedSummary extends _Unused implements GetPortfolioSummaryUseCase {}

class _UnusedHistory extends _Unused implements GetPortfolioHistoryUseCase {}

class _UnusedBenchmark extends _Unused
    implements GetBenchmarkComparisonUseCase {}

class _UnusedDeleteByTicker extends _Unused
    implements DeletePositionsByTickerUseCase {}

class _UnusedClosed extends _Unused implements GetClosedPositionsUseCase {}

class _UnusedPositions extends _Unused implements PositionRepository {}

class _Subscriptions implements SubscriptionRepository {
  _Subscriptions(this.tier);

  final SubscriptionTier tier;

  @override
  Future<SubscriptionStatus> fetchStatus() async => SubscriptionStatus(
    tier: tier,
    queriesUsed: 0,
    queriesLimit: 500,
    month: '2026-10',
  );

  @override
  Future<bool> consumeQuota(int weight) async => true;
}

class _Session implements SupabaseAuthService {
  @override
  Session? get currentSession => Session(
    accessToken: 'token',
    tokenType: 'bearer',
    user: const User(
      id: 'user',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Home extends HomeProvider {
  _Home(Ref ref)
    : super(
        ref: ref,
        getPortfolioSummaryUseCase: _UnusedSummary(),
        getPortfolioHistoryUseCase: _UnusedHistory(),
        getBenchmarkComparisonUseCase: _UnusedBenchmark(),
        deletePositionsByTickerUseCase: _UnusedDeleteByTicker(),
        getClosedPositionsUseCase: _UnusedClosed(),
      ) {
    state = HomeState(summary: heldSummary);
  }

  int refreshes = 0;

  @override
  Future<void> refresh({bool silent = false}) async => refreshes++;
}

/// Anota el orden en que se ejecutó cada cosa.
final _order = <String>[];

class _Add extends AddPositionUseCase {
  _Add() : super(repository: _UnusedPositions());

  @override
  Future<Either<HttpError, Position>> call({
    required AddPositionParams params,
  }) async {
    _order.add('buy:${params.ticker}');
    return Right(
      Position(
        id: 'lot-1',
        ticker: params.ticker,
        quantity: params.quantity,
        purchasePrice: params.purchasePrice,
        purchaseDate: params.purchaseDate,
      ),
    );
  }
}

class _AlertRepo implements PriceAlertsRepository {
  bool fail = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<PriceAlert>> list() async => const [];

  @override
  Future<PriceAlert> create(PriceAlertDraft draft) async {
    _order.add('alert:${draft.symbol}');
    if (fail) throw const PriceAlertInvalid();
    return PriceAlert(
      id: 'alert-1',
      symbol: draft.symbol,
      condition: draft.condition,
      target: draft.target,
      status: PriceAlertStatus.active,
      createdAt: DateTime(2026, 10, 1),
    );
  }
}

class _WatchRepo implements WatchlistRepository {
  _WatchRepo(int preloaded) {
    for (var i = 0; i < preloaded; i++) {
      items.add(
        WatchlistItem(id: 'w$i', symbol: 'W$i', createdAt: DateTime(2026, 10)),
      );
    }
  }

  final items = <WatchlistItem>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<WatchlistItem>> list() async => List.of(items);

  @override
  Future<WatchlistItem> add(String symbol, {double? price}) async {
    _order.add('watch:$symbol');
    final item = WatchlistItem(
      id: 'w${items.length}',
      symbol: symbol,
      createdAt: DateTime(2026, 10, 22),
    );
    items.add(item);
    return item;
  }
}

class _Quotes implements QuoteRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<Either<HttpError, double>> getCurrentPrice(String t) async =>
      const Right(90);

  @override
  Future<Either<HttpError, List<PriceCandle>>> getHistoricalDaily(
    String t,
  ) async => const Right([]);
}

/// `porty_actions` en memoria.
class _ActivityRepo implements PortyActivityRepository {
  final saved = <PortyActionDraft>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<PortyActionRecord> insert(PortyActionDraft draft) async {
    saved.add(draft);
    return PortyActionRecord(
      id: 'rec-${saved.length}',
      proposalId: draft.proposalId,
      kind: draft.kind,
      op: draft.op,
      labelKey: draft.labelKey,
      labelArgs: draft.labelArgs,
      undo: draft.undo,
      undoUntil: draft.undoUntil,
      batchId: draft.batchId,
      createdAt: DateTime(2026, 10, 1),
    );
  }
}

class _Harness {
  _Harness({
    SubscriptionTier tier = SubscriptionTier.premium,
    int watched = 0,
  }) : watch = _WatchRepo(watched) {
    final subs = _Subscriptions(tier);
    final tracker = AiUsageTracker(repository: subs);
    container = ProviderContainer(
      overrides: [
        homeProvider.overrideWith((ref) => home = _Home(ref)),
        aiUsageTrackerProvider.overrideWithValue(tracker),
        revenueCatServiceProvider.overrideWithValue(_UnusedRevenueCat()),
        subscriptionProvider.overrideWith(
          (ref) => SubscriptionNotifier(
            tracker: tracker,
            authService: _Session(),
            revenueCat: _UnusedRevenueCat(),
          ),
        ),
        addPositionUseCaseProvider.overrideWithValue(add),
        priceAlertsRepositoryProvider.overrideWithValue(alerts),
        watchlistProvider.overrideWith(
          (ref) => WatchlistNotifier(watch, () => _Quotes()),
        ),
        portyActionBatchEnabledProvider.overrideWith((_) async => true),
        portyActivityRepositoryProvider.overrideWithValue(activity),
        productEventsProvider.overrideWithValue(events),
        assistantDepsProvider.overrideWithValue(
          AssistantDeps(
            createService: () => throw StateError('no model in these tests'),
            createData: () => fakeDataSources(),
          ),
        ),
      ],
    );
    container.listen(assistantProvider(args), (_, _) {});
    container.read(homeProvider);
    _order.clear();
  }

  static const args = AssistantArgs();
  final add = _Add();
  final alerts = _AlertRepo();
  final _WatchRepo watch;
  final activity = _ActivityRepo();
  final events = FakeProductEvents();
  late _Home home;
  late final ProviderContainer container;

  AssistantProvider get notifier =>
      container.read(assistantProvider(args).notifier);
  AssistantState get state => container.read(assistantProvider(args));

  void dispose() => container.dispose();
}

ActionBatch _batch() => ActionBatch(
  id: 'batch-1',
  surfaceId: 's1',
  turnId: 'turn-12345678',
  items: const [
    BatchItem(
      proposal: ActionProposal(
        id: 'p-buy',
        kind: ActionKind.buy,
        ticker: 'VOO',
      ),
      line: BatchLine.requested,
    ),
    BatchItem(
      proposal: ActionProposal(
        id: 'p-alert',
        kind: ActionKind.alert,
        ticker: 'MELI',
      ),
      line: BatchLine.requested,
    ),
    BatchItem(
      proposal: ActionProposal(
        id: 'p-watch',
        kind: ActionKind.watch,
        ticker: 'QQQ',
      ),
      line: BatchLine.idea,
    ),
  ],
);

final _buyDraft = ActionDraft(
  proposalId: 'p-buy',
  kind: ActionKind.buy,
  ticker: 'VOO',
  shares: 3,
  price: 520,
  date: DateTime(2026, 9, 28),
);
const _alertDraft = ActionDraft(
  proposalId: 'p-alert',
  kind: ActionKind.alert,
  ticker: 'MELI',
  alertCondition: 'above',
  alertTarget: 2000,
  price: 1700,
);
const _watchDraft = ActionDraft(
  proposalId: 'p-watch',
  kind: ActionKind.watch,
  ticker: 'QQQ',
);

void main() {
  late _Harness h;
  tearDown(() => h.dispose());

  group('AssistantProvider.executeBatch', () {
    test('runs one by one in the order Porty proposed, whatever the order '
        'of the drafts', () async {
      h = _Harness();
      h.notifier.registerBatch(_batch());

      await h.notifier.executeBatch('batch-1', [
        _watchDraft,
        _alertDraft,
        _buyDraft,
      ]);

      expect(_order, ['buy:VOO', 'alert:MELI', 'watch:QQQ']);
      for (final id in ['p-buy', 'p-alert', 'p-watch']) {
        expect(h.state.actionProgress(id).status, ActionProposalStatus.done);
      }
      final batch = h.state.batchOf('s1')!;
      expect(batch.sheetRan, isTrue);
      expect(batch.running, isFalse);
      // La Home se refresca una sola vez, al final.
      expect(h.home.refreshes, 1);
      // Cada una se registra con el lote y su inverso.
      expect(h.activity.saved.map((d) => d.batchId).toSet(), {'batch-1'});
      final buy = h.activity.saved.first;
      expect(buy.undo!['op'], UndoOp.deletePosition.wire);
      expect(buy.undo!['position_id'], 'lot-1');
      expect(h.activity.saved[1].undo!['op'], UndoOp.deleteAlert.wire);
      expect(h.activity.saved[2].undo!['op'], UndoOp.unwatch.wire);
      expect(
        h.events.of(ProductEvent.assistantProposalResult).single,
        {'n': 3, 'approved': 3, 'failed': 0, 'cancelled': 0},
      );
    });

    test('a failure does not undo what went well: the rest keeps going and '
        'each line has its own state', () async {
      h = _Harness();
      h.alerts.fail = true;
      h.notifier.registerBatch(_batch());

      await h.notifier.executeBatch('batch-1', [
        _buyDraft,
        _alertDraft,
        _watchDraft,
      ]);

      expect(_order, ['buy:VOO', 'alert:MELI', 'watch:QQQ']);
      expect(h.state.actionProgress('p-buy').status, ActionProposalStatus.done);
      expect(
        h.state.actionProgress('p-alert').status,
        ActionProposalStatus.failed,
      );
      expect(
        h.state.actionProgress('p-watch').status,
        ActionProposalStatus.done,
      );
      final outcomes = h.state.batchOf('s1')!.outcomes;
      expect(outcomes['p-buy'], isA<ActionDone>());
      expect(outcomes['p-alert'], isA<ActionFailed>());
      // Lo hecho queda registrado (se puede deshacer); lo fallido, no.
      expect(h.activity.saved.map((d) => d.proposalId), ['p-buy', 'p-watch']);
    });

    test('a line that needs another plan stays pending and the paywall opens '
        'once, when the sheet ends', () async {
      h = _Harness(tier: SubscriptionTier.free, watched: 3);
      h.notifier.registerBatch(_batch());

      await h.notifier.executeBatch('batch-1', [
        _watchDraft,
        _buyDraft,
        _alertDraft,
      ]);

      // La hoja no se cortó: las otras dos se hicieron.
      expect(_order, ['buy:VOO', 'alert:MELI']);
      expect(
        h.state.actionProgress('p-watch').status,
        ActionProposalStatus.pending,
      );
      expect(h.state.batchOf('s1')!.outcomes['p-watch'], isA<ActionNeedsPlan>());
      expect(h.state.paywallReason, PaywallReason.watchlistLimit);
    });

    test('a second tap while it runs does nothing', () async {
      h = _Harness();
      h.notifier.registerBatch(_batch());

      final first = h.notifier.executeBatch('batch-1', [_buyDraft]);
      expect(
        h.state.actionProgress('p-buy').status,
        ActionProposalStatus.saving,
      );
      final second = h.notifier.executeBatch('batch-1', [_buyDraft]);
      await Future.wait([first, second]);

      expect(_order, ['buy:VOO']);
    });
  });
}
