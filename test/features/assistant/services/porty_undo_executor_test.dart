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
import 'package:portfolio_assistant/features/notifications/data/price_alerts_repository.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/infraestructure/repositories/position_repository_impl.dart';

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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<PriceAlert>> list() async => List.of(alerts);

  @override
  Future<void> setActive(String id, {required bool active}) async =>
      activeCalls[id] = active;

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    alerts.removeWhere((a) => a.id == id);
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
  late ProviderContainer container;
  late _Positions positions;
  late _Delete delete;
  late _AlertRepo alerts;

  PortyUndoExecutor executor({PriceAlertStatus alert = PriceAlertStatus.paused}) {
    positions = _Positions();
    delete = _Delete();
    alerts = _AlertRepo(alert);
    container = ProviderContainer(
      overrides: [
        positionRepositoryProvider.overrideWithValue(positions),
        deletePositionUseCaseProvider.overrideWithValue(delete),
        priceAlertsRepositoryProvider.overrideWithValue(alerts),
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
