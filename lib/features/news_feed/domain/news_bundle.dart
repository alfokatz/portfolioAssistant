import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_bundle.dart';

/// Una noticia del feed (`mine` o `topic_news`): título, medio y link. Nunca
/// se copia texto del artículo. [ticker] falta en las de un tema.
class NewsArticle {
  const NewsArticle({
    required this.id,
    required this.title,
    required this.source,
    required this.domain,
    required this.url,
    this.ticker,
    this.watch = false,
    this.publishedAt,
    this.preferred = false,
    this.imageUrl,
    this.sourceKind,
    this.filingForm,
  });

  final String id;
  final String? ticker;

  /// `kind: watch` (solo Gold). Si no, de la cartera o de un tema.
  final bool watch;
  final String title;
  final String source;
  final String domain;
  final String url;
  final DateTime? publishedAt;
  final bool preferred;

  /// Foto de la nota (`image_url`, https), si el servidor la trae.
  final String? imageUrl;

  /// `filing` para los comunicados de la SEC; `null` en una nota de prensa.
  final String? sourceKind;

  /// Tipo de formulario de la SEC ("8-K"), solo en los `filing`.
  final String? filingForm;

  /// Comunicado oficial de la SEC: sin foto, con chip y "Leer en la SEC".
  bool get isFiling => sourceKind == 'filing';

  static NewsArticle? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final source = raw['source'];
    final url = raw['url'];
    if (id is! String || title is! String || title.trim().isEmpty) return null;
    if (source is! String || url is! String) return null;
    // "CNBC" de CNBC: un link sin titular no dice de qué trata la nota.
    if (title.trim().toLowerCase() == source.trim().toLowerCase()) return null;
    return NewsArticle(
      id: id,
      title: title,
      source: source,
      domain: raw['domain'] is String ? raw['domain'] as String : '',
      url: url,
      ticker: raw['ticker'] is String ? raw['ticker'] as String : null,
      watch: raw['kind'] == 'watch',
      publishedAt: DateTime.tryParse('${raw['published_at']}'),
      preferred: raw['preferred'] == true,
      imageUrl: parseImageUrl(raw['image_url']),
      sourceKind:
          raw['source_kind'] is String ? raw['source_kind'] as String : null,
      filingForm: switch (raw['filing_form']) {
        final String f when f.trim().isNotEmpty => f.trim(),
        _ => null,
      },
    );
  }
}

/// Una viñeta del resumen de un tema: una oración con sus fuentes.
class NewsDigestLine {
  const NewsDigestLine({required this.text, required this.sourceIds});

  final String text;
  final List<String> sourceIds;

  static NewsDigestLine? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final text = raw['text'];
    if (text is! String || text.trim().isEmpty) return null;
    final ids = raw['source_ids'];
    return NewsDigestLine(
      text: text,
      sourceIds: ids is List ? ids.whereType<String>().toList() : const [],
    );
  }
}

/// `ok` | `empty` | `failed`: un tema que falló no tumba el resto.
enum NewsDigestStatus { ok, empty, failed }

class NewsTopicDigest {
  const NewsTopicDigest({
    required this.topicId,
    required this.label,
    required this.status,
    this.lines = const [],
    this.asOf,
  });

  final String topicId;
  final String label;
  final NewsDigestStatus status;
  final List<NewsDigestLine> lines;
  final DateTime? asOf;

  static NewsTopicDigest? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['topic_id'];
    final label = raw['label'];
    if (id is! String || label is! String) return null;
    final lines = raw['summary'];
    return NewsTopicDigest(
      topicId: id,
      label: label,
      status: switch (raw['status']) {
        'ok' => NewsDigestStatus.ok,
        'failed' => NewsDigestStatus.failed,
        _ => NewsDigestStatus.empty,
      },
      lines:
          lines is List
              ? lines
                  .map(NewsDigestLine.tryParse)
                  .whereType<NewsDigestLine>()
                  .toList()
              : const [],
      asOf: DateTime.tryParse('${raw['as_of']}'),
    );
  }
}

