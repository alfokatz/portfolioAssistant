// Deshacer una acción de Porty: la precondición (`expect`) se mira ANTES de
// escribir; si lo que Porty cambió ya cambió, no se toca nada.
// Correr: flutter test test/features/assistant/services/porty_undo_executor_test.dart
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/repositories/position_repository.dart';
import 'package:portfolio_assistant/domain/use_cases/delete_position_use_case.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_undo_executor.dart';
import 'package:portfolio_assistant/features/assistant/models/manage_action.dart';
import 'package:portfolio_assistant/features/notifications/data/notifications_repository.dart';
import 'package:portfolio_assistant/features/notifications/data/price_alerts_repository.dart';
import 'package:portfolio_assistant/features/notifications/domain/notification_preferences.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/infraestructure/managers/preferences_manager_impl.dart';
import 'package:portfolio_assistant/infraestructure/repositories/position_repository_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Positions implements PositionRepository {
  Position? position = Position(
    id: 'lot-1',
    ticker: 'VOO',
    quantity: 3,
    purchasePrice: 520,
    purchaseDate: DateTime(2026, 9, 28),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<Either<HttpError, Position>> getPositionById(String id) async =>
      position == null
          ? Left(HttpError(code: 'position_not_found'))
          : Right(position!);
}

class _Delete extends DeletePositionUseCase {
  _Delete() : super(repository: _Positions());

  final calls = <String>[];

  @override
  Future<Either<HttpError, void>> call({required String params}) async {
    calls.add(params);
    return const Right(null);
  }
}

class _AlertRepo implements PriceAlertsRepository {
  _AlertRepo(PriceAlertStatus status) {
    alerts.add(
      PriceAlert(
        id: 'a1',
        symbol: 'MELI',
        condition: PriceAlertCondition.above,
        target: 2000,
        status: status,
        createdAt: DateTime(2026, 10, 1),
      ),
    );
  }

  final alerts = <PriceAlert>[];
  final activeCalls = <String, bool>{};
  final deleted = <String>[];
  final created = <PriceAlertDraft>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<PriceAlert>> list() async => List.of(alerts);

  @override
  Future<void> setActive(String id, {required bool active}) async =>
      activeCalls[id] = active;

  @override
  Future<PriceAlert> create(PriceAlertDraft draft) async {
    created.add(draft);
    final alert = PriceAlert(
      id: 'new-${created.length}',
      symbol: draft.symbol,
      condition: draft.condition,
      target: draft.target,
      status: PriceAlertStatus.active,
      repeatDaily: draft.repeatDaily,
      createdAt: DateTime(2026, 10, 2),
    );
    alerts.add(alert);
    return alert;
  }

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    alerts.removeWhere((a) => a.id == id);
  }
}

class _NotifRepo implements NotificationsRepository {
  NotificationPreferences saved = const NotificationPreferences();
  var writes = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<NotificationPreferences> loadPreferences() async => saved;

  @override
  Future<void> savePreferences(NotificationPreferences prefs) async {
    writes++;
    saved = prefs;
  }
}

PortyActionRecord _record(ActionUndo undo) => PortyActionRecord(
  id: 'rec',
  proposalId: 'p',
  kind: PortyActionKind.buy,
  labelKey: 'porty_action_buy',
  createdAt: DateTime(2026, 10, 1),
  undo: undo.toJson(),
  undoUntil: DateTime(2099),
);

