import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_settings_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';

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
  (ref) => () async => (await FlutterTimezone.getLocalTimezone()).identifier,
);

/// true si al menos una pieza del agente está prendida para este usuario
/// (`porty_episodes`, `porty_opening`, `porty_action_batch` o
/// `porty_answer_feedback`). Con todas en 0 % el agente está apagado y la
/// app no le escribe nada al servidor.
final portyAgentEnabledProvider = FutureProvider<bool>((ref) async {
  final flags = await Future.wait([
    ref.watch(portyEpisodesEnabledProvider.future),
    ref.watch(portyOpeningEnabledProvider.future),
    ref.watch(portyActionBatchEnabledProvider.future),
    ref.watch(portyAnswerFeedbackEnabledProvider.future),
  ]);
  return flags.any((on) => on);
});

/// Preferencias del agente. Nunca frena la app: si algo falla, queda lo que
/// había.
class PortyAgentSettingsNotifier
    extends StateNotifier<PortyAgentSettingsState> {
  PortyAgentSettingsNotifier(
    this._repo,
    this._deviceTimezone,
    this._agentEnabled,
  ) : super(const PortyAgentSettingsState());

  final PortyAgentSettingsRepository _repo;
  final Future<String?> Function() _deviceTimezone;
  final Future<bool> Function() _agentEnabled;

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
  /// guarda. No tira ni espera al usuario. Con el agente apagado (todos sus
  /// flags en 0 %) no hace nada: no se escribe en el servidor.
  Future<void> syncTimezone() async {
    try {
      if (!await _agentEnabled()) return;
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
          rememberNoticeVersion:
              PortyAgentSettings.currentRememberNoticeVersion,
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

  /// Guarda el estilo de respuesta (las cuatro juntas; todas en null = que
  /// decida Porty). Tira si no se pudo guardar: la pantalla avisa y queda lo
  /// que había.
  Future<void> setStyle({
    PortyAnswerLength? length,
    PortyAnswerLevel? level,
    PortyAnswerTone? tone,
    String? notes,
  }) async {
    await _repo.setStyle(length: length, level: level, tone: tone, notes: notes);
    if (mounted) {
      state = PortyAgentSettingsState(
        settings: state.settings.withStyle(
          length: length,
          level: level,
          tone: tone,
          notes: notes,
          now: DateTime.now(),
        ),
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
        () async {
          try {
            return await ref.read(portyAgentEnabledProvider.future);
          } catch (_) {
            return false;
          }
        },
      ),
    );