/// Una referencia de "Mercado hoy" (índice, materia prima, tasa…). El
/// orden es el del catálogo: nunca se reordena por el tamaño del movimiento.
class NewsInstrument {
  const NewsInstrument({
    required this.symbol,
    required this.label,
    required this.kind,
    this.pct,
    this.asOf,
  });

  final String symbol;
  final String label;
  final String kind;

  /// Variación del último cierre; `null` si no hay dato.
  final double? pct;
  final DateTime? asOf;

  static NewsInstrument? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final symbol = raw['symbol'];
    final label = raw['label'];
    if (symbol is! String || label is! String) return null;
    final pct = raw['pct'];
    return NewsInstrument(
      symbol: symbol,
      label: label,
      kind: raw['kind'] is String ? raw['kind'] as String : 'index',
      pct: pct is num && pct.isFinite ? pct.toDouble() : null,
      asOf: DateTime.tryParse('${raw['as_of']}'),
    );
  }
}

/// Un video de un canal oficial de un medio (YouTube).
class NewsVideo {
  const NewsVideo({
    required this.videoId,
    required this.title,
    required this.channel,
    required this.url,
    this.topicId,
    this.ticker,
    this.publishedAt,
    this.thumbnail,
    this.serverEmbeddable,
  });

  final String videoId;
  final String title;
  final String channel;
  final String url;
  final String? topicId;

  /// El activo de la cartera del que habla (`holding_videos`); `null` en los
  /// de temas y mercado.
  final String? ticker;
  final DateTime? publishedAt;
  final String? thumbnail;

  /// Lo que dice el servidor (`embeddable`); `null` si el bundle es viejo y
  /// no trae el campo.
  final bool? serverEmbeddable;

  static final _id = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// Se muestra el reproductor solo si el id tiene forma de YouTube (11
  /// caracteres) y el servidor no dijo `false`. Sin el campo, solo el id.
  bool get embeddable => serverEmbeddable != false && _id.hasMatch(videoId);

  static NewsVideo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['video_id'];
    final title = raw['title'];
    final channel = raw['channel'];
    final url = raw['url'];
    if (id is! String || title is! String || channel is! String) return null;
    if (url is! String) return null;
    final thumb = raw['thumbnail'];
    return NewsVideo(
      videoId: id,
      title: title,
      channel: channel,
      url: url,
      topicId: raw['topic_id'] is String ? raw['topic_id'] as String : null,
      ticker: switch (raw['ticker']) {
        final String t when t.trim().isNotEmpty => t.trim().toUpperCase(),
        _ => null,
      },
      publishedAt: DateTime.tryParse('${raw['published_at']}'),
      thumbnail: thumb is String && thumb.startsWith('https://') ? thumb : null,
      serverEmbeddable:
          raw['embeddable'] is bool ? raw['embeddable'] as bool : null,
    );
  }
}

/// Por qué una lista de notas está vacía (`mine_status`, `topic_news_status`):
/// `empty` = no hubo noticias; `unavailable` = no se pudo consultar ahora.
/// `null` si el servidor no lo dice (Free, bundle viejo).
enum NewsListStatus {
  ok,
  empty,
  unavailable,

  /// Lista vacía pero el servidor está buscando (ver [NewsSearching]).
  searching;

  static NewsListStatus? parse(Object? raw) => switch (raw) {
    'ok' => NewsListStatus.ok,
    'empty' => NewsListStatus.empty,
    'unavailable' => NewsListStatus.unavailable,
    'searching' => NewsListStatus.searching,
    _ => null,
  };
}

/// Búsqueda en curso del lado del servidor: la app vuelve a pedir el mismo
/// scope cada [retryAfter], hasta [maxRetries] veces.
class NewsSearching {
  const NewsSearching({required this.tickers, required this.retryAfter});

  static const maxRetries = 4;
  static const defaultRetryAfter = Duration(seconds: 10);

  final List<String> tickers;
  final Duration retryAfter;

  static NewsSearching? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final tickers = raw['tickers'];
    final after = raw['retry_after_s'];
    return NewsSearching(
      tickers:
          tickers is List
              ? tickers
                  .whereType<String>()
                  .where((t) => t.trim().isNotEmpty)
                  .toList()
              : const [],
      retryAfter:
          after is num && after.isFinite && after > 0
              ? Duration(milliseconds: (after * 1000).round())
              : defaultRetryAfter,
    );
  }
}