void main() {
  // SharedPreferences.getInstance necesita el binding; en CI no hay otro test
  // que lo inicialice antes en este isolate.
  TestWidgetsFlutterBinding.ensureInitialized();
  // Antes de cada test (no solo dentro de executor()): los de settings piden
  // SharedPreferences.getInstance() antes de llamar a executor(), y con
  // --total-shards pueden ser los primeros del isolate.
  setUp(() => SharedPreferences.setMockInitialValues({}));
  late ProviderContainer container;
  late _Positions positions;
  late _Delete delete;
  late _AlertRepo alerts;
  late _NotifRepo notif;

  PortyUndoExecutor executor({
    PriceAlertStatus alert = PriceAlertStatus.paused,
    SharedPreferences? prefs,
  }) {
    SharedPreferences.setMockInitialValues({});
    notif = _NotifRepo();
    positions = _Positions();
    delete = _Delete();
    alerts = _AlertRepo(alert);
    container = ProviderContainer(
      overrides: [
        positionRepositoryProvider.overrideWithValue(positions),
        deletePositionUseCaseProvider.overrideWithValue(delete),
        priceAlertsRepositoryProvider.overrideWithValue(alerts),
        notificationsRepositoryProvider.overrideWithValue(notif),
        if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);
    return container.read(portyUndoProvider) as PortyUndoExecutor;
  }

  const buyUndo = ActionUndo(
    op: UndoOp.deletePosition,
    args: {'position_id': 'lot-1'},
    expect: {'ticker': 'VOO', 'quantity': 3, 'purchase_price': 520.0},
  );

  group('PortyUndoExecutor', () {
    test('a buy is undone by deleting the lot when it did not change', () async {
      final undoer = executor();
      expect(await undoer.undo(_record(buyUndo)), PortyUndoResult.done);
      expect(delete.calls, ['lot-1']);
    });

    test('the lot changed since: nothing is written', () async {
      final undoer = executor();
      positions.position = Position(
        id: 'lot-1',
        ticker: 'VOO',
        quantity: 2, // el usuario lo editó
        purchasePrice: 520,
        purchaseDate: DateTime(2026, 9, 28),
      );
      expect(await undoer.undo(_record(buyUndo)), PortyUndoResult.changed);
      expect(delete.calls, isEmpty);
    });

    test('the lot is gone: it already changed, nothing to write', () async {
      final undoer = executor();
      positions.position = null;
      expect(await undoer.undo(_record(buyUndo)), PortyUndoResult.changed);
      expect(delete.calls, isEmpty);
    });

    test('an alert Porty paused goes back to active only if still paused',
        () async {
      const undo = ActionUndo(
        op: UndoOp.setAlertStatus,
        args: {'alert_id': 'a1', 'active': true},
        expect: {'exists': true, 'active': false},
      );
      final undoer = executor(alert: PriceAlertStatus.paused);
      expect(await undoer.undo(_record(undo)), PortyUndoResult.done);
      expect(alerts.activeCalls, {'a1': true});
    });

    test('the user reactivated the alert meanwhile: no write', () async {
      const undo = ActionUndo(
        op: UndoOp.setAlertStatus,
        args: {'alert_id': 'a1', 'active': true},
        expect: {'exists': true, 'active': false},
      );
      final undoer = executor(alert: PriceAlertStatus.active);
      expect(await undoer.undo(_record(undo)), PortyUndoResult.changed);
      expect(alerts.activeCalls, isEmpty);
    });

    test('an alert the user already deleted: changed, not failed', () async {
      const undo = ActionUndo(
        op: UndoOp.deleteAlert,
        args: {'alert_id': 'zzz'},
        expect: {'exists': true},
      );
      final undoer = executor();
      expect(await undoer.undo(_record(undo)), PortyUndoResult.changed);
      expect(alerts.deleted, isEmpty);
    });

    test('restoring a deleted alert does not duplicate one that already '
        'exists', () async {
      const undo = ActionUndo(
        op: UndoOp.restoreAlert,
        args: {
          'alert': {
            'symbol': 'MELI',
            'condition': 'above',
            'target': 2000.0,
            'repeat_daily': false,
            'active': true,
          },
        },
      );
      // En el repo ya hay una MELI sube a 2000.
      final undoer = executor(alert: PriceAlertStatus.active);
      expect(await undoer.undo(_record(undo)), PortyUndoResult.changed);
      expect(alerts.created, isEmpty);
    });

    test('restoring a deleted alert recreates it when there is none like it',
        () async {
      const undo = ActionUndo(
        op: UndoOp.restoreAlert,
        args: {
          'alert': {
            'symbol': 'MELI',
            'condition': 'below',
            'target': 1500.0,
            'repeat_daily': false,
            'active': true,
          },
        },
      );
      final undoer = executor(alert: PriceAlertStatus.active);
      expect(await undoer.undo(_record(undo)), PortyUndoResult.done);
      expect(alerts.created.single.target, 1500);
    });

    test('settings: the values Porty set are restored if they are still '
        'those', () async {
      final undoer = executor(prefs: await SharedPreferences.getInstance());
      // Porty apagó "earnings"; quedó apagado.
      notif.saved = const NotificationPreferences(earnings: false);
      const undo = ActionUndo(
        op: UndoOp.restoreSettings,
        args: {
          'changes': {AppSettingKeys.earnings: true},
        },
        expect: {AppSettingKeys.earnings: false},
      );
      expect(await undoer.undo(_record(undo)), PortyUndoResult.done);
      expect(notif.saved.earnings, isTrue);
    });

    test('settings: the user changed them since: nothing is written',
        () async {
      final undoer = executor(prefs: await SharedPreferences.getInstance());
      // Porty lo apagó, pero el usuario lo volvió a prender.
      notif.saved = const NotificationPreferences(earnings: true);
      const undo = ActionUndo(
        op: UndoOp.restoreSettings,
        args: {
          'changes': {AppSettingKeys.earnings: true, AppSettingKeys.bigMoves: false},
        },
        expect: {AppSettingKeys.earnings: false},
      );
      expect(await undoer.undo(_record(undo)), PortyUndoResult.changed);
      expect(notif.writes, 0);
    });

    test('an inverse it does not understand is a failure, never a write',
        () async {
      final undoer = executor();
      final record = PortyActionRecord(
        id: 'rec',
        proposalId: 'p',
        kind: PortyActionKind.buy,
        labelKey: 'porty_action_buy',
        createdAt: DateTime(2026, 10, 1),
        undo: const {'v': 9, 'op': 'delete_position'},
      );
      expect(await undoer.undo(record), PortyUndoResult.failed);
      expect(delete.calls, isEmpty);
    });
  });
}
