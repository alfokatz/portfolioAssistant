import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_undo_executor.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_record.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_action_undoer.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';

/// Desde dónde se tocó "Deshacer" (prop `source` de
/// `assistant_action_undone`).
enum PortyUndoSource { receipt, activity }

/// Quien ejecuta los inversos. El chat lo conecta con una línea:
/// `portyActionUndoerProvider.overrideWith((ref) => ref.watch(portyUndoProvider))`
/// en el arranque, o cambiando el cuerpo de este provider. Sin undoer
/// (`null`), la pantalla no ofrece "Deshacer".
final portyActionUndoerProvider = Provider<PortyActionUndoer?>(
  (ref) => ref.watch(portyUndoProvider),
);

class PortyActivityState {
  const PortyActivityState({
    this.records = const [],
    this.items = const [],
    this.loaded = false,
    this.loadFailed = false,
    this.undoing = const {},
  });

  /// Las acciones de esta sesión (recién aprobadas en el chat), con su
  /// inverso. Las más recientes primero.
  final List<PortyActionRecord> records;

  /// Lo que muestra "Lo que hizo Porty": acciones y corridas, de la vista.
  /// Las más recientes primero.
  final List<PortyActivityItem> items;
  final bool loaded;
  final bool loadFailed;

  /// Ids con un deshacer en curso (evita el doble toque).
  final Set<String> undoing;

  PortyActivityState copyWith({
    List<PortyActionRecord>? records,
    List<PortyActivityItem>? items,
    bool? loaded,
    bool? loadFailed,
    Set<String>? undoing,
  }) => PortyActivityState(
    records: records ?? this.records,
    items: items ?? this.items,
    loaded: loaded ?? this.loaded,
    loadFailed: loadFailed ?? this.loadFailed,
    undoing: undoing ?? this.undoing,
  );
}

