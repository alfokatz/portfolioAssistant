import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/news_feed/data/news_explain_client.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_bundle.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_explanation.dart';
import 'package:portfolio_assistant/features/news_feed/domain/news_story.dart';

final newsExplainClientProvider = Provider<NewsExplainClient>(
  (_) => NewsExplainClient(),
);

/// El resumen de Porty de una nota. Queda en memoria la sesión (no
/// autoDispose): volver a la misma nota no lo pide de nuevo. La caché
/// fuerte es la del servidor, compartida.
final newsExplanationProvider =
    FutureProvider.family<NewsExplanation?, NewsExplainRequest>(
      (ref, request) => ref.read(newsExplainClientProvider).explain(request),
    );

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
  int page,
) {
  var left = newsExplainAhead + 1;
  for (var i = page.clamp(0, stories.length); i < stories.length; i++) {
    final story = stories[i];
    if (story is! NewsArticleStory) continue;
    ref.read(newsExplanationProvider(newsExplainRequestFor(story.article)));
    if (--left == 0) break;
  }
}
