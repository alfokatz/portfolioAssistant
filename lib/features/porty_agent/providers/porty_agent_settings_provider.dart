import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';

class PortyAgentSettingsState {
  const PortyAgentSettingsState({
    this.settings = PortyAgentSettings.defaults,
    this.loaded = false,
    this.loadFailed = false,
  });

  /// Lo guardado, o los defaults si todavía no hay fila.
  final PortyAgentSettings settings;
  final bool loaded;
  final bool loadFailed;
}

/// La zona horaria del teléfono (IANA). Se reemplaza en tests.
final deviceTimezoneProvider = Provider<Future<String?> Function()>(
  (ref) =>
      () async => (await FlutterTimezone.getLocalTimezone()).identifier,
);

/// Preferencias del agente. Nunca frena la app: si algo falla, queda lo que
/// había.
class PortyAgentSettingsNotifier
    extends StateNotifier<PortyAgentSettingsState> {
  PortyAgentSettingsNotifier(this._repo, this._deviceTimezone)
    : super(const PortyAgentSettingsState());

  final PortyAgentSettingsRepository _repo;
  final Future<String?> Function() _deviceTimezone;

  Future<void> load() async {
    try {
      final settings = await _repo.fetch();
      if (mounted) {
        state = PortyAgentSettingsState(
          settings: settings ?? state.settings,
          loaded: true,
        );
      }
    } catch (_) {
      if (mounted) {
        state = PortyAgentSettingsState(
          settings: state.settings,
          loaded: true,
          loadFailed: true,
        );
      }
    }
  }

  /// Al abrir la app: si la zona del teléfono cambió (o no hay fila), la
  /// guarda. No tira ni espera al usuario.
  Future<void> syncTimezone() async {
    try {
      final tz = (await _deviceTimezone())?.trim();
      if (tz == null || tz.isEmpty) return;
      if (!state.loaded) await load();
      if (state.loadFailed) return;
      final known = state.settings.updatedAt != null;
      if (known && state.settings.timezone == tz) return;
      await _repo.syncTimezone(tz);
      if (mounted) {
        state = PortyAgentSettingsState(
          settings: state.settings.copyWith(timezone: tz),
          loaded: true,
        );
      }
    } catch (e) {
      debugPrint('[PortyAgent] no se pudo guardar la zona horaria: $e');
    }
  }

  /// "Entendido": el aviso de primer uso queda reconocido. Tira si no se
  /// pudo guardar (la pantalla avisa y no manda nada).
  Future<void> acknowledgeRememberNotice() async {
    await _repo.acknowledgeRememberNotice();
    if (mounted) {
      state = PortyAgentSettingsState(
        settings: state.settings.copyWith(
          rememberNoticeVersion: PortyAgentSettings.currentRememberNoticeVersion,
          rememberNoticeAt: DateTime.now(),
        ),
        loaded: true,
      );
    }
  }

  Future<void> setRememberConversations(bool value) async {
    await _repo.setRememberConversations(value);
    if (mounted) {
      state = PortyAgentSettingsState(
        settings: state.settings.copyWith(rememberConversations: value),
        loaded: true,
      );
    }
  }

  Future<void> setHeartbeatEnabled(bool value) async {
    await _repo.setHeartbeatEnabled(value);
    if (mounted) {
      state = PortyAgentSettingsState(
        settings: state.settings.copyWith(heartbeatEnabled: value),
        loaded: true,
      );
    }
  }

  Future<void> setProactivePush(bool value) async {
    await _repo.setProactivePush(value);
    if (mounted) {
      state = PortyAgentSettingsState(
        settings: state.settings.copyWith(proactivePush: value),
        loaded: true,
      );
    }
  }
}

final portyAgentSettingsProvider =
    StateNotifierProvider<PortyAgentSettingsNotifier, PortyAgentSettingsState>(
      (ref) => PortyAgentSettingsNotifier(
        ref.watch(portyAgentSettingsRepositoryProvider),
        ref.watch(deviceTimezoneProvider),
      ),
    );