/// Lo que Porty hizo por el usuario: lista, registro y deshacer.
class PortyActivityNotifier extends StateNotifier<PortyActivityState> {
  PortyActivityNotifier(
    this._repo,
    this._events,
    this._undoer, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(const PortyActivityState());

  final PortyActivityRepository _repo;
  final ProductEvents _events;
  final PortyActionUndoer? _undoer;
  final DateTime Function() _clock;

  /// Hay con qué deshacer (si no, no se ofrece el botón).
  bool get canUndo => _undoer != null;

  bool canUndoRecord(PortyActionRecord r) => canUndo && r.canUndo(_clock());

  /// El dreaming se deshace por RPC: no necesita el undoer del chat.
  bool canUndoItem(PortyActivityItem i) =>
      i.isDream ? i.canUndo(_clock()) : canUndo && i.canUndo(_clock());

  /// La última corrida de dreaming que se puede deshacer ahora, si hay.
  PortyActivityItem? get undoableDream =>
      state.items
          .where((i) => i.isDream && i.status == 'done' && i.canUndo(_clock()))
          .firstOrNull;

  /// Deshace "Ordené tu memoria". `null` = quedó deshecha; si no, el motivo.
  /// En `notUndoable` refresca la lista (ya no corresponde ofrecerlo). No
  /// tira.
  Future<PortyDreamUndoError?> undoDream(PortyActivityItem item) async {
    if (!item.isDream || state.undoing.contains(item.id)) {
      return PortyDreamUndoError.requestFailed;
    }
    if (mounted) state = state.copyWith(undoing: {...state.undoing, item.id});
    PortyDreamUndoError? error;
    try {
      await _repo.undoDream(item.id);
      if (mounted) {
        state = state.copyWith(
          items: [
            for (final i in state.items)
              i.id == item.id
                  ? i.copyWith(undoable: false, reason: 'undone')
                  : i,
          ],
        );
      }
    } on PortyDreamUndoFailure catch (e) {
      error = e.error;
    } catch (_) {
      error = PortyDreamUndoError.requestFailed;
    } finally {
      if (mounted) {
        state = state.copyWith(undoing: {...state.undoing}..remove(item.id));
      }
    }
    if (error == PortyDreamUndoError.notUndoable) await load();
    return error;
  }

  Future<void> load() async {
    try {
      final items = await _repo.listActivity();
      if (mounted) {
        state = state.copyWith(items: items, loaded: true, loadFailed: false);
      }
    } catch (_) {
      if (mounted) state = state.copyWith(loaded: true, loadFailed: true);
    }
  }

  /// Registra una acción ya ejecutada y la suma a la lista. Tira si no se
  /// pudo guardar (la acción ya se hizo: quien llama decide qué mostrar).
  Future<PortyActionRecord> record(PortyActionDraft draft) async {
    final saved = await _repo.insert(draft);
    if (mounted) {
      state = state.copyWith(
        records: [saved, ...state.records.where((r) => r.id != saved.id)],
      );
    }
    return saved;
  }

  /// Deshace [record]. Devuelve cómo terminó; no tira.
  ///
  /// - `done`: queda `undone` y se anota el evento.
  /// - `changed`: lo que había ya cambió; queda `undo_failed` ("Ya cambió
  ///   desde entonces") y no se vuelve a ofrecer.
  /// - `failed`: error de red o de la base; sigue vigente para reintentar.
  Future<PortyUndoResult> undo(
    PortyActionRecord record, {
    required PortyUndoSource source,
  }) async {
    final undoer = _undoer;
    if (undoer == null || state.undoing.contains(record.id)) {
      return PortyUndoResult.failed;
    }
    if (mounted) state = state.copyWith(undoing: {...state.undoing, record.id});
    var result = PortyUndoResult.failed;
    try {
      result = await undoer.undo(record);
      if (result != PortyUndoResult.failed) {
        final ok = result == PortyUndoResult.done;
        await _repo.markUndone(record.id, ok: ok);
        _replace(
          record.copyWith(
            status:
                ok ? PortyActionStatus.undone : PortyActionStatus.undoFailed,
            undoneAt: _clock(),
          ),
        );
        if (ok) {
          _events.log(ProductEvent.assistantActionUndone, {
            'kind': record.kind.wire,
            'op': record.op,
            'source': source.name,
          });
        }
      }
    } catch (_) {
      // Si el inverso se ejecutó pero no se pudo anotar, la base sigue
      // diciendo "hecha": se ofrece de nuevo y la precondición responde
      // `changed`. Mejor eso que perder el aviso.
      if (result == PortyUndoResult.done) return result;
      result = PortyUndoResult.failed;
    } finally {
      if (mounted) {
        state = state.copyWith(undoing: {...state.undoing}..remove(record.id));
      }
    }
    return result;
  }

  /// Deshace la acción de una fila de la lista: trae la acción completa (la
  /// vista no expone el inverso) y sigue como [undo]. No tira.
  Future<PortyUndoResult> undoItem(
    PortyActivityItem item, {
    required PortyUndoSource source,
  }) async {
    if (!item.isChat || state.undoing.contains(item.id)) {
      return PortyUndoResult.failed;
    }
    var record = state.records.where((r) => r.id == item.id).firstOrNull;
    if (record == null) {
      if (mounted) {
        state = state.copyWith(undoing: {...state.undoing, item.id});
      }
      try {
        record = await _repo.actionById(item.id);
      } catch (_) {
        record = null;
      } finally {
        if (mounted) {
          state = state.copyWith(undoing: {...state.undoing}..remove(item.id));
        }
      }
      if (record == null || !record.canUndo(_clock())) {
        return PortyUndoResult.failed;
      }
    }
    return undo(record, source: source);
  }

  void _replace(PortyActionRecord updated) {
    if (!mounted) return;
    state = state.copyWith(
      items: [
        for (final i in state.items)
          i.id == updated.id
              ? i.copyWith(status: updated.status.wire, undoable: false)
              : i,
      ],
      records: [
        for (final r in state.records) r.id == updated.id ? updated : r,
      ],
    );
  }
}

/// Reloj del plazo para deshacer; los tests lo fijan para no depender de la
/// fecha real.
final portyActivityClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

final portyActivityProvider =
    StateNotifierProvider<PortyActivityNotifier, PortyActivityState>(
      (ref) => PortyActivityNotifier(
        ref.watch(portyActivityRepositoryProvider),
        ref.watch(productEventsProvider),
        ref.watch(portyActionUndoerProvider),
        clock: ref.watch(portyActivityClockProvider),
      ),
    );
