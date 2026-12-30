// La frontera con practice-trade: rutas, errores tipados y "sin respuesta".
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/features/practice_trading/data/practice_repository.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);

  /// 0 = se corta la conexión.
  final int status;
  final Object body;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (status == 0) {
      throw DioException.connectionError(requestOptions: options, reason: 'x');
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _order = {
  'id': 'o1',
  'side': 'buy',
  'ticker': 'AAPL',
  'status': 'previewed',
  'quotePrice': 243.18,
};

(PracticeRepository, _Adapter) _repo(int status, Object body) {
  final adapter = _Adapter(status, body);
  return (
    PracticeRepository(
      client: () => null,
      edge: PortyEdgeClient(
        dio: Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = adapter,
        baseUrl: 'https://x.supabase.co/functions/v1',
        accessToken: () async => 'jwt',
        anonKey: 'anon',
      ),
    ),
    adapter,
  );
}

Matcher _throws(String type, {String? orderId}) => throwsA(
  isA<PracticeException>()
      .having((e) => e.type, 'type', type)
      .having((e) => e.order?.id, 'order', orderId),
);

void main() {
  test('confirm sends only the order id', () async {
    final (repo, http) = _repo(200, {'order': _order});
    expect((await repo.confirm('o1')).status, PracticeOrderStatus.previewed);
    expect(http.requests, hasLength(1));
    expect(
      http.requests.single.uri.path,
      endsWith('/practice-trade/orders/confirm'),
    );
    expect(http.requests.single.data, {'orderId': 'o1'});
  });

  test('price_moved brings the new draft', () {
    final (repo, _) = _repo(409, {
      'error': {
        'type': 'price_moved',
        'order': {..._order, 'id': 'o2'},
      },
    });
    expect(repo.confirm('o1'), _throws('price_moved', orderId: 'o2'));
  });

  test('no answer, an untyped 5xx and an unreadable 200 are all "network": '
      'nobody knows if it was sent', () async {
    for (final (status, body) in [
      (0, <String, Object?>{}),
      (502, <String, Object?>{}),
      (200, <String, Object?>{'order': 'nope'}),
    ]) {
      final (repo, http) = _repo(status, body);
      await expectLater(repo.confirm('o1'), _throws('network'));
      expect(http.requests, hasLength(1), reason: '$status');
    }
  });

  test('a row of practice_orders reads the same as the function', () {
    final o = PracticeOrder.fromRow({
      'id': 'o1',
      'side': 'sell',
      'ticker': 'AAPL',
      'company_name': 'Apple',
      'status': 'filled',
      'quote_price': 100,
      'preview': {'estimatedUnits': 2},
      'filled_units': 2,
      'filled_price': 101,
      'created_at': '2026-12-29T10:00:00Z',
    });
    expect(o?.side, PracticeSide.sell);
    expect(o?.estimatedTotalUsd, 200);
    expect(o?.createdAt, DateTime.utc(2026, 12, 29, 10));
  });
}
