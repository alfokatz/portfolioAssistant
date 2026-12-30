import 'dart:async';

import 'package:clock/clock.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/providers/practice_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:uuid/uuid.dart';

class PracticeOrderState {
  const PracticeOrderState({
    this.order,
    this.loading = false,
    this.confirming = false,
    this.priceMoved = false,
    this.error,
  });

  /// `null` mientras se cotiza, o si no se pudo ([error]).
  final PracticeOrder? order;

  /// Pidiendo el precio.
  final bool loading;

  /// Desde que toca confirmar hasta que el servidor contesta.
  final bool confirming;

  /// El precio cambió desde lo que vio: hay que confirmar de nuevo.
  final bool priceMoved;

  /// Código de `practice-trade` (ver `PracticeMessages`).
  final String? error;

  bool get canConfirm =>
      order?.status == PracticeOrderStatus.previewed && !confirming && !loading;

  PracticeOrderState copyWith({
    PracticeOrder? order,
    bool? loading,
    bool? confirming,
    bool? priceMoved,
    String? error,
    bool clearError = false,
  }) => PracticeOrderState(
    order: order ?? this.order,
    loading: loading ?? this.loading,
    confirming: confirming ?? this.confirming,
    priceMoved: priceMoved ?? this.priceMoved,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Una orden de principio a fin: cotizar, confirmar UNA vez y seguirla hasta
/// que el servidor diga cómo terminó. Regla: si no hay respuesta al
/// confirmar, no se vuelve a mandar; se pregunta el estado.
class PracticeOrderNotifier extends StateNotifier<PracticeOrderState> {
  PracticeOrderNotifier({
    required PracticeRequest request,
    required PracticeRepository repository,
    required ProductEvents events,
    void Function()? onSettled,
  }) : _request = request,
       _repository = repository,
       _events = events,
       _onSettled = onSettled,
       super(const PracticeOrderState(loading: true)) {
    unawaited(_quote(request.id));
  }

  final PracticeRequest _request;
  final PracticeRepository _repository;
  final ProductEvents _events;
  final void Function()? _onSettled;

  Timer? _poll;
  int _polls = 0;
  DateTime? _shownAt;

  static const _fastPoll = Duration(seconds: 2);
  static const _slowPoll = Duration(seconds: 15);
  static const _fastPolls = 10;

  Future<void> _quote(String requestId) async {
    try {
      final order = await _repository.preview(
        _request.toJson(requestId: requestId),
      );
      if (!mounted) return;
      _shownAt = clock.now();
      _events.log(ProductEvent.practiceOrderPreviewed, {
        'side': order.side.name,
        'origin': _request.origin.name,
      });
      state = PracticeOrderState(order: order);
      _follow(order);
    } on PracticeException catch (e) {
      if (mounted) state = PracticeOrderState(error: e.type);
    }
  }

  /// Un precio nuevo para el mismo pedido (venció, o falló la cotización).
  Future<void> requote() async {
    final order = state.order;
    // Con una orden mandada no hay nada que cotizar.
    if (state.loading ||
        (order != null && order.status != PracticeOrderStatus.expired)) {
      return;
    }
    state = const PracticeOrderState(loading: true);
    await _quote(const Uuid().v4());
  }

  /// [authenticate] corre con la orden tomada: dos toques piden Face ID una
  /// sola vez.
  Future<void> confirm(Future<bool> Function() authenticate) async {
    final order = state.order;
    if (order == null || !state.canConfirm) return;
    state = state.copyWith(confirming: true, clearError: true);
    final allowed = await authenticate();
    if (!mounted) return;
    if (!allowed) {
      state = state.copyWith(confirming: false);
      return;
    }
    _events.log(ProductEvent.practiceOrderConfirmed, {
      'side': order.side.name,
      'origin': _request.origin.name,
      if (_shownAt case final at?)
        'seconds_to_confirm': clock.now().difference(at).inSeconds,
    });
    try {
      final sent = await _repository.confirm(order.id);
      if (!mounted) return;
      state = PracticeOrderState(order: sent);
      _follow(sent);
    } on PracticeException catch (e) {
      if (!mounted) return;
      switch (e.type) {
        case PracticeException.network || 'practice_failed':
          // No sabemos si llegó. Se pregunta; no se reenvía.
          state = PracticeOrderState(
            order: order.withStatus(PracticeOrderStatus.unknown),
          );
          _schedule();
        case 'price_moved' when e.order != null:
          _shownAt = clock.now();
          state = PracticeOrderState(order: e.order, priceMoved: true);
        case 'order_expired':
          state = PracticeOrderState(
            order: order.withStatus(PracticeOrderStatus.expired),
          );
        default:
          state = PracticeOrderState(order: order, error: e.type);
      }
    }
  }

  Future<void> cancel() async {
    final order = state.order;
    if (order == null || !state.canConfirm) return;
    state = PracticeOrderState(
      order: order.withStatus(PracticeOrderStatus.cancelled),
    );
    // Si no llega, el borrador igual vence solo en dos minutos.
    try {
      final now = await _repository.cancel(order.id);
      if (!mounted || now.status == PracticeOrderStatus.cancelled) return;
      // Ya no era un borrador: vale lo que diga el servidor.
      state = PracticeOrderState(order: now);
      _follow(now);
    } on PracticeException {
      return;
    }
  }

  /// Pregunta ya cómo va (al volver a la app o con el botón).
  Future<void> check() async {
    final order = state.order;
    if (order == null || state.confirming) return;
    if (!order.status.isInFlight &&
        order.status != PracticeOrderStatus.unresolved) {
      return;
    }
    _poll?.cancel();
    try {
      var now = await _repository.status(order.id);
      if (now.status == PracticeOrderStatus.previewed) {
        // Se confirmó y para el servidor sigue siendo un borrador: la
        // confirmación puede no haber llegado o estar en camino. Se anula
        // allá, que es atómico: o ya la había tomado (y contesta en qué
        // está), o no se manda nunca.
        now = await _repository.cancel(order.id);
        if (now.status == PracticeOrderStatus.cancelled) {
          now = now.withStatus(PracticeOrderStatus.expired);
        }
      }
      if (!mounted) return;
      final changed = now.status != order.status;
      state = PracticeOrderState(order: now);
      if (changed || now.status.isInFlight) _follow(now);
    } on PracticeException catch (e) {
      if (!mounted) return;
      switch (e.type) {
        case 'practice_not_connected' ||
            'practice_reconnect_required' ||
            'practice_disabled' ||
            'practice_not_configured' ||
            'order_not_found':
          // Preguntar otra vez no va a cambiar la respuesta.
          _settleUnresolved(order);
        default:
          if (order.status.isInFlight) _schedule();
      }
    }
  }

  void _settleUnresolved(PracticeOrder order) {
    if (order.status == PracticeOrderStatus.unresolved) return;
    final unresolved = order.withStatus(PracticeOrderStatus.unresolved);
    state = PracticeOrderState(order: unresolved);
    _follow(unresolved);
  }

  void _follow(PracticeOrder order) {
    if (order.status.isInFlight) {
      _schedule();
      return;
    }
    if (order.status
        case PracticeOrderStatus.filled ||
            PracticeOrderStatus.rejected ||
            PracticeOrderStatus.unresolved) {
      _events.log(ProductEvent.practiceOrderResolved, {
        'side': order.side.name,
        'status': order.status.name,
        if (order.rejectReason != null) 'reject_reason': order.rejectReason,
      });
      _onSettled?.call();
    }
  }

  void _schedule() {
    _poll?.cancel();
    final delay = _polls++ < _fastPolls ? _fastPoll : _slowPoll;
    _poll = Timer(delay, () => unawaited(check()));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}

/// No es autoDispose a propósito: si la tarjeta sale de pantalla (scroll del
/// chat), al volver tiene que mostrar la MISMA orden y no una nueva.
final practiceOrderProvider = StateNotifierProvider.family<
  PracticeOrderNotifier,
  PracticeOrderState,
  PracticeRequest
>((ref, request) {
  ref.watch(practiceUserIdProvider);
  return PracticeOrderNotifier(
    request: request,
    repository: ref.watch(practiceRepositoryProvider),
    events: ref.watch(productEventsProvider),
    onSettled: () => unawaited(ref.read(practiceProvider.notifier).load()),
  );
});
