import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_schedule.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';

class PortyAgentState {
  const PortyAgentState({
    this.schedules = const [],
    this.loaded = false,
    this.loadFailed = false,
    this.busy = const {},
  });

  /// Activos, pausados y fallidos; los más nuevos primero.
  final List<PortySchedule> schedules;
  final bool loaded;
  final bool loadFailed;

  /// Ids con un cambio en curso (evita el doble toque).
  final Set<String> busy;

  int get activeCount => schedules.where((s) => s.isActive).length;

  PortyAgentState copyWith({
    List<PortySchedule>? schedules,
    bool? loaded,
    bool? loadFailed,
    Set<String>? busy,
  }) => PortyAgentState(
    schedules: schedules ?? this.schedules,
    loaded: loaded ?? this.loaded,
    loadFailed: loadFailed ?? this.loadFailed,
    busy: busy ?? this.busy,
  );
}

/// Los pedidos agendados de Porty. Lo usan la pantalla "Lo que Porty agenda"
/// y, para crear, el chat.
///
/// API del chat (todas tiran [PortyAgentFailure]; `limitReached` y
/// `disabled` se distinguen del resto):
/// [create], [pause], [resume], [cancel], [delete] y [load]. El tope de
/// pedidos activos es [activeLimit] (el servidor manda; acá se frena antes).
class PortyAgentNotifier extends StateNotifier<PortyAgentState> {
  PortyAgentNotifier(
    this._repo,
    this._activeLimit,
    this._followupsEnabled,
    this._deviceTimezone,
  ) : super(const PortyAgentState());

  final PortyAgentRepository _repo;
  final int Function() _activeLimit;
  final Future<bool> Function() _followupsEnabled;
  final Future<String?> Function() _deviceTimezone;

  /// Cuántos pedidos activos permite el plan de hoy.
  int get activeLimit => _activeLimit();

  /// Hay lugar para uno activo más.
  bool get hasRoom => state.activeCount < activeLimit;

  Future<void> load() async {
    try {
      final schedules = await _repo.listSchedules();
      if (mounted) {
        state = state.copyWith(
          schedules: schedules,
          loaded: true,
          loadFailed: false,
        );
      }
    } catch (_) {
      if (mounted) state = state.copyWith(loaded: true, loadFailed: true);
    }
  }

  /// Crea un pedido y lo suma a la lista. Tira [PortyAgentDisabled] con el
  /// flag apagado y [PortyAgentLimitReached] con el tope del plan lleno (lo
  /// frena acá y lo vuelve a decir el servidor).
  Future<PortySchedule> create(PortyScheduleDraft draft) async {
    if (!await _followupsEnabled()) throw const PortyAgentDisabled();
    if (!state.loaded) await load();
    if (!hasRoom) throw const PortyAgentLimitReached();
    final tz = draft.timezone ?? (await _deviceTimezone())?.trim();
    if (tz == null || tz.isEmpty) throw const PortyAgentRequestFailed();
    final saved = await _repo.createSchedule(draft.withTimezone(tz));
    if (mounted) {
      state = state.copyWith(schedules: [saved, ...state.schedules]);
    }
    return saved;
  }

  Future<void> pause(String id) => _change(
    id,
    () => _repo.pauseSchedule(id),
    (s) => s.copyWith(
      status: PortyScheduleStatus.paused,
      statusReason: PortyScheduleReason.user,
    ),
  );

  Future<void> resume(String id) async {
    if (!hasRoom) throw const PortyAgentLimitReached();
    await _change(
      id,
      () => _repo.resumeSchedule(id),
      (s) => s.copyWith(
        status: PortyScheduleStatus.active,
        clearStatusReason: true,
      ),
    );
  }

  /// Lo cancela y lo saca de la lista.
  Future<void> cancel(String id) => _remove(id, _repo.cancelSchedule);

  /// Lo borra del todo y lo saca de la lista.
  Future<void> delete(String id) => _remove(id, _repo.deleteSchedule);

  Future<void> setLocalTime(String id, String localTime) => _change(
    id,
    () => _repo.setLocalTime(id, localTime),
    (s) => s.copyWith(localTime: localTime),
  );

  Future<void> _remove(String id, Future<void> Function(String) call) async {
    if (state.busy.contains(id)) return;
    _setBusy(id, true);
    try {
      await call(id);
      if (mounted) {
        state = state.copyWith(
          schedules: [
            for (final s in state.schedules)
              if (s.id != id) s,
          ],
        );
      }
    } finally {
      _setBusy(id, false);
    }
  }

  Future<void> _change(
    String id,
    Future<void> Function() call,
    PortySchedule Function(PortySchedule) apply,
  ) async {
    if (state.busy.contains(id)) return;
    _setBusy(id, true);
    try {
      await call();
      if (mounted) {
        state = state.copyWith(
          schedules: [
            for (final s in state.schedules) s.id == id ? apply(s) : s,
          ],
        );
      }
    } finally {
      _setBusy(id, false);
    }
  }

  void _setBusy(String id, bool on) {
    if (!mounted) return;
    state = state.copyWith(
      busy: on ? {...state.busy, id} : ({...state.busy}..remove(id)),
    );
  }
}

final portyAgentProvider = StateNotifierProvider<
  PortyAgentNotifier,
  PortyAgentState
>(
  (ref) => PortyAgentNotifier(
    ref.watch(portyAgentRepositoryProvider),
    () => PlanMatrix.of(ref.read(subscriptionProvider).tier).agentScheduleLimit,
    () async {
      try {
        return await ref.read(portyFollowupsEnabledProvider.future);
      } catch (_) {
        return false;
      }
    },
    ref.read(deviceTimezoneProvider),
  ),
);
