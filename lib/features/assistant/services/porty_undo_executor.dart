import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/position.dart';
import 'package:portfolio_assistant/domain/use_cases/delete_position_use_case.dart';
import 'package:portfolio_assistant/features/allocation/domain/allocation_plan.dart';
import 'package:portfolio_assistant/features/allocation/providers/allocation_provider.dart';
import 'package:portfolio_assistant/features/assistant/models/action_undo.dart';
import 'package:portfolio_assistant/features/assistant/services/app_settings_gateway.dart';
import 'package:portfolio_assistant/features/goals/data/goal_contributions_repository.dart';
import 'package:portfolio_assistant/features/goals/domain/user_goal.dart';
import 'package:portfolio_assistant/features/goals/providers/goal_contributions_provider.dart';
import 'package:portfolio_assistant/features/goals/providers/goals_provider.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_watch_provider.dart';
import 'package:portfolio_assistant/features/watchlist/domain/watchlist_item.dart';
import 'package:portfolio_assistant/features/watchlist/providers/watchlist_provider.dart';
import 'package:portfolio_assistant/infraestructure/repositories/position_repository_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';

/// Ejecuta el inverso de una acción de Porty (`porty_actions.undo`), con los
/// mismos notifiers que la ejecutaron.
///
/// La regla de oro: **antes de escribir, se mira la precondición**
/// (`undo.expect`). Si lo que Porty cambió ya cambió de nuevo (el usuario
/// editó la alerta, vendió parte del lote…), no se escribe nada y se
/// devuelve [PortyUndoResult.changed]: deshacer nunca pisa un cambio
/// posterior del usuario. Nunca tira: una falla es [PortyUndoResult.failed].
class PortyUndoExecutor implements PortyActionUndoer {
  PortyUndoExecutor(this._ref);

  final Ref _ref;

  @override
  Future<PortyUndoResult> undo(PortyActionRecord record) async {
    final inverse = ActionUndo.fromJson(record.undo);
    if (inverse == null) return PortyUndoResult.failed;
    try {
      return switch (inverse.op) {
        UndoOp.deletePosition => await _deletePosition(inverse),
        UndoOp.deleteAlert => await _deleteAlert(inverse),
        UndoOp.setAlertStatus => await _setAlertStatus(inverse),
        UndoOp.restoreAlert => await _restoreAlert(inverse),
        UndoOp.watch => await _watch(inverse),
        UndoOp.unwatch => await _unwatch(inverse),
        UndoOp.setWatchNotify => await _setWatchNotify(inverse),
        UndoOp.restoreGoal => await _restoreGoal(inverse),
        UndoOp.restoreAllocation => await _restoreAllocation(inverse),
        UndoOp.restoreSettings => await _restoreSettings(inverse),
        UndoOp.deleteSchedule => await _deleteSchedule(inverse),
        UndoOp.setScheduleStatus => await _setScheduleStatus(inverse),
        UndoOp.deleteWatch => await _deleteWatch(inverse),
        UndoOp.restoreWatch => await _restoreWatch(inverse),
        UndoOp.deleteGoalContribution => await _deleteGoalContribution(inverse),
      };
    } on Object {
      return PortyUndoResult.failed;
    }
  }

  // ---------------------------------------------------------------- compra

  Future<PortyUndoResult> _deletePosition(ActionUndo u) async {
    final id = u.args['position_id'];
    if (id is! String) return PortyUndoResult.failed;
    final found = await _ref.read(positionRepositoryProvider).getPositionById(id);
    final Position? position = found.fold((_) => null, (p) => p);
    if (position == null) {
      // Sin el lote: o ya lo borró él (cambió) o no pudimos mirar (falla).
      return found.fold(
            (e) => e.code == 'position_not_found',
            (_) => false,
          )
          ? PortyUndoResult.changed
          : PortyUndoResult.failed;
    }
    if (!u.expectationMet({
      'ticker': position.ticker,
      'quantity': position.quantity,
      'purchase_price': position.purchasePrice,
    })) {
      return PortyUndoResult.changed;
    }
    final deleted = await _ref
        .read(deletePositionUseCaseProvider)
        .call(params: id);
    if (deleted.isLeft()) return PortyUndoResult.failed;
    await _refreshHome();
    return PortyUndoResult.done;
  }

