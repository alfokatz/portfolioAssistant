// La hoja de varias acciones (F2): orden, éxito parcial, paywall sin cortar
// la hoja y registro con inverso. Fakes a mano, sin red.
// Correr: flutter test test/features/assistant/providers/assistant_batch_test.dart
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/domain/entities/portfolio_summary.dart';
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
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/assistant/providers/assistant_provider.dart';
import 'package:portfolio_assistant/features/assistant/services/assistant_deps.dart';
import 'package:portfolio_assistant/features/assistant/states/assistant_state.dart';
import 'package:portfolio_assistant/features/notifications/data/notifications_repository.dart';
import 'package:portfolio_assistant/features/notifications/data/price_alerts_repository.dart';
import 'package:portfolio_assistant/features/notifications/domain/notification_preferences.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/goal_contribution.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/snaptrade/data/snaptrade_repository.dart';
import 'package:portfolio_assistant/features/snaptrade/providers/snaptrade_provider.dart';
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

import '../../goals/goal_contributions_fakes.dart';
import '../../subscription/paywall_test_harness.dart' show FakeProductEvents;
import '../fakes/assistant_fakes.dart';
import '../../../helpers/ai_consent_override.dart';

class _Unused {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected call: ${invocation.memberName}');
}

class _UnusedRevenueCat extends _Unused implements RevenueCatService {
  @override
  void Function() listenStoreTier(void Function(SubscriptionTier tier) _) =>
      () {};
}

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
  _Home(Ref ref, PortfolioSummary summary)
    : super(
        ref: ref,
        getPortfolioSummaryUseCase: _UnusedSummary(),
        getPortfolioHistoryUseCase: _UnusedHistory(),
        getBenchmarkComparisonUseCase: _UnusedBenchmark(),
        deletePositionsByTickerUseCase: _UnusedDeleteByTicker(),
        getClosedPositionsUseCase: _UnusedClosed(),
      ) {
    state = HomeState(summary: summary);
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

class _NotifRepo implements NotificationsRepository {
  NotificationPreferences saved = const NotificationPreferences();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<NotificationPreferences> loadPreferences() async => saved;

  @override
  Future<void> savePreferences(NotificationPreferences prefs) async =>
      saved = prefs;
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

/// SnapTrade que tira al cargar (el gate de `brokerConnect` lo lee).
class _ThrowingSnaptrade extends SnaptradeNotifier {
  _ThrowingSnaptrade() : super(_UnusedSnaptradeRepo(), _UnusedLauncher());

  @override
  Future<void> load() async => throw StateError('boom');
}

class _UnusedSnaptradeRepo extends _Unused implements SnaptradeRepository {}

class _UnusedLauncher extends _Unused implements SnaptradePortalLauncher {}

/// Cartera con [n] posiciones (T0, T1…).
PortfolioSummary _summaryWith(int n) => PortfolioSummary(
  totalValue: 150.0 * n,
  totalCostBasis: 100.0 * n,
  totalPnlAbsolute: 50.0 * n,
  totalPnlPercent: 50,
  valuations: [for (var i = 0; i < n; i++) valuation('T$i')],
);

class _Harness {
  _Harness({
    SubscriptionTier tier = SubscriptionTier.premium,
    int watched = 0,
    int held = 2,
    bool snaptradeThrows = false,
    SharedPreferences? prefs,
    this.goals,
    this.contributions,
    bool contributionsFlag = true,
  }) : watch = _WatchRepo(watched) {
    final subs = _Subscriptions(tier);
    final tracker = AiUsageTracker(repository: subs);
    container = ProviderContainer(
      overrides: [
        aiConsentOverride(),
        homeProvider.overrideWith(
          (ref) => home = _Home(ref, held == 2 ? heldSummary : _summaryWith(held)),
        ),
        notificationsRepositoryProvider.overrideWithValue(notif),
        if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
        if (snaptradeThrows)
          snaptradeProvider.overrideWith((ref) => _ThrowingSnaptrade()),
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
        if (goals != null) goalsProvider.overrideWith((ref) => goals!),
        if (contributions != null) ...[
          goalContributionsRepositoryProvider.overrideWithValue(contributions!),
          portyGoalContributionsEnabledProvider.overrideWith(
            (ref) async => contributionsFlag,
          ),
        ],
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
  final notif = _NotifRepo();
  final _WatchRepo watch;
  final activity = _ActivityRepo();
  final events = FakeProductEvents();
  final FakeGoals? goals;
  final FakeContributionsRepo? contributions;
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

    test('Free position cap counts the new tickers bought earlier in the same '
        'sheet (Home only refreshes at the end)', () async {
      // Free: 10 posiciones. Con 9, solo entra un ticker nuevo.
      h = _Harness(tier: SubscriptionTier.free, held: 9);
      h.notifier.registerBatch(
        ActionBatch(
          id: 'batch-1',
          surfaceId: 's1',
          turnId: 'turn-12345678',
          items: [
            for (final t in ['AAA', 'BBB', 'CCC', 'AAA2'])
              BatchItem(
                proposal: ActionProposal(
                  id: 'p-$t',
                  kind: ActionKind.buy,
                  ticker: t == 'AAA2' ? 'AAA' : t,
                ),
                line: BatchLine.requested,
              ),
          ],
        ),
      );
      ActionDraft buy(String id, String ticker) => ActionDraft(
        proposalId: id,
        kind: ActionKind.buy,
        ticker: ticker,
        shares: 1,
        price: 10,
        date: DateTime(2026, 9, 28),
      );

      await h.notifier.executeBatch('batch-1', [
        buy('p-AAA', 'AAA'),
        buy('p-BBB', 'BBB'),
        buy('p-CCC', 'CCC'),
        // Más de un ticker que ya compró en la hoja: no es una posición nueva.
        buy('p-AAA2', 'AAA'),
      ]);

      expect(_order, ['buy:AAA', 'buy:AAA']);
      expect(h.state.actionProgress('p-AAA').status, ActionProposalStatus.done);
      expect(h.state.actionProgress('p-AAA2').status, ActionProposalStatus.done);
      for (final id in ['p-BBB', 'p-CCC']) {
        expect(h.state.actionProgress(id).status, ActionProposalStatus.pending);
        expect(h.state.batchOf('s1')!.outcomes[id], isA<ActionNeedsPlan>());
      }
      expect(h.state.paywallReason, PaywallReason.positionLimit);
    });

    test('an exception in the plan gate fails that line, closes the sheet and '
        'leaves a receipt', () async {
      h = _Harness(snaptradeThrows: true);
      const connect = ActionDraft(
        proposalId: 'p-conn',
        kind: ActionKind.manage,
        ticker: '',
        manageOp: ManageOp.brokerConnect,
      );
      h.notifier.registerBatch(
        ActionBatch(
          id: 'batch-1',
          surfaceId: 's1',
          turnId: 'turn-12345678',
          items: [
            const BatchItem(
              proposal: ActionProposal(
                id: 'p-conn',
                kind: ActionKind.manage,
                ticker: '',
                manageOp: ManageOp.brokerConnect,
              ),
              line: BatchLine.requested,
            ),
            const BatchItem(
              proposal: ActionProposal(
                id: 'p-watch',
                kind: ActionKind.watch,
                ticker: 'QQQ',
              ),
              line: BatchLine.requested,
            ),
          ],
        ),
      );

      await h.notifier.executeBatch('batch-1', [connect, _watchDraft]);

      final batch = h.state.batchOf('s1')!;
      expect(batch.running, isFalse);
      expect(batch.sheetRan, isTrue);
      expect(batch.outcomes['p-conn'], isA<ActionFailed>());
      expect(h.state.actionProgress('p-conn').status, ActionProposalStatus.failed);
      // La hoja siguió con la otra línea.
      expect(h.state.actionProgress('p-watch').status, ActionProposalStatus.done);
    });

    test('a settings change leaves an inverse with the old values and the '
        'new ones as precondition', () async {
      SharedPreferences.setMockInitialValues({});
      h = _Harness(prefs: await SharedPreferences.getInstance());
      h.notifier.registerBatch(
        ActionBatch(
          id: 'batch-1',
          surfaceId: 's1',
          turnId: 'turn-12345678',
          items: const [
            BatchItem(
              proposal: ActionProposal(
                id: 'p-set',
                kind: ActionKind.manage,
                ticker: '',
                manageOp: ManageOp.settingsChange,
              ),
              line: BatchLine.requested,
            ),
          ],
        ),
      );

      await h.notifier.executeBatch('batch-1', [
        const ActionDraft(
          proposalId: 'p-set',
          kind: ActionKind.manage,
          ticker: '',
          manageOp: ManageOp.settingsChange,
          params: {
            'changes': {AppSettingKeys.earnings: false},
          },
        ),
      ]);

      expect(h.state.actionProgress('p-set').status, ActionProposalStatus.done);
      final undo = h.activity.saved.single.undo!;
      expect(undo['op'], UndoOp.restoreSettings.wire);
      expect(undo['changes'], {AppSettingKeys.earnings: true});
      expect(undo['expect'], {AppSettingKeys.earnings: false});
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

  group('add_contribution (B6)', () {
    ActionBatch contributionBatch() => ActionBatch(
      id: 'batch-1',
      surfaceId: 's1',
      turnId: 'turn-12345678',
      items: const [
        BatchItem(
          proposal: ActionProposal(
            id: 'p-contrib',
            kind: ActionKind.manage,
            ticker: '',
            manageOp: ManageOp.goalContribution,
          ),
          line: BatchLine.requested,
        ),
      ],
    );

    ActionDraft draft(Map<String, Object?> params) => ActionDraft(
      proposalId: 'p-contrib',
      kind: ActionKind.manage,
      ticker: '',
      manageOp: ManageOp.goalContribution,
      targetId: 'g1',
      targetLabel: 'Auto',
      params: params,
    );

    _Harness harness({bool flag = true}) => _Harness(
      goals: FakeGoals([contribGoal()]),
      contributions: FakeContributionsRepo(),
      contributionsFlag: flag,
    );

    test('only when the user confirms: it writes with the porty source, '
        'leaves the undo and logs the event without amounts', () async {
      h = harness();
      h.notifier.registerBatch(contributionBatch());
      // Registrar la tarjeta no escribe nada.
      expect(h.contributions!.adds, isEmpty);

      await h.notifier.executeBatch('batch-1', [
        draft({
          'amount': 200,
          'kind': 'outside',
          'date': '2026-12-05',
          'note': 'sueldo',
          'currency': 'USD',
        }),
      ]);

      expect(
        h.state.actionProgress('p-contrib').status,
        ActionProposalStatus.done,
      );
      final call = h.contributions!.adds.single;
      expect(call.goalId, 'g1');
      expect(call.amount, 200);
      expect(call.kind, GoalContributionKind.outside);
      expect(call.source, GoalContributionSource.porty);
      expect(call.on, DateTime(2026, 12, 5));
      expect(call.note, 'sueldo');
      expect(call.positionId, isNull);
      final saved = h.activity.saved.single;
      expect(saved.op, 'goal_contribution');
      expect(saved.labelKey, 'porty_action_goal_contribution');
      expect(saved.undo!['op'], UndoOp.deleteGoalContribution.wire);
      expect(saved.undo!['contribution_id'], 'new');
      expect(saved.undo!['goal_id'], 'g1');
      expect(saved.undo!['expect'], {'exists': true});
      // Sin montos ni nombre de la meta en lo que se guarda en el recibo.
      expect(saved.labelArgs.values.join(' '), isNot(contains('200')));
    });

    test('invested keeps its kind and without a date goes as today', () async {
      h = harness();
      h.notifier.registerBatch(contributionBatch());
      await h.notifier.executeBatch('batch-1', [
        draft({'amount': 50, 'kind': 'invested', 'currency': 'USD'}),
      ]);
      final call = h.contributions!.adds.single;
      expect(call.kind, GoalContributionKind.invested);
      expect(call.on, isNull);
      expect(call.note, isNull);
    });

    test('flag off: nothing is written, the card fails', () async {
      h = harness(flag: false);
      h.notifier.registerBatch(contributionBatch());
      await h.notifier.executeBatch('batch-1', [
        draft({'amount': 200, 'kind': 'outside', 'currency': 'USD'}),
      ]);
      expect(h.contributions!.adds, isEmpty);
      expect(
        h.state.actionProgress('p-contrib').status,
        ActionProposalStatus.failed,
      );
      expect(h.activity.saved, isEmpty);
    });

    test('a withdrawal bigger than the balance fails with its message and '
        'leaves no undo', () async {
      h = harness();
      h.contributions!.addFailure = const GoalContributionFailure(
        GoalContributionFailureType.insufficientSavings,
      );
      h.notifier.registerBatch(contributionBatch());
      await h.notifier.executeBatch('batch-1', [
        draft({'amount': -900, 'kind': 'outside', 'currency': 'USD'}),
      ]);
      final progress = h.state.actionProgress('p-contrib');
      expect(progress.status, ActionProposalStatus.failed);
      expect(
        progress.errorMessage,
        'Ese retiro es más de lo que tenés registrado afuera.',
      );
      expect(h.activity.saved, isEmpty);
      expect(h.events.of(ProductEvent.goalContribLogged), isEmpty);
    });

    test('goal_contrib_logged carries only source and kind, never an amount '
        'or a name', () async {
      h = harness();
      h.notifier.registerBatch(contributionBatch());
      await h.notifier.executeBatch('batch-1', [
        draft({
          'amount': 1234.5,
          'kind': 'invested',
          'note': 'bono',
          'currency': 'USD',
        }),
      ]);
      expect(h.events.of(ProductEvent.goalContribLogged), [
        {'source': 'porty', 'kind': 'invested'},
      ]);
      // Es de un chat, no de una pregunta de la sincronización.
      expect(h.events.of(ProductEvent.goalContribAskAnswered), isEmpty);
      final wire = h.events.logged.map((e) => '${e.$1.wire} ${e.$2}').join();
      expect(wire, isNot(contains('1234')));
      expect(wire, isNot(contains('Auto')));
      expect(wire, isNot(contains('bono')));
    });
  });
}
