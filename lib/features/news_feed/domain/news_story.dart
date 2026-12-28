import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';

/// Una pantalla del feed vertical de Noticias. El feed tiene principio
/// (Porty abre) y fin (Porty cierra): nunca es infinito.
sealed class NewsStory {
  const NewsStory();
}

/// Qué dice Porty al abrir el feed.
enum NewsIntroKind {
  /// Hay notas de lo tuyo.
  mine,

  /// No hubo notas de lo tuyo en 48 h.
  empty,

  /// El servidor todavía está buscando (y no hay nada para mostrar).
  searching,

  /// No se pudo consultar ahora.
  unavailable,

  /// Free: cuántas posiciones tienen noticias, sin decir cuáles.
  locked,
}

class NewsIntroStory extends NewsStory {
  const NewsIntroStory({
    required this.kind,
    this.count = 0,
    this.leadTicker,
    this.leadWeight,
    this.newCount = 0,
    this.stillSearching = false,
    this.searchingTickers = const [],
  });

  final NewsIntroKind kind;

  /// [NewsIntroKind.mine]: cuántas notas; [NewsIntroKind.locked]: cuántas
  /// posiciones con noticias.
  final int count;

  /// El ticker de la primera nota y su peso en la cartera (en %), si se sabe.
  final String? leadTicker;
  final double? leadWeight;

  /// Cuántas llegaron después de la última visita (0 si son todas: no aporta).
  final int newCount;

  /// Ya hay notas pero el servidor sigue buscando más.
  final bool stillSearching;
  final List<String> searchingTickers;
}

/// Una nota de lo tuyo, con su video (del mismo activo) si hay.
class NewsArticleStory extends NewsStory {
  const NewsArticleStory({
    required this.article,
    this.weight,
    this.dayPct,
    this.video,
    this.isNew = false,
  });

  final NewsArticle article;

  /// Peso del activo en la cartera, en %.
  final double? weight;

  /// Variación del día del activo (de lo que movió la cartera).
  final double? dayPct;
  final NewsVideo? video;

  /// Llegó después de la última visita.
  final bool isNew;
}

/// Un video de un activo de la cartera, sin nota (Free, o un activo sin
/// notas en 48 h).
class NewsHoldingVideoStory extends NewsStory {
  const NewsHoldingVideoStory({required this.video, this.weight, this.dayPct});

  final NewsVideo video;
  final double? weight;
  final double? dayPct;
}

/// "El mercado hoy": se carga recién cuando el usuario llega.
class NewsMarketStory extends NewsStory {
  const NewsMarketStory();
}

/// Un tema que sigue, resumido.
class NewsTopicStory extends NewsStory {
  const NewsTopicStory(this.digest);
  final NewsTopicDigest digest;
}

/// Un video de un tema o del mercado.
class NewsVideoStory extends NewsStory {
  const NewsVideoStory(this.video);
  final NewsVideo video;
}

/// "Ya estás al día".
class NewsOutroStory extends NewsStory {
  const NewsOutroStory({required this.hasTopics});

  /// Sigue algún tema (si no, se le ofrece elegir).
  final bool hasTopics;
}

/// Lo que se muestra de cada bloque (los sub-interruptores del brief).
class NewsStoryPieces {
  const NewsStoryPieces({
    this.market = true,
    this.topics = true,
    this.videos = true,
  });

  final bool market;
  final bool topics;
  final bool videos;
}

