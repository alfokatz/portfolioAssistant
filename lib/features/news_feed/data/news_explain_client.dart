import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/porty_edge_client.dart';

/// Lo que se le pide a `news-explain` por una nota.
class NewsExplainRequest {
  const NewsExplainRequest({
    required this.url,
    required this.title,
    required this.source,
    required this.filing,
    required this.lang,
    this.ticker,
  });

  final String url;
  final String title;
  final String source;
  final String? ticker;

  /// Comunicado de la SEC (`kind: filing`); si no, nota de prensa.
  final bool filing;
  final String lang;

  Map<String, Object?> toJson() => {
    'url': url,
    'title': title,
    'source': source,
    'ticker': ticker,
    'kind': filing ? 'filing' : 'press',
    'lang': lang,
  };

  // La misma nota en el mismo idioma es el mismo resumen (clave del family).
  @override
  bool operator ==(Object other) =>
      other is NewsExplainRequest && other.url == url && other.lang == lang;

  @override
  int get hashCode => Object.hash(url, lang);
}

/// Cliente de `news-explain`. Nunca lanza: sin resumen devuelve null.
class NewsExplainClient {
  NewsExplainClient({PortyEdgeClient? client})
    : _client = client ?? PortyEdgeClient();

  final PortyEdgeClient _client;

  Future<NewsExplanation?> explain(NewsExplainRequest request) async {
    if (!request.url.startsWith('https://')) return null;
    try {
      final response = await _client.post('news-explain', request.toJson());
      return response.ok ? NewsExplanation.tryParse(response.body) : null;
    } catch (_) {
      return null;
    }
  }
}