  // --------------------------------------------------------------- alertas

  Future<PriceAlert?> _alert(String? id) async {
    final notifier = _ref.read(priceAlertsProvider.notifier);
    await notifier.load();
    if (id == null) return null;
    return _ref
        .read(priceAlertsProvider)
        .alerts
        .where((a) => a.id == id)
        .firstOrNull;
  }

  Future<PortyUndoResult> _deleteAlert(ActionUndo u) async {
    final alert = await _alert(u.args['alert_id'] as String?);
    if (!u.expectationMet({'exists': alert != null})) {
      return PortyUndoResult.changed;
    }
    await _ref.read(priceAlertsProvider.notifier).delete(alert!);
    return PortyUndoResult.done;
  }

  Future<PortyUndoResult> _setAlertStatus(ActionUndo u) async {
    final alert = await _alert(u.args['alert_id'] as String?);
    if (alert == null ||
        !u.expectationMet({
          'exists': true,
          'active': alert.status == PriceAlertStatus.active,
        })) {
      return PortyUndoResult.changed;
    }
    await _ref
        .read(priceAlertsProvider.notifier)
        .setActive(alert, active: u.args['active'] == true);
    return PortyUndoResult.done;
  }

  Future<PortyUndoResult> _restoreAlert(ActionUndo u) async {
    final raw = u.args['alert'];
    if (raw is! Map) return PortyUndoResult.failed;
    final symbol = raw['symbol'];
    final target = raw['target'];
    if (symbol is! String || target is! num) return PortyUndoResult.failed;
    final notifier = _ref.read(priceAlertsProvider.notifier);
    // Si ya hay una igual (la volvió a crear el usuario, o se deshizo dos
    // veces), no se duplica.
    await notifier.load();
    final condition = PriceAlertCondition.parse(raw['condition']);
    final duplicate = _ref
        .read(priceAlertsProvider)
        .alerts
        .any(
          (a) =>
              a.symbol.toUpperCase() == symbol.toUpperCase() &&
              a.condition == condition &&
              (a.target - target.toDouble()).abs() <= 1e-6 &&
              a.repeatDaily == (raw['repeat_daily'] == true) &&
              a.status != PriceAlertStatus.triggered,
        );
    if (duplicate) return PortyUndoResult.changed;
    final created = await notifier.create(
      PriceAlertDraft(
        symbol: symbol,
        condition: condition,
        target: target.toDouble(),
        referencePrice: (raw['reference_price'] as num?)?.toDouble(),
        repeatDaily: raw['repeat_daily'] == true,
        source: 'porty',
      ),
    );
    // Si estaba pausada, vuelve pausada.
    if (raw['active'] == false) {
      await notifier.setActive(created, active: false);
    }
    return PortyUndoResult.done;
  }

  // ----------------------------------------------------------- seguimiento

  Future<WatchlistItem?> _watched(String? ticker) async {
    final notifier = _ref.read(watchlistProvider.notifier);
    if (!_ref.read(watchlistProvider).loaded) await notifier.load();
    if (ticker == null) return null;
    final symbol = ticker.trim().toUpperCase();
    return _ref
        .read(watchlistProvider)
        .items
        .where((i) => i.symbol == symbol)
        .firstOrNull;
  }

  Future<PortyUndoResult> _watch(ActionUndo u) async {
    final ticker = u.args['ticker'] as String?;
    final item = await _watched(ticker);
    if (ticker == null || !u.expectationMet({'present': item != null})) {
      return PortyUndoResult.changed;
    }
    final notifier = _ref.read(watchlistProvider.notifier);
    final added = await notifier.add(ticker);
    if (u.args['notify'] == false) await notifier.setNotify(added, false);
    return PortyUndoResult.done;
  }

  Future<PortyUndoResult> _unwatch(ActionUndo u) async {
    final item = await _watched(u.args['ticker'] as String?);
    if (item == null ||
        !u.expectationMet({'present': true, 'notify': item.notify})) {
      return PortyUndoResult.changed;
    }
    await _ref.read(watchlistProvider.notifier).remove(item);
    return PortyUndoResult.done;
  }