/// Arma el feed:
///
/// 1. Porty abre (con el estado de lo tuyo).
/// 2. Lo tuyo: primero lo que llegó después de la última visita ([newUrls]);
///    adentro de cada grupo, de la posición que más pesa a la que menos (lo de la
///    watchlist al final); a igual peso, el orden del servidor. Cada nota
///    lleva el video de su activo, si hay.
/// 3. Videos de activos que no tuvieron nota (en Free, todos).
/// 4. El mercado, los temas que sigue y los videos de temas (hasta
///    [maxTopicVideos]).
/// 5. Porty cierra.
List<NewsStory> buildNewsStories(
  NewsBundle bundle, {
  Map<String, double> weights = const {},
  Map<String, double> dayMoves = const {},
  bool searching = false,
  Set<String> newUrls = const {},
  NewsStoryPieces pieces = const NewsStoryPieces(),
}) {
  String norm(String t) => t.trim().toUpperCase();
  double? weightOf(String? ticker) {
    if (ticker == null) return null;
    final w = weights[norm(ticker)];
    return w != null && w.isFinite ? w : null;
  }

  double? moveOf(String? ticker) {
    if (ticker == null) return null;
    final m = dayMoves[norm(ticker)];
    return m != null && m.isFinite ? m : null;
  }

  // Lo tuyo, ordenado por peso (estable: a igual peso, el del servidor).
  final indexed = [
    for (var i = 0; i < bundle.mine.length; i++) (i, bundle.mine[i]),
  ];
  double rank(NewsArticle a) =>
      a.watch ? -2 : (a.ticker == null ? -1.5 : (weightOf(a.ticker) ?? -1));
  // Si todas son nuevas (la primera visita, o la de otro día) no se marcan.
  final newCount = bundle.mine.where((a) => newUrls.contains(a.url)).length;
  final marksNew = newCount > 0 && newCount < bundle.mine.length;
  bool isNew(NewsArticle a) => marksNew && newUrls.contains(a.url);
  indexed.sort((x, y) {
    if (isNew(x.$2) != isNew(y.$2)) return isNew(x.$2) ? -1 : 1;
    final byWeight = rank(y.$2).compareTo(rank(x.$2));
    return byWeight != 0 ? byWeight : x.$1.compareTo(y.$1);
  });
  final mine = [for (final e in indexed) e.$2];

  // Un video por activo, pegado a la primera nota de ese activo.
  final videosByTicker = <String, NewsVideo>{
    for (final v in bundle.holdingVideos)
      if (v.ticker != null) norm(v.ticker!): v,
  };
  final usedVideos = <String>{};
  final articles = <NewsStory>[];
  for (final a in mine) {
    final key = a.ticker == null ? null : norm(a.ticker!);
    NewsVideo? video;
    if (key != null && !a.watch && !usedVideos.contains(key)) {
      video = videosByTicker[key];
      if (video != null) usedVideos.add(key);
    }
    articles.add(
      NewsArticleStory(
        article: a,
        weight: a.watch ? null : weightOf(a.ticker),
        dayPct: a.watch ? null : moveOf(a.ticker),
        video: video,
        isNew: isNew(a),
      ),
    );
  }
  final leftoverVideos = [
    for (final v in bundle.holdingVideos)
      if (!usedVideos.contains(norm(v.ticker!)))
        NewsHoldingVideoStory(
          video: v,
          weight: weightOf(v.ticker),
          dayPct: moveOf(v.ticker),
        ),
  ]..sort((a, b) => (b.weight ?? -1).compareTo(a.weight ?? -1));

  final lead = mine.firstOrNull;
  final intro = switch (bundle) {
    final b when b.isLocked => NewsIntroStory(
      kind: NewsIntroKind.locked,
      count: b.lockedCount!,
    ),
    final b when b.mine.isNotEmpty => NewsIntroStory(
      kind: NewsIntroKind.mine,
      count: b.mine.length,
      leadTicker: lead?.watch == true ? null : lead?.ticker,
      leadWeight: lead?.watch == true ? null : weightOf(lead?.ticker),
      newCount: marksNew ? newCount : 0,
      stillSearching: searching,
    ),
    _ when searching => NewsIntroStory(
      kind: NewsIntroKind.searching,
      searchingTickers: bundle.searching?.tickers ?? const [],
    ),
    final b when b.mineStatus == NewsListStatus.unavailable =>
      const NewsIntroStory(kind: NewsIntroKind.unavailable),
    _ => const NewsIntroStory(kind: NewsIntroKind.empty),
  };

  final topics = [
    if (pieces.topics)
      for (final t in bundle.topics)
        if (t.status == NewsDigestStatus.ok && t.lines.isNotEmpty)
          NewsTopicStory(t),
  ];

  return [
    intro,
    if (!bundle.isLocked) ...articles,
    if (pieces.videos) ...leftoverVideos,
    if (pieces.market) const NewsMarketStory(),
    ...topics,
    if (pieces.videos)
      for (final v in bundle.videos.take(maxTopicVideos)) NewsVideoStory(v),
    NewsOutroStory(hasTopics: bundle.topics.isNotEmpty),
  ];
}

/// Videos de temas y mercado que entran al feed (el resto queda en cada
/// tema).
const maxTopicVideos = 3;

/// La frase de Porty sobre una nota: clave de traducción y sus argumentos.
/// Se arma con los números de la cartera, nunca la escribe el modelo, y
/// nunca dice que la nota explica el movimiento (solo que da contexto).
(String, Map<String, String>) newsStoryLineKey(
  NewsArticle article, {
  double? weight,
  double? dayPct,
  required String Function(double pct, {bool signed}) formatPct,
}) {
  final ticker = article.ticker;
  if (article.isFiling && ticker != null) {
    return ('news_story_line_filing', {'ticker': ticker});
  }
  if (ticker == null) return ('news_story_line_generic', const {});
  if (article.watch) return ('news_story_line_watch', {'ticker': ticker});
  if (dayPct != null && dayPct.abs() >= 1) {
    return (
      'news_story_line_moved',
      {'ticker': ticker, 'pct': formatPct(dayPct, signed: true)},
    );
  }
  if (weight == null) return ('news_story_line_held', {'ticker': ticker});
  final pct = formatPct(weight, signed: false);
  if (weight >= 15) {
    return ('news_story_line_big', {'ticker': ticker, 'pct': pct});
  }
  if (weight < 5) {
    return ('news_story_line_small', {'ticker': ticker, 'pct': pct});
  }
  return ('news_story_line_mid', {'ticker': ticker, 'pct': pct});
}

/// Una clave estable por pantalla, para seguirla si el feed cambia. Las notas
/// van por URL: el `id` es la posición en la respuesta y cambia de una a otra.
String newsStoryKey(NewsStory s) => switch (s) {
  NewsIntroStory() => 'intro',
  NewsArticleStory(:final article) => 'article:${article.url}',
  NewsHoldingVideoStory(:final video) => 'hvideo:${video.videoId}',
  NewsMarketStory() => 'market',
  NewsTopicStory(:final digest) => 'topic:${digest.topicId}',
  NewsVideoStory(:final video) => 'video:${video.videoId}',
  NewsOutroStory() => 'outro',
};
