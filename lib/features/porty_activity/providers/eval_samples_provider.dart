import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_activity/data/eval_samples_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_eval_sample.dart';

class EvalSamplesState {
  const EvalSamplesState({
    this.samples = const [],
    this.loaded = false,
    this.loadFailed = false,
  });

  final List<PortyEvalSample> samples;
  final bool loaded;
  final bool loadFailed;
}

/// "Respuestas que mandaste": ver y borrar.
class EvalSamplesNotifier extends StateNotifier<EvalSamplesState> {
  EvalSamplesNotifier(this._repo) : super(const EvalSamplesState());

  final EvalSamplesRepository _repo;

  Future<void> load() async {
    try {
      final samples = await _repo.list();
      if (mounted) {
        state = EvalSamplesState(samples: samples, loaded: true);
      }
    } catch (_) {
      if (mounted) {
        state = EvalSamplesState(
          samples: state.samples,
          loaded: true,
          loadFailed: true,
        );
      }
    }
  }

  /// Sube la muestra. Quien llama ya mostró el aviso (arriba de los motivos
  /// de "No era eso"). Tira si no se pudo subir.
  Future<void> submit(PortyEvalSampleDraft draft) => _repo.submit(draft);

  /// Borra la que se mandó en ese turno ("Deshacer"). Tira si no se pudo.
  Future<void> removeTurn(String turnId) => _repo.deleteTurn(turnId);

  /// Tira si no se pudo borrar (la pantalla avisa).
  Future<void> remove(String id) async {
    await _repo.delete(id);
    if (mounted) {
      state = EvalSamplesState(
        samples: state.samples.where((s) => s.id != id).toList(),
        loaded: true,
      );
    }
  }

  Future<void> clear() async {
    await _repo.deleteAll();
    if (mounted) state = const EvalSamplesState(loaded: true);
  }
}

final evalSamplesProvider =
    StateNotifierProvider<EvalSamplesNotifier, EvalSamplesState>(
      (ref) => EvalSamplesNotifier(ref.watch(evalSamplesRepositoryProvider)),
    );