  Future<PortyUndoResult> _setWatchNotify(ActionUndo u) async {
    final item = await _watched(u.args['ticker'] as String?);
    if (item == null ||
        !u.expectationMet({'present': true, 'notify': item.notify})) {
      return PortyUndoResult.changed;
    }
    await _ref
        .read(watchlistProvider.notifier)
        .setNotify(item, u.args['notify'] != false);
    return PortyUndoResult.done;
  }

  // ----------------------------------------------------------------- metas

  Future<PortyUndoResult> _restoreGoal(ActionUndo u) async {
    final goals = _ref.read(goalsProvider.notifier);
    await goals.ensureLoaded();
    final id = u.args['goal_id'] as String?;
    final goal = id == null ? null : _ref.read(goalsProvider).byId(id);
    if (goal == null ||
        !u.expectationMet({
          'exists': true,
          'status': goal.status.storageValue,
          'linked_tickers': ([...goal.linkedTickers]..sort()),
          'external_savings': goal.externalSavings,
        })) {
      return PortyUndoResult.changed;
    }
    final fields = u.args['fields'];
    if (fields is! Map) return PortyUndoResult.failed;
    if (fields['status'] case final String status) {
      await goals.setStatus(goal.id, GoalStatus.fromStorage(status));
    }
    if (fields['linked_tickers'] case final List tickers) {
      await goals.setLinkedTickers(goal.id, {for (final t in tickers) '$t'});
    }
    if (fields['external_savings'] case final num amount) {
      await goals.setExternalSavings(goal.id, amount.toDouble());
    }
    return PortyUndoResult.done;
  }

  /// Borra el aporte que Porty anotó. Si el usuario ya lo borró, o si sacarlo
  /// dejaría el saldo de afuera en negativo (`savings_changed`), no se escribe
  /// nada. Una lista que no se pudo traer es una falla (no "ya cambió").
  Future<PortyUndoResult> _deleteGoalContribution(ActionUndo u) async {
    final id = u.args['contribution_id'];
    final goalId = u.args['goal_id'];
    if (id is! String || goalId is! String) return PortyUndoResult.failed;
    final items = await _ref
        .read(goalContributionsRepositoryProvider)
        .list(goalId, limit: 200);
    if (!u.expectationMet({'exists': items.any((c) => c.id == id)})) {
      return PortyUndoResult.changed;
    }
    try {
      await _ref.read(goalContributionActionsProvider).delete(goalId, id);
    } on GoalContributionFailure catch (e) {
      return switch (e.type) {
        GoalContributionFailureType.notFound ||
        GoalContributionFailureType.savingsChanged => PortyUndoResult.changed,
        _ => PortyUndoResult.failed,
      };
    }
    return PortyUndoResult.done;
  }

  // ------------------------------------------------------ plan y ajustes

  /// Lo que se compara del plan: lo que la base devuelve al cargarlo.
  static Map<String, Object?> planKey(AllocationPlan plan) {
    final row = plan.toRow();
    return {
      for (final k in const [
        'targets',
        'drift_threshold',
        'notify',
        'notify_frequency',
      ])
        k: row[k],
    };
  }

  Future<PortyUndoResult> _restoreAllocation(ActionUndo u) async {
    final notifier = _ref.read(allocationProvider.notifier);
    await notifier.load();
    final current = _ref.read(allocationProvider).saved;
    if (!u.expectationMet({'plan': planKey(current)})) {
      return PortyUndoResult.changed;
    }
    final previous = u.args['plan'];
    // Sin plan antes: queda sin plan.
    final plan =
        previous is Map
            ? AllocationPlan.fromRow(Map<String, dynamic>.from(previous))
            : const AllocationPlan();
    return await notifier.save(plan)
        ? PortyUndoResult.done
        : PortyUndoResult.failed;
  }

  Future<PortyUndoResult> _restoreSettings(ActionUndo u) async {
    final changes = u.args['changes'];
    if (changes is! Map) return PortyUndoResult.failed;
    // Si el usuario ya cambió esos ajustes, no se pisan.
    final current = await AppSettingsGateway.read(_ref);
    if (!u.expectationMet(current)) return PortyUndoResult.changed;
    final error = await AppSettingsGateway.apply(_ref, {
      for (final e in changes.entries) '${e.key}': e.value,
    });
    return error == null ? PortyUndoResult.done : PortyUndoResult.failed;
  }

