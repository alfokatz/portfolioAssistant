import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agenda_contract.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_watch_item.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

class PortyWatchState {
  const PortyWatchState({
    this.items = const [],
    this.loaded = false,
    this.loadFailed = false,
    this.busy = const {},
  });

  /// Los más viejos primero (los sembrados por el servidor arriba).
  final List<PortyWatchItem> items;
  final bool loaded;
  final bool loadFailed;

  /// Ids con un cambio en curso (evita el doble toque).
  final Set<String> busy;

  int get enabledCount => items.where((i) => i.enabled).length;

  PortyWatchState copyWith({
    List<PortyWatchItem>? items,
    bool? loaded,
    bool? loadFailed,
    Set<String>? busy,
  }) => PortyWatchState(
    items: items ?? this.items,
    loaded: loaded ?? this.loaded,
    loadFailed: loadFailed ?? this.loadFailed,
    busy: busy ?? this.busy,
  );
}

/// "Lo que Porty vigila" y el interruptor del heartbeat. Lo usan la pantalla
/// y, para las ops `watch_add` / `watch_remove`, el chat.
///
/// API del chat (todas tiran [PortyAgentFailure]):
/// - [add]: [PortyHeartbeatDisabled] (flag), [PortyWatchLimitReached] (20),
///   [PortyWatchAlreadyExists], [PortyWatchInvalid].
/// - [remove] por id y [removeMatching] por tipo y params (devuelve si había
///   algo); [setEnabled] prende o apaga un ítem.
/// - [setHeartbeat]: [PortyHeartbeatLocked] si el plan no lo incluye
///   (paywall con `PaywallSource.heartbeat`).
class PortyWatchNotifier extends StateNotifier<PortyWatchState> {
  PortyWatchNotifier(
    this._repo,
    this._heartbeatFlag,
    this._planAllows,
    this._saveHeartbeat,
  ) : super(const PortyWatchState());

  final PortyAgentRepository _repo;
  final Future<bool> Function() _heartbeatFlag;
  final bool Function() _planAllows;
  final Future<void> Function(bool) _saveHeartbeat;

  /// Hay lugar para uno más.
  bool get hasRoom => state.items.length < PortyAgendaContract.maxWatchItems;

  Future<void> load() async {
    try {
      final items = await _repo.listWatchItems();
      if (mounted) {
        state = state.copyWith(items: items, loaded: true, loadFailed: false);
      }
    } catch (_) {
      if (mounted) state = state.copyWith(loaded: true, loadFailed: true);
    }
  }

  /// Vigila algo nuevo y lo suma a la lista.
  Future<PortyWatchItem> add(PortyWatchDraft draft) async {
    if (!await _heartbeatFlag()) throw const PortyHeartbeatDisabled();
    if (!state.loaded) await load();
    if (state.items.any((i) => i.identity == draft.identity)) {
      throw const PortyWatchAlreadyExists();
    }
    if (!hasRoom) throw const PortyWatchLimitReached();
    final saved = await _repo.addWatchItem(draft);
    if (mounted) state = state.copyWith(items: [...state.items, saved]);
    return saved;
  }

  Future<void> remove(String id) async {
    if (state.busy.contains(id)) return;
    _setBusy(id, true);
    try {
      await _repo.removeWatchItem(id);
      if (mounted) {
        state = state.copyWith(
          items: [
            for (final i in state.items)
              if (i.id != id) i,
          ],
        );
      }
    } finally {
      _setBusy(id, false);
    }
  }

  /// Saca el ítem con ese tipo y params (el chat no conoce ids). `false` si
  /// no había.
  Future<bool> removeMatching(
    PortyWatchKind kind,
    Map<String, Object?> params,
  ) async {
    if (!state.loaded) await load();
    final key = PortyWatchItem.identityOf(kind, params);
    for (final i in state.items) {
      if (i.identity == key) {
        await remove(i.id);
        return true;
      }
    }
    return false;
  }

  Future<void> setEnabled(String id, bool enabled) async {
    if (state.busy.contains(id)) return;
    _setBusy(id, true);
    try {
      await _repo.setWatchEnabled(id, enabled);
      if (mounted) {
        state = state.copyWith(
          items: [
            for (final i in state.items)
              i.id == id ? i.copyWith(enabled: enabled) : i,
          ],
        );
      }
    } finally {
      _setBusy(id, false);
    }
  }

  /// Prende o apaga el heartbeat (`porty_agent_settings.heartbeat_enabled`).
  /// Prenderlo exige que el plan lo incluya; apagarlo siempre se puede.
  Future<void> setHeartbeat(bool on) async {
    if (on && !_planAllows()) throw const PortyHeartbeatLocked();
    try {
      await _saveHeartbeat(on);
    } catch (_) {
      throw const PortyAgentRequestFailed();
    }
  }

  void _setBusy(String id, bool on) {
    if (!mounted) return;
    state = state.copyWith(
      busy: on ? {...state.busy, id} : ({...state.busy}..remove(id)),
    );
  }
}

final portyWatchProvider =
    StateNotifierProvider<PortyWatchNotifier, PortyWatchState>(
      (ref) => PortyWatchNotifier(
        ref.watch(portyAgentRepositoryProvider),
        () async {
          try {
            return await ref.read(portyHeartbeatEnabledProvider.future);
          } catch (_) {
            return false;
          }
        },
        () => PlanMatrix.allows(
          ref.read(subscriptionProvider).tier,
          PlanFeature.portyHeartbeat,
        ),
        (on) => ref
            .read(portyAgentSettingsProvider.notifier)
            .setHeartbeatEnabled(on),
      ),
    );