/// La respuesta de `daily-brief` para `feed`, `topic` y `market` (§3.5).
/// Tolerante: un bloque que falta o viene roto llega vacío.
class NewsBundle {
  const NewsBundle({
    this.tier = 'free',
    this.mine = const [],
    this.mineStatus,
    this.topicNewsStatus,
    this.lockedCount,
    this.topics = const [],
    this.topicNews = const [],
    this.instruments = const [],
    this.pulse = const [],
    this.videos = const [],
    this.holdingVideos = const [],
    this.sources = const {},
    this.asOf,
    this.searching,
  });

  static const empty = NewsBundle();

  final String tier;

  /// Titulares de la cartera (y, en Gold, de la watchlist).
  final List<NewsArticle> mine;

  /// Por qué [mine] está vacía (solo Premium/Gold).
  final NewsListStatus? mineStatus;

  /// Lo mismo para [topicNews] (scope `topic`).
  final NewsListStatus? topicNewsStatus;

  /// Free: cuántos tickers de su cartera tienen noticias en 48 h. Sin
  /// tickers. `null` si el plan sí ve [mine].
  final int? lockedCount;
  final List<NewsTopicDigest> topics;

  /// Titulares de un tema (scope `topic`).
  final List<NewsArticle> topicNews;
  final List<NewsInstrument> instruments;
  final List<BriefMarketFact> pulse;
  final List<NewsVideo> videos;

  /// Videos de los activos de la cartera (`holding_videos`, con `ticker`).
  /// En todos los planes: YouTube no deja condicionarlos a un plan pago.
  final List<NewsVideo> holdingVideos;
  final Map<String, BriefSource> sources;
  final DateTime? asOf;

  /// Hay una búsqueda en curso (puede venir con [mine] no vacía).
  final NewsSearching? searching;

  static NewsBundle parse(Map<String, Object?> body) {
    final plan = body['plan'];
    final market = body['market'];
    final locked = body['locked'];
    final sources = body['sources'];
    List<T> list<T>(Object? raw, T? Function(Object?) parse) =>
        raw is List ? raw.map(parse).whereType<T>().toList() : <T>[];
    final count = locked is Map ? locked['mine_tickers_48h'] : null;
    return NewsBundle(
      tier:
          plan is Map && plan['tier'] is String
              ? plan['tier'] as String
              : 'free',
      mine: list(body['mine'], NewsArticle.tryParse),
      mineStatus: NewsListStatus.parse(body['mine_status']),
      topicNewsStatus: NewsListStatus.parse(body['topic_news_status']),
      lockedCount: count is num ? count.toInt() : null,
      topics: list(body['topics'], NewsTopicDigest.tryParse),
      topicNews: list(body['topic_news'], NewsArticle.tryParse),
      instruments: list(
        market is Map ? market['instruments'] : null,
        NewsInstrument.tryParse,
      ),
      pulse: list(
        market is Map ? market['pulse'] : null,
        BriefMarketFact.tryParse,
      ),
      videos: list(body['videos'], NewsVideo.tryParse),
      holdingVideos:
          list(
            body['holding_videos'],
            NewsVideo.tryParse,
          ).where((v) => v.ticker != null).toList(),
      sources: {
        if (sources is Map)
          for (final e in sources.entries)
            if (e.key is String)
              if (BriefSource.tryParse(e.value) case final s?)
                e.key as String: s,
      },
      asOf: DateTime.tryParse('${body['as_of']}'),
      searching: NewsSearching.tryParse(body['searching']),
    );
  }

  /// La primera fuente citada por [ids] que exista.
  BriefSource? sourceOf(List<String> ids) {
    for (final id in ids) {
      final s = sources[id];
      if (s != null) return s;
    }
    return null;
  }

  /// Porty está buscando noticias ahora mismo (y todavía no hay para mostrar).
  bool get isSearching =>
      searching != null || mineStatus == NewsListStatus.searching;

  bool get isLocked => lockedCount != null;
}
