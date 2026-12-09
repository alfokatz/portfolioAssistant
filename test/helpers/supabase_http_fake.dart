// Un SupabaseClient real con el HTTP falso: anota cada pedido y contesta lo
// que el test diga. Sirve para probar repositorios (qué tabla, qué filtros,
// qué cuerpo) sin red. Helper compartido: no es un test.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SentRequest {
  SentRequest(this.method, this.url, this.headers, this.body);

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String body;

  /// `<tabla>` o `rpc/<función>` (sin `/rest/v1/`).
  String get path => url.path.replaceFirst('/rest/v1/', '');

  Object? get json => body.isEmpty ? null : jsonDecode(body);
}

class SupabaseHttpFake {
  SupabaseHttpFake([this.respond]) {
    client = SupabaseClient(
      'https://project.supabase.co',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final sent = SentRequest(
          request.method,
          request.url,
          request.headers,
          request.body,
        );
        requests.add(sent);
        final answer = respond?.call(sent) ?? http.Response('[]', 200);
        // Postgrest lee `response.request`: el MockClient no lo completa.
        return http.Response(
          answer.body,
          answer.statusCode,
          headers: answer.headers,
          request: request,
        );
      }),
    );
  }

  /// Contesta un pedido; si devuelve `null`, `[]` con 200.
  http.Response? Function(SentRequest request)? respond;

  final requests = <SentRequest>[];
  late final SupabaseClient client;

  static http.Response ok(Object? json, {int status = 200}) => http.Response(
    jsonEncode(json),
    status,
    headers: {'content-type': 'application/json'},
  );

  static http.Response error(String code, {int status = 400}) => http.Response(
    jsonEncode({'code': code, 'message': 'error $code', 'details': null}),
    status,
    headers: {'content-type': 'application/json'},
  );

  void dispose() => client.dispose();
}
