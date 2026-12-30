import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_client_provider.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Error tipado de `practice-trade` (`error.type`), o `network` si no hubo
/// respuesta: ahí NO se sabe si el servidor hizo algo.
class PracticeException implements Exception {
  const PracticeException(this.type, {this.order});

  static const network = 'network';

  final String type;

  /// `price_moved`: el borrador nuevo para confirmar. `order_in_flight`: la
  /// orden que está en curso.
  final PracticeOrder? order;

  @override
  String toString() => 'PracticeException($type)';
}

/// La conexión y las órdenes recientes se LEEN de las tablas (RLS); todo lo
/// demás pasa por la edge function, la única que ve los tokens y la única
/// que habla con eToro.
class PracticeRepository {
  PracticeRepository({
    required SupabaseClient? Function() client,
    required PortyEdgeClient edge,
  }) : _client = client,
       _edge = edge;

  final SupabaseClient? Function() _client;
  final PortyEdgeClient _edge;

  Future<PracticeConnectionStatus> loadConnection() async {
    final client = _client();
    if (client == null || client.auth.currentUser == null) {
      return PracticeConnectionStatus.notConnected;
    }
    final row =
        await client
            .from('practice_connections')
            .select('status')
            .maybeSingle();
    return PracticeConnectionStatus.fromWire(row?['status']);
  }

  /// Las últimas órdenes que se mandaron (los borradores no se muestran).
  Future<List<PracticeOrder>> recentOrders() async {
    final client = _client();
    if (client == null || client.auth.currentUser == null) return const [];
    final rows = await client
        .from('practice_orders')
        .select()
        .not('submitted_at', 'is', null)
        .order('created_at', ascending: false)
        .limit(20);
    return rows.map(PracticeOrder.fromRow).nonNulls.toList();
  }

  Future<Uri> startConnect() async {
    final url = (await _post('connect/start'))['authorizeUrl'];
    if (url is! String) throw const PracticeException('bad_response');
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

  Future<PracticePortfolio> portfolio() async =>
      PracticePortfolio.fromJson(await _post('portfolio'));

  Future<PracticeOrder> preview(Map<String, Object?> request) =>
      _order('preview', request);

  Future<PracticeOrder> confirm(String orderId) =>
      _order('confirm', {'orderId': orderId});

  Future<PracticeOrder> cancel(String orderId) =>
      _order('cancel', {'orderId': orderId});

  Future<PracticeOrder> status(String orderId) =>
      _order('status', {'orderId': orderId});

  Future<PracticeOrder> _order(String op, Map<String, Object?> body) async {
    final data = await _post('orders/$op', body);
    final order = PracticeOrder.fromJson(data['order']);
    // Una respuesta que no se entiende no dice qué pasó: como sin red.
    if (order == null) throw const PracticeException(PracticeException.network);
    return order;
  }

  Future<Map<String, Object?>> _post(
    String route, [
    Map<String, Object?> body = const {},
  ]) async {
    final response = await _edge.post('practice-trade/$route', body);
    if (response.ok) return response.body!;
    final type = response.errorType;
    if (type == null) throw const PracticeException(PracticeException.network);
    final error = response.body?['error'];
    throw PracticeException(
      type,
      order: PracticeOrder.fromJson(error is Map ? error['order'] : null),
    );
  }
}

final practiceRepositoryProvider = Provider<PracticeRepository>(
  (ref) => PracticeRepository(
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
