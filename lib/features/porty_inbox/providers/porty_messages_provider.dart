import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/porty_agent/data/porty_agent_repository.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_message.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/features/porty_inbox/domain/porty_insights_builder.dart';
import 'package:portfolio_assistant/features/porty_inbox/providers/porty_inbox_provider.dart';

class PortyMessagesState {
  const PortyMessagesState({
    this.messages = const [],
    this.loaded = false,
    this.loadFailed = false,
  });

  /// Los que siguen en la bandeja, más nuevos primero.
  final List<PortyMessage> messages;
  final bool loaded;
  final bool loadFailed;

  List<PortyMessage> get unread => [
    for (final m in messages)
      if (m.isUnread) m,
  ];

  PortyMessagesState copyWith({
    List<PortyMessage>? messages,
    bool? loaded,
    bool? loadFailed,
  }) => PortyMessagesState(
    messages: messages ?? this.messages,
    loaded: loaded ?? this.loaded,
    loadFailed: loadFailed ?? this.loadFailed,
  );
}

/// Los mensajes que Porty dejó en la bandeja (`porty_messages`). Con el flag
/// `porty_followups` apagado no pide nada. Nunca frena la Home: si algo
/// falla, queda lo que había.
class PortyMessagesNotifier extends StateNotifier<PortyMessagesState> {
  PortyMessagesNotifier(this._repo, this._enabled)
    : super(const PortyMessagesState());

  final PortyAgentRepository _repo;
  final Future<bool> Function() _enabled;

  Future<void> load() async {
    try {
      if (!await _enabled()) {
        if (mounted) state = state.copyWith(loaded: true, messages: const []);
        return;
      }
      final messages = await _repo.listMessages();
      if (mounted) {
        state = state.copyWith(
          messages: messages,
          loaded: true,
          loadFailed: false,
        );
      }
    } catch (_) {
      if (mounted) state = state.copyWith(loaded: true, loadFailed: true);
    }
  }

  /// El mensaje [id]: de la lista o, si viene de un push y no está, del
  /// servidor. `null` si no existe (venció o no es del usuario).
  Future<PortyMessage?> find(String id) async {
    for (final m in state.messages) {
      if (m.id == id) return m;
    }
    final fetched = await _repo.getMessage(id);
    if (fetched != null && mounted) {
      state = state.copyWith(messages: [fetched, ...state.messages]);
    }
    return fetched;
  }

  /// La abrió. No tira: marcar leído nunca debe romper la pantalla.
  Future<void> markRead(String id) async {
    final m = _byId(id);
    if (m == null || !m.isUnread) return;
    _replace(m.copyWith(readAt: DateTime.now()));
    try {
      await _repo.markMessage(id, PortyMessageAction.read);
    } catch (_) {}
  }

  /// La saca de la bandeja. Tira si no se pudo (la pantalla avisa).
  Future<void> dismiss(String id) async {
    final before = state.messages;
    if (mounted) {
      state = state.copyWith(
        messages: [
          for (final m in before)
            if (m.id != id) m,
        ],
      );
    }
    try {
      await _repo.markMessage(id, PortyMessageAction.dismiss);
    } catch (_) {
      if (mounted) state = state.copyWith(messages: before);
      rethrow;
    }
  }

  /// "¿Te sirvió?". Tira si no se pudo guardar.
  Future<void> rate(String id, {required bool useful}) async {
    final m = _byId(id);
    final value = useful ? 'useful' : 'not_useful';
    await _repo.markMessage(
      id,
      useful ? PortyMessageAction.useful : PortyMessageAction.notUseful,
    );
    if (m != null) _replace(m.copyWith(feedback: value));
  }

  PortyMessage? _byId(String id) {
    for (final m in state.messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _replace(PortyMessage updated) {
    if (!mounted) return;
    state = state.copyWith(
      messages: [
        for (final m in state.messages) m.id == updated.id ? updated : m,
      ],
    );
  }
}

final portyMessagesProvider =
    StateNotifierProvider<PortyMessagesNotifier, PortyMessagesState>(
      (ref) => PortyMessagesNotifier(
        ref.watch(portyAgentRepositoryProvider),
        () async {
          try {
            return await ref.read(portyFollowupsEnabledProvider.future);
          } catch (_) {
            return false;
          }
        },
      ),
    );

/// Los mensajes sin leer, para la Home (tope de 3 entre mensajes e insights
/// lo pone la bandeja).
final portyUnreadMessagesProvider = Provider<List<PortyMessage>>(
  (ref) => ref.watch(portyMessagesProvider.select((s) => s.unread)),
);

/// Cuántas filas trae hoy la bandeja de la Home (mensajes sin leer y lo
/// urgente que marca la app, como mucho PortyInsightsBuilder.max): la franja
/// de "Hoy en tu cartera" lo avisa en una línea.
final portyTodayInboxCountProvider = Provider<int>((ref) {
  final total =
      ref.watch(portyUnreadMessagesProvider).length +
      ref.watch(portyTodayInsightsProvider).length;
  return total > PortyInsightsBuilder.max ? PortyInsightsBuilder.max : total;
});
