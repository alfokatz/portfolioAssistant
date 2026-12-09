import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/data/porty_episodes_repository.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';

class PortyEpisodesState {
  const PortyEpisodesState({
    this.episodes = const [],
    this.loaded = false,
    this.loadFailed = false,
  });

  /// Los más recientes primero.
  final List<PortyEpisode> episodes;
  final bool loaded;
  final bool loadFailed;
}

/// Las charlas resumidas del usuario. Nunca frena el chat: si algo falla,
/// queda lo que había.
class PortyEpisodesNotifier extends StateNotifier<PortyEpisodesState> {
  PortyEpisodesNotifier(this._repo) : super(const PortyEpisodesState());

  final PortyEpisodesRepository _repo;

  Future<void> load() async {
    try {
      final episodes = await _repo.list();
      if (mounted) state = PortyEpisodesState(episodes: episodes, loaded: true);
    } catch (_) {
      if (mounted) {
        state = PortyEpisodesState(
          episodes: state.episodes,
          loaded: true,
          loadFailed: true,
        );
      }
    }
  }

  Future<List<PortyEpisode>> ensureLoaded() async {
    if (!state.loaded) await load();
    return state.episodes;
  }

  /// Tira si no se pudo borrar (la pantalla avisa).
  Future<void> remove(String id) async {
    await _repo.delete(id);
    if (mounted) {
      state = PortyEpisodesState(
        episodes: [
          for (final e in state.episodes)
            if (e.id != id) e,
        ],
        loaded: true,
      );
    }
  }

  /// "Ya no": descarta un pendiente. Tira si no se pudo.
  Future<void> dismissLoop(String episodeId, String loopId) async {
    await _repo.dismissLoop(episodeId, loopId);
    if (mounted) {
      state = PortyEpisodesState(
        episodes: [
          for (final e in state.episodes)
            if (e.id == episodeId)
              e.withLoops([
                for (final l in e.openLoops)
                  if (l.id == loopId)
                    l.copyWith(status: PortyLoopStatus.dismissed)
                  else
                    l,
              ])
            else
              e,
        ],
        loaded: true,
      );
    }
  }

  /// Borra todos los resúmenes. Tira si no se pudo.
  Future<void> clear() async {
    await _repo.clear();
    if (mounted) state = const PortyEpisodesState(loaded: true);
  }
}

final portyEpisodesProvider = StateNotifierProvider<
  PortyEpisodesNotifier,
  PortyEpisodesState
>((ref) => PortyEpisodesNotifier(ref.watch(portyEpisodesRepositoryProvider)));

/// Hay que mostrar la tarjeta de primer uso de "Recordar mis charlas" (S7):
/// las preferencias ya cargaron, el usuario no reconoció la versión vigente
/// del aviso y no apagó el interruptor. Mientras cargan, `false`: nunca
/// parpadea una tarjeta que después desaparece.
///
/// No mira el flag `porty_episodes`: lo decide quien la monta.
final rememberNoticePendingProvider = Provider<bool>((ref) {
  final state = ref.watch(portyAgentSettingsProvider);
  if (!state.loaded || state.loadFailed) return false;
  final s = state.settings;
  return s.rememberConversations && !s.rememberNoticeAcknowledged;
});
