import 'dart:async';

import 'package:clock/clock.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/trading/data/trading_repository.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/providers/trading_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:uuid/uuid.dart';

class TradingOrderState {
  const TradingOrderState({
    this.order,
    this.loading = false,
    this.confirming = false,
    this.priceMoved = false,
    this.error,
  });

  /// `null` mientras se cotiza, o si no se pudo ([error]).
  final TradingOrder? order;

  /// Pidiendo el precio.
  final bool loading;

  /// Desde que toca confirmar hasta que el servidor contesta.
  final bool confirming;

  /// El precio cambió desde lo que vio: hay que confirmar de nuevo.
  final bool priceMoved;

  /// Código de `trading` (ver `TradingMessages`).
  final String? error;

  bool get canConfirm =>
      order?.status == TradingOrderStatus.previewed && !confirming && !loading;

  TradingOrderState copyWith({
    TradingOrder? order,
    bool? loading,
    bool? confirming,
    bool? priceMoved,
    String? error,
    bool clearError = false,
  }) => TradingOrderState(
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
class TradingOrderNotifier extends StateNotifier<TradingOrderState> {
  TradingOrderNotifier({
    required TradingRequest request,
    required TradingRepository repository,
    required ProductEvents events,
    void Function(TradingOrder order)? onSettled,
  }) : _request = request,
       _repository = repository,
       _events = events,
       _onSettled = onSettled,
       super(const TradingOrderState(loading: true)) {
    unawaited(_quote(request.id));
  }

  final TradingRequest _request;
  final TradingRepository _repository;
  final ProductEvents _events;
  final void Function(TradingOrder order)? _onSettled;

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
      _events.log(ProductEvent.tradingOrderPreviewed, {
        'side': order.side.name,
        'origin': _request.origin.name,
      });
      state = TradingOrderState(order: order);
      _follow(order);
    } on TradingException catch (e) {
      if (mounted) state = TradingOrderState(error: e.type);
    }
  }

  /// Un precio nuevo para el mismo pedido (venció, o falló la cotización).
  Future<void> requote() async {
    final order = state.order;
    // Con una orden mandada no hay nada que cotizar.
    if (state.loading ||
        (order != null && order.status != TradingOrderStatus.expired)) {
      return;
    }
    state = const TradingOrderState(loading: true);
    await _quote(const Uuid().v4());
  }

  /// [authenticate] corre con la orden tomada: dos toques piden Face ID una
  /// sola vez. Si lanza un [TradingException], no se manda y se muestra.
  Future<void> confirm(Future<bool> Function() authenticate) async {
    final order = state.order;
    if (order == null || !state.canConfirm) return;
    state = state.copyWith(confirming: true, clearError: true);
    final bool allowed;
    try {
      allowed = await authenticate();
    } on TradingException catch (e) {
      if (mounted) state = state.copyWith(confirming: false, error: e.type);
      return;
    }
    if (!mounted) return;
    if (!allowed) {
      state = state.copyWith(confirming: false);
      return;
    }
    _events.log(ProductEvent.tradingOrderConfirmed, {
      'side': order.side.name,
      'origin': _request.origin.name,
      if (_shownAt case final at?)
        'seconds_to_confirm': clock.now().difference(at).inSeconds,
    });
    try {
      final sent = await _repository.confirm(order.id);
      if (!mounted) return;
      state = TradingOrderState(order: sent);
      _follow(sent);
    } on TradingException catch (e) {
      if (!mounted) return;
      switch (e.type) {
        case TradingException.network || 'trading_failed':
          // No sabemos si llegó. Se pregunta; no se reenvía.
          state = TradingOrderState(
            order: order.withStatus(TradingOrderStatus.unknown),
          );
          _schedule();
        case 'price_moved' when e.order != null:
          _shownAt = clock.now();
          state = TradingOrderState(order: e.order, priceMoved: true);
        case 'order_expired':
          state = TradingOrderState(
            order: order.withStatus(TradingOrderStatus.expired),
          );
        default:
          state = TradingOrderState(order: order, error: e.type);
      }
    }
  }

  Future<void> cancel() async {
    final order = state.order;
    if (order == null || !state.canConfirm) return;
    state = TradingOrderState(
      order: order.withStatus(TradingOrderStatus.cancelled),
    );
    // Si no llega, el borrador igual vence solo en dos minutos.
    try {
      final now = await _repository.cancel(order.id);
      if (!mounted || now.status == TradingOrderStatus.cancelled) return;
      // Ya no era un borrador: vale lo que diga el servidor.
      state = TradingOrderState(order: now);
      _follow(now);
    } on TradingException {
      return;
    }
  }

  /// Pregunta ya cómo va (al volver a la app o con el botón).
  Future<void> check() async {
    final order = state.order;
    if (order == null || state.confirming) return;
    if (!order.status.isInFlight &&
        order.status != TradingOrderStatus.unresolved) {
      return;
    }
    _poll?.cancel();
    try {
      var now = await _repository.status(order.id);
      if (now.status == TradingOrderStatus.previewed) {
        // Se confirmó y para el servidor sigue siendo un borrador: la
        // confirmación puede no haber llegado o estar en camino. Se anula
        // allá, que es atómico: o ya la había tomado (y contesta en qué
        // está), o no se manda nunca.
        now = await _repository.cancel(order.id);
        if (now.status == TradingOrderStatus.cancelled) {
          now = now.withStatus(TradingOrderStatus.expired);
        }
      }
      if (!mounted) return;
      final changed = now.status != order.status;
      state = TradingOrderState(order: now);
      if (changed || now.status.isInFlight) _follow(now);
    } on TradingException catch (e) {
      if (!mounted) return;
      switch (e.type) {
        case 'trading_not_connected' ||
            'trading_reconnect_required' ||
            'trading_disabled' ||
            'trading_not_configured' ||
            'order_not_found':
          // Preguntar otra vez no va a cambiar la respuesta.
          _settleUnresolved(order);
        default:
          if (order.status.isInFlight) _schedule();
      }
    }
  }

  void _settleUnresolved(TradingOrder order) {
    if (order.status == TradingOrderStatus.unresolved) return;
    final unresolved = order.withStatus(TradingOrderStatus.unresolved);
    state = TradingOrderState(order: unresolved);
    _follow(unresolved);
  }

  void _follow(TradingOrder order) {
    if (order.status.isInFlight) {
      _schedule();
      return;
    }
    if (order.status
        case TradingOrderStatus.filled ||
            TradingOrderStatus.rejected ||
            TradingOrderStatus.unresolved) {
      _events.log(ProductEvent.tradingOrderResolved, {
        'side': order.side.name,
        'status': order.status.name,
        if (order.rejectReason != null) 'reject_reason': order.rejectReason,
      });
      _onSettled?.call(order);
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
final tradingOrderProvider = StateNotifierProvider.family<
  TradingOrderNotifier,
  TradingOrderState,
  TradingRequest
>((ref, request) {
  ref.watch(tradingUserIdProvider);
  return TradingOrderNotifier(
    request: request,
    repository: ref.watch(tradingRepositoryProvider),
    events: ref.watch(productEventsProvider),
    onSettled: (order) {
      unawaited(ref.read(tradingProvider.notifier).load());
      if (!order.demo && order.status == TradingOrderStatus.filled) {
        unawaited(ref.read(tradingPortfolioSyncProvider)());
      }
    },
  );
});
