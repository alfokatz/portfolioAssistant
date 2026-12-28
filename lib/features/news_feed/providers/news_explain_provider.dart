import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';
import 'package:portfolio_assistant/features/news_feed/providers/news_feed_provider.dart';

final newsExplainClientProvider = Provider<NewsExplainClient>(
  (_) => NewsExplainClient(),
);

/// El resumen de Porty de una nota: el guardado en el teléfono o, si no hay,
/// el del servidor (compartido entre usuarios). Queda en memoria la sesión.
final newsExplanationProvider = FutureProvider.family<
  NewsExplanation?,
  NewsExplainRequest
>((ref, request) async {
  final cache = ref.watch(newsLocalCacheProvider);
  final saved = cache.readExplanation(request.url, request.lang);
  if (saved != null) return saved;
  final found = await ref.read(newsExplainClientProvider).explain(request);
  if (found != null) {
    cache.writeExplanation(request.url, request.lang, found);
  } else {
    ref.read(_explainFailedAtProvider)[request] = ref.read(newsClockProvider)();
  }
  return found;
});

/// Cuándo falló cada resumen en esta sesión.
final _explainFailedAtProvider = Provider<Map<NewsExplainRequest, DateTime>>(
  (_) => {},
);

/// Pasado esto, un resumen que falló se vuelve a pedir al pasar por la nota
/// (antes quedaba sin resumen hasta cerrar la app). El servidor recuerda las
/// fallas unos minutos: insistir no gasta.
const newsExplainRetryAfter = Duration(minutes: 3);

/// El pedido de resumen de una nota del feed.
NewsExplainRequest newsExplainRequestFor(NewsArticle a) => NewsExplainRequest(
  url: a.url,
  title: a.title,
  source: a.source,
  ticker: a.ticker,
  filing: a.isFiling,
  lang: AppLanguage.code,
);

/// Cuántas notas por delante de la que se ve se piden de antemano.
const newsExplainAhead = 3;

/// Pide de antemano los resúmenes de la nota que se ve y de las
/// [newsExplainAhead] siguientes, para que al llegar a cada una el resumen
/// ya esté (antes aparecía la frase genérica y a los segundos el resumen).
/// Un pedido ya hecho no se repite: el family lo guarda.
void prefetchNewsExplanations(
  WidgetRef ref,
  List<NewsStory> stories,
  int page, {
  int ahead = newsExplainAhead,
}) {
  final failedAt = ref.read(_explainFailedAtProvider);
  final now = ref.read(newsClockProvider)();
  var left = ahead + 1;
  for (var i = page.clamp(0, stories.length); i < stories.length; i++) {
    final story = stories[i];
    if (story is! NewsArticleStory) continue;
    final request = newsExplainRequestFor(story.article);
    final failed = failedAt[request];
    if (failed != null && now.difference(failed) >= newsExplainRetryAfter) {
      failedAt.remove(request);
      ref.invalidate(newsExplanationProvider(request));
    }
    ref.read(newsExplanationProvider(request));
    if (--left == 0) break;
  }
}
