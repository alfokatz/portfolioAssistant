import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_portfolio.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Error tipado de `trading` (`error.type`), o `network` si no hubo
/// respuesta: ahí NO se sabe si el servidor hizo algo.
class TradingException implements Exception {
  const TradingException(this.type, {this.order});

  static const network = 'network';

  final String type;

  /// `price_moved`: el borrador nuevo para confirmar. `order_in_flight`: la
  /// orden que está en curso.
  final TradingOrder? order;

  @override
  String toString() => 'TradingException($type)';
}

/// Las órdenes recientes se LEEN de la tabla (RLS); todo lo demás pasa por la edge function, la única que ve los tokens y la única
/// que habla con eToro.
class TradingRepository {
  TradingRepository({
    required SupabaseClient? Function() client,
    required PortyEdgeClient edge,
  }) : _client = client,
       _edge = edge;

  final SupabaseClient? Function() _client;
  final PortyEdgeClient _edge;

  /// Lo dice la función y no la tabla: es la única que sabe qué cuenta (real
  /// o demo) opera este entorno.
  Future<TradingAccount> loadAccount() async {
    final data = await _post('account');
    return (
      status: TradingConnectionStatus.fromWire(data['status']),
      demo: data['environment'] == 'demo',
    );
  }

  /// Las últimas órdenes que se mandaron en esa cuenta (los borradores no se
  /// muestran).
  Future<List<TradingOrder>> recentOrders({required bool demo}) async {
    final client = _client();
    if (client == null || client.auth.currentUser == null) return const [];
    final rows = await client
        .from('trading_orders')
        .select()
        .eq('environment', demo ? 'demo' : 'real')
        .not('submitted_at', 'is', null)
        .order('created_at', ascending: false)
        .limit(20);
    return rows.map(TradingOrder.fromRow).nonNulls.toList();
  }

  Future<Uri> startConnect() async {
    final url = (await _post('connect/start'))['authorizeUrl'];
    if (url is! String) throw const TradingException('bad_response');
    return Uri.parse(url);
  }

  /// `(status, reason)` de la vinculación.
  Future<({String status, String? reason})> completeConnect(
    String handle,
  ) async {
    final data = await _post('connect/complete', {'handle': handle});
    return (status: '${data['status']}', reason: data['reason'] as String?);
  }

  Future<void> disconnect() => _post('disconnect');

  Future<TradingPortfolio> portfolio() async =>
      TradingPortfolio.fromJson(await _post('portfolio'));

  Future<TradingOrder> preview(Map<String, Object?> request) =>
      _order('preview', request);

  Future<TradingOrder> confirm(String orderId) =>
      _order('confirm', {'orderId': orderId});

  Future<TradingOrder> cancel(String orderId) =>
      _order('cancel', {'orderId': orderId});

  Future<TradingOrder> status(String orderId) =>
      _order('status', {'orderId': orderId});

  Future<TradingOrder> _order(String op, Map<String, Object?> body) async {
    final data = await _post('orders/$op', body);
    final order = TradingOrder.fromJson(data['order']);
    // Una respuesta que no se entiende no dice qué pasó: como sin red.
    if (order == null) throw const TradingException(TradingException.network);
    return order;
  }

  Future<Map<String, Object?>> _post(
    String route, [
    Map<String, Object?> body = const {},
  ]) async {
    final response = await _edge.post('trading/$route', body);
    if (response.ok) return response.body!;
    final type = response.errorType;
    if (type == null) throw const TradingException(TradingException.network);
    final error = response.body?['error'];
    throw TradingException(
      type,
      order: TradingOrder.fromJson(error is Map ? error['order'] : null),
    );
  }
}

final tradingRepositoryProvider = Provider<TradingRepository>(
  (ref) => TradingRepository(
    client: () {
      try {
        return ref.read(supabaseClientProvider);
      } catch (_) {
        return null;
      }
    },
    edge: PortyEdgeClient(),
  ),
);