  // ---------------------------------------------------- avisos agendados

  /// El pedido [id] tal como está hoy, o `null` si ya no está. Una lista que
  /// no se pudo traer es una falla (no "ya cambió").
  Future<PortySchedule?> _schedule(String? id) async {
    final notifier = _ref.read(portyAgentProvider.notifier);
    await notifier.load();
    if (_ref.read(portyAgentProvider).loadFailed) {
      throw StateError('agenda_unavailable');
    }
    if (id == null) return null;
    return _ref
        .read(portyAgentProvider)
        .schedules
        .where((s) => s.id == id)
        .firstOrNull;
  }

  Future<PortyUndoResult> _deleteSchedule(ActionUndo u) async {
    final schedule = await _schedule(u.args['schedule_id'] as String?);
    if (schedule == null ||
        !u.expectationMet({'exists': true, 'status': schedule.status.wire})) {
      return PortyUndoResult.changed;
    }
    await _ref.read(portyAgentProvider.notifier).delete(schedule.id);
    return PortyUndoResult.done;
  }

  Future<PortyUndoResult> _setScheduleStatus(ActionUndo u) async {
    final schedule = await _schedule(u.args['schedule_id'] as String?);
    if (schedule == null ||
        !u.expectationMet({'exists': true, 'status': schedule.status.wire})) {
      return PortyUndoResult.changed;
    }
    final notifier = _ref.read(portyAgentProvider.notifier);
    await (u.args['active'] == true
        ? notifier.resume(schedule.id)
        : notifier.pause(schedule.id));
    return PortyUndoResult.done;
  }

  // ------------------------------------------------------ lo que vigilo

  /// Lo que Porty vigila hoy. Una lista que no se pudo traer es una falla
  /// (no "ya cambió").
  Future<List<PortyWatchItem>> _watching() async {
    final notifier = _ref.read(portyWatchProvider.notifier);
    await notifier.load();
    final state = _ref.read(portyWatchProvider);
    if (state.loadFailed) throw StateError('watch_unavailable');
    return state.items;
  }

  Future<PortyUndoResult> _deleteWatch(ActionUndo u) async {
    final id = u.args['watch_id'];
    final items = await _watching();
    final found = items.where((i) => i.id == id).firstOrNull;
    if (found == null || !u.expectationMet({'exists': true})) {
      return PortyUndoResult.changed;
    }
    await _ref.read(portyWatchProvider.notifier).remove(found.id);
    return PortyUndoResult.done;
  }

  Future<PortyUndoResult> _restoreWatch(ActionUndo u) async {
    final kind = PortyWatchKind.parse(u.args['kind']);
    final params = u.args['params'];
    if (kind == null || params is! Map) return PortyUndoResult.failed;
    final reasonArgs = u.args['reason_args'];
    final draft = PortyWatchDraft(
      kind: kind,
      params: Map<String, Object?>.from(params),
      source:
          PortyWatchSource.parse(u.args['source']) == PortyWatchSource.user
              ? PortyWatchSource.user
              : PortyWatchSource.porty,
      reasonKey: u.args['reason_key'] as String?,
      reasonArgs: {
        if (reasonArgs is Map)
          for (final e in reasonArgs.entries) '${e.key}': '${e.value}',
      },
      cooldownDays:
          (u.args['cooldown_days'] as num?)?.toInt() ??
          PortyWatchItem.defaultCooldownDays,
    );
    // Si lo volvió a pedir él, no se duplica.
    final items = await _watching();
    if (!u.expectationMet({
      'present': items.any((i) => i.identity == draft.identity),
    })) {
      return PortyUndoResult.changed;
    }
    final notifier = _ref.read(portyWatchProvider.notifier);
    final saved = await notifier.add(draft);
    if (u.args['enabled'] == false) await notifier.setEnabled(saved.id, false);
    return PortyUndoResult.done;
  }

  Future<void> _refreshHome() async {
    try {
      await _ref.read(homeProvider.notifier).refresh(silent: true);
    } catch (_) {}
  }
}

/// El ejecutor de deshacer del chat. `portyActionUndoerProvider` (la
/// pantalla "Lo que hizo Porty") lo lee de acá.
final portyUndoProvider = Provider<PortyActionUndoer>(PortyUndoExecutor.new);
